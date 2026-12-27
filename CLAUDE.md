# ckmux

Personal, stripped-down fork of cmux (a Ghostty-based macOS terminal). Local terminals only:
the in-app browser, SSH, the tmux integrations (remote mirroring, local-tmux, tmux-compat
commands and the agent-team launchers built on them), cmux Cloud, accounts, iOS/phone pairing, simulator,
Computer Use, git diff viewer, Chief, Canvas, Sentry/PostHog/Sparkle, remote feature flags,
feedback composer, menu-bar profiling, sudo broker, terminal import, herdr resume and the app-level
tests were removed; the SwiftPM package tests remain. Only English localization remains. The terminal
render-grid types (used for agent screen detection) and a no-op `DiagnosticLog` live in
`Packages/macOS/CmuxTerminal` (`RenderGrid/`, `Runtime/`); the agent session records live in
`Packages/Shared/CmuxAgentChat` (`Session/`).

## Build and run

- `scripts/dev.sh build` — incremental Debug build into `~/Library/Developer/Xcode/DerivedData/ckmux`.
- `scripts/dev.sh run` — build and launch `cmux DEV.app` with `CMUX_TAG=ckmux`
  (bundle id `com.cmuxterm.app.debug`, socket `/tmp/cmux-debug-ckmux.sock`), separate from the
  installed `/Applications/cmux.app`.
- `scripts/dev.sh cli <args>` — bundled CLI against the debug socket; `scripts/dev.sh stop` quits it.
- `scripts/dev.sh test [package ...]` — run the SwiftPM package tests in parallel (all packages, or the
  named ones); a suite that fails under load is rerun alone before it counts as failed.
- `scripts/dev.sh release` — Release build, ad-hoc signed, installed as `/Applications/ckmux.app`
  (bundle id `com.chka.ckmux`, socket `/tmp/cmux-debug-ckmux-app.sock`, URL scheme `ckmux://`) plus a
  `~/.local/bin/ckmux` CLI shim. Coexists with the real `/Applications/cmux.app`.
- `ckmux prompt [--agent claude|codex] [--cwd <dir>] [--name <title>] <text>` and
  `ckmux://prompt?text=…&cwd=…&agent=…&name=…&token=…` start an agent in a new workspace. The URL asks
  for confirmation unless `token` matches `~/.config/ckmux/prompt-url-token`.
- Opening `cmux.xcodeproj` in Xcode and pressing Run also works.
- GhosttyKit is a prebuilt xcframework symlinked at `GhosttyKit.xcframework`;
  `scripts/ensure-ghosttykit.sh` downloads the pinned build (sha in the script) when the link is
  broken. `ghostty/` holds only `include/`, `src/shell-integration/` and `build.zig.zon`; the Zig
  build is skipped (`CMUX_SKIP_ZIG_BUILD=1`).

## Layout

- `Sources/` app target, `CLI/` the `cmux` socket CLI, `Packages/{macOS,Shared}` local SwiftPM
  packages, `vendor/bonsplit` the split/tab engine.
- Sidebar code lives in `Sources/Sidebar*`, `Sources/ContentView*.swift` and `Packages/macOS/CmuxSidebar`.
- Remote/cloud/browser call sites were replaced by local-only stubs rather than rewritten; see
  `Sources/Surfaces/SurfaceCatalog+Ownership.swift`, `Sources/Workspace+TitleOwnership.swift`,
  `Sources/TerminalControllerControlCommandContext.swift` and
  `Sources/TerminalController+ControlPaneTopology.swift` for the stub collections.
