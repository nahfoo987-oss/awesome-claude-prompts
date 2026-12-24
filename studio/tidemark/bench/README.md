# Harness check, 24 December 2026

Three short Luau tasks, run through Relay's runner in its sandbox. The worker never saw the specs in `hidden/`. No reviewer was used.
`seed/` is the starting code. Limit: 900 seconds and $1 a task.

| Worker | Solved | Seconds | Estimated cost each |
|---|---|---|---|
| Claude Code, sonnet | 6 of 6 | 7 to 11 | $0.028 to $0.051 |
| Claude Code, haiku | 6 of 6 | 8 to 18 | $0.002 to $0.004 |
| Hermes, local Qwen3 4B | 0 of 1 | hit the 900 s limit | $0 |

- The Hermes run (`merge`) failed the hidden spec twice and then ran out of time, on four processor cores with no graphics card. Test suites shared the machine for part of it.
- The other five Hermes runs were not completed: they were stopped, not failed by the model.
- The models differ, so this doesn't compare one harness with another. The tasks are too easy to separate sonnet from haiku.

To check an answer, put it in `<any folder>/merge.luau` here and run `LUAU=/path/to/luau python3 check.py merge`.

## Tasks

`{f}` is the worker's own folder.

### merge

Write {f}/merge.luau, a strict Luau module that returns a table with one function:
merge(a: {[string]: number}, b: {[string]: number}, max: number) -> (merged, left)
It returns a new bag holding a plus as much of b as fits, with at most `max` of each item, and a second new bag with what did not fit (only items with something left). If `a` already holds more than max of an item, keep it and add nothing. Counts in b that are zero, negative, fractional or NaN are ignored. Never change the inputs.

### wash

seed/wash.luau has several bugs. Write the corrected module to {f}/wash.luau with the same function, apply(players, water) -> number. Everyone standing at or below the water line loses all they carry; the return value is the number of individual items lost (sum of counts). Players stay in the list. Banked items are never changed, and carried must never be the same table as banked. Do not edit the seed file.

### clock

Write {f}/clock.luau, a strict Luau module returning a table with parse(text: any) -> number?
It reads durations such as "90s", "1m30s", "2m", "1h", "1h2m3s" into seconds. Units are h, m, s, in that order, each at most once, whole numbers only, with no spaces or signs. When a larger unit is present, the smaller ones must be below 60. Return nil for anything else, including an empty string, a plain number without a unit, or a value that is not text.
