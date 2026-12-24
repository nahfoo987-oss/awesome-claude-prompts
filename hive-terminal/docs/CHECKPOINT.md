# Checkpoint: Phase I.1, Physical Validation and Visual Refinement

Last updated 2026-12-24. Start here to continue without repeating discovery.

## Works today

Only checks that ran are listed.

| Check | Where | Result |
| --- | --- | --- |
| Builds and launches | Target M5 Mac, reported by its owner | Yes, before the I.1 visual changes |
| I.1 compiles, core tests | macOS 15 Intel, commit b99213a | Pass, 41 tests |
| Core tests | macOS 26 Apple Silicon CI, commit dd36740 | Pass, 42 tests |
| Driven checks, two launches | Same | 51 of 52 passed: typing, signals, splits, Claude Code, Codex and Gemini launching, stopping, layout and scrollback restored, no processes left behind. The failure was the history check. |
| Key to echo | Same, virtual M1, debug build | Median 14.2 ms, slowest 42.8 ms, 40 keys. Drawing isn't included. |
| Longest pause while printing 60,000 lines | Same | 86 ms |

Added in I.1: identity plate instead of the large Genesis heading, new label and reading typography, lighter panels, four collapsible and movable instrument modules with saved arrangement, project explorer with guides, folder change markers and hover, tabs with agent marks and split buttons, Antigravity CLI support, `--metrics`, `--doctor` and `scripts/validate.sh`.

## Decisions and why

| Decision | Reason |
| --- | --- |
| SwiftTerm 1.99.6 is the terminal engine | It supplies the view, the PTY and an optional Metal renderer. |
| libghostty isn't used | The header `ghostty.h` says the full embedding API is internal, is used only by Ghostty's own Mac app, and isn't meant for others. It points embedders to `libghostty-vt`, which parses and tracks terminal state but leaves drawing, the PTY and the view to the host. |
| `HiveCore` has no Apple UI code | Its tests run on Linux and macOS in seconds. |
| AppKit owns the window and terminals, SwiftUI draws the rest | Terminal views must survive tab and workspace changes without restarting. |
| Agents aren't restarted after relaunch | Starting one can use quota. Return starts it. |
| No reading of agents' private session files | Those formats are internal and can change. |
| Hardware sampling every 2 s, only while the window is visible | Keeps idle cost low. Views redraw only on a new sample. |
| Steady cursor | A blinking one keeps an idle terminal drawing. |
| Unbuilt workspaces are visible but disabled | No mock screens. |
| Metal is off by default | Turn it on with `-metal YES`. The default changes only if the target Mac's own numbers show a gain in app, window server and GPU load together. A CI virtual GPU can't decide this. |
| Gemini means `agy` first, then `gemini` | The README in Google's `@google/gemini-cli` 0.74.1 package says free, Pro and Ultra accounts moved to Antigravity CLI on 18 June 2026. Gemini CLI still serves Code Assist licences and paid API keys. |
| Missing agents link to the maker's setup page | Hive never installs one. |
| New `WorkspaceState` fields are optional | The file is decoded strictly, so a new required field would reject an existing workspace. |

## Map

- `Sources/HiveCore`: layout tree, saved state, history, launchers, discovery, Ollama, palette ranking, termination, and the Abundance backends (`Abundance`, `StatusLine`, `TaskQueue`, `Routing`, `ContextBudget`).
- `Sources/HiveTerminal`: `AppModel` (all behaviour), `TerminalSession`, `PaneGrid`, `ShellView`, `GenesisView`, `Theme` and `Glyphs` (design system), `HardwareMonitor`, `Diagnostics` (`--metrics`, `--doctor`), `Verifier` (debug builds only).
- `scripts/bundle.sh` builds the app. `scripts/drive.sh <folder>` drives the debug app through two launches. `scripts/measure.sh <folder>` measures the release app. `scripts/compare-metrics.py <binary>` checks readings against macOS tools. `scripts/validate.sh` runs all of them into one report.

## Project Abundance

Benchmarking, checkpoints, compute discovery, provider availability, task queue, routing and context budgeting are implemented and unit tested in `HiveCore`. None is connected to a screen. The queue stores tasks but doesn't run them, and the benchmark hasn't been run against a real model. Token profiling is a protocol only. The plan is in [PHASE2.md](PHASE2.md).

## Not done or not known

- The history failure is probably exits reported after the 1.5 s wait at quit. Quitting now records them itself. Not confirmed by a new run.
- The interface was compared with the concept illustrations from CI screenshots. The target Mac's Genesis and Shell screenshots never reached the development session.
- No results yet for: hardware readings against macOS tools, idle CPU and memory of the release build, and Metal against Core Graphics. `scripts/validate.sh` measures all of them.
- Whether `agy` or `gemini` is on the target Mac. `scripts/validate.sh quick` answers it.
- GPU load has one source, the graphics driver's counter, so it can't be checked independently without `sudo powermetrics`.
- GitHub often has no Apple Silicon Mac free, and its Macs have a virtual GPU.

## Continue

1. Run `scripts/validate.sh` on the target Mac and record its report here beside the CI results.
2. Fix what it finds. Decide the Metal default from its numbers.
3. Start [PHASE2.md](PHASE2.md) with Agent Integration.
