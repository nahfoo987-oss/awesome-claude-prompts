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

The file finder was tuned on those same commits: it found 40% before. So 63% is too good, and only a project it has never seen can tell the real number.

## Prepared studies

None has run. Each needs its own approval, because it uses quota or hours of the Mac.

| Study | Question | Arms | Size | Stop or revise when |
| --- | --- | --- | --- | --- |
| Pilot | Do the instruments work on real agents? | claude, local, cascade | 4 tasks | Any attempt is recorded wrongly |
| AB-01 | Does compiled context save input without losing correctness? | claude, claude-context | 25 paired tasks from larger projects | It solves fewer tasks, or saves under 10% |
| AB-02 | What can a local model do, and do fixed steps beat an open loop? | local, local-loop | 25 routine tasks | Under 20% solved |
| AB-03 | Does local first cost less per solved task? | claude, cascade | The tasks of AB-02 | More false acceptances, or no saving once failed tries are counted |
| AB-04 | Can a local model extract fields reliably? | constrained output, plain prompt, simple rules | 50 labelled examples | Simple rules do as well |
| AB-05 | Does each program report starts, limits and refusals truthfully? | codex, gemini, antigravity | Scripted cases | A failure looks like success |
| AB-06 | Can another agent continue after an interruption? | with and without a handover | 20 interruptions | No gain over the repository alone |

AB-04 to AB-06 still need their task sets, and the harness can't run Codex, Gemini or Antigravity as arms yet.

**What 25 tasks can show:** only large differences, around 30 points. Seeing 20 points takes about 75 tasks. No false acceptance in 25 attempts still allows a true rate of about 11%.
