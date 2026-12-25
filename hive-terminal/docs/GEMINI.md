# Gemini

One adapter, `GeminiAdapter`, talks to Google's Gemini API. Every workspace uses that one. It starts no program and is separate from Antigravity.

**State on 25 December 2026:** the core and the commands work against a stand-in server on Linux. No request with a real key has been made. The app has a Chat workspace with connection settings. Its driven checks replace the network and the Keychain.

## Connect

In the app: Chat, Option-Command-8, then Connection. Or in a terminal, with the same key, approval and chats:

```bash
hive gemini connect
```

```bash
hive gemini models
```

```bash
hive gemini model NAME
```

```bash
hive gemini approve 200000
```

```bash
hive chat "What does this do?" --attach README.md
```

The key is typed without being shown and goes to the macOS Keychain, never to a file. Without a saved key Hive uses `GEMINI_API_KEY` if your shell sets it, and `hive gemini status` says so. `hive gemini status` shows what is left, `revoke` stops all sending, `disconnect` removes the key from this Mac.

## Paying

- The API is metered: it counts against the Google project of the key and may be billed. A Google AI subscription isn't used.
- Nothing that generates text is sent until you approve a number of tokens. Listing models generates nothing.
- Before each request Hive reserves the most it could use, and corrects that with the count Google reports. If the reservation doesn't fit, nothing is sent.
- A failed request is never repeated by itself. A stopped one keeps its whole reservation, because Google may already have counted it.
- The size of text and files before sending is an estimate. Approved tokens are a brake inside Hive, so also set a budget in Google's console.
- Antigravity has its own sign-in. If it uses a key of the same project, both share one limit.

## Where it is used

| Area | Today | Missing |
| --- | --- | --- |
| Chat | `hive chat`: lasting conversations, streaming, files up to 14 MB, stored in `CollabStore` | Chats with other agents, formatted headings and lists. An answer that you stop isn't kept |
| Swarm | Reviewer, and author of the independent tests | Writing changes (it has no file tools), discussions among several agents |
| Laboratory | Study arm `gemini`, and `hive calibrate gemini` | A run with a real model |
| Abundance | Tokens in the usage log, facts in the registry, `hive route` | `hive route` only advises. Nothing is handed out by itself |
| Research | Pictures, PDF, sound and long text as attachments | Google Search as a source |

Chats are kept as long as Hive's other records: 30 days without use, unless you change that in the Privacy menu.

## Adding images later

`AgentFeature.imageOutput`, `ChatPart` and the `.media` event exist, and `GeminiReader` reads returned pictures. What's left is offering the feature for a suitable model, reserving its different price, and showing the picture.

## Not checked

- Storing and reading the key in the Keychain: that code only compiles on a Mac.
- Real wording of Google's errors for a wrong key, a used-up limit or a blocked answer.
- Whether Hive may show Gemini's logo. Google asks for a request first, so Hive's own purple symbol stays. See [NOTICES.md](NOTICES.md).
