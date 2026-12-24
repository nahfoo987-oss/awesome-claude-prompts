# Sculpting a creature

- Decide the animal's life first: what it eats, what hunts it, what the tide does to it. The body follows.
- One idea per creature, visible in the outline. If it is "a crab with X", push until X changes the whole shape.
- Read two creatures in `art/sculpt.py` and reuse its helpers (`Sculpt`, `ball`, `limb`, `path`, `eye`, `fin`, `noise`, `on`, `pair`). `make()` returns `{piece: (mesh, pivot)}`; separate a piece when it will move on its own, with the pivot at its joint.
- Face +Z, stand on y = 0, about 3 to 6 studs long, at most 20,000 triangles in all.
- Blend soft shapes where flesh meets flesh; keep hard edges for shell and horn. Three sizes of shape: big, middle, small.
- Colour: dark back, pale belly, one accent where the eye should go. Eyes with a highlight or it looks dead.
- Look at all three previews. Fix the worst thing, not the easiest.
