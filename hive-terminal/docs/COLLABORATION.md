# Agent collaboration (Phase II.1)

How two agents work on one task in Hive Terminal: what is stored, what each agent may do, and what each number means. The code is in `Sources/HiveCore/Collaboration`.

## What it does

One agent implements a change. A second one writes tests from the task alone, without seeing the change, and Hive runs them together with your own check. A reviewer is optional. You decide what happens to the result. This is Review mode. Pair, Council, Swarm and Continuity aren't built.

```
you ─ task ─▶ implementer ─ report ─▶ reviewer ─ findings ─▶ implementer ─ …
                   │                      ▲
                   ▼                      │ request, diff, files, check output
             separate worktree ─▶ Hive snapshots it and runs the check
```

## Architecture

| Part | File | Job |
| --- | --- | --- |
| Records and store | `Records.swift` | Participants, messages, evidence, run state. Plain files, events only appended. |
| Provider events | `AgentEvents.swift` | Turns each provider's documented stream into one vocabulary |
| Adapters | `AgentAdapters.swift` | Starts a provider with the fewest permissions its role needs |
| Process runner | `LineProcess.swift` | Own process group, time limit, output cap, cancel |
| Worktree and check | `IsolatedWork.swift` | Git worktree, snapshots, sandboxed check |
| Engine | `ReviewEngine.swift` | The loop, delivery, permissions, limits, recovery |

The app (Swarm workspace) and the `hive` command are two views of the same records.

An interactive agent in a terminal pane is not a controllable agent. Hive types nothing into panes and reads nothing out of them for this.

## Protocol

Every message is one line in `collaboration/<run>/events.jsonl`: `seq`, `id`, `at`, `kind`, `from`, `to`, `text`, `replyTo`, `evidence`, `facts`.

| Kind | From, to |
| --- | --- |
| `task` | You to implementer |
| `report` | Implementer to reviewer: summary, and an answer to each finding |
| `reviewRequest` | Hive to reviewer: diff, changed files, check output |
| `review` | Reviewer to implementer: verdict and findings |
| `note` | You or Hive to an agent, or an agent's question to you |

Rules:

1. A message is stored before it is delivered, so a crash or a limit loses nothing.
2. Delivery happens at the start of the recipient's next turn. `delivered` is stored when its program reports that it started, `answered` when it gave a valid reply. Failed turns leave messages waiting.
3. Agents never receive the whole history. A resumed implementer gets only new messages. A reviewer starts fresh and gets the task, the current diff and files, the check, and its own last review.
4. A reviewer can ask for up to six more project files once per round.
5. Findings carry a file and line. Hive checks that the place exists and says so when it doesn't.
6. Messages between anyone other than you, Hive and the run's two agents are refused and logged.

A run ends its loop when the check passed, the independent tests passed **and** any reviewer approved, all on the same version (`readyForApproval`), or when a person is needed (`needsAttention`): no check, check failing, rounds used up, nothing changed, or the reviewer objecting again to an unchanged version. Agreement alone never counts as correct.

## Provider capabilities

Checked with real calls on the target Mac on 24 December 2026, except where noted.

| | Claude Code 2.1.352 | Codex CLI 0.180.0 alpha | Local model through Ollama | Antigravity or Gemini CLI |
| --- | --- | --- | --- | --- |
| Interface | `claude -p`, stream-json | `codex exec --json` | `/api/chat` on this Mac | Not installed there, no adapter |
| Role in Hive | Implementer, reviewer | Reviewer | Reviewer | None yet |
| Tokens | Reported | Reported | Reported | Unknown |
| Limit usage | Percent and reset time | Only an error text once reached | No limit | Unknown |
| Cost | Its own list-price estimate | Not reported | None | Unknown |
| Session continues | Yes | Possible, not used | No | Unknown |
| Structured reply | Yes | Yes | Yes | Unknown |

