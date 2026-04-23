defmodule Rune do
  @moduledoc """
  Public entrypoint for Rune's text-first prompt DSL.

  Rune compiles human-editable layout text into an internal layout struct and
  renders it against a prompt context map. The initial implementation focuses on
  the layout language and render pipeline so the future daemon/runtime work can
  build on stable primitives.

  ## Layout DSL

  Layouts are written as plain text with named lines and `|`-separated tokens:

      top:
        "│ " | cwd | " on "?git | git.branch | git.dirty
        " is "?package | package | " via "?runtime | runtime

      bottom:
        "│ " | prompt_input

  Supported tokens:

  - string literals, e.g. `"│ "`
  - element paths, e.g. `cwd` or `git.branch`
  - conditional literals, e.g. `" on "?git`
  - `fill`, which expands to the remaining terminal width

  ## Context

  Rendering uses plain maps. Element paths walk nested maps and accept both atom
  and string keys:

      %{
        cwd: "~/project/git_repo",
        git: %{branch: "main", dirty: "*"},
        package: "📦 1.0.0",
        runtime: "🦀 1.58.1",
        prompt_input: "cd ../py_git"
      }
  """

  alias Rune.Layout
  alias Rune.Layout.Parser
  alias Rune.Renderer

  @doc """
  Parses layout source into a `%Rune.Layout{}` struct.

  ## Examples

      iex> layout = "top:\\n  \\"│ \\" | cwd\\n"
      iex> {:ok, parsed} = Rune.compile_layout(layout)
      iex> Enum.map(parsed.lines, & &1.name)
      [:top]
  """
  @spec compile_layout(String.t()) :: {:ok, Layout.t()} | {:error, term()}
  def compile_layout(source) when is_binary(source) do
    Parser.parse(source)
  end

  @doc """
  Compiles layout source and raises when the DSL is invalid.
  """
  @spec compile_layout!(String.t()) :: Layout.t()
  def compile_layout!(source) when is_binary(source) do
    case compile_layout(source) do
      {:ok, layout} -> layout
      {:error, reason} -> raise ArgumentError, "invalid Rune layout: #{inspect(reason)}"
    end
  end

  @doc """
  Renders a compiled layout or layout source against a context map.

  The `:width` option controls how much space `fill` expands into.

  ## Examples

      iex> layout = Rune.compile_layout!("top:\\n  \\"│ \\" | cwd\\n")
      iex> Rune.render(layout, %{cwd: "~/project"})
      "│ ~/project"

      iex> Rune.render("top:\\n  cwd\\n", %{cwd: "~/project"})
      "~/project"
  """
  @spec render(Layout.t() | String.t(), map(), keyword()) :: String.t()
  def render(layout_or_source, context, opts \\ [])

  def render(%Layout{} = layout, context, opts) when is_map(context) and is_list(opts) do
    Renderer.render(layout, context, opts)
  end

  def render(source, context, opts) when is_binary(source) and is_map(context) and is_list(opts) do
    source
    |> compile_layout!()
    |> render(context, opts)
  end
end
