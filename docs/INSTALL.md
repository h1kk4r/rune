# Installation

## Build

```bash
mix deps.get
mix escript.build
```

This creates a local `./rune` binary in the project root.

## Install Rune

```bash
./rune install
```

That flow:

- installs the binary to `~/.bin/rune`
- creates `~/.config/rune/config.exs` if missing
- installs shell hooks for the detected shell
- tries to start the Rune daemon

You can also force the shell explicitly:

```bash
./rune install zsh
./rune install fish
```

## Shell Reload

For `zsh`:

```bash
source ~/.zshrc
```

For `fish`:

```bash
source ~/.config/fish/config.fish
```

## Binary-Only Install

```bash
./rune bin install
```

This copies the current build to:

```text
~/.bin/rune
```

## Uninstall

```bash
./rune uninstall
./rune uninstall zsh
./rune uninstall fish
```

This removes shell integration and stops the daemon, but keeps the installed
binary in `~/.bin/rune`.

## Health Check

```bash
./rune doctor
./rune doctor zsh
./rune doctor fish
```