- The Gemini API is a separate adapter that needs no program: reviewer and test author, metered. It was written from Google's API description and hasn't made a real call yet. See [GEMINI.md](GEMINI.md).
- Codex has no structured code for a usage limit. Hive recognises the wording of `turn.failed`, which can change.
- With its default features on, Codex sent 264,923 tokens for one tiny request to a local model. With the features a reviewer doesn't need switched off, the same request took 1,624. Both are Ollama's counts. That saving applies to local models only: with its hosted model Codex loads tools on demand. See [CONTEXT-OVERHEAD.md](CONTEXT-OVERHEAD.md).

## Security and permissions

| Risk | Rule |
| --- | --- |
| Implementer reaches beyond the task | File tools only, confined to the worktree. No shell, no web, no MCP servers, no user or project settings. |
| Independent tests are bent to fit the change | Their author gets the task and the original files, never the change. They are written once and run on the original too, to show what they prove. |
| Reviewer reads private files | No tools at all. Codex's read-only sandbox can still read any file you can, so its shell is off. |
| Your uncommitted work | Never touched and never included. The run starts from the last commit, in a separate worktree. |
| Agent-written code runs during the check | On macOS it runs under `sandbox-exec`: no network, writes only in a throwaway copy, common credential folders unreadable, no tokens from your environment. If the sandbox is missing, the check doesn't run. |
| Agent rewrites the tests | Files you mark as protected always come from the original version, and changes to them are reported. |
| Agent plants Git settings or links | Hive names the Git folder itself, turns off hooks, monitors and external diff tools, and reads files from Git objects, not from disk. |
| Instructions hidden in code or messages | Everything from another agent or a file is wrapped in randomly named tags and described as material, not orders. No agent message can trigger a commit, a merge or a wider permission: only your action does. |
| Merging | Hive never merges. Accepting makes one commit on `hive/<run>`. |
| Secrets | Stored messages and evidence pass through the same masking as scrollback. Files are readable only by you. |

What this doesn't do:

- The implementer's provider sees whatever it reads in the worktree. The reviewer's provider sees the diff and changed files.
- `sandbox-exec` is marked deprecated by Apple, though macOS still ships it. It limits damage but isn't a virtual machine: other files your account can read stay readable by the check.
- Masking knows common formats only.
- A check that needs the network, a local server, or its own sandbox (`swift test` without `--disable-sandbox`) will fail.

Closed runs follow the retention setting in the Privacy menu. Open runs are kept, because their worktrees may hold work that isn't committed.

## What the numbers mean

| Reading | Source |
| --- | --- |
| Tokens in, cached, out | The provider's own report for each turn. In includes cached tokens for every provider. |
| List price | Claude Code's estimate for the session, split into turns. Not a bill. |
| Limit | The last percentage Claude Code reported |
| Seconds | Measured by Hive around the whole program, including its start |
| Check | Exit code, measured time and whether the sandbox was on. A run that finds no tests fails, whatever its exit code. |
| Anything not reported | Shown as `n/a` |

To compare one agent with two, use the same starting commit, task text and check, plus acceptance tests that neither agent sees. Record correct or not, tokens, seconds, rounds and whether you accepted. First results are in [CONTEXT-OVERHEAD.md](CONTEXT-OVERHEAD.md): independent tests and a strong reviewer both caught all six known bugs, and small local reviewers didn't.

## Command line

After `scripts/bundle.sh` the command is inside the app:

```bash
"dist/Hive Terminal.app/Contents/Helpers/hive" agents
```

```bash
"dist/Hive Terminal.app/Contents/Helpers/hive" review --project ~/path/to/repo --task "What to change" --check "python3 -m unittest discover -s tests" --protect tests --reviewer codex
```

`--reviewer auto` is the default: Hive picks from the records, or nobody. `--verifier none` switches the independent tests off.

`hive show <run> --full` prints the conversation with the diff. `hive continue <run> --reviewer ollama:<model>` hands the review to a local model, for example when the first reviewer hit a limit.

## Tests

`CollaborationTests.swift` runs the whole loop with stand-in agents that speak the recorded formats. They cover rounds, failing checks, tampered tests, limits and handover, file requests, disagreement, cancelling, rejecting, planted Git settings and damaged records. They prove Hive's side only. Runs with stand-ins are marked as simulated wherever they appear.
