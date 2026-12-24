# Systems

## Registry
The brief lists twelve systems. Built separately, several would hold the same facts twice. The twelve names stay as labels.
The code should have **five parts**, each owning its own facts.

| Code part | Covers | Owns | Asks others for |
|---|---|---|---|
| **World** | Genesis, Atlas, Bestiary | Tide, places, weather, creatures, town state | Nothing |
| **People** | Anima, Society, Renown | Townsfolk, memories, trust, groups, reputation | World, Record |
| **Making** | Forge, Mercury | Items, materials, recipes, trades, prices | World |
| **Record** | Chronicle, the Gazette | What truly happened, who found it, who knows what | Everyone reports to it |
| **Story** | Enigma, Mythos, Echoes | Written scenes, quest conditions, clues | All of the above, read only |

Main overlaps removed: Renown is what People and Record already know about you, so it is a view and not a store. The Gazette shows
the Record. Echoes is Mythos told with objects instead of words.

**One rule holds it together:** the server decides facts. Story and any AI text may read facts, never create them.

## Size and order
Size is effort for a small team: S, M, L or XL. "Smallest version" is what to build first.

| System | Smallest version | Size | Needs first | Main danger |
|---|---|---|---|---|
| Enigma | One written secret quest | S | Saved player flags | Unfair or random conditions |
| Mythos | Three townspeople, one legend | M | Character art | Too much text for a phone |
| Echoes | Carvings and objects in ruins | S | Nothing | Players miss them |
| Bestiary | One useful habit per creature | S | Nothing | Turning creatures into tools |
| Atlas | A map that fills in as you walk | M | Fixed places | Seabeds are partly random now |
| Chronicle | One town board of real firsts | S | Safe shared saving | Clutter and rude names |
| Forge | Materials with properties, tried freely | M | More than four recipes | Guides list every recipe in a week |
| Anima | Townsfolk remember four or five facts | M | Mythos | Age rating, see below |
| Genesis | 20 villagers with no graphics (approved test) | L | Nothing | It is dull to watch |
| Mercury | Trade between two players | L | Forge, safe saving | Copied items, scams |
| Society | Shared workshop for a small group | L | Mercury | Empty groups |
| Renown | Titles read from the Record | S | Chronicle | Becoming a grind |

## Quests (Enigma)
A quest is data: conditions, steps and results. The server checks it. No AI is involved.

```
id          "second_bell"
offered if  every condition is true
steps       each names one fact the server can check
results     only from an approved list: recipe, word, trust, record
```

**Fairness rules**
1. Every hidden condition has at least two clues in the world.
2. A failed attempt teaches something.
3. No condition depends on luck alone, real money, or being online on one date.
4. Whatever a player needs has to exist: tests check every step can be finished.
5. If a friend tells you the answer, you still get to do something interesting.

| Kind | Starts when | First use |
|---|---|---|
| Secret | You connect clues | Slice |
| Situational | The world changes, such as a storm breaking the docks | After Genesis works |
| Personal | Someone trusts you | After the slice |
| Legendary | Many players each hold a part | Deferred |
| Emergent | Nobody planned it | The Record notices it afterwards |

*The Forgotten Blacksmith* from the brief is the best second quest. It needs only an old mark, a trusted person and a craft history.

**Secrets will reach the internet within days, and that is fine.** Sharing is allowed. So the value has to survive being told: the
answer varies with your tide, your creature or your mark, and the doing is fun by itself.

## Professions and invention (Forge)
No class at the start (approved). You become what you practise. What you have done opens related work, and mixes are allowed.

- **First trade:** smith, because the forge exists. Next: naturalist (creatures) and cartographer (map).
- **Invention:** each material has three or four properties, such as hard, light, bright or salt-proof. A technique changes them. A good
  mix makes a valid item. No recipe is hidden behind pure guesswork.
- **Failure** gives back most of the material and one true sentence about why.
- **New techniques** can be taught, published or kept. The first maker goes in the Record.
- All fourteen professions in the brief are possible later. Each must change what you *do*, not only which list you craft from.

## Knowledge
Knowledge is saved as facts you have learned, such as `word:bell` or `place:temple_vault`. Quests, people and the map read the same list.
A player who already knows an answer from a friend may use it, except where the character must be taught a skill.

