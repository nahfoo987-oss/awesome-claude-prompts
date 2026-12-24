# Waiting for the owner

> **Moved.** Tidemark now lives in its own private repository. This copy is frozen; don't work from it.

Four finished pieces from the first studio run, 23 December 2026. Each passed its checks and an independent AI review. **None is merged into Ebb Run, and none has been opened in Roblox Studio.**

| Piece | Read first |
|---|---|
| Net Loft, a modular Saltmere building | `architecture/review.md` |
| Wrackwheel, a creature concept | `creatures/review.md` |
| Ebb pack, a tested inventory | `gameplay/review.md` |
| Session lock for the quick-rejoin loss (D-006) | `infrastructure/review.md` |

The pictures are Blender concept renders.

To accept a piece, run this from the repository root, then the specs:

```bash
git apply studio/tidemark/pending/architecture/change.patch
```

```bash
python3 ebb-run/tools/test.py /path/to/luau
```

All four apply together to this branch. With all four, 10 specs pass. `record.json` holds the runs, costs and recent events.

After accepting one, delete its folder here. After the session lock, also update the "known gap" notes in `ebb-run/STUDIO_CHECK.md`, `ARCHITECTURE.md` and `INTERFACE_CONTRACTS.md`, and test a two-server rejoin in Studio.
