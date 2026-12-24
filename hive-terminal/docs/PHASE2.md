# Phase II plan: Collaborative Intelligence and Abundance

Each milestone is finished and measured before the next one grows. Anything that can't show a measured benefit doesn't stay.

| Milestone | Scope | Status |
| --- | --- | --- |
| Foundation gate | Genesis smooth on the owner's M5 | Done. The orb holds 60 fps in all four cases on the M5. |
| II.1 Communication | Shared events, agent lifecycle, implement and review with two agents | Built. The real two-provider run on the M5 hasn't happened. |
| II.2 Continuity | Checkpoints any provider can read, approved handoffs, checking what the receiver understood | Only a change of reviewer works so far |
| II.3 Swarm | Pair, then Council and Swarm modes, live agent geometry | The live picture of a review run is built. Pair, Council and Swarm modes aren't. |
| II.4 Observatory | Tokens, latency, limits and accepted work over time, from run records | Not started. The records already hold the data. |
| II.5 Abundance | Context budgets, retrieval, caching, routing, local scheduling, legitimate compute sources | Foundation built: microscope, profiles, budgets, reviewer records, routing by evidence, independent tests, comparisons. Results: [CONTEXT-OVERHEAD.md](CONTEXT-OVERHEAD.md) |
| II.6 Laboratory | Repeatable benchmarks for local and hosted models | Not started |

Integration map: [INTEGRATION.md](INTEGRATION.md). Protocol, permissions and measurements: [COLLABORATION.md](COLLABORATION.md).

## II.1 is done when

1. Claude Code implements and Codex reviews a real, bounded task on the M5, and they exchange messages without copying.
2. The conversation, progress, diff and check result are visible in the app.
3. The driven checks pass on Apple Silicon.

## Limits

- Documented interfaces only. No reading of private session files and no way round usage limits.
- Nothing is bought, downloaded or sent to a provider without the owner's action.
- Unknown stays unknown. Consensus isn't correctness, and no confidence percentages are shown.
- AXIOM stays out of scope.
