# Release Notes

## Suggested GitHub Release Text

### Rune v0.1.0

First public release of Rune, a programmable shell prompt runtime for `zsh` and
`fish`.

Highlights:

- install flow with `rune install`
- binary deployment to `~/.bin/rune`
- preset-based config generation with `rune configure`
- text-first layout DSL backed by Elixir config
- built-in prompt with Git, package, runtime, status, and duration segments
- daemon-backed rendering with safe local fallback
- doctor tooling for shell, config, and runtime inspection

Main commands:

```bash
rune install
rune configure maximal
rune doctor
```

Docs:

- `README.md`
- `docs/INSTALL.md`
- `docs/CONFIG.md`
- `docs/ARCHITECTURE.md`

## Release Surface

Rune `0.1.x` ships with:

- `zsh` and `fish` integration
- binary install to `~/.bin/rune`
- user config in `~/.config/rune/config.exs`
- text-first layout DSL
- built-in prompt with Git, package, runtime, status, and duration
- daemon-backed render path with local fallback
- doctor and configure flows

## Recommended Release Checklist

Before tagging:

```bash
mix test
mix escript.build
./rune doctor
./rune prompt render --shell plain --status 1 --duration-ms 7712 --width 100
HOME=/tmp/rune-release-home ./rune configure maximal
HOME=/tmp/rune-release-home ./rune doctor zsh
```

## Known Limitations

- daemon health may report `stale` in some restricted environments while prompt fallback still works
- prompt rendering is safe-first rather than fully daemon-dependent
- advanced integrations like `direnv`, `mise`, `asdf`, `kube`, and container markers are not yet included

## Suggested Versioning

Current code is suitable for:

- `v0.1.0`

It is strong enough for a first public release, but still intentionally short
of a `1.0` stability promise.
