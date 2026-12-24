# Project Abundance: what fills an agent's context before it starts

Measured on the owner's M5 on 2026-12-24 with Claude Code 2.1.352 and codex-cli 0.180.0-alpha.5.1. Everything ran on throwaway copies. No tool, skill or plugin was switched off permanently: each profile is only a set of command-line options.

## Main results

1. **The 264,923-token figure doesn't apply to hosted Codex.** Codex sends every connected app's tool definitions in full when it doesn't recognise the model, as with a local one. When it is given its usual hosted model it loads them on demand. Its first request was then 16,257 tokens, and 8,539 with Hive's reviewer options.
2. **Claude Code's own estimate is 98.4k tokens by default and 5.0k with Hive's implementer profile**, for an empty conversation in the same folder.
3. **The small profile lost no correctness on ten tasks, three of them in a large repository.** List price was 94% lower on three tiny tasks on the M5, 50% lower on four more varied ones in a leaner setup and 36% lower in the large repository.
4. **Limiting tools alone can backfire.** `--tools` with five file tools but MCP servers still connected raised Claude Code's estimate to 823.7k, more than its context holds, because on-demand loading was no longer available. Hive's profile avoids this with `--strict-mcp-config`.
5. **Tests written from the task alone stopped every known bug, as did Claude Code as reviewer. Small local reviewers didn't.**

## Claude Code

`claude -p "/context"` makes no model call and cost nothing. The numbers are Claude Code's estimates, not billed tokens. Three repeats of each gave identical totals.

| Setup | Total | System prompt | Built-in tools | MCP tools | MCP instructions | Skills | Messages |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Default | 98.4k | 3.1k | 23.0k | 29.7k | 8.6k | 9.8k | 23.8k |
| No MCP servers | 39.1k | 3.1k | 23.0k | 0 | 0 | 9.8k | 2.9k |
| No user settings or plugins | 28.6k | 3.2k | 21.0k | 0 | 0 | 2.9k | 1.6k |
| Safe mode | 29.7k | 2.2k | 23.0k | 0 | 0 | 3.0k | 1.5k |
| Five file tools, MCP left on | **823.7k** | 2.6k | 3.2k | 807.6k | 8.6k | 0 | 1.3k |
| With a 4 KB `CLAUDE.md` | 99.6k | 3.1k | 23.0k | 29.7k | 8.6k | 9.8k | 23.8k |
| Hive implementer | 5.0k | 1.8k | 3.2k | 0 | 0 | 0 | 0.01k |
| Hive reviewer | 1.8k | 1.8k | 0 | 0 | 0 | 0 | 0.01k |

What each part adds:

- MCP servers: 59.3k, 60% of the default. About 21k of that is in "messages", the text Claude Code injects automatically. Another 777.8k of tool definitions stay unloaded until needed.
- Skills: 9.8k. Built-in tools: 23.0k. System prompt: 3.1k. A 4 KB instruction file: 1.3k, listed as memory files.
- Not measured: skills switched off alone (`/context` returned nothing with `--disable-slash-commands`).

## Codex

A small server on the same Mac took the place of the provider and recorded the first request. Nothing reached OpenAI, so this used no quota. Text was counted with the `o200k_base` tokenizer and discarded. Three repeats of each were identical. A real hosted request may differ, and OpenAI's own count may too.

| Setup | Usual hosted model | Local model name |
| --- | --- | --- |
| Default | 16,257 | 303,896 |
| Apps off | 15,483 | 39,588 |
| Plugins off | 12,451 | 300,055 |
| Apps and plugins off | 11,677 | 35,782 |
| User configuration ignored | 11,770 | not run |
| With a 4 KB `AGENTS.md` | 17,253 | not run |
| Coding profile | 9,391 | not run |
| Hive reviewer | 8,539 | 6,636 |

| Part of the default request | Usual hosted model | Local model name |
| --- | --- | --- |
| Connected apps' tools | loaded on demand | 264,308 |
| One personal MCP server's tools | loaded on demand | 24,932 |
| Other tools | 6,705 | 6,241 |
| Instructions from Codex | 4,042 | 4,365 |
| Skills list | 3,864 | 3,864 |
| List of tools available on demand | 938 | none |
| Roles, permissions, environment | 649 | 179 |
| Repository instructions block | 52 | none |

