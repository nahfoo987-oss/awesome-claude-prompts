# Checkpoint: visual system, Observatory, Atlas and Laboratory

Last updated 2026-12-25. Start here to continue without repeating discovery.

## Phase III: where it stands

**Current plan, owners and study design: [PHASE3B.md](PHASE3B.md).** Plan, decisions and audit: [PHASE3.md](PHASE3.md). Studies: [LABORATORY.md](LABORATORY.md). Offers and limits: [RESOURCES.md](RESOURCES.md).

- **Which version is which.** Latest pushed: the tip of `claude/admiring-brown-b1bdhy`. Latest run on the M5: `66bad52`, which has none of the Gemini or Phase III-B work. Installed on the M5: `40c6300`.
- **Tests of commit `1d6e16d`:** Linux: light suite 158 of 158, five times in a row, and heavy suite 27 of 27. Intel Mac on GitHub: the app compiles and both suites pass. Apple Silicon: a release build of the commit before it succeeded. The driven checks, which include the new Chat checks, hadn't run when this was written. See the latest workflow run.
- **M5, commit `66bad52`:** compiles, 159 of 159 core tests, all 19 known versions judged correctly, eight pilot runs correct. The driven checks haven't run, because the Mac was in use.
- **Built:** the study harness, Context Compiler, skill suggestions, local fixed steps, open loop, cascade, handovers, and Gemini and Antigravity as separate agents.
- **Measured:** the lean profile with compiled context used 93% less input on four small tasks. That tests the instruments. No part of it is credited to the compiler.
- **Phase III-B, free batch: done.** Cache writes and single requests are recorded, five new study arms exist, six draft tasks wait for review, and three ideas were tested without a model. Results in PHASE3B.md. To take over: [HANDOFF.md](HANDOFF.md).
- **Not installed.** Installing needs the owner's approval.
- **Gemini API adapter:** built on its own branch, tested with a stand-in only. No request with a real key yet. The Chat workspace (Option-Command-8) has lasting chats, files, streaming, Stop, and settings for key, model and approval. See [GEMINI.md](GEMINI.md).
- **Next:** Codex reviews `studies/ab-01`. Then the driven checks and the free local study on the M5, on power. AB-01 stage 1 needs approval.
- **Fixed on the way:** reading imports crashed on Linux for folders with a one-letter name. Apple's Foundation is different code, so the app most likely never had this.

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
| Core tests on Linux, stand-in agents | 100 of 100. The rare Git timeout is explained: on Linux, Foundation's `Process` learns that a command ended through a socket that a neighbouring child could inherit, so a finished command looked hung until the neighbour ended. `Subprocess` now starts helpers itself, and `SpawnRaceTests` covers it. The timeout wasn't raised. |
| M5, commit 7366364 | 74 of 74 core tests |
| Real Claude Code with local reviewers on the M5 | Four runs on copies of a small project, all awaiting the owner's approval. In one, the independent check failed, Claude Code corrected its change, and round 2 passed. Results and a reviewer mistake: [CONTEXT-OVERHEAD.md](CONTEXT-OVERHEAD.md) |
| macOS 15 on Apple Silicon CI, commit 78026d7 | 74 of 74 core tests including the sandbox ones, 66 of 66 driven checks. The Swarm checks use stand-in agents. Layout faults seen in those screenshots were fixed afterwards. |
| macOS 15 on Apple Silicon CI, commit 5b12410 | 102 of 102 core tests, 76 of 76 driven checks, including Abundance, the Swarm picture and Engineering offered first |
| Real Claude Code and Codex on one task | **Not done.** Codex on the M5 is at its usage limit until 26 December 2026, 2:53 PM local time. |

Provider formats were recorded from one small real call to each program on the M5, so a wider real run may still show surprises.

## Genesis fluidity (I.2): done, measured on the M5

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
| Metal ring (**invisible**, see below) | still | 60.0 | 17.2 | 18.4 | 0 | 7.6% |
| | typing | 60.0 | 17.8 | 19.1 | 0 | 16.0% |
| | resizing | 59.9 | 17.6 | 18.6 | 0 | 42.3% |
| | switching | **35.9** | 90.1 | 432.6 | 38 | 13.0% |

