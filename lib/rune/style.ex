defmodule Rune.Style do
  @moduledoc """
  Small styling helper for prompt text.

  Rune renders in three targets:

  - `:ansi` for direct terminal output
  - `:zsh` for prompt-safe escape sequences
  - `:plain` for tests and debugging
  """

  @type target :: :ansi | :zsh | :plain
  @type color_spec ::
          String.t()
          | :default
          | :black
          | :red
          | :green
          | :yellow
          | :blue
          | :magenta
          | :cyan
          | :white

  @palette %{
    border: "#6B7280",
    connector: "#8B93A7",
    cwd: "#D9DEE7",
    root: "#F2CC60",
    git_branch: "#FF7B72",
    git_dirty: "#F2CC60",
    git_diverged: "#F2CC60",
    git_error: "#FF7B72",
    package: "#7DF9C1",
    runtime: "#FCA5A5",
    status_error: "#FF7B72",
    duration: "#8B93A7",
    prompt: "#7EE787",
    prompt_error: "#FF7B72"
  }

  @spec paint(iodata(), atom(), target()) :: String.t()
  def paint(text, role, target \\ :ansi) do
    binary = IO.iodata_to_binary(text)
    color = Map.get(@palette, role, role)

    case target do
      :plain ->
        binary

      :ansi ->
        wrap(binary, color, :ansi)

      :zsh ->
        wrap(binary, color, :zsh)
    end
  end

  @spec reset(target()) :: String.t()
  def reset(:plain), do: ""
  def reset(:ansi), do: "\e[0m"
  def reset(:zsh), do: "%{\e[0m%}"

  defp wrap("", _hex, _target), do: ""

  defp wrap(text, color, :ansi) do
    code = ansi_color(color)
    code <> text <> reset(:ansi)
  end

  defp wrap(text, color, :zsh) do
    code = ansi_color(color)
    "%{" <> code <> "%}" <> text <> reset(:zsh)
  end

  defp ansi_color(:default), do: "\e[39m"
  defp ansi_color(:black), do: "\e[30m"
  defp ansi_color(:red), do: "\e[31m"
  defp ansi_color(:green), do: "\e[32m"
  defp ansi_color(:yellow), do: "\e[33m"
  defp ansi_color(:blue), do: "\e[34m"
  defp ansi_color(:magenta), do: "\e[35m"
  defp ansi_color(:cyan), do: "\e[36m"
  defp ansi_color(:white), do: "\e[37m"

  defp ansi_color("default"), do: ansi_color(:default)
  defp ansi_color("black"), do: ansi_color(:black)
  defp ansi_color("red"), do: ansi_color(:red)
  defp ansi_color("green"), do: ansi_color(:green)
  defp ansi_color("yellow"), do: ansi_color(:yellow)
  defp ansi_color("blue"), do: ansi_color(:blue)
  defp ansi_color("magenta"), do: ansi_color(:magenta)
  defp ansi_color("cyan"), do: ansi_color(:cyan)
  defp ansi_color("white"), do: ansi_color(:white)

  defp ansi_color("#" <> hex) when byte_size(hex) == 6 do
    <<r::binary-size(2), g::binary-size(2), b::binary-size(2)>> = hex
    "\e[38;2;#{String.to_integer(r, 16)};#{String.to_integer(g, 16)};#{String.to_integer(b, 16)}m"
  end
end
