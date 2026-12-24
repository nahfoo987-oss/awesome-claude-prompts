# Integration map

What Phase II reuses, what was missing, and what could conflict. The owner has other local services for tasks and knowledge. They are private, so this public file describes them only in general terms.

| Need | Already exists | Decision |
| --- | --- | --- |
| Agent terminals, sessions, launching | Hive Terminal | Reuse |
| Provider discovery, private files, secret masking, Ollama client | `HiveCore` | Reuse |
| Checkpoint format | `CheckpointFiles` in `HiveCore`, and a richer one in an existing local service that separates observed from reported facts | Align with the richer one in II.2 |
| Task list with pause, resume and cancel | Existing local service. `FileTaskQueue` stores only. | Connect in II.2. Don't build a second one. |
| Memory-aware model choice, inference permit | Existing local service. `LocalFirstRouter` is simpler. | Connect in II.5 |
| Rooms, mentions, reply limits | Existing hosted service. Needs a database and sends room content to providers. | Optional later transport. Its loop limits informed the round and disagreement rules here. |
| Controlled agent with real edits and independent checks | Only partly, for one provider and local models | Built: `Collaboration` |
| Durable direct messages between two agents without a server | Missing | Built: `CollabStore` |
| Benchmark harness | Missing. The repository named for it is a small practice project. | II.6 |
| Project Abundance as a separate project | Not found | Its interfaces are in `HiveCore` |

## Conflicts to watch

- Two parts of the system could each start local inference on a 16 GB Mac. Until the permit is shared, run one local reviewer at a time.
- Checkpoint formats differ. Convert, don't fork a third.
- The existing local service listens on this Mac only, with a token. Store that token in the Keychain when connecting.
- Nothing was deleted, migrated or changed in any existing service.