The app quit normally after all three runs. The switching gaps didn't come back in the later run below, so their cause isn't proven. Shell being still explains part of the lower rate. GPU and memory weren't recorded in that run. The script records them now.

**Correction:** the Metal ring and the first orb drew no particles on the M5. Their fragment shader read `[[point_size]]`, which is 0 there on Apple GPUs. The CI Macs drew them. So the "Metal ring" rows above measured an invisible ring and say nothing about its cost. Commit 5ed72cf passes the size on as a normal value.

## Genesis orb: measured on the M5, requirement met

Commit cf978a4 with that fix, on AC power, 60 Hz, 1208 x 860 points at 2x. No gap over 25 ms in any case.

| Case | Screen fps | p95 ms | Worst ms | App CPU | Memory |
| --- | --- | --- | --- | --- | --- |
| still | 60.0 | 17.5 | 19.8 | 7.5% | 137 MB |
| typing | 60.0 | 17.5 | 18.4 | 12.2% | n/a |
| resizing | 60.1 | 17.7 | 19.8 | 33.3% | 238 MB |
| switching | 60.0 | 17.9 | 19.8 | 12.3% | 204 MB |

Building a workspace on a switch takes 47 to 66 ms to Genesis and 46 to 52 ms to Shell. That is SwiftUI making the view. The picture keeps moving because it doesn't depend on the main thread. Whole-Mac GPU load was 62 to 87%, but that includes the recording and the window server, and there is no reading without Hive to compare with. **Genesis gets no more decorative work.**

`Orb.swift` in HiveCore holds the geometry, `OrbView.swift` the Metal renderer, pointer input and inspector. It replaces the flat dial as the default. `-dial layers`, `metal` and `canvas` still work, for comparison.

- Particles are made once and stay in one GPU buffer. The shader turns, opens and dims them. Only the CPU and memory trace is rebuilt, once per reading.
- Measured: the CPU and memory trace, core brightness (CPU now), and the nodes, which are real agents, projects and sessions. Decoration: shells, filaments and the Lorenz attractor. The help text says so.
- Drag turns it, scroll or pinch zooms, double-click opens the core, hovering names a node, and clicking pins an inspector.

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
| Until Phase III, Gemini meant `agy` first, then `gemini`. They're separate agents now | The README in Google's `@google/gemini-cli` 0.74.1 package says free, Pro and Ultra accounts moved to Antigravity CLI on 18 June 2026. Gemini CLI still serves Code Assist licences and paid API keys. |
| Missing agents link to the maker's setup page | Hive never installs one. |
| New `WorkspaceState` fields are optional | The file is decoded strictly, so a new required field would reject an existing workspace. |

## Map

- `Sources/HiveCore`: layout tree, saved state, history, launchers, discovery, Ollama, palette ranking, termination, and the Abundance backends (`Abundance`, `StatusLine`, `TaskQueue`, `Routing`, `ContextBudget`).
- `Sources/HiveCore/Collaboration`: agent review runs. `Sources/HiveCommand`: the `hive` command.
- `Sources/HiveTerminal`: `CollabModel` and `SwarmView` (review runs), `AppModel` (all behaviour), `TerminalSession`, `PaneGrid`, `ShellView`, `GenesisView`, `GenesisDial`, `OrbView`, `FrameTest` (`-frameTest`), `Theme` and `Glyphs` (design system), `HardwareMonitor`, `Diagnostics` (`--metrics`, `--doctor`), `Verifier` (debug builds only).
- `scripts/bundle.sh` builds the app. `scripts/drive.sh <folder>` drives the debug app through two launches. `scripts/measure.sh <folder>` measures the release app. `scripts/compare-metrics.py <binary>` checks readings against macOS tools. `scripts/validate.sh` runs all of them into one report.

## Project Abundance

`Sources/HiveCore/Abundance`, the Abundance workspace (⌥⌘4) and the `hive` command. Results: [CONTEXT-OVERHEAD.md](CONTEXT-OVERHEAD.md).

