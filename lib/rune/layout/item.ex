defmodule Rune.Layout.Item do
  @moduledoc """
  Token structs produced by the layout parser.
  """

  defmodule Literal do
    @moduledoc "Static text inserted into the rendered prompt."
    defstruct [:text]
  end

  defmodule ConditionalLiteral do
    @moduledoc "Static text shown only when the referenced element is visible."
    defstruct [:text, :when_visible]
  end

  defmodule Element do
    @moduledoc "Lookup path into the prompt context."
    defstruct [:path]
  end

  defmodule Fill do
    @moduledoc "Expands to consume the remaining width of the line."
    defstruct []
  end
end
