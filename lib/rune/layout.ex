defmodule Rune.Layout do
  @moduledoc """
  Internal layout representation used by the parser and renderer.
  """

  alias Rune.Layout.Line

  @type t :: %__MODULE__{
          source: String.t(),
          lines: [Line.t()]
        }

  defstruct [:source, lines: []]
end
