# Plan: agent activity, Swarm modes and Shell

Asked for on 24 December 2026. **Not started.** The owner wants the current version validated on the M5 first. Project Abundance and independence from any one provider stay the main goals.

## Order

| Step | What | Done when |
| --- | --- | --- |
| 0 | Validate commit 40c6300 on the M5: tests, driven checks, Swarm frames while agents work | Results are in the checkpoint |
| 1 | Activity core: one state model fed by real events, stored with the existing records | Tested against recorded provider events |
| 2 | Activity in Swarm, Genesis and Shell: label, elapsed time, current operation, a motion for each state | Measured on the M5 for frames and idle cost |
| 3 | Conversations: Discussion mode, with mentions, direct and group messages, and a token budget | A real talk between two agents with no repository change |
| 4 | Three views of any conversation: space, time, evidence. Panels that collapse and resize. | Selecting a message lights its real path in every view |
| 5 | Research and Council modes on the same records | Each has a measured benefit, or it isn't kept |
| 6 | Shell: explorers for projects, sessions and agents, instruments that follow the active agent, looks for each provider | Terminal checks and input latency are unchanged |
| 7 | Idle time, stalls and repeated work in Abundance and Observatory | Figures come from stored activity only |

## Where a state comes from

A state is shown only when something observable supports it. Otherwise a running agent is "Processing".

| State | Evidence |
| --- | --- |
| Offline | Program not found, or its process has ended |
| Idle | Process alive, last turn finished |
| Processing | A turn has begun and nothing more specific is known |
| Reading context | A read or search tool started |
| Writing code | An edit or write tool started |
| Executing tools | Any other tool started |
| Communicating | A stored message is being delivered or answered |
| Verifying | Hive's check, the independent tests or a review turn is running |
| Waiting for another agent | The conversation says whose turn it is, and it isn't this agent's |
| Waiting for approval | The provider's permission event, or a run that needs the owner's decision |
| Completed, interrupted, usage limited | The provider's own end, stop or limit event |

No hidden reasoning, no percentages. "Thinking" isn't claimed, because a program that is waiting for its provider looks the same from outside.

| Agent | In Hive's own runs | In a terminal you type in |
| --- | --- | --- |
| Claude Code | Event stream, already read by `ClaudeReader` | Documented hooks, passed for that session only |
| Codex | Event stream, already read by `CodexReader` | Documented hooks, but Codex skips new ones until you trust them with `/hooks`. Hive won't use the flag that bypasses this. Until then: Processing or Idle. |
| Gemini | None yet | To be checked. Until then: Processing or Idle. |
| Ollama | Hive makes the request itself | Process state only |

A hook runs with your permissions, so it only writes the event name, tool name, file name and time into Hive's private folder. It never answers a permission question, and private panes get none.

## Reuse, not rebuild

- `CollabStore`, `CollabEvent` and `Participant` are the one communication infrastructure. A conversation is another kind of record in it, without a worktree, check or rounds.
- The owner's existing hosted room service already has rooms, mentions and reply limits. It stays the possible remote transport. Its rules are followed, not copied into a second service.
- The terminal header's symbol, tab symbols, agent colours and seasons exist since 40c6300.

## Rules for conversations

- An agent speaks when it is addressed, mentioned or invited. Otherwise it stays silent and costs nothing.
- Each conversation has a token budget. At the limit it stops and asks.
- Messages from agents are untrusted text. They can't start a tool, a transfer or a repository change.
