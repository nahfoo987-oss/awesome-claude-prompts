# Phase III-B: convergence

Written 25 December 2026 (UTC) from an audit of both branches, CI and the M5. This is the shared plan for every session that works on Hive.

## Branches

```
claude/elegant-gauss-xovy80   b7f86a7   Laboratory, Context Compiler, Abundance, app
        └── claude/admiring-brown-b1bdhy   the same history plus the Gemini API adapter
```

The Gemini branch starts at the tip of the other one, which has nothing of its own since. No conflict exists today, and bringing them together is a fast-forward. That stays true only while one branch moves at a time, so **new work starts from `claude/admiring-brown-b1bdhy`** until the owner approves joining them.

```
CollabStore, AgentAdapter, LineProcess        one record store, one adapter protocol
  ├── ReviewEngine ........ Swarm             Claude, Codex, Ollama, Gemini API
  ├── ConversationEngine .. hive chat         Gemini API            → chat tab (next)
  ├── StudyRunner ......... Laboratory        Claude, Ollama, Gemini API
  │     └── ContextCompiler, TaskSet, CheckRunner
  ├── EvidenceRouter (who did well) and CapabilityRouter (who can, and who pays)
  └── UsageLog ............ Observatory       all of the above
```

## Owners

One owner for each part. Others report problems and don't edit.

| Part | Owner | Files |
| --- | --- | --- |
| Laboratory, Context Compiler, Abundance, app shell, Swarm view | Genesis | `Laboratory/`, `Abundance/`, `HiveTerminal/` except chat |
| Providers, conversations, chat tab, connection settings | Gemini session | `Providers/`, `HiveCommand/Chat.swift`, new chat views |
| Shared contracts: `AgentAdapters`, `AgentEvents`, `Records`, `UsageLog` | Whoever needs the change, in a commit of its own that says so | `Collaboration/`, `UsageLog.swift` |
| Independent review of methods and task sets | Codex, read only | none |

## Overlaps and inconsistencies

| Found | Do |
| --- | --- |
| Two routers: one by results, one by ability and cost | Keep both, and call them in order: ability and cost first, then results |
| `hive compare` (`Experiment`, `Comparison`) and `hive study` both run paired comparisons | `hive study` is the one to extend. Keep `compare` for old records |
| `StudyTokens` added cache writes and uncached input together | Done: cache writes, every single request and repeated tool text are recorded. Old records still open |
| `CapabilityRouter` names `GeminiAdapter` to read the allowance | Move the allowance into the adapter protocol with the second metered provider |
| Study arms couldn't switch servers and skills separately | Done: `no-servers` and `no-skills` |
| The Mac's checkout and running app are at `40c6300`, 9 commits behind | Leave them until the owner approves an update |
| `agy` isn't on the Mac's PATH, but the Gemini app contains one | Look there when the Antigravity adapter is built. Not tested |

## What the 93% is made of

From the pilot's raw records (4 tasks, one attempt a side):

| | Ordinary | Optimized | Less |
| --- | --- | --- | --- |
| Input tokens | 2,654,134 | 187,409 | 93% |
| Input not read from cache | 328,643 | 35,713 | 89% |
| List price, estimated | $1.66 | $0.23 | 86% |
| Turns | 42 | 19 | 55% |
| Input for each turn | 63,194 | 9,864 | 84% |

- Input is turns times size. On a log scale about 70% of the drop is smaller turns and 30% is fewer turns.
- **Nothing here credits the Context Compiler.** The profile alone cut input by 96% on three other small tasks on the same Mac. Different tasks, so that isn't a comparison, but it leaves no gain to assign.
- The compiler found every relevant file in all four tasks. The project is too small to test it.
- The saving gets smaller as work grows: list price fell 86% here, 50% on a small project and 36% in Django. The last two ran where the default setup was much leaner.
- What the parts weigh at the start, by Claude Code's own estimate: servers 59k of 98k, built-in tools 23k, skills 10k, system prompt 3k.

## AB-01: which part helps?

