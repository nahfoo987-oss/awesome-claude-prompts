# Project Abundance: what fills an agent's context before it starts

Measured on the owner's M5 on 2026-12-24 with Claude Code 2.1.352 and codex-cli 0.180.0-alpha.5.1. Everything ran on throwaway copies. No tool, skill or plugin was switched off permanently: each profile is only a set of command-line options.

## Main results

1. **The 264,923-token figure doesn't apply to hosted Codex.** Codex sends every connected app's tool definitions in full when it doesn't recognise the model, as with a local one. When it is given its usual hosted model it loads them on demand. Its first request was then 16,257 tokens, and 8,539 with Hive's reviewer options.
2. **Claude Code's own estimate is 98.4k tokens by default and 5.0k with Hive's implementer profile**, for an empty conversation in the same folder.
3. **The small profile lost no correctness on three small tasks.** Both setups passed 20 of 20 hidden tests. The profile's list price was 94% lower.
4. **Limiting tools alone can backfire.** `--tools` with five file tools but MCP servers still connected raised Claude Code's estimate to 823.7k, more than its context holds, because on-demand loading was no longer available. Hive's profile avoids this with `--strict-mcp-config`.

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

This isn't a fair test of review yet: three of the four changes had no known defect to find. A test with six known bugs that pass the visible tests is written, but it stopped before its first case because the Mac's battery was at 4%.

## Not covered

- Gemini and Antigravity: neither program is installed on this Mac.
- Conversation history and file retrieval on their own. The totals above include both.
- Larger tasks, repeats of the correctness runs, or tasks that need the tools a profile removes.
- The default setup always ran first, so cache effects between runs aren't separated. It could also run the tests itself, which explains some of its extra turns.
- Local inference: a local model gets only the text Hive sends. Reviews took 1,322 to 4,321 input tokens a turn by Ollama's count.

## Next

1. Finish the known-bug test for local reviewers, with power connected.
2. Repeat the correctness runs with larger tasks and a changed order.
3. Offer the profiles in Hive as named choices at launch, with the default untouched.
