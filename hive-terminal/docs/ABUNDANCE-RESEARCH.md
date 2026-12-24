# Project Abundance: what to reuse before building more

Researched 2026-12-24. Nothing here is built yet. Licences marked ✓ were read in the project's own licence file or package record. Claims from papers are theirs and weren't reproduced.

## Recommendation

| Capability | Start from | Write ourselves | First experiment, and what would stop it |
| --- | --- | --- | --- |
| Context Compiler | [Aider's repository map](https://github.com/Aider-AI/aider) (Apache 2.0 ✓) as the design, run as a separate tool | The choice of what a task needs, with a list of what was left out | The three large-repository tasks with and without a map of 1,000 to 4,000 tokens. Drop it if tokens for each pass don't fall. |
| Task-specific skill routing | What Hive has: word overlap between the task and names, shown before launch | Matching on the skill's full text, not only its name | 30 tasks with the right skill written down first. Keep word matching unless something beats it clearly. |
| Model capability registry | [models.dev](https://github.com/anomalyco/models.dev) (MIT ✓), or [LiteLLM's price file](https://github.com/BerriAI/litellm) (MIT outside `enterprise/` ✓) as a cross-check | A second table, kept apart: what each model did on this Mac | None needed. Facts and prices come from the file, ability only from our own runs. |
| Reusable independent verification | Hive's `verify` phase. [Hypothesis](https://pypi.org/project/hypothesis/) (MPL 2.0 ✓) and [mutmut](https://pypi.org/project/mutmut/) (BSD 3-clause ✓) as optional tools of the project under test | Keeping the tests of an approved run, and checking that a test really fails on a planted fault | Known faults again, on the large repository |
| Usage forecasting | Claude Code's [status line fields](https://code.claude.com/docs/en/statusline) and Codex's `account/rateLimits/read` | A straight line through real readings, with its range | Predict, then compare with the next real reading. Show nothing until the error is known. |
| Adaptive model escalation | The idea of [FrugalGPT](https://arxiv.org/html/2406.18665v3)-style cascades: try, check, then move up | The rule: a failed independent test moves the task up, never a model's opinion of itself | Small model first on all seven tasks. Drop it if failures cost more than they save. |
| Legitimate compute discovery | Ollama on this Mac. [exo](https://github.com/exo-explore/exo) (Apache 2.0 ✓) only if there is a second machine | A list of what is installed and signed in, and what the provider documents | None. It reports, and never signs up for anything. |

## What we found

**Context Compiler.** Packing a repository isn't the answer for a large one. [Repomix](https://www.npmjs.com/package/repomix) 1.19.0 (MIT ✓) with compression turned Django's 883 source files into 601,562 tokens. An agent that searched for itself fixed a planted bug in the same code with 77,176 input tokens for the whole session, all turns counted. A ranked map is the more promising form. [LLMLingua](https://github.com/microsoft/LLMLingua) (MIT ✓, last release April 2024) shortens prose by dropping words, and [work on code](https://arxiv.org/html/2510.00446v1) reports that such methods ignore its structure. [SWE-Pruner](https://arxiv.org/pdf/2601.16746) targets coding agents. Its licence wasn't found.

**Skill routing.** [SkillRouter](https://arxiv.org/abs/2603.22455) reports that hiding a skill's body and leaving only its name and description lowers the hit rate by 31 to 44 points. Hive matches names today, so this is the first thing to test. [SkillRet](https://arxiv.org/pdf/2605.05726) is a public benchmark. Another [comparison](https://arxiv.org/pdf/2608.06196) reports a negative result where others were positive.

**Registry.** Both files list prices, limits and features. Neither says how well a model works. LiteLLM's has 7,774 entries. Prices there are list prices and never a bill or a subscription share.

**Verification.** [One study](https://www.alphaxiv.org/abs/2607.06636.md) finds that giving the test writer the specification matters more than having more tests. [Another](https://arxiv.org/pdf/2610.28667) warns that code and tests from one reading of a task can agree and both be wrong. That matches our design, where the test writer sees the task and the original files but not the change. Our evidence is 12 of 12 faulty versions caught, on six small bugs. Generated tests are [often invalid](https://arxiv.org/abs/2602.10522), so each has to be run before it counts.

**Forecasting.** Claude Code's status line documents `used_percentage` and `resets_at` for a five-hour and a seven-day window, for subscribers, after the first answer of a session. Codex 0.180.0's own schema gives `usedPercent`, `resetsAt` and `windowDurationMins`. Both are reliable readings. [ccusage](https://www.npmjs.com/package/ccusage) (MIT ✓) projects from tokens in session files, which Hive doesn't read, and a [request in Claude Code's tracker](https://github.com/anthropics/claude-code/issues/20636) notes that its windows may not match the provider's percentage. So: forecast a percentage from percentages, never from tokens or prices.

**Escalation.** [RouteLLM](https://github.com/lm-sys/RouteLLM) (Apache 2.0 ✓, last release July 2024) picks a model in advance from chat preferences, not from coding results. A later [benchmark](https://web3.arxiv.org/pdf/2601.07206) reports smaller gains from routing than assumed. A cascade that is moved up by a real test fits what Hive already has.

**Compute.** Allowed: programs already installed, plans already paid for, and free tiers used within their published terms by the owner's own account. Not allowed: extra accounts, shared keys, resold access or anything that hides who is asking. Free tiers change often, and [one comparison](https://openrouter.ai/blog/tutorials/free-llm-apis-compared/) says to check current limits first. Some providers may train on what is sent there, so private code stays off them unless the owner agrees.

## Local models

Reviewing was too hard for them. Simple jobs are a better fit, but not all of them: see [CONTEXT-OVERHEAD.md](CONTEXT-OVERHEAD.md#local-models-on-simple-jobs).

## Order

1. Finish measuring the present build on the M5.
2. Usage readings on screen, because the data already exists.
3. The repository map experiment.
4. Skill matching on full text.
5. Escalation on a failed test.
