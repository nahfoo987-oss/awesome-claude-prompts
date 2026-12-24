# Quality standards

**Done** means all of these:
1. The brief and every acceptance criterion are met, or the gap is stated plainly.
2. The named checks passed when the runner ran them, not when the agent said so.
3. An independent reviewer looked at the exact commit.
4. The owner approved that commit.

| Work | Must show |
|---|---|
| Luau rules | A spec that fails without the change. Edge cases: nothing, one, many, wrong type, repeated request |
| Bug fix | The failing case first, then the fix |
| Building or prop | Three previews, real part count and size, inside the art bible limits |
| Creature | Three previews, triangle count, a one-page concept with silhouette, behaviour, where it lives |
| Anything a player touches | How it behaves on a phone and on a bad connection |

**Not evidence:** "should work", a render presented as the game, a test that cannot fail, a passing check with zero tests.

**Previews are not Studio.** Speed, lighting, collisions and feel need a Studio play-test by a person. Say so.
