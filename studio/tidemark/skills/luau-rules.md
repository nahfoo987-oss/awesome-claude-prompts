# Rule modules in Luau

- `--!strict` at the top. Types exported. No `game`, no yields: time, random and stores come in as arguments.
- Requires in shared modules use paths (`require("./Items")`) so plain `luau` can run the specs.
- All or nothing: check everything, then change everything. No yield between check and change.
- Never trust the client: wrong types, unknown ids, zero, negative, fractional, huge and repeated requests all have a defined answer.
- Specs are `ebb-run/tests/<name>.spec.luau`: plain `assert`s and a last line `print("<name> ok")`. Write the failing case first.
- Old saves must still load. New fields need a default.
- Prefer a small module that does one thing to a framework.
