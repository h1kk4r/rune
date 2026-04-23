# Architecture

Rune has four main layers.

## 1. CLI

`Rune.CLI` is the user-facing entrypoint.

It handles:

- install and uninstall flows
- config generation
- shell snippets
- doctor output
- prompt rendering entrypoints

## 2. Rendering

Two render paths exist:

- `Rune.Prompt.Default`: built-in prompt renderer
- `Rune.Prompt.Custom`: renderer for user `Rune.Config` layouts

The layout DSL is parsed into internal structs by:

- `Rune.Layout`
- `Rune.Layout.Parser`
- `Rune.Renderer`

## 3. Prompt Context

`Rune.Prompt.Context` builds the live context used for rendering.

It combines:

- shell-local fields like status and duration
- shared project metadata from cache
- a synchronous first-render hydration path when cache is missing

Shared metadata is collected by `Rune.Prompt.Collector`.

## 4. Daemon and Cache

`Rune.Daemon` is a lightweight background helper that:

- warms prompt metadata snapshots in the background
- accepts prompt render requests
- reports heartbeat-based health

`Rune.Prompt.Cache` stores file-backed snapshots keyed by working directory.

The render strategy is:

1. try daemon-backed render
2. fall back to local render if the daemon is unavailable or slow

This keeps the shell usable even if the daemon is down.

## Current Limits

Rune is release-ready for `0.1.x`, but it is not yet a `1.0` architecture.

Known non-final parts:

- daemon lifecycle can still fall back more often than ideal
- shell integration is reliable, but not deeply integration-tested across environments
- width degradation is solid but still basic compared with mature prompt engines
