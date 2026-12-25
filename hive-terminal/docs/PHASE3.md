# Phase III: audit, decisions and plan

Goal: the most verified useful work per token, dollar and hour. Written on 25 December 2026. Results go into [LABORATORY.md](LABORATORY.md) and [CHECKPOINT.md](CHECKPOINT.md), offers and prices into [RESOURCES.md](RESOURCES.md).

## What the audit found

| Area | State | What it means |
| --- | --- | --- |
| Hive on the M5 | `cae4f8a` was validated: 124 core tests, 84 driven checks. `66bad52` compiles there and passes 159 core tests, without driven checks | Run the driven checks when the Mac is free |
| Mac CI | The runs for `08a5c71` and `66bad52` never started. GitHub had no free Mac and gave up after 15 minutes | The app needs a compile on a Mac before anything else |
| Earlier comparison | One task, 6 of 6 correct on both sides, 54% less input with a lean profile | Promising, but one task proves nothing in general |
| Collaboration | One real run took two agents, a verifier and a reviewer, 53 seconds and about $0.09 at list price | No single-agent baseline, so no claim about efficiency |
| Local reviewer | Caught 0 of 6 known bugs | Its approval counts for nothing. Local models get jobs that a test can judge |
| Benchmarks | `hive compare` handled one task at a time, with a visible score only | Extended into task sets with hidden tests |
| Finding files | Atlas already read imports | Reused for the Context Compiler |

## Decisions

| Decision | Why | Alternatives | What would change it |
| --- | --- | --- | --- |
| Hidden tests decide, never a model | On the pilot set the visible tests let 10 of 11 wrong versions through. The local reviewer missed all six known bugs | A model as judge, a vote | A judge that passes calibration on enough known-wrong work |
| Every task set is checked with right and wrong versions before a study starts | A blind test would make every number meaningless | Trust the tests | Nothing |
| Files are found by words, names and imports, without embeddings | Runs anywhere, always gives the same answer, costs no memory next to a local model | Embeddings, a language server | Embeddings finding at least 10 points more on the same unseen projects |
| Local models work in fixed steps: context, one edit, test, at most three tries | Published work favours fixed steps for weaker models. The open loop is built too, so this can be tested | An open loop with tools | The open loop solving more tasks in AB-02 |
| The cascade escalates when the visible test fails | The only signal we have that isn't a model's opinion | The model's own confidence | False acceptances above the frontier-only arm |
| Gemini CLI and Antigravity are two agents | Different programs, sign-ins and terms. They can still share one allowance, and the registry says so | One entry with two programs | Google merging them again |
| Hive drives neither the Gemini CLI nor Antigravity by itself yet. Gemini itself goes through its [API](GEMINI.md) | Not tested on a real machine. `agy` ends with exit code 0 even when a tool was refused, so a naive adapter would report false success | Build it from the documentation | One supervised run with both programs installed |
| Skills are suggested, never switched on | Matching by words makes mistakes | Automatic selection | A labelled test with few wrong suggestions |

## Order of work

1. **Baseline.** Compile and validate the candidate on the M5.
2. **Harness.** `hive study check` on that Mac, then the file finder on a project it wasn't tuned on.
3. **Pilot.** Four tasks, to test the instruments and not to rank anything.
4. **Local speed.** One model at a time, with memory pressure and swap recorded.
5. **Studies** AB-01 to AB-06, each only after its cost is approved.
6. **Product.** Activity states, lasting chat tabs, several agents in Swarm. These don't depend on the studies, but come after the candidate is validated.

Steps 1 to 4 need the Mac. Steps 5 and 6 can run side by side.

## State of each part

| Part | State |
| --- | --- |
| Provider registry, `hive agents --details` | Built and tested. The app doesn't show it yet |
| Laboratory harness | Built. Eight real runs recorded correctly in the pilot |
| Context Compiler, `hive pack` | Built. Beats a plain word count on three unseen projects, but finds only 22% on one of them |
| Skill suggestions, `hive skills` | Built. Quality not measured |
| Local fixed steps, open loop, cascade | Built and tested with scripted models. No real model yet |
| Continuity, `hive handoff` | Saves goal, repository state, done, open, test results and why it stopped. Recovery rate not measured |
| MLX and llama.cpp | Not installed, not compared |
| Chat tabs, activity states, images | Not started in this phase |

## Weak points we know of

- 50% less input, 30% local work, 95% recovery and twice the work per budget are targets. None is shown yet.
- The Context Compiler reads symbols with patterns, not a real parser. It can miss unusual code.
- The pilot project is small. Whole files often fit, so it can't show what the Context Compiler is worth.
- Models may have seen public repositories in training. Private or new tasks are better evidence.
