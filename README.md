# Rune

Rune is a programmable shell prompt runtime for `zsh` and `fish`.

It gives you:

- a two-line prompt with Git, package, runtime, status, and duration segments
- a text-first layout DSL with Elixir config
- install flow through `~/.bin/rune`
- shell integration for `zsh` and `fish`
- daemon-backed rendering with safe local fallback

## Quick Start

Requirements:

- Elixir `~> 1.19`
- Erlang/OTP compatible with your Elixir install

Build and install:

```bash
mix deps.get
mix escript.build
./rune install
source ~/.zshrc
```

Or for Fish:

```bash
./rune install fish
source ~/.config/fish/config.fish
```

Check the setup:

```bash
./rune doctor
./rune prompt render --shell plain --width 100
```

Write a preset config:

```bash
./rune configure
./rune configure minimal
./rune configure maximal
```

## Docs

- [Installation](./docs/INSTALL.md)
- [Configuration](./docs/CONFIG.md)
- [Architecture](./docs/ARCHITECTURE.md)
- [Release Notes](./docs/RELEASE.md)
- [Reference Prompts](./docs/REFERENCE_PROMPTS.md)

## Common Commands

```bash
./rune install [zsh|fish]
./rune configure [default|minimal|maximal]
./rune doctor [zsh|fish]
./rune prompt render --shell plain --width 100
./rune uninstall [zsh|fish]
```

## Development

```bash
mix test
mix escript.build
mix prompt.demo
```