| Part | File | State |
| --- | --- | --- |
| Context Microscope | `Microscope.swift` | Reads Claude Code's own `/context`. No model call. Codex reports nothing like it. |
| Profiles, picks for a task | `Profiles.swift` | Full, Research, Engineering, Minimal. Options for one launch. Anything that touches approvals or the sandbox is refused. |
| Budgets and warnings | `ContextBudget.swift` | Names what is large and unused |
| Reviewer records | `Evidence.swift`, `KnownCases.swift` | Caught, wrong reason, missed, false alarm, no answer, tokens, seconds |
| Choice of reviewer | `EvidenceRouter` | From records only. Nobody, if no one has earned it. |
| Independent tests | `ReviewEngine.swift`, phase `verify` | Written from the task and original files, never from the change. A run can't be ready for approval without them, unless switched off. |
| Comparisons | `Comparison.swift` | `hive compare`: fresh copies, swapped order, hidden score, exact options and versions saved |

Engineering is offered first for coding: on the agent cards, in the palette and as ⌃⌥⌘1 and ⌃⌥⌘2. Full Intelligence stands beside it, and ⌃⌘1 and ⌃⌘2 still start it. What to reuse for the next parts is in [ABUNDANCE-RESEARCH.md](ABUNDANCE-RESEARCH.md).

Benchmarks and the task queue are still not connected to a screen.

## Swarm picture

`SwarmField.swift` places agents and paths from stored events only. `SwarmFieldView.swift` draws them with Metal: another body for each agent, light along a path when a message really passed, and a direct path between agents. It moves only while something works or has just arrived. Clicking an agent or path filters the exchange below. **Compiled, driven and seen on CI's Mac with stand-in agents. Not yet on the M5, and not measured there.** The first screenshots showed names cut off and notes over each other in a small window. Sizes and places are now computed in the core and tested at four window sizes.

## Validation of cae4f8a on the M5, 24 December 2026

An isolated candidate build. The installed app kept running the whole time and wasn't touched. On battery, 62 to 73%.

| Gate | Result |
| --- | --- |
| Core tests | 124 of 124 |
| Driven checks | 84 of 84, in a sample project of their own |
| Codex starts in Hive's terminal | Yes. `minimal`, `engineering`, `research` and `full` all still ran after 14 s and showed Codex's own folder question |
| Codex finishes a small task | Yes with `minimal`, `engineering` and `research`, using a local model. **Not tested with `full`, and not tested at all with OpenAI's models** |
| Failed launches can't pass | True since e6b4e42, not in cae4f8a |
| Heavy output | Longest pause 47 ms. Earlier runs here: 34 and 62 ms |
| Resizing Genesis | 6 of 6 runs without a freeze, 59.9 to 60.1 fps, worst gap 26 ms |
| Three visual fixes | Right: amber rings and "under 100 tokens" in Atlas, code from the top left in Laboratory, a "simulated" label in Swarm |
| Observatory | Same as a separate count of the stored events: Claude 142,652 in, 8,641 out, 5 readings. Local 19,203 in, 872 out, 7 readings |

### The Codex task

Codex 0.180.0 ran headless with the options of each profile and `--oss`, with qwen3:8b on a temporary Ollama server with room for 16,384 tokens. No hosted turn was made, because the account's limit lasts until 26 December, 2:53 PM. The job: correct one wrong line in `calc.py` with a given command. `test_calc.py` failed before and passed after, run separately from Codex.

| Profile | In | Out | Time |
| --- | --- | --- | --- |
| minimal | 4,238 | 526 | 35 s |
| engineering | 8,413 | 1,054 | 103 s |
| research | 13,028 | 1,257 | 128 s |

These are single runs, and tokens add up over turns, so they don't compare the profiles. Earlier attempts failed because of the model: it used `sed -i` the Linux way, or asked for permission it didn't need. It succeeded once the prompt named the exact command. That shows the launch, the profile's options and Codex's tools work. It says nothing about how well qwen3:8b codes.

`full` loads every plugin and server. An earlier local start used about 304,000 tokens, which doesn't fit here.

### The resize freeze

It happened once in eight runs of 40c6300 (no new picture for 6.9 s while the main thread kept running) and in none of six runs of cae4f8a. Nothing was changed to fix it, so **the cause isn't proven and it may come back**. What a small separate program on the M5 showed, drawing a different grey in every picture and reading the greys back from a recording:

