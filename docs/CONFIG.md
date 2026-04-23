# Configuration

Rune loads config from:

1. `RUNE_CONFIG`
2. `~/.config/rune/config.exs`

Print the resolved path:

```bash
./rune config path
```

## Presets

Write a preset config:

```bash
./rune configure
./rune configure minimal
./rune configure maximal
```

Or only initialize when the file does not exist:

```bash
./rune config init
./rune config init --preset minimal
./rune config init --preset maximal
```

## Layout DSL

Layouts are text-first and line-oriented:

```elixir
layout """
top:
  "│ " | cwd | " on "?git | git.branch | git.dirty
  | " is "?package | package | " via "?runtime | runtime

bottom:
  "│ "
"""
```

Supported tokens:

- `"literal"`: unconditional text
- `"literal"?path`: text shown only when `path` is visible
- `path.to.value`: nested lookup from the prompt context
- `fill`: expandable spacer for width-aware layouts

## Config DSL

```elixir
defmodule Rune.UserConfig do
  use Rune.Config

  palette do
    color :ok, "#7ee787"
    color :warn, :yellow
    color :err, :red
    color :git_branch, :red
  end

  layout """
  top:
    "│ " | user_prefix | cwd | " on "?git | git.branch | git.dirty
    | " is "?package | package | " via "?runtime | runtime
    | " · "?duration_badge | duration_badge

  bottom:
    "│ "
  """

  element :git do
    style :clean, fg: :git_branch
    style :dirty, fg: :warn
    style :error, fg: :err
  end
end
```

## Built-In Context Fields

Common fields available to layouts:

- `cwd`
- `user_prefix`
- `git.branch`
- `git.dirty`
- `package`
- `runtime`
- `duration_badge`

Built-in prompt context also contains status and runtime metadata used by the
default renderer.

## Terminal Colors

Palette values support:

- hex values like `"#ff7b72"`
- terminal colors: `:default`, `:black`, `:red`, `:green`, `:yellow`, `:blue`, `:magenta`, `:cyan`, `:white`
