# An original tidal creature: concept and sculpt

Waiting for the owner's decision. Not merged.

Independent reviewer: **pass**

I would ship this as concept work. The side preview shows one clear idea: an open ring with nine hooks all curving the same way and a small animal slung low inside. It would read in grey and does not resemble the four existing creatures.

I checked the numbers against the GLB's own data. It has 18,743 triangles in 6 pieces, a lowest point of y = 0.0, and bounds of 2.70 x 5.21 x 5.18 studs, all matching the concept page. The face points to +Z and the pieces have their own pivots.

The colours are art bible values with terracotta as the only accent, and the eye highlight shows in the front and side previews. The page is labelled "concept, not in Ebb Run", covers every requested topic, and nothing is wired into the game. The runner reports the creature check passed, and I looked at all three previews.

Two things rest on the author's report alone: the exchange with architecture and the successive sculpt passes. The findings below are polish and do not block.

- **minor**: ebb-run/art/creatures/wrackwheel.py:20-26 and :54: the shell plate lips come out ragged. The side preview shows torn, saw-toothed edges and small dark slivers, for example at the top of the ring and at the left rim. The likely cause is the abrupt jump in `step` at each plate, meshed at a coarse 0.06 grid and then reduced to 7,600 faces. It passes as worn shell from a distance but looks like a mesh fault up close. A short ramp at the lip or a finer grid should clean it up; about 1,250 triangles are still free.
- **minor**: ebb-run/docs/creatures/wrackwheel.md:35-36 and wrackwheel.py:114-115: both arms are one piece and both legs are one piece, each with a single central pivot. Left and right therefore cannot alternate, and turning a pair about its pivot swings the hands or feet off the rim. The 'climbing a ladder' walk on line 17 is not achievable with this split. The page says the arms move together and admits the sliding problem, but it should also say that left and right need separating before animation.
- **minor**: ebb-run/docs/creatures/wrackwheel.md:8 and :17: the page is unclear about what drives the wheel. The one idea is that the tide turns it, yet Movement says it walks the inside of the hoop, and on the flood it 'runs ahead of the surge'. One sentence saying when the water drives it and when the animal does would settle this for animation.
- **minor**: ebb-run/art/creatures/wrackwheel.py:76 and :94: the neck is a separate mesh pushed into the body with no blend. In the side preview its rear end shows as a hard, near-vertical edge against the flank. A collar, or a neck base buried deeper in the chest, would hide the join and also cover it when the head turns.
