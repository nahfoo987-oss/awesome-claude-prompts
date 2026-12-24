# Checkpoint: Phase II.1, two agents on one task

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

## Phase II.1: what exists and what doesn't

Built: the collaboration core, the `hive` command and the Swarm conversation view. Design, protocol and permissions are in [COLLABORATION.md](COLLABORATION.md), reuse decisions in [INTEGRATION.md](INTEGRATION.md).

| Check | Result |
| --- | --- |
| Core tests on Linux, stand-in agents | 77 of 77. The rare Git timeout is explained: on Linux, Foundation's `Process` learns that a command ended through a socket that a neighbouring child could inherit, so a finished command looked hung until the neighbour ended. `Subprocess` now starts helpers itself, and `SpawnRaceTests` covers it. The timeout wasn't raised. |
| M5, commit 7366364 | 74 of 74 core tests |
| Real Claude Code with local reviewers on the M5 | Four runs on copies of a small project, all awaiting the owner's approval. In one, the independent check failed, Claude Code corrected its change, and round 2 passed. Results and a reviewer mistake: [CONTEXT-OVERHEAD.md](CONTEXT-OVERHEAD.md) |
| macOS 15 on Apple Silicon CI, commit 78026d7 | 74 of 74 core tests including the sandbox ones, 66 of 66 driven checks. The Swarm checks use stand-in agents. Layout faults seen in those screenshots were fixed afterwards. |
| Real Claude Code and Codex on one task | **Not done.** Codex on the M5 is at its usage limit until 26 December 2026, 2:53 PM local time. |

Provider formats were recorded from one small real call to each program on the M5, so a wider real run may still show surprises.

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

**Measured on the M5** (commit 7366364, battery about 11%, 60 Hz, 1208 x 860 points at 2x, no thermal limit). Screen figures come from ScreenCaptureKit, and a hitch is a gap over 25 ms.

| Dial | Case | Screen fps | p95 ms | Worst ms | Hitches | App CPU |
| --- | --- | --- | --- | --- | --- | --- |
| Old (canvas) | still | 13.7 | 101.4 | 946.5 | 97 | 2.7% |
| | typing | 15.5 | 87.6 | 101.0 | 91 | 10.2% |
| | resizing | 57.0 | 20.9 | 68.6 | 9 | 54.9% |
| | switching | 19.5 | 231.5 | 397.1 | 52 | 10.5% |
| Layers | still | 60.0 | 17.1 | 19.1 | 0 | 2.8% |
| | typing | 60.0 | 17.8 | 19.1 | 0 | 11.5% |
| | resizing | 60.1 | 17.4 | 18.0 | 0 | 42.0% |
| | switching | **36.5** | 107.2 | 431.2 | 31 | 12.6% |
| Metal ring | still | 60.0 | 17.2 | 18.4 | 0 | 7.6% |
| | typing | 60.0 | 17.8 | 19.1 | 0 | 16.0% |
| | resizing | 59.9 | 17.6 | 18.6 | 0 | 42.3% |
| | switching | **35.9** | 90.1 | 432.6 | 38 | 13.0% |

The app quit normally after all three runs. Switching workspaces still has gaps: the main thread stops for about 80 ms, probably because each switch rebuilds the whole view. Shell being still explains part of the lower rate. GPU and memory weren't recorded in that run. The script records them now.

## Genesis orb: built, not yet seen on a Mac

`Orb.swift` in HiveCore holds the geometry, `OrbView.swift` the Metal renderer, pointer input and inspector. It replaces the flat dial as the default. `-dial layers`, `metal` and `canvas` still work, for comparison.

- Particles are made once and stay in one GPU buffer. The shader turns, opens and dims them. Only the CPU and memory trace is rebuilt, once per reading.
- Measured: the CPU and memory trace, core brightness (CPU now), and the nodes, which are real agents, projects and sessions. Decoration: shells, filaments and the Lorenz attractor. The help text says so.
- Drag turns it, scroll or pinch zooms, double-click opens the core, hovering names a node, and clicking pins an inspector.
- The look was judged from a software preview with the same maths. **Compiling, frame pacing, GPU load and pointer input still have to be checked on a Mac.**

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
| Genesis is gated | It isn't called fixed until the owner's M5 shows smooth frame pacing. Compiling, tests or low CPU don't count. |
| Private panes are filtered when saving | `withoutPrivatePanes` is the only path to disk, so a private pane can't be saved by a later feature by accident. |
| Gemini means `agy` first, then `gemini` | The README in Google's `@google/gemini-cli` 0.74.1 package says free, Pro and Ultra accounts moved to Antigravity CLI on 18 June 2026. Gemini CLI still serves Code Assist licences and paid API keys. |
| Missing agents link to the maker's setup page | Hive never installs one. |
| New `WorkspaceState` fields are optional | The file is decoded strictly, so a new required field would reject an existing workspace. |

## Map

- `Sources/HiveCore`: layout tree, saved state, history, launchers, discovery, Ollama, palette ranking, termination, and the Abundance backends (`Abundance`, `StatusLine`, `TaskQueue`, `Routing`, `ContextBudget`).
- `Sources/HiveCore/Collaboration`: agent review runs. `Sources/HiveCommand`: the `hive` command.
- `Sources/HiveTerminal`: `CollabModel` and `SwarmView` (review runs), `AppModel` (all behaviour), `TerminalSession`, `PaneGrid`, `ShellView`, `GenesisView`, `GenesisDial`, `OrbView`, `FrameTest` (`-frameTest`), `Theme` and `Glyphs` (design system), `HardwareMonitor`, `Diagnostics` (`--metrics`, `--doctor`), `Verifier` (debug builds only).
- `scripts/bundle.sh` builds the app. `scripts/drive.sh <folder>` drives the debug app through two launches. `scripts/measure.sh <folder>` measures the release app. `scripts/compare-metrics.py <binary>` checks readings against macOS tools. `scripts/validate.sh` runs all of them into one report.

## Project Abundance

Benchmarking, checkpoints, compute discovery, provider availability, task queue, routing and context budgeting are implemented and unit tested in `HiveCore`. None is connected to a screen. The queue stores tasks but doesn't run them, and the benchmark hasn't been run against a real model. Token profiling is a protocol only. The plan is in [PHASE2.md](PHASE2.md).

## Not done or not known

- The Genesis orb on any Mac, and smooth workspace switching.
- The new `Subprocess` on macOS, including the login-shell lookup.
- Secret masking knows common key formats and names. It can miss others, and it doesn't cover what an agent stores itself.
- The interface was compared with the concept illustrations from CI screenshots. The target Mac's Genesis and Shell screenshots never reached the development session.
- Hardware readings against macOS tools on the M5: not in the owner's message.
- GPU load has one source, the graphics driver's counter, so it can't be checked independently without `sudo powermetrics`.
- GitHub often has no Apple Silicon Mac free, and its Macs have a virtual GPU.

## Continue

1. Read the latest workflow run. Fix what the Apple Silicon jobs show and look at the `swarm-*` screenshots.
2. On the M5, on power, run the core tests, then `scripts/genesis-perf.sh`, and record the orb's table here. Look at it before styling anything else.
3. Run the known-bug test for local reviewers. After Codex's limit resets, run Claude Code with Codex, which is the II.1 milestone.
4. Then II.2 in [PHASE2.md](PHASE2.md).
