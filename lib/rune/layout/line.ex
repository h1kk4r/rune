defmodule Rune.Layout.Line do
  @moduledoc """
  Represents a single named prompt line.
  """

  @type t :: %__MODULE__{
          name: atom(),
          items: [term()]
        }

  defstruct [:name, items: []]
end
