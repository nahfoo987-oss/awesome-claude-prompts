# Hive Terminal

A native macOS terminal for working with coding agents. Two workspaces exist today:

- **Genesis**: pick a project, see which agents and local models are installed, launch one, or run a command.
- **Shell**: real terminal sessions in tabs and split panes, with project files, Git state and live instruments.

Swarm, Observatory, Laboratory, Canvas, Atlas, Compute and Inspector appear in the rail but are switched off until they're built.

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
| ⌘Y | Session history |
| ⌘T, ⌘W, ⇧⌘W | New shell, close pane, close tab |
| ⌘D, ⇧⌘D | Split right, split down |
| ⌥⌘ arrows | Move between panes |
| ⌘1 to ⌘9 | Go to a tab |
| ⌃⌘1, ⌃⌘2, ⌃⌘3 | New Claude Code, Codex, Gemini CLI session |
| ⌥⌘1, ⌥⌘2 | Genesis, Shell |
| ⌘B, ⌘I | Show files, show instruments |
| ⌘F, ⇧⌘K | Find, clear scrollback |

## How it behaves

- Agents run as plain commands (`claude`, `codex`, `gemini`, `ollama run <model>`) through your login shell. Hive adds no approval, sandbox or model flags.
- After a restart, shells resume in their old folders with their old text. Agents wait for you to press Return, because starting one can use your quota.
- Closing a pane sends a hang-up, then a terminate, then a kill signal. Programs you detached on purpose are left alone.
- Every number on screen is measured. A value the system won't give is shown as `n/a`. GPU load comes from a driver figure Apple doesn't document.
- Monitoring stops while the window is hidden.
- Everything is stored in `~/Library/Application Support/Hive Terminal`, readable only by you. That includes the last 2,000 lines of each pane, so secrets printed in a terminal are saved there until the pane is closed. Hive sends nothing over the network except to Ollama on this Mac.

## Tests

```bash
swift test
```

The workflow in `.github/workflows/hive-terminal.yml` also drives the real app on a Mac with key and scroll events, launches the real agent programs, restarts the app, and measures the release build. See [docs/CHECKPOINT.md](docs/CHECKPOINT.md) for results and next steps.

## Credits

[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT) provides terminal emulation. The typeface is a subset of Iosevka Charon Mono (SIL Open Font License, included beside the fonts).
