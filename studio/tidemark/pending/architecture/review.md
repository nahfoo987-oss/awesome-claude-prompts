# Net Loft: first modular Saltmere building

Waiting for the owner's decision. Not merged.

Independent reviewer: **pass**

I would ship this. I read the module and the document, looked at all three previews and worked the geometry through by hand; I did not run anything or see it in Studio.

- **Outline:** the lopsided roof on stilts, tall net mast, hoist gable and outside stair read clearly as more than a box with a roof.
- **Part count and size:** counting the parts by hand gives 377, matching the document and well under 700. The stated size also matches the coordinates.
- **Access:** every stair rise is 1, including the last one onto the landing. The stair is 4.15 clear between rails. The gallery entry is about 4.85 wide and 7.95 high. The ground-floor bays are 7.1 wide and 8.2 high.
- **Colours:** all come from Kit.COLOURS. Lantern gold appears only at the mending bench and the stair foot.
- **Modules:** there are well over four functions that take a CFrame.
- **Flicker:** I found no overlapping co-planar visible faces. The parts I checked either sit inside each other or only touch at the edges.
- **Placement:** the listed clashes in Town.luau match its coordinates, and Town.luau is not among the changed files.
- **Document:** it is honest about what has not been checked in Studio.

The findings are minor and do not block shipping.

- **minor**: ebb-run/docs/buildings/net-loft.md:30: the document says only `slats`, `roof` and `backWall` use fixed heights. In NetLoft.luau, `frame` (lines 78-88) also hard-codes post heights 19.2/18.2, joist 9.1, tie 18.25 and posts at z +/-7.5. `bay` (lines 91-99) hard-codes the same beam heights, depth and DECK, and `stair` (lines 179-199) is fixed at 9 steps up to DECK. Someone reusing these for a building of another height would be misled, so add them to the note.
- **minor**: ebb-run/src/server/Buildings/NetLoft.luau:174: the mast's back stay is a non-colliding trim that comes down to the ground at about (-17.5, 0.2, -7) with no peg or ring. In NetLoft-back.png it looks like a loose pole ending on bare ground, and players will walk through it. A small stone or iron anchor at its foot would explain it.