- Drawn the way Genesis draws, the picture really changes during a resize: 59.8 and 59.9 new greys a second, 21 ms at most between two. So Genesis isn't just being stretched.
- Two other ways of drawing (only on the display's clock, or together with the window's own update) were worse, 44 to 59 a second. Nothing was changed.
- Metal's own count of shown pictures is useless while the window changes size: it called nine in ten dropped. It said the same for Genesis, 4 to 6 a second. The frame test no longer reports it for that case.
- The recording can go silent for 5 to 7 s in that program too, which contains none of Hive's code, while the program keeps drawing. That's what the freeze looked like. Whether the screen itself also stands still then isn't known: auto mode blocked the screenshots that would have told. Dragging the window's edge for ten seconds and watching the orb would.

Switching between Shell and Genesis still drops to 35 to 36 fps, with a longest gap of 361 to 482 ms in these runs. That's the same as in older builds.

## What changed after cae4f8a

- **Reviewer approvals.** A local model's approval counts only after it has done well on known bugs, and no reviewer that did badly counts. If it doesn't count and there are no independent tests, the run ends as "needs attention". With passing independent tests it's ready for you, and Hive says the approval wasn't counted. An untested hosted reviewer still counts, and Hive says it's untested. Nothing is ever committed without a person's Accept.
- **Failed launches.** One rule judges every agent launch: it has to be still running and have shown something of its own. What Hive and your shell's startup files write into the pane doesn't count. Agents that end with an error, end quietly, crash, show nothing or don't exist are now started on purpose, and the check fails if any of them passes. An agent that isn't signed in is listed as skipped, with the number of skips.
- **Projects.** The driven checks and the frame test refuse to run without a data folder of their own and a sample project that their script made and marked.
- **Records.** A new reviewer no longer inherits the last one's verdict. Runs that were ready on a reviewer's word alone, from before this rule, now say "needs attention". Codex doesn't report which model it used, so good results on known bugs don't make it "proven", while bad ones count against it.
- **Heavy output.** The check itself read the whole scrollback on the main thread every 50 ms, inside the pause it measured. It now reads the visible rows, and floods the terminal three times. The limit is still 250 ms.
- **Symbols.** Hive's own shapes replace the company logos. [NOTICES.md](NOTICES.md) says why.
- **Laboratory.** `hive record RUN --hardware FILE` keeps a real collaboration run: tokens, tests before and after, the reviewer's results on known bugs, hardware readings. Simulated runs are refused. The view says that without a single-agent run of the same task it can't show efficiency.

## Visual system