The earlier 1,624 was Ollama's count for a different option set and isn't directly comparable with 6,636.

## Does the small profile still do the work?

Same model (Claude Sonnet through the `sonnet` alias), three tasks, one run each, spending capped at $1 a run. The hidden tests weren't in the folder. Tokens are what Claude Code reported for the whole run.

| Task | Setup | Turns | Written to cache | Read from cache | Uncached | Output | List price | Time | Hidden tests |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| allocate | default | 7 | 104,192 | 409,266 | 10 | 2,341 | $0.481 | 19.3 s | 7/7 |
| allocate | profile | 5 | 3,498 | 23,325 | 8 | 917 | $0.026 | 7.2 s | 7/7 |
| evaluate | default | 10 | 78,094 | 751,476 | 16 | 5,259 | $0.440 | 40.0 s | 6/6 |
| evaluate | profile | 5 | 3,281 | 24,319 | 8 | 1,992 | $0.036 | 14.7 s | 6/6 |
| percentile | default | 7 | 76,582 | 648,065 | 14 | 2,291 | $0.394 | 20.8 s | 7/7 |
| percentile | profile | 3 | 1,789 | 17,350 | 6 | 576 | $0.015 | 5.5 s | 7/7 |
| **Total** | default | 24 | 258,868 | 1,808,807 | 40 | 9,891 | **$1.315** | 80.1 s | **20/20** |
| **Total** | profile | 13 | 8,568 | 64,994 | 22 | 3,485 | **$0.076** | 27.4 s | **20/20** |

List price is Claude Code's figure at API rates. A subscription isn't charged that amount.

Almost all input was cached. Every turn reads the whole context again, so a large start is paid for again and again.

## One agent, or one agent and a reviewer?

Hive's real runs hold both answers: the implementer's version before review, and the result after it.

| Task | Implementer alone | Time | Local reviewer | Extra time | What the review changed |
| --- | --- | --- | --- | --- | --- |
| allocate | 7/7 hidden | 15 s | qwen3:8b approved | 20 s | nothing |
| evaluate | 6/6 hidden | 24 s | qwen3:8b approved | 24 s | nothing |
| percentile | 7/7 hidden | 12 s | qwen3:8b approved | 9 s | nothing |
| duration | failed the independent check, passed after one correction | 39 s | qwen2.5-coder:7b approved | 31 s | nothing |

**The independent check caused the only correction. The local reviewers caused none.** The last review also contains a false statement: it says units may come "in any order", while the version it approved rejects that. So an approval from a small local model isn't evidence of correctness.

## Which check finds a known bug?

Six versions with a planted bug that still pass the visible tests, and three correct versions, from the three small tasks above. Each reviewer saw the task, the change and the visible test result.

| Check | Bugs stopped | Stopped for the right reason | Faulty versions approved | No answer | Correct versions stopped | Cost for each version |
| --- | --- | --- | --- | --- | --- | --- |
| Visible tests only (one agent on its own) | 0 of 6, by design | - | 6 | 0 | 0 of 3 | none |
| Tests another agent wrote from the task alone, two repeats | 12 of 12 | 12 | 0 | 0 | 0 of 6 | $0.013 to $0.035 and 6 to 14 s for a test file, then nothing for later versions |
| Claude Code as reviewer | 6 of 6 | 6 | 0 | 0 | 0 of 3 | about 4,600 tokens in, 900 out, $0.023, 7.6 s |
| qwen3:8b | 4 of 6 | 1 | 1 | 1 | 1 of 3 | 2 to 42 s, local |
| qwen2.5:7b | 6 of 6 | 1 | 0 | 0 | 1 of 3 | 19 to 44 s, local |
| qwen2.5-coder:7b | 1 of 6 | 1 | 4 | 1 | 0 of 3 | 9 to 38 s, local |
| deepseek-r1:8b | not finished | - | - | 2 of 2 tried | - | over 170 s, stopped when the Mac went onto battery |

What follows from this:

