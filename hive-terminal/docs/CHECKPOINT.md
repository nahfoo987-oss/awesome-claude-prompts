# Checkpoint: Phase I, Genesis

Last updated 2026-12-24. Start here to continue without repeating discovery.

## Works today

@@RESULTS@@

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

## Map

- `Sources/HiveCore`: layout tree, saved state, history, launchers, discovery, Ollama, palette ranking, termination, `Abundance.swift` interfaces.
- `Sources/HiveTerminal`: `AppModel` (all behaviour), `TerminalSession`, `PaneGrid`, `ShellView`, `GenesisView`, `Theme` and `Glyphs` (design system), `HardwareMonitor`, `Verifier` (debug builds only).
- `scripts/bundle.sh` builds the app. `scripts/measure.sh <folder>` measures it.

## Project Abundance interfaces

| Interface | State |
| --- | --- |
| Model benchmarking | Implemented and unit tested: `OllamaClient.benchmark`, using Ollama's own timings. No screen yet, and not run against a real model. |
| Agent checkpoints | Implemented: `CheckpointFiles`. No screen yet. |
| Compute discovery | Implemented for this Mac only: `LocalCompute`. |
| Token profiling, context optimization, provider availability, task queue, model routing | Protocols only. Connect them to the existing Hive service rather than writing a second backend. |

For Claude usage limits, use the documented status line input (`context_window`, `rate_limits`). Each field can be absent, so show it as unknown when it is.

## Not done or not known

@@GAPS@@

## Continue

1. Run `swift test`, then `scripts/bundle.sh`, then `scripts/measure.sh out` on the target Mac. Record those numbers here beside the CI ones.
2. Connect `TaskQueueing` to the existing Hive service on loopback. Keep its token in the Keychain.
3. Build Compute next: Ollama models, benchmarks and memory fit. Most of its data layer exists.
4. Then Inspector (token use from the status line input) and Observatory.

To run the driven check locally, with a throwaway data folder:

```bash
HIVE_HOME=$(mktemp -d) HIVE_VERIFY_OUT=$PWD/out HIVE_VERIFY_PHASE=1 .build/debug/HiveTerminal -confirmClose NO
```

It types into the front window for about two minutes, so leave the keyboard alone. Phase 2 needs the same `HIVE_HOME` as phase 1. The workflow runs both.
