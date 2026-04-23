defmodule Rune.Prompt.Custom do
  @moduledoc """
  Styled renderer for user-defined `Rune.Config` layouts.

  This keeps the text DSL while giving user configs access to the same semantic
  prompt styling as the built-in renderer.
  """

  alias Rune.Layout.Item.ConditionalLiteral
  alias Rune.Layout.Item.Element
  alias Rune.Layout.Item.Fill
  alias Rune.Layout.Item.Literal
  alias Rune.Style

  @spec render(map(), map(), keyword()) :: String.t()
  def render(config, context, opts \\ []) do
    target = Keyword.get(opts, :target, :ansi)
    width = Keyword.get(opts, :width, 80)

    config.layout.lines
    |> Enum.map(&render_line(&1, context, config, target, width))
    |> Enum.join("\n")
  end

  defp render_line(%{items: items}, context, config, target, width) do
    rendered =
      Enum.map(items, fn item ->
        case render_item(item, context, config, target) do
          {:fill, text} -> %{kind: :fill, text: text}
          text -> %{kind: :fixed, text: text}
        end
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
          next_extra = max(remaining_extra - 1, 0)
          {[String.duplicate(" ", width_for_fill) | acc], next_extra}

        %{text: text}, {acc, remaining_extra} ->
          {[text | acc], remaining_extra}
      end)

    parts |> Enum.reverse() |> Enum.join()
  end

  defp render_item(%Literal{text: text}, context, _config, target) do
    style_text(text, literal_role(text, context), target)
  end

  defp render_item(%ConditionalLiteral{text: text, when_visible: path}, context, _config, target) do
    if visible?(context, path) do
      style_text(text, literal_role(text, context), target)
    else
      ""
    end
  end

  defp render_item(%Element{path: path}, context, config, target) do
    style_path(fetch_path(context, path), path, context, config, target)
  end

  defp render_item(%Fill{}, _context, _config, _target), do: {:fill, ""}

  defp style_path(nil, _path, _context, _config, _target), do: ""
  defp style_path("", _path, _context, _config, _target), do: ""

  defp style_path(value, [:git, :branch], _context, _config, target),
    do: style_text(to_string(value), :git_branch, target)

  defp style_path(value, [:git, :dirty], _context, _config, target),
    do: style_text(to_string(value), :git_dirty, target)

  defp style_path(value, [:cwd], _context, _config, target), do: style_text(to_string(value), :cwd, target)
  defp style_path(value, [:user_prefix], _context, _config, target), do: style_text(to_string(value), :root, target)
  defp style_path(value, [:prompt_char], context, _config, target), do: style_text(to_string(value), prompt_role(context), target)
  defp style_path(value, [:status_badge], _context, _config, target), do: style_text(to_string(value), :status_error, target)
  defp style_path(value, [:duration_badge], _context, _config, target), do: style_text(to_string(value), :duration, target)

  defp style_path(value, path, _context, config, target) do
    role =
      path
      |> List.first()
      |> role_for_path(config)

    style_text(stringify(value), role, target)
  end

  defp role_for_path(:git, config), do: role_from_styles(config, :git, :clean, :git_branch)
  defp role_for_path(:package, _config), do: :package
  defp role_for_path(:runtime, _config), do: :runtime
  defp role_for_path(:duration_badge, _config), do: :duration
  defp role_for_path(_other, _config), do: :cwd

  defp role_from_styles(config, element, state, default) do
    with %{elements: elements} <- config,
         %{styles: styles} <- Map.get(elements, element),
         style when is_map(style) <- Map.get(styles, state),
         fg when is_atom(fg) <- Map.get(style, :fg) do
      fg
    else
      _ -> default
    end
  end

  defp literal_role("│ ", context), do: border_role(context)
  defp literal_role(" on ", _context), do: :connector
  defp literal_role(" is ", _context), do: :connector
  defp literal_role(" via ", _context), do: :connector
  defp literal_role(_text, _context), do: :connector

  defp border_role(%{status_code: status}) when is_integer(status) and status >= 100, do: :status_error
  defp border_role(%{status_code: status}) when is_integer(status) and status > 0, do: :git_dirty
  defp border_role(_context), do: :prompt

  defp prompt_role(%{status_code: status}) when is_integer(status) and status > 0, do: :prompt_error
  defp prompt_role(_context), do: :prompt

  defp style_text(text, role, target), do: Style.paint(text, role, target)

  defp visible?(context, path), do: context |> fetch_path(path) |> present?()
  defp present?(nil), do: false
  defp present?(""), do: false
  defp present?([]), do: false
  defp present?(_), do: true

  defp fetch_path(data, []), do: data
  defp fetch_path(data, [segment | rest]) when is_map(data) do
    value = Map.get(data, segment) || Map.get(data, Atom.to_string(segment))
    fetch_path(value, rest)
  end
  defp fetch_path(_data, _path), do: nil

  defp stringify(%{icon: icon, version: version}), do: "#{icon} #{version}"
  defp stringify(value) when is_binary(value), do: value
  defp stringify(value) when is_atom(value), do: Atom.to_string(value)
  defp stringify(value), do: to_string(value)

  defp display_width(binary) do
    Regex.replace(~r/\e\[[0-9;]*m/, binary, "") |> String.length()
  end
end
