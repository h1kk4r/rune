defmodule Rune.Daemon do
  @moduledoc """
  Lightweight background daemon for warming prompt snapshots and serving prompt
  render requests.

  The daemon reads queued working directories from a spool file and refreshes
  their cached prompt metadata on a short interval. This keeps prompt renders
  fast without making shell hooks run expensive Git/runtime commands inline.
  """

  alias Rune.Prompt.Context
  alias Rune.Config.Loader
  alias Rune.Prompt.Default

  @poll_interval_ms 1_500
  @render_timeout_ms 80
  @heartbeat_stale_after_ms 5_000
  @start_wait_attempts 20
  @start_wait_interval_ms 50

  @spec ensure_started() :: :ok | {:error, :failed_to_start}
  def ensure_started do
    case status() do
      :running -> :ok
      :stale -> start()
      :stopped -> start()
    end
  end

  @spec start() :: :ok | {:error, :failed_to_start}
  def start do
    stop_if_stale()
    File.mkdir_p!(runtime_dir())

    script = to_string(:escript.script_name())
    command = "nohup #{shell_escape(script)} daemon run >/dev/null 2>&1 &"
    System.cmd("/bin/sh", ["-c", command], stderr_to_stdout: true)
    wait_until_running(@start_wait_attempts)
  end

  @spec run() :: no_return()
  def run do
    File.mkdir_p!(runtime_dir())
    File.mkdir_p!(sessions_dir())
    ensure_fifo(request_fifo())
    File.write!(pid_file(), os_pid())
    heartbeat()
    spawn_link(fn -> request_loop() end)
    loop()
  end

  @spec stop() :: :ok
  def stop do
    case read_pid() do
      {:ok, pid} ->
        System.cmd("kill", ["-TERM", pid], stderr_to_stdout: true)
        cleanup_runtime_files()
        :ok

      :error ->
        :ok
    end
  end

  @spec status() :: :running | :stale | :stopped
  def status do
    cond do
      not File.exists?(pid_file()) -> :stopped
      heartbeat_fresh?() and File.exists?(request_fifo()) -> :running
      true -> :stale
    end
  end

  @spec touch(String.t()) :: :ok
  def touch(cwd) when is_binary(cwd) do
    File.mkdir_p!(runtime_dir())
    File.write!(queue_file(), cwd <> "\n", [:append])
    :ok
  end

  @spec request(String.t()) :: :ok
  def request(session_id) when is_binary(session_id) do
    ensure_fifo(request_fifo())
    File.write!(request_fifo(), session_id <> "\n")
    :ok
  end

  @spec render(map(), keyword()) :: {:ok, String.t()} | {:error, term()}
  def render(state, opts \\ []) when is_map(state) and is_list(opts) do
    timeout_ms = Keyword.get(opts, :timeout_ms, @render_timeout_ms)
    session_id = session_id()

    try do
      with :running <- status(),
         :ok <- write_state(session_id, state),
         :ok <- request(session_id),
         {:ok, prompt} <- await_response(session_id, timeout_ms) do
        {:ok, prompt}
      else
        :stopped -> {:error, :daemon_stopped}
        :stale -> {:error, :daemon_stale}
        {:error, _} = error -> error
        other -> {:error, other}
      end
    after
      cleanup_session(session_id)
    end
  end

  @spec runtime_dir() :: String.t()
  def runtime_dir do
    System.get_env("RUNE_RUNTIME_DIR") ||
      Path.join(System.tmp_dir!(), "rune-daemon-#{System.get_env("USER") || "user"}")
  end

  @spec pid_file() :: String.t()
  def pid_file, do: Path.join(runtime_dir(), "daemon.pid")

  @spec queue_file() :: String.t()
  def queue_file, do: Path.join(runtime_dir(), "queue")

  @spec heartbeat_file() :: String.t()
  def heartbeat_file, do: Path.join(runtime_dir(), "heartbeat")

  @spec request_fifo() :: String.t()
  def request_fifo, do: Path.join(runtime_dir(), "request.fifo")

  @spec sessions_dir() :: String.t()
  def sessions_dir, do: Path.join(runtime_dir(), "sessions")

  @spec state_file(String.t()) :: String.t()
  def state_file(session_id), do: Path.join(sessions_dir(), "#{session_id}.state")

  @spec response_fifo(String.t()) :: String.t()
  def response_fifo(session_id), do: Path.join(sessions_dir(), "#{session_id}.response.fifo")

  @spec response_file(String.t()) :: String.t()
  def response_file(session_id), do: Path.join(sessions_dir(), "#{session_id}.response")

  defp loop do
    heartbeat()
    flush_queue()

    receive do
    after
      @poll_interval_ms -> loop()
    end
  end

  defp flush_queue do
    dirs =
      case File.read(queue_file()) do
        {:ok, contents} ->
          File.write!(queue_file(), "")

          contents
          |> String.split("\n", trim: true)
          |> Enum.uniq()

        {:error, _} ->
          []
      end

    Enum.each(dirs, fn cwd -> Context.refresh(cwd: cwd) end)
  end

  defp request_loop do
    ensure_fifo(request_fifo())

    {:ok, device} = File.open(request_fifo(), [:read])

    try do
      device
      |> IO.stream(:line)
      |> Enum.each(fn line ->
        session_id = String.trim(line)
        if session_id != "", do: handle_request(session_id)
      end)
    after
      File.close(device)
    end

    request_loop()
  end

  defp handle_request(session_id) do
    with {:ok, state} <- read_state(session_id) do
      prompt = render_session_prompt(state)
      File.write!(response_file(session_id), prompt)
    end
  rescue
    _ -> :ok
  end

  defp read_state(session_id) do
    path = state_file(session_id)

    with {:ok, content} <- File.read(path) do
      state =
        content
        |> String.split("\n", trim: true)
        |> Enum.reduce(%{}, fn line, acc ->
          case String.split(line, "=", parts: 2) do
            [key, value] -> Map.put(acc, key, value)
            _ -> acc
          end
        end)

      {:ok, state}
    end
  end

  defp render_session_prompt(state) do
    context = Context.capture_from_state(state)
    opts = [width: int_value(state["width"], 80), target: target_value(state["target"])]

    case Loader.load() do
      {:ok, module} -> module.render_prompt(context, opts)
      {:error, _reason} -> Default.render(context, opts)
    end
  end

  defp target_value("plain"), do: :plain
  defp target_value("zsh"), do: :zsh
  defp target_value(_), do: :ansi

  defp int_value(nil, default), do: default

  defp int_value(value, default) do
    case Integer.parse(to_string(value)) do
      {parsed, _} -> parsed
      :error -> default
    end
  end

  defp stop_if_stale do
    if status() == :stale do
      cleanup_runtime_files()
    end
  end

  defp cleanup_runtime_files do
    Enum.each([pid_file(), queue_file(), request_fifo(), heartbeat_file()], fn path ->
      if File.exists?(path), do: File.rm(path)
    end)

    if File.dir?(sessions_dir()) do
      File.rm_rf!(sessions_dir())
    end
  end

  defp write_state(session_id, state) do
    File.mkdir_p!(sessions_dir())

    payload =
      state
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Enum.map_join("\n", fn {key, value} -> "#{key}=#{value}" end)

    File.write(state_file(session_id), payload <> "\n")
  end

  defp await_response(session_id, timeout_ms) do
    path = response_file(session_id)
    deadline_ms = System.monotonic_time(:millisecond) + timeout_ms
    do_await_response(path, deadline_ms)
  end

  defp do_await_response(path, deadline_ms) do
    case File.read(path) do
      {:ok, prompt} ->
        {:ok, prompt}

      {:error, _reason} ->
        if System.monotonic_time(:millisecond) >= deadline_ms do
          {:error, :timeout}
        else
          Process.sleep(5)
          do_await_response(path, deadline_ms)
        end
    end
  end

  defp cleanup_session(session_id) do
    Enum.each([state_file(session_id), response_file(session_id), response_fifo(session_id)], fn path ->
      if File.exists?(path), do: File.rm(path)
    end)
  end

  defp read_pid do
    case File.read(pid_file()) do
      {:ok, pid} -> {:ok, String.trim(pid)}
      _ -> :error
    end
  end

  defp os_pid do
    :os.getpid() |> List.to_string()
  end

  defp session_id do
    "session-#{System.unique_integer([:positive, :monotonic])}"
  end

  defp heartbeat do
    File.write!(heartbeat_file(), Integer.to_string(System.system_time(:millisecond)))
  end

  defp heartbeat_fresh? do
    case File.read(heartbeat_file()) do
      {:ok, content} ->
        case Integer.parse(String.trim(content)) do
          {ts, _} -> System.system_time(:millisecond) - ts <= @heartbeat_stale_after_ms
          :error -> false
        end

      {:error, _} ->
        false
    end
  end

  defp wait_until_running(0), do: {:error, :failed_to_start}

  defp wait_until_running(attempts_left) do
    case status() do
      :running ->
        :ok

      _ ->
        Process.sleep(@start_wait_interval_ms)
        wait_until_running(attempts_left - 1)
    end
  end

  defp shell_escape(binary) do
    "'" <> String.replace(binary, "'", "'\"'\"'") <> "'"
  end

  defp ensure_fifo(path) do
    File.mkdir_p!(Path.dirname(path))

    if File.exists?(path) do
      :ok
    else
      System.cmd("mkfifo", [path], stderr_to_stdout: true)
      :ok
    end
  end
end