- **Tests written from the task did as well as a strong reviewer, and their cost doesn't repeat for each version.** They also leave something that can be run again. So `hive review` now runs them before approval, and a reviewer is optional.
- **The small local models aren't usable as a gate.** qwen2.5:7b looks perfect until the reasons are read: it rejects nearly everything, mostly with false statements. That is why Hive's reviewer records count a stop for the wrong reason separately.
- Nine cases, plain bugs, written by the same author as the harness. A strong reviewer may earn its cost on faults that tests can't express, such as design or security. This doesn't show it.

`hive calibrate` repeats this for any reviewer, and `hive reviewers` shows the records it leaves.

## Harder and more varied tasks

Four tasks on one small ledger project with house rules in `CLAUDE.md`, run with `hive compare` in a Linux container with 11 plugins and 71 skills but no MCP servers, where the default starts at 27k tokens. Same model for both sides, two attempts each, the order swapped on the second. Hidden tests decide. Averages for an attempt:

| Task | Setup | Passed | Input tokens | Output | Time | List price | Tokens for each pass |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Easy: off-by-one and bad input | default | 2 of 2 | 136,482 | 1,577 | 11 s | $0.116 | 138,059 |
| | Engineering | 2 of 2 | 28,523 | 1,143 | 8 s | $0.033 | 29,667 |
| Feature under house rules, several files | default | 2 of 2 | 328,914 | 6,805 | 41 s | $0.233 | 335,719 |
| | Engineering | 2 of 2 | 79,212 | 8,494 | 46 s | $0.143 | 87,706 |
| Find a bug from its symptom | default | 2 of 2 | 253,785 | 3,503 | 24 s | $0.161 | 257,288 |
| | Engineering | 2 of 2 | 73,140 | 3,178 | 21 s | $0.071 | 76,318 |
| Algorithm with an exact optimum and a time limit | default | 2 of 2 | 236,049 | 8,827 | 49 s | $0.226 | 244,877 |
| | Engineering | 2 of 2 | 50,556 | 7,496 | 42 s | $0.123 | 58,052 |

- Correctness: no difference seen, 8 of 8 on both sides. Two attempts a side can't show a small one. All four tasks were within this model's reach, so they don't show where the lean side would break.
- The saving shrinks as real work grows: input tokens fell 76% over all four tasks, but list price only 50%, because most input is cached and cheap. By task the price fell 72, 39, 56 and 46%. **The 94% from the first three tasks doesn't carry over.** That Mac had far more connected, and the tasks were tiny.
- The lean side isn't always faster. It took 5 s longer on the feature.
- The first attempt at the hard task was thrown away: the hidden test added amounts at 28 digits and rejected exact answers. The table has the runs with the corrected test.

## A large repository

Three tasks in Django 5.2: 6,869 files and 488,009 lines of Python, with two bugs planted for this test and one feature to add. Claude Code 2.1.358 with Sonnet, in the same container, two attempts a side, the order swapped on the second. Hidden tests decide. Each was seen to fail on the starting copy and pass on a correct one before any run. Averages for an attempt:

| Task | Setup | Passed | Input tokens | Of these, not cached | Output | Time | List price |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Bug from its symptom: large deletions fail | default | 2 of 2 | 424,425 | 34,875 | 4,783 | 32 s | $0.226 |
| | Engineering | 2 of 2 | 202,517 | 19,551 | 5,039 | 37 s | $0.147 |
| Bug from its symptom: cache drops the wrong entries | default | 2 of 2 | 275,992 | 28,618 | 3,080 | 24 s | $0.170 |
| | Engineering | 2 of 2 | 77,176 | 9,665 | 2,991 | 23 s | $0.075 |
| Feature in six files, with documentation and tests | default | 2 of 2 | 461,114 | 48,579 | 10,474 | 58 s | $0.340 |
| | Engineering | 2 of 2 | 249,785 | 29,263 | 10,723 | 67 s | $0.246 |

- 6 of 6 on both sides. Input fell 54% over the three tasks and list price 36%. By task the price fell 35, 56 and 28%.
- **The saving shrinks again as the work grows**, from 50% on the small project to 36% here. The profile removes a fixed amount from every turn. It does nothing about what the agent reads.
- Engineering was no faster. On two tasks it took 5 and 9 s longer.
- Django is public, so the model probably knows it. A private repository of this size could go differently.
- This was the container's default of 27k, not the M5's 98.4k.
- The saved records count 86 and 51 changed files for Engineering on the feature, against 6 by default. A repeated run showed the same 6 real changes, and the rest were Python's compiled files. They are no longer counted.

