# Hive Terminal

A native macOS terminal for working with coding agents. Seven workspaces exist today:

- **Genesis**: pick a project, see which agents and local models are installed, launch one, or run a command.
- **Shell**: real terminal sessions in tabs and split panes, with project files, Git state and live instruments.
- **Abundance**: see what fills an agent's context before it starts, open a session with only what the task needs, and see which reviewers have earned trust. See [docs/CONTEXT-OVERHEAD.md](docs/CONTEXT-OVERHEAD.md).
- **Studies** (command line only): run the same tasks with different agents or settings, scored by hidden tests. See [docs/LABORATORY.md](docs/LABORATORY.md) and the plan in [docs/PHASE3.md](docs/PHASE3.md).
- **Swarm**: give one agent a task, have it checked by tests another agent wrote and by an optional reviewer, and read their conversation, the diff and the test result. See [docs/COLLABORATION.md](docs/COLLABORATION.md).
- **Observatory**: one day as a clock, with the output tokens each agent reported. It covers what Hive started: review runs, reviewer tests and profile trials. It has no estimates.
- **Atlas**: the open project as a map. One point is one file, and lines show which folders import from which. Open a session in a folder, or take the folder to Abundance as a task.
- **Laboratory**: how each reviewer did on code whose right answer is known, version by version.

**Gemini** can be used through its API as a chat, a Swarm reviewer or test author, and a study arm. For now this is command line only (`hive gemini`, `hive chat`): [docs/GEMINI.md](docs/GEMINI.md).

Canvas, Compute and Inspector appear in the rail but are switched off until they're built.

The **Season** menu follows the calendar (winter runs from 1 December to 6 January), or you pick a season or switch it off. A season changes the ambient light, what particles look like, the terminal's cursor and selection, and the picture behind Genesis. Each has its own switch. Text, status and agent colours stay the same: Claude orange, Codex blue, Gemini purple, Ollama white, Antigravity green. The small symbols on the agents are Hive's own, not company logos: [docs/NOTICES.md](docs/NOTICES.md) says why.

## Build and run

You need macOS 15 or later and Xcode 26 (Swift 6.2).

```bash
scripts/bundle.sh
```

```bash
open "dist/Hive Terminal.app"
```

The app is signed for the Mac that built it, so build it on the Mac where you'll use it.

## Shortcuts

| Keys | Action |
| --- | --- |
| ⌘K | Command palette |
| ⌘P, ⌘O | Switch project, open a folder |
| ⇧⌘N | New private shell |
| ⌘Y | Session history |
| ⌘T, ⌘W, ⇧⌘W | New shell, close pane, close tab |
| ⌘D, ⇧⌘D | Split right, split down |
| ⌥⌘ arrows | Move between panes |
| ⌘1 to ⌘9 | Go to a tab |
| ⌃⌘1, ⌃⌘2, ⌃⌘3, ⌃⌘4 | New Claude Code, Codex, Gemini, Antigravity session |
| ⌃⌥⌘1, ⌃⌥⌘2 | The same with the lean Engineering profile, suggested for coding |
| ⌥⌘1 to ⌥⌘7 | Genesis, Shell, Swarm, Abundance, Observatory, Atlas, Laboratory |
| ⌘B, ⌘I | Show files, show instruments |
| ⌘F, ⇧⌘K | Find, clear scrollback |

## How it behaves

- Agents run as plain commands (`claude`, `codex`, `gemini`, `agy`, `ollama run <model>`) through your login shell. Gemini CLI and Antigravity CLI (`agy`) are separate agents: personal Google accounts have only worked with `agy` since 18 June 2026, and Gemini CLI needs an API key or a company licence. Hive adds no approval, sandbox or model flags. A lean profile, if you pick one, adds options that leave out tools, servers and skills for that session only.
- After a restart, shells resume in their old folders with their old text. Agents wait for you to press Return, because starting one can use your quota.
- Closing a pane sends a hang-up, then a terminate, then a kill signal. Programs you detached on purpose are left alone.
- Every number on screen is measured. A value the system won't give is shown as `n/a`. GPU load comes from a driver figure Apple doesn't document.
- Monitoring stops while the window is hidden.
- Everything is stored in `~/Library/Application Support/Hive Terminal`, readable only by you. That includes the last 2,000 lines of each pane, so secrets printed in a terminal are saved there until the pane is closed. Hive itself talks only to Ollama on this Mac, and to Google's Gemini API once you connect a key and approve tokens for it ([docs/GEMINI.md](docs/GEMINI.md)). Agents you start, in a pane or in a review run, send what they read to their own providers.

## Instruments

The panel beside the terminal has four modules: agent matrix, system, output and core load. Click a title to collapse it, right-click it to move or hide it, or use the slider button. The arrangement is saved.

## Privacy

Hive saves scrollback and session history on this Mac only, so they survive a restart. The Privacy menu controls it:

- Turn off saving scrollback, session history or both.
- Keep saved data for 1, 7, 30 or 90 days, or until you erase it. The default is 30 days.
- Hide secrets in saved scrollback, on by default. It recognises common key formats and names, so treat it as a safety net and use a private shell for sensitive work.
- Erase everything saved. Agent runs that are still open are kept.

**New Private Shell** (⇧⌘N) opens a pane that leaves no scrollback, history or layout on disk. Your shell still keeps its own command history.

## Check it on your Mac

```bash
scripts/validate.sh
```

It takes about 25 minutes, installs nothing and uses a throwaway data folder. It compares CPU, memory and swap readings with macOS tools (GPU has only one source, so it can't be checked independently), looks for each agent, compares Genesis frame pacing with the old and new dial, drives the app with real key events, and measures CPU, memory and the Metal renderer. It opens windows and types, so leave the keyboard alone. Agents are started but sent no prompt. The report goes to `validation/report.txt`. For agents and hardware readings only, add `quick`.

## Tests

```bash
swift test
```

The workflow in `.github/workflows/hive-terminal.yml` also drives the real app on a Mac with key and scroll events, launches the real agent programs, restarts the app, and measures the release build. The collaboration checks there use stand-in agents and say so. See [docs/CHECKPOINT.md](docs/CHECKPOINT.md) for results and next steps.

## Credits

[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT) provides terminal emulation. The typeface is a subset of Iosevka Charon Mono (SIL Open Font License, included beside the fonts).
