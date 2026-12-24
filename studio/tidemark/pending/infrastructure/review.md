# Bug: quick rejoin on another server loses progress

Waiting for the owner's decision. Not merged.

Independent reviewer: **pass**

I would ship this. I reviewed by reading the code and did not run the specs; the runner reports them passed.

- **Original loss:** the D-006 block in profile.spec.luau falls back to a plain load when Profile.claim is missing. Against the old rules, A's save moves the version to 1 and B's save at version 0 is refused, so the LOSS assert fires. With the fix B waits, reads A's save, and both sets of progress survive.
- **Lost lock:** ownership is checked inside the same UpdateAsync as the write, by server and by claim number. A server that lost its lock therefore cannot overwrite the new owner, including after the new owner releases. This is specced.
- **Crashed server:** its lock expires 90 seconds after the last renewal (SessionLock.STALE). Renewal is every 30 seconds.
- **Wait runs out:** after at most 30 seconds the player is kicked with an explanation, and the save is untouched.
- **Failed or damaged loads:** these are never marked as saveable.
- **Old saves:** records without a lock are claimed at once. The existing profile assertions are unchanged.
- **Shutdown:** final saves run in parallel, and pending claims stop at their next wake, at most 5 seconds plus the store calls. That design fits the 30 second limit unless DataStore itself stalls.
- **Scope:** tide, runs, crafting and hatching rules are untouched.

**Not verified:** the author's summary was not among the files I was given. I could not confirm that it contains the failing output, the shutdown working, or the statement of what only a live two-server test can prove. Check those three before approval. Real UpdateAsync timing, PlayerRemoving and BindToClose ordering, and clock skew between servers still need a live test.

- **minor**: ebb-run/src/shared/SessionLock.luau:74-90: keepWaiting is checked only after an UpdateAsync attempt, not after pause() returns. A join whose player left during the 5 second pause still makes one more claim, which succeeds if the lock was released meanwhile. If the player has already rejoined this same server and claimed, the old join takes the claim over, because the owner is the same, and then releases it. The live session's next save returns "lost" and the player is kicked, losing up to about 30 seconds of play. The window is narrow and the player is told, but checking keepWaiting again after the pause would close most of it.
- **minor**: ebb-run/src/server/Main.server.luau:195-201: the final save on leave is tried once. If it returns "error", which Profile.save documents as safe to repeat, the session is dropped anyway. Progress since the last save (up to about 30 seconds) can be lost with only a server warning, and the lock stays until it is 90 seconds stale, so a quick rejoin elsewhere is kicked. The single attempt predates this change, but a failed release now also blocks the next join. One or two bounded retries would help.
- **minor**: ebb-run/STUDIO_CHECK.md:51-52 and studio/tidemark/ARCHITECTURE.md:18-19 still describe the quick-rejoin loss as a known gap, and studio/tidemark/INTERFACE_CONTRACTS.md:12-13 does not mention Profile.claim, the hold argument or the second return value of Profile.save. These files are outside the changed set, so they need a follow-up, including a two-server check in STUDIO_CHECK.md.