**Hypotheses, each can fail.** H1: without servers, skills and extra tools, price for each solved task falls at least 30% on tasks from larger projects. H2: compiled context lowers it at least another 10%. H3: neither solves fewer tasks.

| Arm | Servers | Skills, plugins | Tools | Compiled context |
| --- | --- | --- | --- | --- |
| `full` | yes | yes | all | no |
| `full-context` (new) | yes | yes | all | yes |
| `claude` | no | no | six | no |
| `claude-context` | no | no | six | yes |
| `no-servers` (new) | no | yes | all | no |
| `no-skills` (new) | yes | no | all | no |

The first four form a square that separates the profile, the context and their interaction. The last two split the profile. Fewer tools with servers still connected isn't an arm: it raised the start to 824k. The system prompt can't be removed, so it's reported as a constant. History and cache are measured in every arm from the usage of each turn, not switched.

| Stage | Size | Estimated list price | Tokens, mostly cached | Goes on when |
| --- | --- | --- | --- | --- |
| 0. Starting size of each arm with `/context` | 6 readings | none, no model call | 0 | Each arm differs only where it should |
| 1. Pilot | 3 harder tasks × 4 arms = 12 | about $3 to $6 | 4 to 8 million | Records complete, at least one arm fails something |
| 2. Study | 25 tasks × 3 arms = 75, `full-context` only if stage 1 shows an interaction | about $20 to $35 | 25 to 45 million | The owner approves after stage 1 |
| 3. Split | 8 of those tasks × 2 arms = 16 | about $5 to $8 | 8 to 14 million | H1 holds |

Prices are guesses from earlier runs. They're API list prices and not what a plan counts. **25 pairs can show a 10% to 20% change in tokens, but only a difference of about 30 points in solved tasks.** So H3 can be disproved here, not proved.

**Tasks still to make:** 25 from at least five projects the compiler was never tuned on, at least three languages. About 10 bugs from a symptom, 6 features over several files, 4 compiler or test failures, 3 refactorings, 2 tasks that need documentation. Each needs one right and two wrong versions, and passes `hive study check`. Codex reviews the set before any run. The settings of the compiler are frozen first.

**Report for each arm:** solved, false acceptances, turns, input, cache reads and writes, output, seconds, list price, retries, and price for each solved task with failures included.

**State on 25 December 2026:** all arms exist. The first six tasks are in `studies/ab-01` as a draft. Codex hasn't reviewed them, so nothing may run on them yet. See [LABORATORY.md](LABORATORY.md).

### Starting sizes (stage 0)

Claude Code's own estimate from `/context` on the M5, 24 December 2026. No model was called.

| Arm | Tokens at the start | Source |
| --- | --- | --- |
| `full` | 98.4k | read |
| `no-skills` | about 88.6k | `full` less the 9.8k of skills. Claude Code gives no reading with this option, so the first request of the run has to confirm it |
| `no-servers` | 39.1k | read |
| `claude` | 7.2k | read |
| `full-context`, `claude-context` | the same plus up to 6k of compiled context | by design |
| `claude-agents` | not read | needs one free reading on the M5 |

Servers account for 59k of the 91k that the lean profile removes. That's a statement about size, not about results.

## The other experiments

None starts before AB-01 stage 1, and each begins with the smallest test that could end it.

| Part | First test | Drop it when |
| --- | --- | --- |
| File finding on unknown projects | Rerun swift-png with repeated messages left out, then three projects in other languages. No model | Under 10 points better than counting words |
| Context limit for each task | Replay saved runs: how much text was read twice? No model | Under 10% was repeated |
| Subagents | 6 tasks, alone or with one subagent, same total budget | No more tasks solved for the same tokens |
| Session renewal | 5 long tasks, stopped halfway: go on, or start fresh from `hive handoff` | More failures, or rebuilding costs more than it saves |
| Picking servers and skills for a task | 40 labelled task descriptions, no model | It misses a needed one in over 5% |
| Local models (AB-02, AB-03) | The four pilot tasks with fixed steps, on mains power | Under 20% solved |

### Results so far, no model used

