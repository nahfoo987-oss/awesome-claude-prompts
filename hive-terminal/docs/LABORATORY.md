# Laboratory

`hive study` runs the same tasks with different ways of working and lets hidden tests decide.

```bash
hive study check studies/pilot-1
hive study run studies/pilot-1 --arms claude,local --name "Pilot"
hive study list
hive study show ID
```

`run` shows the plan and its limits first and asks before it uses anything.

## How a study stays honest

- **The tests are tested first.** Each task has a right version and at least two wrong ones. If a hidden test misses one, the study doesn't start.
- **Hidden tests stay hidden.** They're copied in after the agent has finished, over whatever it left there.
- **Pairs run back to back**, in random order. The seed is saved.
- **Every attempt is kept** in an append-only file, also failed ones. A changed task set or setup can't be mixed into an old study.
- **Limits and failed launches aren't the agent's mistakes.** They're listed, but left out of the shares.
- **Unknown stays unknown.** A missing token count is never counted as zero.
- **Failed attempts cost too.** Tokens per solved task include the attempts that didn't solve it.
- **Pretended agents are marked as simulated** wherever they appear.

An attempt that the visible test accepts and the hidden one rejects is a *false acceptance*. That's the number to watch in a cascade.

## Making a task set

```
my-set/
  set.json                 {"id": "my-set", "version": 1, "about": "…"}
  projects/NAME/           the project, or pinned.json with {"url", "commit"} and --copy NAME=FOLDER
  tasks/ID/task.json       id, kind, project, prompt, check, hidden, protected, relevant
  tasks/ID/start/          files that set up the starting point
  tasks/ID/hidden/         files for the hidden test
  tasks/ID/correct/NAME/   versions that are right
  tasks/ID/faulty/NAME/    versions that are wrong, two or more
```

## Measured so far

On Linux, without any model:

| Check | Result |
| --- | --- |
| Hidden tests on 19 known versions of four tasks | All judged correctly |
| Wrong versions the visible tests let through | 10 of 11 |
| Harness on pretended agents: correct, idle, false claims, emptied tests, faulty, too slow, at a limit | All recorded for what they are |
| File finder on 26 commits of this repository, in 2% of its text | 63% of changed files (50 to 76). A plain word count finds 49% |

The file finder was tuned on those same commits, so 63% is too good. With the settings frozen, on public projects it had never seen, 40 commits each:

| Project | Changed files found | Plain word count |
| --- | --- | --- |
| SwiftTerm | 74% (66 to 82) | 54% (46 to 62) |
| swift-argument-parser | 57% (45 to 69) | 24% (15 to 35) |
| swift-png, first try | 22% (12 to 34) | 12% (4 to 21) |
| swift-png, without repeated messages | 23% (12 to 34) | 12% (4 to 22) |
| gin (Go) | 87% (77 to 95) | 63% (50 to 76) |
| click (Python) | 78% (69 to 87) | 66% (56 to 77) |
| got (TypeScript) | 71% (61 to 81) | 63% (52 to 74) |
| fd (Rust) | 88% (79 to 96) | 85% (74 to 94) |

Most commit messages in swift-png are just "[autosync]", which says nothing about any file. Messages used three times or more are now left out, and that hardly changed the result. The project has 6 million tokens of text, so two thirds of the changed files aren't even outlined. **The finder is always at least as good as counting words, but its lead goes from 3 to 33 points and is small in projects with few files.**

## Pilot 1: eight real runs on the M5

Commit `66bad52`, Claude Code 2.1.352 with Sonnet 5.5, 24 December 2026 local time. *Ordinary* is the owner's full setup. *Optimized* is the Engineering profile with compiled context.

| Task | Setup | Correct | Input tokens (cached) | Output | List price, estimated | Seconds | Tool calls |
| --- | --- | --- | --- | --- | --- | --- | --- |
| bracket-limit | ordinary | yes | 649,441 (554,570) | 2,204 | $0.457 | 28.7 | 10 |
| | optimized | yes | 49,082 (41,559) | 995 | $0.044 | 10.0 | 4 |
| holiday-after-weekend | ordinary | yes | 649,979 (570,498) | 2,218 | $0.397 | 27.1 | 9 |
| | optimized | yes | 24,769 (17,263) | 858 | $0.040 | 7.3 | 2 |
| latest-event | ordinary | yes | 817,933 (739,880) | 4,195 | $0.428 | 33.3 | 10 |
| | optimized | yes | 58,973 (47,824) | 2,991 | $0.079 | 21.2 | 5 |
| split-discount | ordinary | yes | 536,781 (460,543) | 2,939 | $0.380 | 30.3 | 7 |
| | optimized | yes | 54,585 (45,050) | 1,914 | $0.062 | 13.6 | 4 |
| **Total** | ordinary | 4 of 4 | 2,654,134 | 11,556 | $1.66 | 119 | 36 |
| | optimized | 4 of 4 | 187,409 | 6,758 | $0.23 | 52 | 15 |

