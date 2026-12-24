# Phase II plan: Agent Integration, Observatory, Project Abundance

Status: plan only. The target Mac passed validation on commit dd36740. Work starts once Genesis frame pacing is confirmed there (see [CHECKPOINT.md](CHECKPOINT.md)).

## Priorities, in the owner's order

1. Agent lifecycle and session tracking (step 1).
2. Usage-limit detection through documented provider interfaces (step 1).
3. Durable task checkpoints that any provider can read (step 1).
4. Handoffs between Claude, Codex, Gemini and local models, each approved by the user (step 3).
5. Token and context profiling where reliable data exists (steps 1 and 3).
6. Observatory, designed from the owner's own scientific references. Options are shown before it is built (step 2).
7. Connection to the owner's existing local task and knowledge services (step 3). Tokens go in the Keychain.
8. A repeatable productivity baseline: accepted changes, tokens, elapsed time and verification results (Measures of success).

The core tests and driven checks run after each one.

Goal: get more finished work out of each token, each hour and each watt, and never lose the thread when a limit is hit. A feature that can't show it helped with a measured before and after doesn't stay.

## Order of work

### 1. Agent Integration: know the state of every session

| Piece | How | Done when |
| --- | --- | --- |
| Claude usage | Hive launches Claude Code with a session-only status line command that forwards the documented JSON to Hive over a private socket. The user's own settings file isn't touched. An existing status line keeps working. | Context and limit percentages match what Claude Code shows. Missing fields read "unknown". |
| Waiting for you | Terminal bell, notification escape codes and exit status only. No guessing from screen text. | A tab is marked within a second when its agent asks for attention. |
| Codex and Gemini | Find out which usage figures each documents. Until then their state stays "unknown". | Each figure shown links to the page that documents it. |
| Checkpoints | "Save checkpoint" on an agent tab records objective, done, remaining, branch and changed files with `CheckpointFiles`. | After quitting Hive, a different agent can be started from the checkpoint. |

Open question to settle first: whether a session-only status line can be combined with one the user already has. If it can't, ask before changing anything.

### 2. Observatory: see what happened

A local timeline built from Hive's own records: sessions, durations, exits, output activity, usage reports and hardware samples.

- Views: timeline by project, usage against limits over time, and machine load while agents ran.
- Storage: append-only files under Hive's data folder, with a size cap and one button to clear them.
- Prompts and replies are never stored here.
- Done when: seven days of records open in under 200 ms and add less than 0.5% of one core while idle.

### 3. Project Abundance: spend less for the same result

| Piece | Exists in `HiveCore` | Still needed |
| --- | --- | --- |
| Compute discovery, model benchmark | `LocalCompute`, `OllamaClient.benchmark` | Compute screen, runs started only by the user, results kept per model and Mac |
| Provider availability | `LocalProviderMonitor` | Live usage from step 1 |
| Routing | `LocalFirstRouter` | A suggestion with its reason, accepted or changed by the user. Never automatic at first. |
| Task queue | `FileTaskQueue`, storage only | A runner with pause and cancel that stops at limits and under memory pressure. Connect to an existing local task service where there is one. |
| Context budget | `BudgetContextOptimizer` | A preview of what is kept and dropped before anything is sent |
| Handoff | `CheckpointFiles` | On reaching a limit: save, then offer another installed agent or a local model |

## Measures of success

Record a two-week baseline before switching on routing or context trimming.

1. Time from reaching a limit to work continuing.
2. Tokens per accepted change, from provider-reported counts only.
3. Share of tasks finished on local models without being redone.
4. Sessions restarted from a checkpoint without repeating discovery.

## Limits

- Documented integrations only. No scraping of private session files and no ways round usage limits.
- Nothing paid, downloaded or sent to a provider without the user's action.
- Unknown stays unknown. No estimates presented as readings.
- AXIOM stays out of scope.
