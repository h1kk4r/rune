defmodule Mix.Tasks.Prompt.Demo do
  @moduledoc """
  Renders a built-in Rune demo prompt so the layout DSL can be smoke-tested
  without writing any extra code.

  ## Usage

      mix prompt.demo
  """

  use Mix.Task

  @shortdoc "Render a built-in Rune prompt demo"

  @impl true
  def run(_args) do
    Mix.Task.run("app.start")

    context = %{
      cwd: "~/project/git_repo",
      git: %{branch: "main", dirty?: true, ahead: 0, behind: 0},
      package: %{icon: "📦", version: "1.0.0"},
      runtime: %{icon: "🦀", version: "1.58.1"},
      status_code: 1,
      duration_ms: 7_712,
      prompt_char: "❯"
    }

    context
    |> Rune.Prompt.Default.render(target: :ansi, width: 50)
    |> Mix.shell().info()
  end
end
