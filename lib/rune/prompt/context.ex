defmodule Rune.Prompt.Context do
  @moduledoc """
  Captures live shell context for the built-in prompt.

  Shared project metadata is served from the local snapshot cache whenever
  possible so steady-state renders stay fast. On the very first render for a
  directory we do one synchronous shared-data collection, cache it, and then
  let the daemon keep subsequent renders warm in the background.
  """

  alias Rune.Daemon
  alias Rune.Prompt.Cache
  alias Rune.Prompt.Collector

  @spec capture(keyword()) :: map()
  def capture(opts \\ []) do
    cwd = File.cwd!()
    build_context(cwd, Keyword.get(opts, :status, 0), Keyword.get(opts, :duration_ms, 0))
  end

  @spec refresh(keyword()) :: map()
  def refresh(opts \\ []) do
    cwd = Keyword.get(opts, :cwd, File.cwd!())
    snapshot = Collector.collect_shared(cwd)
    :ok = Cache.put(cwd, snapshot)
    snapshot
  end

  @spec capture_from_state(map()) :: map()
  def capture_from_state(state) when is_map(state) do
    cwd = Map.get(state, "cwd", File.cwd!())
    status = int_value(Map.get(state, "status"), 0)
    duration_ms = int_value(Map.get(state, "duration_ms"), 0)
    build_context(cwd, status, duration_ms)
  end

  defp build_context(cwd, status, duration_ms) do
    root? = root_user?()
    shared = shared_context(cwd)

    %{
      cwd: pretty_cwd(cwd),
      user_prefix: if(root?, do: "root in ", else: ""),
      status_code: status,
      duration_ms: duration_ms,
      prompt_char: if(root?, do: "#", else: "❯"),
      duration_badge: format_duration_badge(duration_ms)
    }
    |> Map.merge(shared)
    |> Map.merge(compat_context(shared))
    |> drop_blank_maps()
  end

  defp shared_context(cwd) do
    case Cache.fetch(cwd) do
      {:fresh, snapshot} ->
        snapshot

      {:stale, snapshot} ->
        case Daemon.status() do
          :running ->
            enqueue_refresh(cwd)
            snapshot

          _ ->
            collect_initial_shared(cwd)
        end

      :miss ->
        collect_initial_shared(cwd)
    end
  end

  defp collect_initial_shared(cwd) do
    snapshot = Collector.collect_shared(cwd)
    _ = Cache.put(cwd, snapshot)
    enqueue_refresh(cwd)
    snapshot
  rescue
    _ ->
      enqueue_refresh(cwd)
      %{}
  end

  defp enqueue_refresh(cwd) do
    :ok = Daemon.touch(cwd)
  rescue
    _ -> :ok
  end

  defp root_user?, do: System.get_env("USER") == "root"

  defp pretty_cwd(cwd) do
    home = System.user_home()

    if is_binary(home) and String.starts_with?(cwd, home) do
      "~" <> String.trim_leading(cwd, home)
    else
      cwd
    end
  end

  defp drop_blank_maps(context) do
    Enum.reduce(context, %{}, fn
      {_key, value}, acc when value in [%{}, "", nil] -> acc
      {key, value}, acc -> Map.put(acc, key, value)
    end)
  end

  defp compat_context(shared) do
    git_compat =
      case Map.get(shared, :git) do
        %{dirty?: true} -> %{git: %{branch: shared.git.branch, dirty: "*"}}
        %{branch: branch} -> %{git: %{branch: branch, dirty: ""}}
        _ -> %{}
      end

    package_compat =
      case Map.get(shared, :package) do
        %{icon: icon, version: version} -> %{package: "#{icon} #{version}"}
        _ -> %{}
      end

    runtime_compat =
      case Map.get(shared, :runtime) do
        %{icon: icon, version: version} -> %{runtime: "#{icon} #{version}"}
        _ -> %{}
      end

    Map.merge(git_compat, Map.merge(package_compat, runtime_compat))
  end

  defp format_duration_badge(duration_ms) when is_integer(duration_ms) and duration_ms >= 1000 do
    "#{div(duration_ms, 1000)}s #{rem(duration_ms, 1000)}ms"
  end

  defp format_duration_badge(_duration_ms), do: nil

  defp int_value(nil, default), do: default

  defp int_value(value, default) do
    case Integer.parse(to_string(value)) do
      {parsed, _} -> parsed
      :error -> default
    end
  end
end