No false acceptance, no failed attempt and no harness retry. Memory pressure stayed normal and swap didn't grow. CPU and GPU figures cover the whole Mac, which was in use, so they say little about the runs.

**What it doesn't show:**

- **Which part helped.** The profile and the compiled context changed together, so **the 93% isn't a result of the Context Compiler**. On three other small tasks the profile alone cut input by 96%.
- **Anything about correctness.** Both sides solved everything, so the tasks are too easy to tell them apart.
- **A general saving.** It's four small tasks, and the ordinary setup has an unusually large number of tools.
- **Subscription savings.** Tokens and list price are known. How the plan counts them isn't.

**What went wrong:** the study's own ceiling of 2,000,000 tokens was too low and stopped it after five attempts. The other three ran as two more studies, so the pair for latest-event didn't run back to back. The ceiling now grows with the size of the study. A study also stops if Claude Code reports paid extra usage.

## AB-01, the first six tasks: a draft

In `studies/ab-01`. Real projects in three languages, each pinned to a commit and not copied. The bugs and features are made up, so no published fix gives the answer away.

| Task | Project | Kind | Files to change | Right and wrong versions |
| --- | --- | --- | --- | --- |
| `c-list-index` | cJSON, C | Bug from a symptom. It's in the published code | 1 | 3, 3 |
| `c-all-or-nothing` | cJSON, C | Feature | 2 | 2, 4 |
| `js-zero-retries` | commander, JavaScript | Bug from a symptom | 1 | 2, 3 |
| `js-any-case-choices` | commander, JavaScript | Feature | 4 | 1, 4 |
| `py-styled-names` | click, Python | Failing test, two causes | 1 | 1, 4 |
| `py-byte-sizes` | click, Python | Feature | 2 | 1, 4 |

`hive study check` judges all 32 versions correctly. The visible tests let 20 of the 22 wrong ones through, so the hidden tests are needed. It needs `cc`, `python3`, `node` 22 and copies of the three projects:

```
hive study check studies/ab-01 --copy click=DIR --copy commander=DIR --copy cjson=DIR
```

**The compiler on these tasks, without a model:** it shows 9 of the 11 files that have to change. It misses `formatting.py` in `py-styled-names` and `__init__.py` in `py-byte-sizes`. At first it showed none of the three C files, because it knew no definitions in C. That was added. The two Python misses are left as they are: tuning on these tasks would make the study worthless.

**For the reviewer:**

1. Does each prompt say everything that its hidden test asks for?
2. Is there a right solution that a hidden test would refuse, or a wrong one that it would accept?
3. `js-zero-retries` leaves `false` out, because commander stores a switched off option that way. Is that clear enough?
4. Is any task solved by looking up the project's own history?
5. Three of six are features. The full 25 should have about 10 bugs, 6 features, 4 failing tests, 3 refactorings and 2 that need documentation.

## Prepared studies

Only the pilot has run. Each needs its own approval, because it uses quota or hours of the Mac.

| Study | Question | Arms | Size | Stop or revise when |
| --- | --- | --- | --- | --- |
| Pilot | Do the instruments work on real agents? | full, claude-context | 4 tasks | Done, see above |
| AB-01 | Does compiled context save input without losing correctness? | full, claude, claude-context, to separate the profile from the context | 25 paired tasks from larger projects | It solves fewer tasks, or saves under 10% |
| AB-02 | What can a local model do, and do fixed steps beat an open loop? | local, local-loop | 25 routine tasks | Under 20% solved |
| AB-03 | Does local first cost less per solved task? | claude, cascade | The tasks of AB-02 | More false acceptances, or no saving once failed tries are counted |
| AB-04 | Can a local model extract fields reliably? | constrained output, plain prompt, simple rules | 50 labelled examples | Simple rules do as well |
| AB-05 | Does each program report starts, limits and refusals truthfully? | codex, gemini, antigravity | Scripted cases | A failure looks like success |
| AB-06 | Can another agent continue after an interruption? | with and without a handover | 20 interruptions | No gain over the repository alone |

AB-04 to AB-06 still need their task sets, and the harness can't run Codex or Antigravity as arms yet. A `gemini` arm exists (Gemini API in the same fixed steps as a local model) but has only run against a stand-in.

**What 25 tasks can show:** only large differences, around 30 points. Seeing 20 points takes about 75 tasks. No false acceptance in 25 attempts still allows a true rate of about 11%.
