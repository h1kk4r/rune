defmodule Rune.CLI do
  @moduledoc """
  Command-line entrypoint for Rune.

  The CLI currently exposes:

  - `rune install [zsh|fish]`: one-shot setup for config + shell hooks + daemon
  - `rune bin install`: install the current Rune binary into `~/.bin/rune`
  - `rune configure [preset]`: write or replace the user config from a preset
  - `rune uninstall [zsh|fish]`: remove shell hooks and optionally the user binary
  - `rune doctor [zsh|fish]`: inspect runtime, shell, config, and daemon health
  - `rune prompt render`: render the active prompt using live shell context
  - `rune prompt refresh`: warm the cached prompt snapshot for the current directory
  - `rune prompt touch`: enqueue the current directory for background refresh
  - `rune daemon ...`: manage the background cache warmer
  - `rune shell init zsh|fish`: print shell integration snippets
  - `rune shell install zsh|fish`: append Rune integration to your shell config
  - `rune shell uninstall zsh|fish`: remove Rune integration from your shell config
  - `rune shell doctor [zsh|fish]`: inspect shell integration health
  - `rune config init`: write a starter config file
  - `rune config path`: print the active config location
  """

  alias Rune.Config.Loader
  alias Rune.Daemon
  alias Rune.Prompt.Context
  alias Rune.Prompt.Default

  @spec main([String.t()]) :: :ok
  def main(args) do
    case args do
      ["install" | tail] ->
        IO.puts(install(tail))

      ["bin", "install"] ->
        IO.puts(bin_install())

      ["configure" | tail] ->
        IO.puts(configure(tail))

      ["uninstall" | tail] ->
        IO.puts(uninstall(tail))

      ["doctor" | tail] ->
        IO.puts(doctor(tail))

      ["prompt", "render" | tail] ->
        IO.write(render_prompt(tail))

      ["prompt", "refresh" | tail] ->
        refresh_prompt(tail)

      ["prompt", "touch" | tail] ->
        touch_prompt(tail)

      ["daemon", command | tail] when command in ["ensure", "start", "run", "stop", "status"] ->
        daemon_command(command, tail)

      ["shell", "init", shell] when shell in ["zsh", "fish"] ->
        IO.puts(shell_init(shell))

      ["shell", "install", shell] when shell in ["zsh", "fish"] ->
        IO.puts(shell_install(shell))

      ["shell", "uninstall", shell] when shell in ["zsh", "fish"] ->
        IO.puts(shell_uninstall(shell))

      ["shell", "doctor" | tail] ->
        IO.puts(shell_doctor(tail))

      ["config", "init"] ->
        IO.puts(config_init())

      ["config", "init" | tail] ->
        IO.puts(config_init(tail))

      ["config", "path"] ->
        IO.puts(config_path_command())

      _ ->
        IO.puts(help())
    end

    :ok
  end

  defp render_prompt(args) do
    {opts, _, _} =
      OptionParser.parse(args,
        strict: [status: :integer, duration_ms: :integer, width: :integer, shell: :string]
      )

    render_opts = [width: Keyword.get(opts, :width, 80), target: target_from_opts(opts)]
    state = prompt_state(opts)

    case Daemon.render(state, timeout_ms: 80) do
      {:ok, prompt} ->
        prompt

      {:error, _reason} ->
        context = Context.capture(opts)
        local_render(context, render_opts)
    end
  end

  defp refresh_prompt(args) do
    {opts, _, _} = OptionParser.parse(args, strict: [cwd: :string])
    Context.refresh(opts)
    :ok
  end

  defp touch_prompt(args) do
    {opts, _, _} = OptionParser.parse(args, strict: [cwd: :string])
    cwd = Keyword.get(opts, :cwd, File.cwd!())
    _ = Daemon.ensure_started()
    :ok = Daemon.touch(cwd)
    :ok
  end

  defp target_from_opts(opts) do
    case Keyword.get(opts, :shell, "ansi") do
      "plain" -> :plain
      "zsh" -> :zsh
      _ -> :ansi
    end
  end

  defp daemon_command("ensure", _tail), do: Daemon.ensure_started()
  defp daemon_command("start", _tail), do: Daemon.start()
  defp daemon_command("run", _tail), do: Daemon.run()
  defp daemon_command("stop", _tail), do: Daemon.stop()
  defp daemon_command("status", _tail), do: IO.puts(Atom.to_string(Daemon.status()))

  defp prompt_state(opts) do
    %{
      "cwd" => File.cwd!(),
      "status" => Keyword.get(opts, :status, 0),
      "duration_ms" => Keyword.get(opts, :duration_ms, 0),
      "width" => Keyword.get(opts, :width, 80),
      "target" => target_name_from_opts(opts)
    }
  end

  defp target_name_from_opts(opts) do
    case Keyword.get(opts, :shell, "ansi") do
      "plain" -> "plain"
      "zsh" -> "zsh"
      _ -> "ansi"
    end
  end

  defp shell_init("zsh") do
    queue_file = Daemon.queue_file()
    runtime_dir = Path.dirname(queue_file)
    rune = preferred_binary_path()

    """
    autoload -Uz add-zsh-hook
    setopt prompt_subst

    typeset -g RUNE_QUEUE_FILE="#{queue_file}"
    typeset -g RUNE_LAST_STATUS=0
    typeset -g RUNE_CMD_DURATION_MS=0
    typeset -gF RUNE_CMD_STARTED_AT=0
    typeset -g RUNE_LAST_COMMAND=""
    typeset -g RUNE_HAS_PREEXEC=0
    typeset -g RUNE_SHOW_SPACER=0

    function _rune_is_clear_like() {
      [[ "$1" == clear(|[[:space:]]*)* || "$1" == c(|[[:space:]]*)* ]]
    }

    function _rune_preexec() {
      RUNE_CMD_STARTED_AT=$EPOCHREALTIME
      RUNE_LAST_COMMAND="$1"
      RUNE_HAS_PREEXEC=1
    }

    function _rune_precmd() {
      local exit_code=$?
      RUNE_LAST_STATUS=$exit_code

      if [[ -n "$RUNE_CMD_STARTED_AT" && "$RUNE_CMD_STARTED_AT" != "0" ]]; then
        local -F now=$EPOCHREALTIME
        local -i elapsed_ms=$(( (now - RUNE_CMD_STARTED_AT) * 1000 ))
        (( elapsed_ms < 0 )) && elapsed_ms=0
        RUNE_CMD_DURATION_MS=$elapsed_ms
      else
        RUNE_CMD_DURATION_MS=0
      fi

      if [[ "$RUNE_HAS_PREEXEC" == "1" ]]; then
        if _rune_is_clear_like "$RUNE_LAST_COMMAND"; then
          RUNE_SHOW_SPACER=0
        else
          RUNE_SHOW_SPACER=1
        fi
      else
        RUNE_SHOW_SPACER=0
      fi

      RUNE_HAS_PREEXEC=0
    }

    function _rune_prompt() {
      if [[ "$RUNE_SHOW_SPACER" == "1" ]]; then
        printf '\n'
      fi
      command "#{rune}" prompt render --shell zsh --status "$RUNE_LAST_STATUS" --duration-ms "$RUNE_CMD_DURATION_MS" --width "${COLUMNS:-80}"
    }

    function _rune_refresh() {
      mkdir -p "#{runtime_dir}" 2>/dev/null
      print -r -- "$PWD" >> "$RUNE_QUEUE_FILE"
    }

    command "#{rune}" daemon ensure >/dev/null 2>&1
    add-zsh-hook preexec _rune_preexec
    add-zsh-hook precmd _rune_precmd
    add-zsh-hook precmd _rune_refresh
    PROMPT='$(_rune_prompt)'
    """
  end

  defp shell_init("fish") do
    queue_file = Daemon.queue_file()
    runtime_dir = Path.dirname(queue_file)
    rune = preferred_binary_path()

    """
    set -g RUNE_QUEUE_FILE "#{queue_file}"
    mkdir -p "#{runtime_dir}" 2>/dev/null
    #{rune} daemon ensure >/dev/null 2>&1

    function __rune_prompt_duration --on-event fish_preexec
      set -g __rune_last_command $argv[1]
      set -g __rune_has_preexec 1
      set -g __rune_cmd_started_ms (date +%s%3N)
    end

    function __rune_is_clear_like
      string match -qr '^(clear|c)(\\s.*)?$' -- "$argv[1]"
    end

    function __rune_prompt_postexec --on-event fish_postexec
      if set -q __rune_has_preexec
        if __rune_is_clear_like "$__rune_last_command"
          set -g __rune_show_spacer 0
        else
          set -g __rune_show_spacer 1
        end
      else
        set -g __rune_show_spacer 0
      end

      set -e __rune_has_preexec
    end

    function fish_prompt
      set -l current_status $status
      set -l duration_ms 0

      if set -q CMD_DURATION
        set duration_ms $CMD_DURATION
      else if set -q __rune_cmd_started_ms
        set -l now_ms (date +%s%3N)
        set duration_ms (math "$now_ms - $__rune_cmd_started_ms")
      end

      printf "%s\n" "$PWD" >> "$RUNE_QUEUE_FILE"
      if set -q __rune_show_spacer
        if test "$__rune_show_spacer" = "1"
          echo
        end
        set -g __rune_show_spacer 0
      end
      #{rune} prompt render --shell fish --status $current_status --duration-ms $duration_ms --width $COLUMNS
    end
    """
  end

  defp shell_install("zsh") do
    rc_path = Path.join(System.user_home() || "~", ".zshrc")
    block = shell_block("zsh")
    install_block(rc_path, block)
  end

  defp shell_install("fish") do
    rc_path = Path.join(System.user_home() || "~", ".config/fish/config.fish")
    block = shell_block("fish")
    install_block(rc_path, block)
  end

  defp shell_block("zsh") do
    """
    # >>> rune prompt >>>
    eval "$("#{preferred_binary_path()}" shell init zsh)"
    # <<< rune prompt <<<
    """
  end

  defp shell_block("fish") do
    """
    # >>> rune prompt >>>
    #{preferred_binary_path()} shell init fish | source
    # <<< rune prompt <<<
    """
  end

  defp shell_uninstall("zsh") do
    uninstall_block(Path.join(System.user_home() || "~", ".zshrc"))
  end

  defp shell_uninstall("fish") do
    uninstall_block(Path.join(System.user_home() || "~", ".config/fish/config.fish"))
  end

  defp install_block(path, block) do
    File.mkdir_p!(Path.dirname(path))

    current =
      case File.read(path) do
        {:ok, contents} -> contents
        {:error, _} -> ""
      end

    if String.contains?(current, "# >>> rune prompt >>>") do
      "Rune shell integration already installed in #{path}"
    else
      separator = if current == "" or String.ends_with?(current, "\n"), do: "", else: "\n"
      File.write!(path, current <> separator <> block <> "\n")
      "Installed Rune shell integration into #{path}"
    end
  end

  defp uninstall_block(path) do
    case File.read(path) do
      {:ok, current} ->
        updated =
          Regex.replace(
            ~r/\n?# >>> rune prompt >>>.*?# <<< rune prompt <<<\n?/ms,
            current,
            "\n"
          )

        File.write!(path, updated)
        "Removed Rune shell integration from #{path}"

      {:error, _} ->
        "No shell config found at #{path}"
    end
  end

  defp shell_doctor([]), do: shell_doctor([detect_shell()])

  defp shell_doctor([shell]) when shell in ["zsh", "fish"] do
    path = shell_config_path(shell)
    installed? = shell_hook_installed?(path)
    script_in_path? = binary_in_path?("rune")
    config_exists? = match?({:ok, _}, Loader.config_path()) and config_exists?()
    daemon_status = Atom.to_string(Daemon.status())

    [
      "Shell: #{shell}",
      "Shell config: #{path}",
      "Rune in PATH: #{yes_no(script_in_path?)}",
      "Shell hook installed: #{yes_no(installed?)}",
      "Prompt config present: #{yes_no(config_exists?)}",
      "Daemon status: #{daemon_status}",
      shell_hint(installed?, script_in_path?, config_exists?, daemon_status)
    ]
    |> Enum.join("\n")
  end

  defp config_init, do: config_init([])

  defp config_init(args) do
    {opts, _, _} = OptionParser.parse(args, strict: [preset: :string])
    preset = preset_name(Keyword.get(opts, :preset, "default"))

    case Loader.config_path() do
      {:ok, path} ->
        File.mkdir_p!(Path.dirname(path))

        if File.exists?(path) do
          "Config already exists at #{path}"
        else
          File.write!(path, preset_config(preset))
          "Wrote #{preset} config to #{path}"
        end

      {:error, :missing_home} ->
        "Could not resolve home directory for Rune config"
    end
  end

  defp configure([]), do: configure(["default"])

  defp configure([preset_name]) do
    preset = preset_name(preset_name)

    case Loader.config_path() do
      {:ok, path} ->
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, preset_config(preset))
        "Wrote #{preset} config to #{path}"

      {:error, :missing_home} ->
        "Could not resolve home directory for Rune config"
    end
  end

  defp configure(_tail), do: "Usage: rune configure [default|minimal|maximal]"

  defp config_path_command do
    case Loader.config_path() do
      {:ok, path} -> path
      {:error, :missing_home} -> "Could not resolve home directory for Rune config"
    end
  end

  defp install([]), do: install([detect_shell()])

  defp install([shell]) when shell in ["zsh", "fish"] do
    bin_message = bin_install()
    config_message = config_init([])
    shell_message = shell_install(shell)
    daemon_message = install_daemon_message()
    config_path = config_path_command()

    [
      "Rune is installed for #{shell}.",
      "",
      bin_message,
      config_message,
      shell_message,
      daemon_message,
      "Rune binary: #{preferred_binary_path()}",
      "Config path: #{config_path}",
      next_step(shell)
    ]
    |> Enum.join("\n")
  end

  defp install(_tail) do
    "Usage: rune install [zsh|fish]"
  end

  defp uninstall([]), do: uninstall([detect_shell()])

  defp uninstall([shell]) when shell in ["zsh", "fish"] do
    shell_message = shell_uninstall(shell)
    daemon_message = stop_daemon_message()

    [
      "Rune shell integration removed for #{shell}.",
      shell_message,
      daemon_message,
      "Installed binary kept at #{preferred_binary_path()}"
    ]
    |> Enum.join("\n")
  end

  defp uninstall(_tail) do
    "Usage: rune uninstall [zsh|fish]"
  end

  defp install_daemon_message do
    case Daemon.ensure_started() do
      :ok -> "Daemon status: running"
      {:error, :failed_to_start} -> "Daemon status: failed to start, prompt will use local fallback"
      other -> "Daemon status: #{inspect(other)}"
    end
  rescue
    error -> "Daemon status: failed (#{Exception.message(error)})"
  end

  defp stop_daemon_message do
    case Daemon.stop() do
      :ok -> "Daemon status: stopped"
      other -> "Daemon status: #{inspect(other)}"
    end
  rescue
    error -> "Daemon status: failed to stop (#{Exception.message(error)})"
  end

  defp bin_install do
    source = source_binary_path()
    target = installed_binary_path()

    File.mkdir_p!(Path.dirname(target))
    File.cp!(source, target)
    File.chmod!(target, 0o755)
    "Installed Rune binary to #{target}"
  rescue
    error -> "Could not install Rune binary: #{Exception.message(error)}"
  end

  defp preset_config("minimal") do
    """
    defmodule Rune.UserConfig do
      use Rune.Config

      layout \"\"\"
      top:
        "│ " | cwd | " on "?git | git.branch | git.dirty | " · "?duration_badge | duration_badge

      bottom:
        "│ "
      \"\"\"

      palette do
        color :ok, :green
        color :warn, :yellow
        color :err, :red
        color :git_branch, :red
      end

      element :git do
        style :clean, fg: :git_branch
        style :dirty, fg: :warn
        style :error, fg: :err
      end
    end
    """
  end

  defp preset_config("maximal") do
    """
    defmodule Rune.UserConfig do
      use Rune.Config

      # Rich preset with all the common built-in fields enabled.
      layout \"\"\"
      top:
        "│ " | user_prefix | cwd | " on "?git | git.branch | git.dirty | " is "?package | package | " via "?runtime | runtime | " · "?duration_badge | duration_badge

      bottom:
        "│ "
      \"\"\"

      palette do
        color :ok, "#7ee787"
        color :warn, "#f2cc60"
        color :err, "#ff7b72"
        color :git_branch, "#ff7b72"
        color :runtime, :cyan
        color :package, :magenta
      end

      element :git do
        style :clean, fg: :git_branch
        style :dirty, fg: :warn
        style :error, fg: :err
      end
    end
    """
  end

  defp preset_config(_preset) do
    """
    defmodule Rune.UserConfig do
      use Rune.Config

      # This starter config uses the plain-text layout DSL. The renderer applies
      # semantic styles automatically:
      #
      # - "│ " follows exit-status coloring
      # - cwd gets cwd styling
      # - git.branch and git.dirty get git styling
      # - package/runtime/duration use their own semantic colors
      #
      # Available common fields in context:
      #
      # - cwd
      # - user_prefix
      # - git.branch
      # - git.dirty
      # - package
      # - runtime
      # - duration_badge
      #
      # Example:
      #   "│ " | cwd | " on "?git | git.branch | git.dirty
      #
      layout \"\"\"
      top:
        "│ " | user_prefix | cwd | " on "?git | git.branch | git.dirty | " is "?package | package | " via "?runtime | runtime | " · "?duration_badge | duration_badge

      bottom:
        "│ "
      \"\"\"

      palette do
        color :ok, "#7ee787"
        color :warn, "#f2cc60"
        color :err, "#ff7b72"
        color :git_branch, "#ff7b72"
      end

      element :git do
        style :clean, fg: :git_branch
        style :dirty, fg: :warn
        style :error, fg: :err
      end
    end
    """
  end

  defp help do
    """
    Rune commands:
      rune install [zsh|fish]
      rune bin install
      rune configure [default|minimal|maximal]
      rune uninstall [zsh|fish]
      rune doctor [zsh|fish]
      rune prompt render [--status N] [--duration-ms N] [--width N] [--shell ansi|plain|zsh]
      rune prompt refresh [--cwd PATH]
      rune prompt touch [--cwd PATH]
      rune daemon ensure|start|run|stop|status
      rune shell init zsh
      rune shell init fish
      rune shell install zsh
      rune shell install fish
      rune shell uninstall zsh
      rune shell uninstall fish
      rune shell doctor [zsh|fish]
      rune config init [--preset default|minimal|maximal]
      rune config path
    """
  end

  defp binary_in_path?(binary) do
    System.find_executable(binary) != nil
  end

  defp doctor([]), do: doctor([detect_shell()])

  defp doctor([shell]) when shell in ["zsh", "fish"] do
    shell_config = shell_config_path(shell)
    binary_path = preferred_binary_path()
    config_path = config_path_command()
    config_status = config_load_status()

    [
      "Rune doctor",
      "Binary path: #{binary_path}",
      "Binary installed: #{yes_no(File.exists?(binary_path))}",
      "Shell: #{shell}",
      "Shell config: #{shell_config}",
      "Shell hook installed: #{yes_no(shell_hook_installed?(shell_config))}",
      "Config path: #{config_path}",
      "Config present: #{yes_no(config_exists?())}",
      "Config load: #{config_status}",
      "Daemon status: #{Atom.to_string(Daemon.status())}",
      "Runtime dir: #{Daemon.runtime_dir()}",
      doctor_hint(shell, binary_path, shell_config, config_status)
    ]
    |> Enum.join("\n")
  end

  defp doctor(_tail), do: "Usage: rune doctor [zsh|fish]"

  defp config_exists? do
    case Loader.config_path() do
      {:ok, path} -> File.exists?(path)
      _ -> false
    end
  end

  defp yes_no(true), do: "yes"
  defp yes_no(false), do: "no"

  defp detect_shell do
    System.get_env("RUNE_SHELL") ||
      (System.get_env("SHELL")
       |> to_string()
       |> Path.basename()
       |> case do
         "fish" -> "fish"
         _ -> "zsh"
       end)
  end

  defp next_step("zsh"), do: "Next: source ~/.zshrc"
  defp next_step("fish"), do: "Next: source ~/.config/fish/config.fish"

  defp shell_hint(installed?, script_in_path?, config_exists?, daemon_status) do
    cond do
      not installed? -> "Hint: run `rune shell install #{detect_shell()}`"
      not config_exists? -> "Hint: run `rune config init`"
      daemon_status != "running" -> "Hint: daemon fallback is active; try `rune daemon ensure`"
      not script_in_path? -> "Hint: shell hooks use the installed binary directly, but adding ~/.bin to PATH is still recommended"
      true -> "Hint: shell integration looks healthy"
    end
  end

  defp doctor_hint(shell, binary_path, shell_config, config_status) do
    cond do
      not File.exists?(binary_path) ->
        "Action: run `rune bin install`"

      not shell_hook_installed?(shell_config) ->
        "Action: run `rune shell install #{shell}`"

      String.starts_with?(config_status, "error") ->
        "Action: fix the config or rewrite it with `rune configure default`"

      true ->
        "Action: release-ready basics are in place"
    end
  end

  defp shell_config_path("zsh"), do: Path.join(System.user_home() || "~", ".zshrc")
  defp shell_config_path("fish"), do: Path.join(System.user_home() || "~", ".config/fish/config.fish")

  defp shell_hook_installed?(path) do
    case File.read(path) do
      {:ok, current} -> String.contains?(current, "# >>> rune prompt >>>")
      {:error, _} -> false
    end
  end

  defp config_load_status do
    case Loader.load() do
      {:ok, module} -> "ok (#{inspect(module)})"
      {:error, reason} -> "error (#{inspect(reason)})"
    end
  end

  defp preset_name(nil), do: "default"

  defp preset_name(name) do
    case to_string(name) do
      "minimal" -> "minimal"
      "maximal" -> "maximal"
      _ -> "default"
    end
  end

  defp preferred_binary_path do
    target = installed_binary_path()

    if File.exists?(target) do
      target
    else
      source_binary_path()
    end
  end

  defp installed_binary_path do
    Path.join(bin_dir(), "rune")
  end

  defp bin_dir do
    Path.join(System.user_home() || "~", ".bin")
  end

  defp source_binary_path do
    :escript.script_name()
    |> to_string()
    |> case do
      "" -> System.find_executable("rune") || Path.join(File.cwd!(), "rune")
      path -> Path.expand(path)
    end
  end

  defp local_render(context, render_opts) do
    case Loader.load() do
      {:ok, module} -> module.render_prompt(context, render_opts)
      {:error, _reason} -> Default.render(context, render_opts)
    end
  end
end
