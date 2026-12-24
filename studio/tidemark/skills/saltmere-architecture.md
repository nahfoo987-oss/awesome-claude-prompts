# Building for Saltmere

- Start from use: who works here, what goes in and out, where the water gets to. Then the silhouette. Then parts.
- A building needs one clear big shape, one odd thing you remember, and small wear that has a cause.
- Build in modules (bay, corner, stair, roof) as local functions that take a CFrame. A second building should be able to reuse them.
- `Kit` already has walls, gables, windows, doors, arches, lamps, barrels, crates. Read it first. Use its colours by name, never new hex codes without a reason.
- Avoid: box plus roof, everything symmetrical, equal window spacing, details floating off walls, surfaces in the same plane (they flicker).
- Small trim uses `Kit.trim` (no collision, no shadow). Anything a player can stand on uses `Kit.part`.
- Doorways at least 4 wide and 7.5 high; stairs at most 1 stud a step; walkways at least 4 wide with a rail above 6 studs.
- Look at all three previews each time. Ask: does it read from far away? What still looks like a block?
