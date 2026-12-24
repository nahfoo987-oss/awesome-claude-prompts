# Checkpoint: Phase I.2, Genesis Fluidity and Privacy

Last updated 2026-12-24. Start here to continue without repeating discovery.

## Works today

Only checks that ran are listed.

| Check | Where | Result |
| --- | --- | --- |
| Core tests | Target M5, commit dd36740, reported by its owner | 42 of 42 |
| Driven checks | Same | 50 of 51 on Core Graphics and on Metal. The failure is Gemini, whose CLI isn't installed. Such a check now counts as skipped. |
| Shell, idle | Same | 69 MB footprint, 0.73% of one core |
| Input latency | Same | Median 1.5 ms |
| Metal in terminals | Same | Less app CPU under heavy output, more overhead when idle |
| Genesis | Same | **Laggy, animation not smooth.** See the next section. |
| Core tests, driven checks | macOS 15 Apple Silicon CI, commit c11fc27 | 42 of 42, 55 of 55 |

The M5 figures came in a message. Its `report.txt` and screenshots didn't reach the development session.

## Genesis fluidity (I.2): open until measured on the M5

**Cause found in the code:** the dial had no animation. Each reading, every two seconds, redrew one drawing on the main thread: 3,300 particles and every ring letter. So it moved about once every two seconds, whatever the CPU load was.

**Change:** three independent layers in `GenesisDial.swift`.

| Layer | Redrawn |
| --- | --- |
| Ground, grid and hub | When the window size changes |
| Ring lettering | One label at a time, when its text changes |
| Particle ring | Each half-second slice once. Core Animation turns the ring and fades slices without main-thread work between readings. |

The ring now shows a true 60 seconds and turns once a minute, so it takes a minute to fill after launch. Panel shadows follow a fixed shape and aren't blurred again when content changes. The rate is 60 frames a second in use, 30 after 15 quiet seconds, in the background or in Low Power Mode, 15 under memory pressure or serious heat, and none when hidden, with Reduce Motion, or at a critical level (`MotionLevel`).

`scripts/genesis-perf.sh` compares the old dial (`-dial canvas`), the new one (`-dial layers`) and a Metal version (`-dial metal`) in four cases: still, typing, resizing and switching workspaces. `scripts/genesis-perf.sh trace` records Instruments traces. The old dial can go once the M5 comparison is done.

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
| Core Graphics is the default terminal renderer | Decided by the owner after the M5 test: Metal costs more when idle. `-metal YES` turns it on. |
| Genesis is gated | Phase II doesn't expand until the owner's M5 shows smooth frame pacing. Compiling, tests or low CPU don't count. |
| Private panes are filtered when saving | `withoutPrivatePanes` is the only path to disk, so a private pane can't be saved by a later feature by accident. |
| Gemini means `agy` first, then `gemini` | The README in Google's `@google/gemini-cli` 0.74.1 package says free, Pro and Ultra accounts moved to Antigravity CLI on 18 June 2026. Gemini CLI still serves Code Assist licences and paid API keys. |
| Missing agents link to the maker's setup page | Hive never installs one. |
| New `WorkspaceState` fields are optional | The file is decoded strictly, so a new required field would reject an existing workspace. |

## Map

- `Sources/HiveCore`: layout tree, saved state, history, launchers, discovery, Ollama, palette ranking, termination, and the Abundance backends (`Abundance`, `StatusLine`, `TaskQueue`, `Routing`, `ContextBudget`).
- `Sources/HiveTerminal`: `AppModel` (all behaviour), `TerminalSession`, `PaneGrid`, `ShellView`, `GenesisView`, `GenesisDial`, `FrameTest` (`-frameTest`), `Theme` and `Glyphs` (design system), `HardwareMonitor`, `Diagnostics` (`--metrics`, `--doctor`), `Verifier` (debug builds only).
- `scripts/bundle.sh` builds the app. `scripts/drive.sh <folder>` drives the debug app through two launches. `scripts/measure.sh <folder>` measures the release app. `scripts/compare-metrics.py <binary>` checks readings against macOS tools. `scripts/validate.sh` runs all of them into one report.

## Project Abundance

Benchmarking, checkpoints, compute discovery, provider availability, task queue, routing and context budgeting are implemented and unit tested in `HiveCore`. None is connected to a screen. The queue stores tasks but doesn't run them, and the benchmark hasn't been run against a real model. Token profiling is a protocol only. The plan is in [PHASE2.md](PHASE2.md).

## Not done or not known

- Genesis frame pacing on the M5, before and after.
- Secret masking knows common key formats and names. It can miss others, and it doesn't cover what an agent stores itself.
- The interface was compared with the concept illustrations from CI screenshots. The target Mac's Genesis and Shell screenshots never reached the development session.
- Hardware readings against macOS tools on the M5: not in the owner's message.
- GPU load has one source, the graphics driver's counter, so it can't be checked independently without `sudo powermetrics`.
- GitHub often has no Apple Silicon Mac free, and its Macs have a virtual GPU.

## Continue

1. Run `scripts/genesis-perf.sh` on the M5 and record its table here. Fix what it shows.
2. Compare Genesis and Shell screenshots from the M5 with the concept illustrations.
3. Then start [PHASE2.md](PHASE2.md) with agent lifecycle and session tracking.
