# Tidemark production workspace

> **Moved.** Tidemark now lives in its own private repository. This copy is frozen; don't work from it.

What Relay Studio needs to run Tidemark: the production documents agents read, the department list, and skill notes.
Ebb Run (`../../ebb-run`) is the first slice.

| File | Holds | Who may change it |
|---|---|---|
| `DESIGN_BIBLE.md` | What the game is and what this slice includes | Owner |
| `ART_BIBLE.md` | Look, colours, limits | Owner, after an art direction proposal |
| `ARCHITECTURE.md` | How the code is laid out and why | Owner, after an engineering proposal |
| `INTERFACE_CONTRACTS.md` | The functions other departments may rely on | Owner, both sides agreeing |
| `QUALITY_STANDARDS.md` | What "done" means and how it is checked | Owner |
| `DECISIONS.md` | What was decided, when, what it replaced | Owner |
| `AGENTS.md` | Rules for every agent | Owner |
| `TASKS.md` | Planned order of work. Live status is in Relay, never here | Owner |
| `ASSET_REGISTRY.md` | Every asset, its source and licence | Executive production |
| `production.json` | The 16 departments, their files, instructions and limits | Owner |

The full game design document is private. This repository is public, so it is added in Relay when
the production is created and shown to agents read-only; it is never committed here. Start-up steps are in Relay's
`docs/production-studio.md`.
