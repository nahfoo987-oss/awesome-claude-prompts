# Handover

25 December 2026. For any agent that continues. Read this, then [PHASE3B.md](PHASE3B.md). The rest only when needed.

## Where the work is

| | Branch | Commit |
| --- | --- | --- |
| **Start here** | `claude/admiring-brown-b1bdhy` | its tip |
| Genesis, fully contained in it | `claude/elegant-gauss-xovy80` | `b7f86a7` |
| Last version run on the M5 | detached worktree | `66bad52` |
| Installed on the M5 | the owner's checkout, 9 commits behind Genesis | `40c6300` |

Joining the two branches is a fast-forward and needs the owner's approval. Until then one session writes at a time.

**Not confirmed:** the Genesis session was marked as having unpushed work. Its last recorded commit is the pushed `b7f86a7`, but only the owner can open that session and ask. If something turns up there, it goes to its own branch first.

## Finished

- Gemini API as one adapter for Swarm, Laboratory, Abundance, `hive chat` and the Chat workspace. Tested with a stand-in, never with a real key.
- Study arms: `full`, `full-context`, `no-servers`, `no-skills`, `claude`, `claude-context`, `claude-agents`, `claude-renewed`, `local`, `local-loop`, `cascade`, `gemini`. The new ones have run only in tests, not on a real agent.
- Records of cache writes, single requests, subagents' share and repeated tool text.
- `studies/ab-01`: six tasks. `studies/selection`: 40 labelled task descriptions.

## Open

1. Codex reviews `studies/ab-01`. Questions for it are in [LABORATORY.md](LABORATORY.md).
2. A first real Gemini request: the owner connects a key in Chat and approves a small number of tokens.
3. On the M5, on power, with the owner's approval: core tests and driven checks of the tip, then the pilot's four tasks on local models.
4. AB-01 stage 1, 12 paid attempts, only after 1 and with approval.
5. 19 more tasks. Keep them private until their study is over.

## Don't

- Credit the 93% to the Context Compiler. The profile changed at the same time.
- Tune the compiler on `studies/ab-01`.
- Merge the four finished runs on the M5, or touch the one that needs attention, without the owner.
- Limit Claude Code's tools while servers stay connected: it raised the start to 824k tokens.
- Call token savings subscription savings.

## Facts that cost time to find

- An older app sets the whole layout aside if `workspace.json` names a workspace it doesn't know. `StateStore` therefore saves Chat in a separate field. Do the same for new workspaces.
- `--disable-slash-commands` gives no `/context` reading.
- `hive study locate` takes about eight minutes on swift-png, which has 6 million tokens of text. Use a release build.
- In tests on Linux, a program written and started at once can fail with "Text file busy". Copy it with `cp` first.
- Run light and heavy tests one after the other. Together they break tests with time limits.

## Private records

Raw records of the experiments are on the owner's Mac under Application Support, in "Hive Lab Archive": 2,346 files from the temporary folder and 6 saved sessions, each with a checksum list that was verified against the source. The originals weren't changed. Don't copy them here.
