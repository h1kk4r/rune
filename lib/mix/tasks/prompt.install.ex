defmodule Mix.Tasks.Prompt.Install do
  @moduledoc """
  Prints shell integration steps for Rune's built-in prompt.

  ## Usage

      mix prompt.install zsh
      mix prompt.install fish
  """

  use Mix.Task

  @shortdoc "Print shell install instructions"

  @impl true
  def run([shell]) when shell in ["zsh", "fish"] do
    Mix.Task.run("escript.build")
    Mix.shell().info("Run `./rune shell install #{shell}` to install Rune into your shell config.")
  end

  def run(_args) do
    Mix.raise("usage: mix prompt.install zsh|fish")
  end
end
