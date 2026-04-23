defmodule Rune.Prompt.Default do
  @moduledoc """
  Built-in prompt layout used by the initial shell integration.

  This gives Rune a concrete, working prompt while the higher-level config and
  daemon runtime evolve around it.
  """

  alias Rune.Style

  @type target :: Style.target()

  @doc """
  Renders the built-in prompt against captured prompt context.
  """
  @spec render(map(), keyword()) :: String.t()
  def render(context, opts \\ []) do
    target = Keyword.get(opts, :target, :ansi)
    width = Keyword.get(opts, :width, 80)

    top_context = compact_context(context, width)

    [top_line(top_context, target), bottom_line(context, target)]
    |> Enum.join("\n")
  end

  defp top_line(context, target) do
    [
      status_border(context, target),
      root_prefix(context, target),
      Style.paint(Map.fetch!(context, :cwd), :cwd, target),
      git_segment(context, target),
      package_segment(context, target),
      runtime_segment(context, target),
      duration_badge(context, target)
    ]
    |> IO.iodata_to_binary()
  end

  defp bottom_line(context, target) do
    [
      status_border(context, target)
    ]
    |> IO.iodata_to_binary()
  end

  defp status_border(%{status_code: status}, target) when is_integer(status) and status > 0 do
    role =
      cond do
        status >= 100 -> :status_error
        status > 0 -> :git_dirty
      end

    Style.paint("│ ", role, target)
  end

  defp status_border(_context, target), do: Style.paint("│ ", :prompt, target)

  defp root_prefix(%{user_prefix: prefix}, target) when prefix != "" do
    Style.paint(prefix, :root, target)
  end

  defp root_prefix(_context, _target), do: ""

  defp git_segment(%{git: git}, target) when is_map(git) and map_size(git) > 0 do
    [
      Style.paint(" on ", :connector, target),
      Style.paint(Map.get(git, :branch, ""), :git_branch, target),
      dirty_marker(git, target),
      ahead_behind(git, target),
      git_state(git, target),
      stash_marker(git, target)
    ]
  end

  defp git_segment(_context, _target), do: ""

  defp dirty_marker(%{dirty?: true}, target), do: Style.paint("*", :git_dirty, target)
  defp dirty_marker(_git, _target), do: ""

  defp ahead_behind(git, target) do
    parts = []
    parts = if (git[:ahead] || 0) > 0, do: [Style.paint(" +#{git.ahead}", :git_diverged, target) | parts], else: parts
    parts = if (git[:behind] || 0) > 0, do: [Style.paint(" -#{git.behind}", :git_diverged, target) | parts], else: parts
    parts |> Enum.reverse()
  end

  defp git_state(%{state: :ready}, _target), do: ""
  defp git_state(%{state: :unknown}, _target), do: ""
  defp git_state(%{state: state}, target), do: Style.paint(" #{git_state_label(state)}", :git_dirty, target)
  defp git_state(_git, _target), do: ""

  defp stash_marker(%{stash_count: count}, target) when is_integer(count) and count > 0 do
    Style.paint(" ≡#{count}", :git_diverged, target)
  end

  defp stash_marker(_git, _target), do: ""

  defp package_segment(%{package: %{icon: icon, version: version}}, target) do
    [
      Style.paint(" is ", :connector, target),
      Style.paint("#{icon} #{version}", :package, target)
    ]
  end

  defp package_segment(_context, _target), do: ""

  defp runtime_segment(%{runtime: %{icon: icon, version: version}}, target) do
    [
      Style.paint(" via ", :connector, target),
      Style.paint("#{icon} #{version}", :runtime, target)
    ]
  end

  defp runtime_segment(_context, _target), do: ""

  defp duration_badge(%{duration_ms: duration_ms}, target) when is_integer(duration_ms) and duration_ms >= 1000 do
    Style.paint(" · #{format_duration(duration_ms)}", :duration, target)
  end

  defp duration_badge(_context, _target), do: ""

  defp format_duration(duration_ms) when duration_ms >= 60_000 do
    minutes = div(duration_ms, 60_000)
    seconds = rem(duration_ms, 60_000) / 1000
    "#{minutes}m #{Float.round(seconds, 1)}s"
  end

  defp format_duration(duration_ms) do
    seconds = div(duration_ms, 1000)
    millis = rem(duration_ms, 1000)
    "#{seconds}s #{millis}ms"
  end

  defp compact_context(context, width) when width < 45 do
    context
    |> Map.update(:cwd, "", &compact_cwd(&1, 18))
    |> Map.update(:git, %{}, &compact_git(&1, :minimal))
    |> Map.delete(:package)
    |> Map.delete(:runtime)
  end

  defp compact_context(context, width) when width < 70 do
    context
    |> Map.update(:cwd, "", &compact_cwd(&1, 28))
    |> Map.update(:git, %{}, &compact_git(&1, :short))
    |> Map.delete(:package)
  end

  defp compact_context(context, width) when width < 90 do
    context
    |> Map.update(:cwd, "", &compact_cwd(&1, 36))
    |> Map.update(:git, %{}, &compact_git(&1, :medium))
  end

  defp compact_context(context, _width), do: context

  defp compact_cwd(cwd, max_length) when is_binary(cwd) do
    if String.length(cwd) > max_length do
      suffix_length = max(max_length - 1, 1)
      "…" <> String.slice(cwd, -suffix_length, suffix_length)
    else
      cwd
    end
  end

  defp compact_cwd(cwd, _max_length), do: cwd

  defp compact_git(git, :minimal) do
    git |> Map.put(:ahead, 0) |> Map.put(:behind, 0) |> Map.put(:stash_count, 0) |> Map.put(:state, :ready)
  end

  defp compact_git(git, :short) do
    git |> Map.put(:stash_count, 0)
  end

  defp compact_git(git, :medium) do
    git
  end

  defp git_state_label(:rebase), do: "REBASE"
  defp git_state_label(:apply), do: "APPLY"
  defp git_state_label(:merge), do: "MERGE"
  defp git_state_label(:cherry_pick), do: "PICK"
  defp git_state_label(:bisect), do: "BISECT"
  defp git_state_label(:conflict), do: "CONFLICT"
  defp git_state_label(other), do: other |> Atom.to_string() |> String.upcase()
end
