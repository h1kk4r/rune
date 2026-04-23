defmodule Rune.Renderer do
  @moduledoc """
  Renders a compiled layout against prompt context data.

  The renderer is intentionally pure: it receives an immutable layout and a
  context snapshot, which is exactly the contract the future daemon runtime will
  need when background collectors start feeding data into the system.
  """

  alias Rune.Layout
  alias Rune.Layout.Item.ConditionalLiteral
  alias Rune.Layout.Item.Element
  alias Rune.Layout.Item.Fill
  alias Rune.Layout.Item.Literal
  alias Rune.Layout.Line

  @default_width 80

  @spec render(Layout.t(), map(), keyword()) :: String.t()
  def render(%Layout{lines: lines}, context, opts \\ []) do
    width = Keyword.get(opts, :width, @default_width)

    lines
    |> Enum.map(&render_line(&1, context, width))
    |> Enum.join("\n")
  end

  defp render_line(%Line{items: items}, context, width) do
    rendered =
      Enum.map(items, fn item ->
        %{
          kind: item_kind(item),
          text: render_item(item, context)
        }
      end)

    fill_count = Enum.count(rendered, &(&1.kind == :fill))

    fixed_width =
      rendered
      |> Enum.reject(&(&1.kind == :fill))
      |> Enum.map(&display_width(&1.text))
      |> Enum.sum()

    fill_width = max(width - fixed_width, 0)
    per_fill = if fill_count > 0, do: div(fill_width, fill_count), else: 0
    extra = if fill_count > 0, do: rem(fill_width, fill_count), else: 0

    {parts, _remaining_extra} =
      Enum.reduce(rendered, {[], extra}, fn
        %{kind: :fill}, {acc, remaining_extra} ->
          width_for_fill = per_fill + if remaining_extra > 0, do: 1, else: 0
          text = String.duplicate(" ", width_for_fill)
          next_extra = max(remaining_extra - 1, 0)
          {[text | acc], next_extra}

        %{text: text}, {acc, remaining_extra} ->
          {[text | acc], remaining_extra}
      end)

    parts
    |> Enum.reverse()
    |> Enum.join()
    |> String.trim_trailing()
  end

  defp item_kind(%Fill{}), do: :fill
  defp item_kind(_item), do: :fixed

  defp render_item(%Literal{text: text}, _context), do: text

  defp render_item(%ConditionalLiteral{text: text, when_visible: path}, context) do
    if visible?(context, path), do: text, else: ""
  end

  defp render_item(%Element{path: path}, context) do
    case fetch_path(context, path) do
      nil -> ""
      value when is_binary(value) -> value
      value when is_atom(value) -> Atom.to_string(value)
      value when is_integer(value) or is_float(value) -> to_string(value)
      value -> inspect(value)
    end
  end

  defp render_item(%Fill{}, _context), do: ""

  defp visible?(context, path) do
    context
    |> fetch_path(path)
    |> present?()
  end

  defp present?(nil), do: false
  defp present?(""), do: false
  defp present?([]), do: false
  defp present?(_value), do: true

  defp fetch_path(data, []), do: data

  defp fetch_path(data, [segment | rest]) when is_map(data) do
    value =
      case Map.fetch(data, segment) do
        {:ok, found} ->
          found

        :error ->
          Map.get(data, Atom.to_string(segment))
      end

    fetch_path(value, rest)
  end

  defp fetch_path(_data, _path), do: nil

  defp display_width(text) when is_binary(text) do
    String.length(text)
  end
end
