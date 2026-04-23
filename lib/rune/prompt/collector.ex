defmodule Rune.Prompt.Collector do
  @moduledoc """
  Collects prompt data from the local system.

  Heavy data can be cached by `Rune.Prompt.Cache` and refreshed asynchronously by
  shell hooks, while light session data stays live on every render.
  """

  @spec collect_shared(String.t()) :: map()
  def collect_shared(cwd) do
    %{
      git: git_context(cwd),
      package: package_context(cwd),
      runtime: runtime_context(cwd)
    }
    |> drop_blank_maps()
  end

  @spec git_context(String.t()) :: map()
  def git_context(cwd) do
    with {:ok, inside} <- git_output(cwd, ["rev-parse", "--is-inside-work-tree"]),
         "true" <- inside,
         {:ok, branch} <- git_output(cwd, ["rev-parse", "--abbrev-ref", "HEAD"]) do
      {ahead, behind} = upstream_counts(cwd)
      git_state = git_state(cwd)
      stash_count = stash_count(cwd)

      dirty =
        case git_output(cwd, ["status", "--porcelain"]) do
          {:ok, ""} -> false
          {:ok, _changes} -> true
          {:error, _} -> false
        end

      %{
        branch: normalize_head(branch),
        dirty?: dirty,
        ahead: ahead,
        behind: behind,
        state: git_state,
        detached?: branch == "HEAD",
        stash_count: stash_count
      }
    else
      _ -> %{}
    end
  end

  @spec package_context(String.t()) :: map() | nil
  def package_context(cwd) do
    cond do
      version = package_json_version(cwd) ->
        %{icon: "📦", version: version, ecosystem: :node}

      version = cargo_version(cwd) ->
        %{icon: "📦", version: version, ecosystem: :rust}

      version = pyproject_version(cwd) ->
        %{icon: "📦", version: version, ecosystem: :python}

      version = mix_version(cwd) ->
        %{icon: "📦", version: version, ecosystem: :elixir}

      true ->
        nil
    end
  end

  @spec runtime_context(String.t()) :: map() | nil
  def runtime_context(cwd) do
    cond do
      File.exists?(Path.join(cwd, "Cargo.toml")) ->
        versioned_runtime("rustc", ["--version"], "🦀", ~r/rustc\s+([^\s]+)/, :rust)

      File.exists?(Path.join(cwd, "mix.exs")) ->
        versioned_runtime("elixir", ["--version"], "💧", ~r/Elixir\s+([^\s]+)/, :elixir)

      File.exists?(Path.join(cwd, ".python-version")) or File.exists?(Path.join(cwd, "pyproject.toml")) ->
        versioned_runtime("python3", ["--version"], "🐍", ~r/Python\s+([^\s]+)/, :python)

      File.exists?(Path.join(cwd, "go.mod")) ->
        versioned_runtime("go", ["version"], "🐹", ~r/go version go([^\s]+)/, :go)

      File.exists?(Path.join(cwd, "package.json")) ->
        versioned_runtime("node", ["--version"], "⬢", ~r/v(.+)/, :node)

      true ->
        nil
    end
  end

  defp versioned_runtime(command, args, icon, regex, language) do
    case System.cmd(command, args, stderr_to_stdout: true) do
      {output, 0} ->
        case Regex.run(regex, String.trim(output)) do
          [_, version] -> %{icon: icon, version: version, language: language}
          _ -> nil
        end

      _ ->
        nil
    end
  rescue
    ErlangError -> nil
  end

  defp upstream_counts(cwd) do
    case git_output(cwd, ["rev-list", "--left-right", "--count", "HEAD...@{upstream}"]) do
      {:ok, counts} ->
        case String.split(counts, ~r/\s+/, trim: true) do
          [ahead, behind] -> {String.to_integer(ahead), String.to_integer(behind)}
          _ -> {0, 0}
        end

      {:error, _} ->
        {0, 0}
    end
  end

  defp normalize_head("HEAD"), do: "detached"
  defp normalize_head(branch), do: branch

  defp git_state(cwd) do
    git_dir =
      case git_output(cwd, ["rev-parse", "--git-dir"]) do
        {:ok, path} -> Path.expand(path, cwd)
        _ -> nil
      end

    cond do
      is_nil(git_dir) -> :unknown
      File.exists?(Path.join(git_dir, "rebase-merge")) -> :rebase
      File.exists?(Path.join(git_dir, "rebase-apply")) -> :apply
      File.exists?(Path.join(git_dir, "MERGE_HEAD")) -> :merge
      File.exists?(Path.join(git_dir, "CHERRY_PICK_HEAD")) -> :cherry_pick
      File.exists?(Path.join(git_dir, "BISECT_LOG")) -> :bisect
      conflict?(cwd) -> :conflict
      true -> :ready
    end
  end

  defp conflict?(cwd) do
    case git_output(cwd, ["diff", "--name-only", "--diff-filter=U"]) do
      {:ok, ""} -> false
      {:ok, _} -> true
      _ -> false
    end
  end

  defp stash_count(cwd) do
    case git_output(cwd, ["stash", "list"]) do
      {:ok, ""} -> 0
      {:ok, text} -> text |> String.split("\n", trim: true) |> length()
      _ -> 0
    end
  end

  defp package_json_version(cwd) do
    path = Path.join(cwd, "package.json")

    with true <- File.exists?(path),
         {:ok, content} <- File.read(path),
         [_, version] <- Regex.run(~r/"version"\s*:\s*"([^"]+)"/, content) do
      version
    else
      _ -> nil
    end
  end

  defp cargo_version(cwd) do
    path = Path.join(cwd, "Cargo.toml")

    with true <- File.exists?(path),
         {:ok, content} <- File.read(path),
         [_, version] <- Regex.run(~r/^\s*version\s*=\s*"([^"]+)"/m, content) do
      version
    else
      _ -> nil
    end
  end

  defp pyproject_version(cwd) do
    path = Path.join(cwd, "pyproject.toml")

    with true <- File.exists?(path),
         {:ok, content} <- File.read(path),
         [_, version] <-
           Regex.run(~r/^\s*version\s*=\s*"([^"]+)"/m, content) ||
             Regex.run(~r/^\s*dynamic\s*=\s*\[[^\]]*"version"[^\]]*\]/m, content) do
      version
    else
      _ -> nil
    end
  end

  defp mix_version(cwd) do
    path = Path.join(cwd, "mix.exs")

    with true <- File.exists?(path),
         {:ok, content} <- File.read(path),
         [_, version] <- Regex.run(~r/version:\s*"([^"]+)"/, content) do
      version
    else
      _ -> nil
    end
  end

  defp git_output(cwd, args) do
    case System.cmd("git", args, cd: cwd, stderr_to_stdout: true) do
      {output, 0} -> {:ok, String.trim(output)}
      {output, _status} -> {:error, String.trim(output)}
    end
  rescue
    ErlangError -> {:error, :git_unavailable}
  end

  defp drop_blank_maps(context) do
    Enum.reduce(context, %{}, fn
      {_key, value}, acc when value in [%{}, "", nil] -> acc
      {key, value}, acc -> Map.put(acc, key, value)
    end)
  end
end
