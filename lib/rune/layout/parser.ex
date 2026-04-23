defmodule Rune.Layout.Parser do
  @moduledoc """
  Parser for Rune's text-based layout DSL.

  The grammar intentionally stays small:

  - line headers end with `:`
  - line bodies are indented and use `|` as a visual composition operator
  - string literals are quoted
  - `"literal"?path` emits text only when `path` resolves to visible content
  - `fill` creates an expandable spacer
  """

  alias Rune.Layout
  alias Rune.Layout.Item.ConditionalLiteral
  alias Rune.Layout.Item.Element
  alias Rune.Layout.Item.Fill
  alias Rune.Layout.Item.Literal
  alias Rune.Layout.Line

  @spec parse(String.t()) :: {:ok, Layout.t()} | {:error, term()}
  def parse(source) when is_binary(source) do
    source
    |> String.split("\n")
    |> Enum.with_index(1)
    |> Enum.reduce_while({nil, []}, &parse_line/2)
    |> case do
      {:error, _} = error ->
        error

      {nil, []} ->
        {:error, :empty_layout}

      {current_line, lines} ->
        lines =
          lines
          |> finalize_line(current_line)
          |> Enum.reverse()

        {:ok, %Layout{source: source, lines: lines}}
    end
  end

  defp parse_line({raw_line, line_number}, {current_line, lines}) do
    trimmed = String.trim(raw_line)

    cond do
      trimmed == "" ->
        {:cont, {current_line, lines}}

      header?(raw_line) ->
        case parse_header(raw_line, line_number) do
          {:ok, next_line} ->
            {:cont, {next_line, finalize_line(lines, current_line)}}

          {:error, _} = error ->
            {:halt, error}
        end

      current_line == nil ->
        {:halt, {:error, {:unexpected_content, line_number, trimmed}}}

      true ->
        case parse_items(trimmed, line_number) do
          {:ok, items} ->
            updated = append_items(current_line, items)
            {:cont, {updated, lines}}

          {:error, _} = error ->
            {:halt, error}
        end
    end
  end

  defp header?(raw_line) do
    trimmed = String.trim(raw_line)
    String.ends_with?(trimmed, ":") and not String.contains?(trimmed, "|")
  end

  defp parse_header(raw_line, line_number) do
    name =
      raw_line
      |> String.trim()
      |> String.trim_trailing(":")
      |> String.trim()

    if name == "" do
      {:error, {:invalid_line_header, line_number}}
    else
      {:ok, %Line{name: String.to_atom(name), items: []}}
    end
  end

  defp parse_items(trimmed, line_number) do
    trimmed
    |> String.split("|")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.reduce_while({:ok, []}, fn token, {:ok, acc} ->
      case parse_item(token) do
        {:ok, item} -> {:cont, {:ok, [item | acc]}}
        {:error, reason} -> {:halt, {:error, {reason, line_number, token}}}
      end
    end)
    |> case do
      {:ok, items} -> {:ok, Enum.reverse(items)}
      {:error, _} = error -> error
    end
  end

  defp parse_item("fill"), do: {:ok, %Fill{}}

  defp parse_item(token) do
    cond do
      String.starts_with?(token, "\"") ->
        parse_literal_item(token)

      valid_path?(token) ->
        {:ok, %Element{path: parse_path(token)}}

      true ->
        {:error, :invalid_item}
    end
  end

  defp parse_literal_item(token) do
    with {:ok, literal, rest} <- parse_quoted(token) do
      case String.trim(rest) do
        "" ->
          {:ok, %Literal{text: literal}}

        "?" <> path ->
          if valid_path?(path) do
            {:ok, %ConditionalLiteral{text: literal, when_visible: parse_path(path)}}
          else
            {:error, :invalid_literal}
          end

        _ ->
          {:error, :invalid_literal}
      end
    end
  end

  defp parse_quoted("\"" <> rest) do
    do_parse_quoted(rest, "")
  end

  defp do_parse_quoted(<<"\\\"", tail::binary>>, acc), do: do_parse_quoted(tail, acc <> "\"")
  defp do_parse_quoted(<<"\\\\", tail::binary>>, acc), do: do_parse_quoted(tail, acc <> "\\")
  defp do_parse_quoted(<<"\"", tail::binary>>, acc), do: {:ok, acc, tail}

  defp do_parse_quoted(<<char::utf8, tail::binary>>, acc),
    do: do_parse_quoted(tail, acc <> <<char::utf8>>)

  defp do_parse_quoted("", _acc), do: {:error, :unterminated_string}

  defp valid_path?(path) do
    Regex.match?(~r/^[a-zA-Z_][a-zA-Z0-9_]*(\.[a-zA-Z_][a-zA-Z0-9_]*)*$/, path)
  end

  defp parse_path(path) do
    path
    |> String.split(".")
    |> Enum.map(&String.to_atom/1)
  end

  defp append_items(%Line{} = current_line, items) do
    %{current_line | items: current_line.items ++ items}
  end

  defp finalize_line(lines, nil), do: lines
  defp finalize_line(lines, %Line{} = line), do: [line | lines]
end