| Test | Result | Decision |
| --- | --- | --- |
| File finding, swift-png again and four new projects in four languages | Better than counting words by 24 points (gin, Go), 12 (click, Python), 11 (swift-png), 8 (got, TypeScript) and 3 (fd, Rust), 40 commits each. Only in gin do the ranges nearly part | **Mixed.** Three of five pass the 10 points. It stays, but AB-01 has to show that it helps |
| Repeated reading | Six short saved sessions: nothing repeated. One session of 855 KB of tool text: 0.2% came back whole, 12.5% as single long lines | **Leaving out exact repeats isn't worth building.** The size of the first request and the number of requests matter more. Studies now record this, so real runs can overturn it |
| Picking servers and skills by name | 40 labelled tasks: 19 of 37 needed ones missed, one picked for nothing | **Dropped as a way to switch things off by itself.** People ask "am I free on Thursday", not "use Google Calendar". It stays a suggestion |

The labels in `studies/selection` were written by the same session that ran the test, before running it, and need a second reader.

### What each governor stands on

Nothing here decides for the owner yet. Each part has an instrument, and gets a policy only when its experiment supports one.

| Part | Already there | Added now | Next step |
| --- | --- | --- | --- |
| Context governor | `ContextBudget`, `ContextCompiler`, launch profiles | Size of the first and last request, cache writes, repeated tool text | AB-01 stage 1 |
| Subagent governor | The Engineering profile, which has no subagent tool | Arm `claude-agents`, and the share of input that subagents sent | Six tasks, `claude` against `claude-agents` |
| Session lifecycle | `AgentCheckpoint`, `hive handoff` | Arm `claude-renewed`: a new session from Hive's own handover once 40% of the budget is used | Five long tasks |
| Capability router | `CapabilityRouter`, `EvidenceRouter`, `TaskSelector` | `hive study select`, 40 labelled tasks | Let a small local model pick, on the same 40 tasks. Free, but needs the M5 on power |
| Local first | `cascade`, `local`, `local-loop` | Totals that stay right when parts are added up | The pilot's four tasks on local models |

A cached token costs less but still counts as context, so renewal has to win on solved tasks and on price, not on input alone.

## Checks still open

| Check | State |
| --- | --- |
| `paidExtraUsageStopsTheStudy` failed now and then | Explained: the budget stop is right. On Linux the test's own fake program was sometimes still held open and couldn't start. Fixed in the test |
| Gemini adapter | Linux and an Intel Mac pass, with the real Keychain. No real request |
| Newest commit on Apple Silicon | The commit before it passed, with 88 of 88 driven checks on macOS 26. The newest run was cancelled before those jobs ended |
| Driven checks on the M5 for Phase III | Not run. They take about 25 minutes of keyboard and mouse |
| Real local models in the fixed steps | Not run |
| Several agents at once, memory pressure under load | Not measured |
| Switching workspaces at 36 frames a second in one early run | Cause unproven |
| Codex as reviewer on a real task | Waits for its limit |

## Exposure check

Checked on 25 December 2026. Nothing was changed: not the visibility, not the history.

| Point | State | Recommendation |
| --- | --- | --- |
| Commit email | 9 commits carry the owner's personal address. It stays readable in the public history | In GitHub's email settings, switch on "Keep my email addresses private" and "Block command line pushes that expose my email", and use the noreply address in Git |
| Keys in the history | No real key found with common formats, on all branches | Switch on secret scanning and push protection. Whether they're on can't be read from a session |
| Dependency alerts | Off | Switch on. The app has one dependency |
| Build artifacts | 13, about 70 MB, kept 90 days. They hold the app and screenshots of made-up data | Keep them for 14 days |
| Build logs | Screenshots are printed as text into public logs | Fine while they show made-up data only. Never run the driven checks there on real records |
| Task sets | Right answers and hidden tests are public | Use sets once. Keep the final 25 private until their study is done |
| Raw records and sessions | Only on the owner's Mac, with checksums | Keep them out of Git |


A search of the whole history of all branches for common key formats found only made-up examples in tests. This folder contains no home folder names, computer names or private project names. Pilot records hold setup details, so they stay on the Mac.
