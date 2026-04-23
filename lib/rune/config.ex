defmodule Rune.Config do
  @moduledoc """
  Compile-time DSL for defining Rune prompt configuration in Elixir.

  The config DSL keeps layout text easy to edit while still allowing richer
  metadata like palettes and per-element state styles to live alongside it.

  ## Example

      defmodule MyPrompt do
        use Rune.Config

        palette do
          color :ok, "#7ee787"
          color :warn, "#f2cc60"
        end

        layout '''
        top:
          "│ " | cwd | " on "?git | git.branch | git.dirty

        bottom:
          "│ " | prompt_input
        '''

        element :git do
          style :clean, fg: :ok
          style :dirty, fg: :warn
        end
      end
  """

  defmacro __using__(_opts) do
    quote do
      import Rune.Config

      Module.register_attribute(__MODULE__, :rune_layout_source, accumulate: false)
      Module.register_attribute(__MODULE__, :rune_palette_entries, accumulate: true)
      Module.register_attribute(__MODULE__, :rune_elements, accumulate: true)

      @before_compile Rune.Config
    end
  end

  @doc "Stores plain-text layout source."
  defmacro layout(source) do
    quote bind_quoted: [source: source] do
      @rune_layout_source source
    end
  end

  @doc "Groups palette colors in a readable block."
  defmacro palette(do: block) do
    block
  end

  @doc "Registers a semantic color token."
  defmacro color(name, value) do
    quote bind_quoted: [name: name, value: value] do
      @rune_palette_entries {name, value}
    end
  end

  @doc "Registers per-element styling metadata."
  defmacro element(name, do: block) do
    quote do
      name = unquote(name)
      Module.put_attribute(__MODULE__, :current_rune_element, name)
      unquote(block)
      Module.delete_attribute(__MODULE__, :current_rune_element)
    end
  end

  @doc "Stores style metadata for the current element."
  defmacro style(state, opts) do
    quote bind_quoted: [state: state, opts: opts] do
      element = Module.get_attribute(__MODULE__, :current_rune_element)

      if is_nil(element) do
        raise ArgumentError, "style/2 must be called inside element/2"
      end

      @rune_elements {element, state, Enum.into(opts, %{})}
    end
  end

  defmacro __before_compile__(env) do
    layout_source = Module.get_attribute(env.module, :rune_layout_source) || ""
    palette_entries = env.module |> Module.get_attribute(:rune_palette_entries) |> Enum.reverse()
    element_entries = env.module |> Module.get_attribute(:rune_elements) |> Enum.reverse()
    layout = Rune.compile_layout!(layout_source)
    palette = Map.new(palette_entries)

    elements =
      Enum.reduce(element_entries, %{}, fn {element, state, style}, acc ->
        Map.update(acc, element, %{styles: %{state => style}}, fn current ->
          styles = Map.get(current, :styles, %{})
          Map.put(current, :styles, Map.put(styles, state, style))
        end)
      end)

    quote do
      @doc "Returns the compiled Rune prompt configuration."
      def __rune_config__ do
        %{
          layout_source: unquote(layout_source),
          layout: unquote(Macro.escape(layout)),
          palette: unquote(Macro.escape(palette)),
          elements: unquote(Macro.escape(elements))
        }
      end

      @doc "Renders the configured layout against a context map."
      def render_prompt(context, opts \\ []) when is_map(context) and is_list(opts) do
        Rune.Prompt.Custom.render(__rune_config__(), context, opts)
      end
    end
  end
end