## People (Anima)
Each person has a name, a job, a daily path, two or three wants, friends, and a short memory of what you did in front of them or what
someone told them. They can be wrong. They cannot know what they were never told.

**The AI limit that changes the plan.** Roblox's [generative AI rules](https://create.roblox.com/docs/generative-AI) count a game as
having *extended AI interactions* if an AI character keeps your earlier conversations and uses them in a later visit. Such a game must be
rated Restricted, which shuts out everyone under 18. "People who remember", done with AI chat, would cost us most of Roblox.

So: **memory is ordinary code and written lines. No AI model gets a saved conversation.** Townsfolk still remember, and it costs nothing
per visit. If AI wording is tried later, it is short, optional and forgets when you leave. Even then it must be declared in the content
questionnaire. Check the rule again before building.

## Creatures (Bestiary)
| Species | Lives | Eats | Around the tide | With you (proposed) |
|---|---|---|---|---|
| Skimmer | Open shallows | Small fish at the water's edge | Leaves first, returns last | Circles over far-off finds |
| Bellcrab | Rocks and wrecks | Barnacles | Its shell rings just before the turn | Warns you early |
| Lampfin | Dark places | Glowing plankton | Stranded ones hide in pools | Lights hidden carvings |
| Mudpup | Soft sand | Worms and buried shells | Digs in and waits | Digs up buried finds |

The habits come first and the help follows from them, so a creature never feels like a button. Some species should never be tameable.
Conservation as a job is **deferred**. Hunting to extinction is **rejected** until a simulation shows it can recover.

Raph Koster, who worked on Ultima Online, blames its closed resource pool for the collapse of its creature ecology, not only players
killing everything. ([his account](https://www.raphkoster.com/?p=46439), read as a search summary only). Lesson: give nature its own steady
supply and test it without players first.

## Economy (Mercury)
**Deferred** until people stay and saving is safe. Then in order: trade face to face, a stall, contracts, shared workshops, routes.

- Every item keeps its maker and its past owners (maker is built; owners are not).
- Coins and materials need ways out as well as ways in, or prices run away.
- Prices follow what the town has, with upper and lower limits.
- Real money moves only through Roblox's own systems (approved).
- No loans, shares, betting or resale speculation.

## The Record (Chronicle and Gazette)
Records only what the server saw happen: first to reach a place, first to make something, a town project finished, who took part.

- **Start with set phrases, not free writing.** "*{player}* first reached *{place}* on the *{n}*th ebb" needs no moderation beyond the name.
- Free writing (books, papers, adverts) is **deferred**. Roblox makes us responsible for [filtering stored text](https://create.roblox.com/docs/ui/text-filtering)
  again when it is shown, and it needs reporting and someone to read the reports.
- Players can ask for their name to be removed. The event stays, as "a traveller".

## Living world (Genesis)
Genesis 001 stays a separate experiment (approved) and does not hold up the game.

**Roblox does not run a world when nobody is in it.** Servers close when empty. "The world goes on without you" therefore means: save the
time, and when a server opens, quickly work out what happened since. This suits simple rules and rules out constant AI thinking.

**Many servers, one world.** Each server has its own Saltmere. Shared things, such as the Record and big town projects, are saved
centrally and appear in all of them. Nobody should be told they share one town when they do not.

## Platform limits checked 24 December 2026
| Limit | Official figure | What it means here |
|---|---|---|
| [Data store value](https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits) | 4,194,304 characters per key | Plenty for a player. Split the Record by month |
| Data store writes, one key | 4 MB a minute | Never save the whole town to one busy key |
| Total storage | 500 MB + 1 MB per lifetime user | Keep histories short |
| [Messages between servers](https://create.roblox.com/docs/reference/engine/classes/MessagingService) | 1 kB each | Send "something changed", not the thing |
| [Fast shared memory](https://create.roblox.com/docs/cloud-services/memory-stores) | 64 KB + 1.2 KB per user, and it expires | For live events only |
| [Built-in AI text](https://create.roblox.com/docs/reference/engine/classes/TextGenerator) | 100 requests a minute at first | Could never run every villager |