## Local models on simple jobs

Run on the M5 with Ollama 0.40.25: 27 small jobs, at most 4 minutes a model, 40 s an answer, fixed output format, thinking off, temperature 0. Code marks every answer against facts written down beforehand. **The Mac was on battery, so times may be better on power.**

| Model | Extraction, fields right | Classification | One-line documentation | Shortening, facts kept | All 27 jobs |
| --- | --- | --- | --- | --- | --- |
| qwen3:8b | 25 of 28 | 11 of 14 | 4 of 4 | 25 of 26 | 53 s |
| qwen3:4b | 26 of 28 | 11 of 14 | 3 of 4 | 25 of 26 | 29 s |
| qwen2.5:7b | 25 of 28 | 11 of 14 | 4 of 4 | 23 of 26 | 43 s |
| qwen2.5-coder:7b | 25 of 28 | 11 of 14 | 3 of 4 | 20 of 26 | 57 s |
| gemma3:4b | 26 of 28 | 8 of 14 | 4 of 4 | 15 of 26, one without an answer | 50 s |
| phi4-mini | 23 of 28 | 3 of 14 | 3 of 4 | 24 of 26 | 25 s |
| No model: first 40% of the text | | | | 6 of 26 | |

- **Shortening text is where they help.** qwen3:4b kept 25 of 26 facts at about 3 s a text, and was as good as the model twice its size. The texts had about 120 words, so long logs are untested.
- **Extraction isn't safe unchecked.** qwen3:8b and phi4-mini gave an invoice's subtotal as its total. Every value has to be checked against the source, and plain code is better where the format is fixed.
- **Classification is weak.** The usual mistake was calling everything a bug. Some of these labels can be argued about.
- One extraction question didn't say whether a test's name includes its class. Five models included it and were marked wrong.
- Four documentation jobs and three texts are too few to rank models by.
- None of this makes them reviewers. That result stands: 1 to 6 of 6 known bugs, mostly for the wrong reason.
- **deepseek-r1:8b is too slow here.** It took 21 to 40 s for each extraction, three of the first six gave no answer, and its four minutes ran out after eight jobs, with 11 of 28 fields right. As a reviewer it had already passed 170 s on both cases tried, so its remaining seven weren't run.


## Profiles

All of them are options for one launch. No global setting is written, and the next normal launch is unchanged.

| Claude Code on the M5 | Starting context |
| --- | --- |
| Full Intelligence (default) | 98.4k |
| Engineering | 7.2k |
| Research | 6.5k |
| Minimal | 5.8k |
| Engineering with skills picked | 12.6k |
| Research with one server picked | 6.1k |

Codex 0.180.0 with two test servers, first request recorded on a local server without contacting OpenAI, counted with `o200k_base`: 10,940 by default and 10,710 to 10,750 with each profile. The profiles do remove servers and keep a picked one, but a bare Codex has little to remove. On the owner's Mac, with its real plugins, the measured drop was 16,257 to 9,391.

## Three numbers that aren't the same

| | What it is | Where from |
| --- | --- | --- |
| Tokens | What was sent and returned | The provider, for each turn |
| Estimated API price | Those tokens at list price | Claude Code's own estimate. Codex gives none. |
| Subscription usage | Share of a limit that is used up | Only a percentage from Claude Code, at times. In these runs it named the five-hour window but gave no percentage. |

**No subscription saving is claimed.** Providers don't publish how cached tokens count towards a limit, and other sessions draw on the same one.

## Not covered

- Gemini and Antigravity: neither program is installed on this Mac.
- Conversation history and file retrieval on their own. The totals above include both.
- Large private repositories, long sessions, and tasks that need the tools a profile removes.
- In the first three tasks the default always ran first, so cache effects aren't separated there. It could also run the tests itself, which explains some of its extra turns.
- Local inference: a local model gets only the text Hive sends. Reviews took 1,322 to 4,321 input tokens a turn by Ollama's count.

## Next

1. On the M5, on power: repeat tasks there, where the default is 98.4k and not 27k.
2. A map of the repository, to cut what the agent reads. See [ABUNDANCE-RESEARCH.md](ABUNDANCE-RESEARCH.md).
3. Codex, after its limit resets.