The owner approved a reference sheet for all workspaces, then changed the agent colours to Claude orange, Codex blue, Gemini purple and Ollama white (`AgentFamily.tint`, the only place they're set).

- `Season.swift` decides what a season may change, and `Atmosphere` in `Theme.swift` holds today's look. Text, status, agent colours and layout never change with it.
- `ProviderMark.swift` holds the makers' marks, `ProviderLogo` draws them: white, unmodified, no effects. Rules and open permission questions: [NOTICES.md](NOTICES.md). They have their own switch.
- Four corners are the one selection sign (`corners`).
- One moving picture for each window at most. Observatory, Atlas and Laboratory are still pictures, redrawn only when something changes.

| Workspace | Data | Limits |
| --- | --- | --- |
| Observatory | `UsageLog`: tokens that agents reported in review runs, reviewer tests and trials | Sessions typed into a terminal report nothing, so they're missing, and the screen says so |
| Atlas | `ProjectMap`: Git's file list, counted lines, import lines that lead to a file in the project | At most 6,000 files and 8 folders. Path aliases and unusual imports are left out, not guessed. The token figure is marked as rough. |
| Laboratory | `LabGrid`: the stored known-case results | One set of nine versions with plain bugs |

## M5 on commit 5d3f1b9, battery, macOS 27.2

103 of 103 core tests, 71 of 73 driven checks. Both failures were faults in the checks, fixed since. Installed on the owner's Mac. The orb was still at 60.0 fps with no gap over 25 ms while still, typing and resizing. Switching workspaces had gaps up to 385 ms. Idle: Swarm 1.17% of one core and 79 MB, Abundance 0.04% and 61 MB, Genesis 4.60% and 146 MB, Shell 0.69% and 69 MB.

## M5 validation of commit 40c6300: not passed as it stood

24 December 2026, battery at about 80%, macOS 27.2, 60 Hz, window 1209 x 860 at 2x, no thermal limit. The app wasn't installed, because Codex failed (below). The fixes are in the commits after it and need a run on the M5 before anything is replaced.

| Check | Result |
| --- | --- |
| Core tests | 121 of 121 |
| Driven checks | 83 of 83 reported, Gemini skipped because it isn't installed. **One pass was false:** Codex had exited with code 1. |
| CI, macOS 26 on Apple Silicon | 121 of 121 and 86 of 86. Intel: core tests passed. |

### Faults found

| Fault | Cause | State |
| --- | --- | --- |
| Codex doesn't start with the Engineering, Research or Minimal profile: `invalid transport in mcp_servers.codex_app` | Hive switched off every server Codex lists. Codex refuses to start when told to switch off one that has no entry in its own settings. Reproduced with codex-cli 0.180.0 on Linux. The version installed before has it too. | Fixed: Hive tries first, leaves such a server alone and names it. Old lists are asked for again. Two tests. |
| The driven check called that a launch | It accepted any exit that printed something | Fixed: an exit with an error message fails |
| The driven checks used the first project on the Mac, and made and removed a file in it | `scripts/drive.sh` had no project of its own | Fixed: it makes one. The final screenshot shows the file gone and no changes in the project. |
| Laboratory's code sample in the middle of its panel | Scroll content is centred by default | Fixed |
| Atlas says "0k tokens" | Rounding | Fixed: small amounts read "under 100 tokens" |
| Atlas's changed files hard to tell apart | Two warm tones | Fixed: other files are neutral, changed ones are amber with a ring |

### Frames

Hitch: a gap over 25 ms. GPU is the whole Mac's, with the recording in it. Swarm's two rows use an invented run on screen.

| Case | Screen fps | p95 ms | Worst ms | Hitches | App CPU | Mac GPU | Memory |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Genesis still | 60.0 | 17.3 | 18.5 | 0 | 9.2% | 55% | 144 MB |
| Genesis typing | 60.0 | 17.9 | 19.3 | 0 | 16.5% | 54% | 145 MB |
| Genesis resizing | 59.9 to 60.0, see below | 17.5 to 18.1 | 23 | 0 | 38.7% | 42% | 279 MB |
| Shell and Genesis in turn | 35.7 | 96.7 | 266 | 41 | 13.5% | 48% | 210 MB |
| Swarm, agents working | 60.1 | 17.3 | 21.0 | 0 | 8.4% | 50% | 172 MB |
| Swarm, 16 messages | 60.1 | 17.4 | 20.4 | 0 | 12.0% | 49% | 157 MB |
| Genesis and Swarm in turn | 57.4 | 17.9 | 74.9 | 10 | 17.2% | 52% | 204 MB |

- **Unexplained:** in one of eight runs, resizing Genesis gave no new picture for 6.9 seconds. The main thread kept running. Seven later runs were clean, five of them watched by a second recorder. The recorder is the likely cause, but that isn't proven. The frame test now also counts the frames Metal reports as shown, which will settle it if it happens again. Resizing CPU, GPU and memory above are from that run.
- In one of the seven later runs, Genesis standing still ran at 17 fps, 8 seconds after launch. The other six were at 60.
- Shell and Genesis in turn is no worse than before: 36 to 40 fps with the old version, 36 to 37 with the new one. Shell is a still picture, which is part of the gaps.

### Swarm with real agents

A small sample repository and a data folder of its own. Claude Code fixed `merge()`, another Claude Code wrote tests without seeing the change, and qwen3:8b asked for a file and then approved. 53 seconds, nothing merged. Measured from outside the app in slices of 5 seconds:

| While | Screen fps | Worst ms | Hitches in 5 s | App CPU | Mac GPU |
| --- | --- | --- | --- | --- | --- |
| Claude Code works | 59.6 to 60.0 | 28.9 | 0 to 1 | 6% | 47 to 50% |
| The local model works | 59.2 to 59.9 | 72.1 | 1 to 3 | 4 to 6% | 75 to 98% |
| The run is over | stops | | | 0.1% | 5 to 9% |

Memory was 125 to 130 MB, then 84 MB. Tokens as reported: Claude Code 24,843 in (18,074 of them cached) and 1,809 out, qwen3:8b 1,990 in and 202 out. Claude Code's own list price estimate is $0.094. That isn't a bill, and nothing is known about the subscription's share.

**qwen3:8b's approval is worth nothing.** The same hour it approved all six planted bugs in the known-bug test. In this run, Hive's check and the independent tests are what count.

### Idle, on copies of real records

| | Genesis | Shell | Swarm | Abundance | Observatory | Atlas | Laboratory |
| --- | --- | --- | --- | --- | --- | --- | --- |
| CPU, % of one core | 2.25 | 0.95 | 0.25 | 0.08 | 0.08 | 0.20 | 0.08 |
| Memory, MB | 140 | 57 | 68 | 55 | 46 | 48 | 32 |

### Real data and simulated data

- Observatory showed Claude 142,652 in and 8,641 out, local models 19,203 in and 872 out. A separate count of the stored records gives the same numbers.
- Atlas read this repository, and Laboratory showed the qwen3:8b test above.
- The app itself makes no invented data. Only the driven checks and the frame test do. Simulated runs are left out of Observatory and Abundance, and are marked in Swarm's list, in the `hive` command and now on the picture itself.
- Logos, agent colours and the winter look were checked in the M5 screenshots. Codex's blue and orange Claude are as chosen.
- Company logos were still used in this build. They have been replaced since: [NOTICES.md](NOTICES.md).

Screenshots are on the owner's Mac only, because they show private project names: `~/Library/Application Support/Hive Terminal Backups/validation-40c6300`.

### Do it again

Run in `hive-terminal`. Keep your hands off the keyboard for the second and fourth.

```bash
swift test
scripts/drive.sh /tmp/hive-drive
HIVE_APP="/tmp/hive-candidate/Hive Terminal.app" scripts/bundle.sh
HIVE_APP="/tmp/hive-candidate/Hive Terminal.app" SKIP_BUILD=1 scripts/genesis-perf.sh /tmp/hive-perf orb
swiftc -O scripts/window-frames.swift -o /tmp/window-frames
/tmp/window-frames PID 60 5
HIVE_HOME=/tmp/hive-lab .build/release/hive calibrate ollama:qwen3:8b
```

`HIVE_APP` builds a candidate without touching the installed app. For real agents, start `hive review` and the candidate with the same `HIVE_HOME`, then run `window-frames` with the app's process number.

Next work, not started: [ACTIVITY-PLAN.md](ACTIVITY-PLAN.md).

## Not done or not known

- What changed after cae4f8a, on the M5.
- Codex with OpenAI's models, and Codex with the `full` profile: possible from 26 December 2026, 2:53 PM Pacific.
- The cause of the one Genesis resize freeze.
- Whether collaborating is cheaper or better than one agent. No single-agent baseline exists.
- Swarm with Codex as one of the agents.
- Until this commit the command palette could keep showing old rows after typing, so Return could run something other than the highlighted row. Seen in a CI screenshot. The driven check read only the typed text, so it had passed.
- Secret masking knows common key formats and names. It can miss others, and it doesn't cover what an agent stores itself.
- The interface was compared with the concept illustrations from CI screenshots. The target Mac's Genesis and Shell screenshots never reached the development session.
- Hardware readings against macOS tools on the M5: not in the owner's message.
- GPU load has one source, the graphics driver's counter, so it can't be checked independently without `sudo powermetrics`.
- GitHub often has no Apple Silicon Mac free, and its Macs have a virtual GPU.

## Continue

1. Read the latest workflow run. Fix what the Apple Silicon jobs show and look at the `swarm-*` and `abundance-*` screenshots.
2. On the M5, on power, after the owner approves the commit: build, run the core tests and driven checks, run `scripts/genesis-perf.sh`, and replace the installed app.
3. After Codex's limit resets, run Claude Code with Codex, which is the II.1 milestone.
4. Several agents at once in Swarm: the owner chose this on 24 December 2026. Each agent works on its own part in its own worktree, and nothing is merged without approval. Finish the validation first, then show the owner a short design. Don't build before they approve it. Measure one agent on the same task too, or the result says nothing about efficiency.
5. Council and Collaborative Engineering wait for the owner's illustrations.
6. The four finished runs on the M5 wait for the owner's approval. Don't merge them.
