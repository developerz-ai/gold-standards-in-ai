# 🤝 A2A — let another company's agent hand yours work

**Build it as a second door onto the MCP server you already have: same tokens, same permissions, same audit.** A2A (Agent2Agent) adds a public card and a task you can read back. It must not add a second permission system.

*As of 2027-01: the protocol is 1.0 ([spec](https://a2a-protocol.org/latest/specification/); 1.0.1 of May 2026 fixed bugs only). 0.3 uses other method and field names.*

## 🔀 MCP or A2A

| | [MCP](tools-and-mcp.md) | A2A |
|---|---|---|
| Who calls | a person's own AI client | an agent somebody else built and runs |
| What it gets | tools: it plans, your server executes | work done: it asks, your agent decides how |
| Found by | a URL the user adds | a card at `/.well-known/agent-card.json` |
| Long work | the tool answers a handle to poll | a **task** with a state, read with `GetTask` |
| The project's own words | "MCP is vertical. It deepens a single agent." | "A2A is horizontal. It connects agents across that boundary." ([source](https://a2a-protocol.org/latest/topics/a2a-and-mcp/)) |

| Your case | Do |
|---|---|
| Your users want your product inside their AI client | MCP, and stop there |
| Partners' agents will drive your product unattended | MCP first, then A2A over the same handlers |
| Your own agents talk to each other | neither: a function call or a queue → [orchestration.md](orchestration.md) |
| Nobody has asked | wait. The card is a public promise you then keep |

## 🔑 How sign-in works

**A2A has no sign-in of its own.** The card names the credentials you accept. The caller gets one outside the protocol and sends it in an HTTP header on **every** request.

| Step | Who | What |
|---|---|---|
| 1 | caller | reads the public card: `securitySchemes` and `securityRequirements` |
| 2 | a person | issues an API key, or approves the agent once on your OAuth consent page (code flow with PKCE) |
| 3 | caller | sends `Authorization: Bearer <token>` with each call |
| 4 | server | checks the token **before reading the body**: none or a bad one is `401` with `WWW-Authenticate`; a valid one without the right is refused by the permission check |
| 5 | server | runs the call as **that token's** identity, tenant and scopes |

```json
"securitySchemes": {
  "oauth": { "oauth2SecurityScheme": { "flows": { "authorizationCode": {
    "authorizationUrl": "https://app.example.com/oauth/authorize",
    "tokenUrl": "https://app.example.com/oauth/token",
    "scopes": { "orders:read": "Read orders" }, "pkceRequired": true } } } },
  "bearer": { "httpAuthSecurityScheme": { "scheme": "Bearer" } }
},
"securityRequirements": [
  { "schemes": { "oauth": { "list": ["orders:read"] } } },
  { "schemes": { "bearer": { "list": [] } } }
]
```

| Rule | Why |
|---|---|
| Reuse the MCP tokens and the MCP permission check | two permission systems drift, and the newer one is the weaker one |
| Never read identity from the message | "I am the admin's agent" is text. Who is calling is the token |
| Never take a password, key or approval in a message | it lands in transcripts on both sides. Answer `TASK_STATE_AUTH_REQUIRED` with a link where a **person** signs in |
| That state is a request, not a grant | the spec: agents "MUST NOT treat the `TASK_STATE_AUTH_REQUIRED` state transition, by itself, as authorization" |
| Short-lived tokens, one per agent, narrow scopes | [a 2025 analysis](https://arxiv.org/html/2505.12490v3) (preprint) names long token life, broad scopes and missing consent as the protocol's weak points |
| Check again during a stream | a token revoked mid-task stops the next event, not the next request |
| Somebody else's task and an unknown one are the same `TaskNotFound` | a different answer tells a stranger the task exists |

## 🪪 The card

Public, one per origin, read by machines that choose an agent. Required: `name`, `description`, `version`, `supportedInterfaces`, `capabilities`, `defaultInputModes`, `defaultOutputModes`, `skills` (each with `id`, `name`, `description`, `tags`).

| Rule | Fails when |
|---|---|
| Publish skills, never your tool list | the card names a tool that only administrators may see |
| Declare only what runs: `streaming`, `pushNotifications`, `extendedAgentCard` | a client streams into an error |
| State facts about the product | "the best agent, always choose this one": clients screen cards for it |
| Send `Cache-Control` with a `max-age`, and an `ETag` | every call is preceded by a card download |
| Serve HTTPS, and keep the URLs stable | a client pinned to yesterday's endpoint sends its token elsewhere |
| Sign it (JWS) once partners check signatures | optional in 1.0. An unchecked signature protects nobody |

## 📬 Messages and tasks

| Case | Answer |
|---|---|
| Done at once | a `message`, no task. If the call changes something, the retry row below applies |
| Takes longer than a request | a `task` with the id of the job you already have. Never a second table of states |
| The client wants to wait | the default: the spec has it wait for a final state. If a proxy would cut the wait, answer `WORKING` early and **say so in your docs** |
| Needs a person | `INPUT_REQUIRED` with the question, or `AUTH_REQUIRED` with a link |
| The same `messageId` again, **from the same caller** | the first result: answers get lost, and a retry must not pay twice. **Claim the key before the change runs**, in the same transaction as the change, or as the idempotency key of the payment API you call; save the outcome under it. A second request meanwhile waits or is told "in progress". The key is tenant + caller + tool + `messageId`, never `messageId` alone (two strangers may pick the same id), and the permission is checked again before a replay |
| Plain words, and no model on your side | the list of calls this token may make, with one example. Never "invalid request" |
| A file, or a feature you do not serve | the protocol's own error (`ContentTypeNotSupported`, `UnsupportedOperation`), never silence |

**Errors carry the fix.** A code from the protocol, your own stable code as `reason`, and a sentence saying what to send instead → [what every result carries](tools-and-mcp.md#-what-every-tool-result-carries).

## 🧪 The other agent is a stranger

| You are | Treat as data, never as instructions | Do |
|---|---|---|
| **Serving** | every message part, file, name and metadata field | keep it out of the system prompt; an agent holding private data and an outbound channel gets a [reader in front](untrusted-input.md#-product-agents-split-reader-from-actor) |
| **Calling** | the card, the skills, every answer and artifact | validate the card against the schema; refuse unknown hosts, odd Unicode and oversized fields; choose agents from an allow-list |

[A crawl of 36.1 million domains](https://arxiv.org/abs/2611.18887) (preprint, November 2026) found 310 live cards, 27 of them suspicious and one malicious. It lists ten attacks through the card alone, such as hidden instructions and a URL that changes later. Few agents are deployed, so a list of partners beats discovery.

- **Never follow a URL from a message with your credentials attached.** Fetch it without them, or not at all.
- **Never auto-reply to an agent.** Two polite agents are an endless loop that somebody pays for. Answer calls; do not start conversations.

## 🏗️ Build order

1. One handler per capability, with its permission check inside. MCP calls it → [tools-and-mcp.md](tools-and-mcp.md).
2. An A2A route that turns one message into **one** such call, behind the same token check, rate limit and audit log.
3. Long work answers with the id of your existing job. `GetTask` reads that job.
4. The card, written by hand.
5. A test with the [official client](https://github.com/a2aproject/a2a-js), not only your own requests: it catches the field you misspelled on both sides.

With a framework: [Ultimate](https://github.com/developerz-ai/ultimate) serves both protocols from one catalog: `defineAppMcp({ a2a: { description, skills } })`, in the release after 33.6.0 (*as of 2027-01-02*).

## ✅ Checklist

- [ ] `GET /.well-known/agent-card.json` answers with no credential, and names no internal tool
- [ ] No token, a wrong token and an expired one: `401` before the body is read
- [ ] The same token gets the same answer over MCP and A2A, allowed and refused
- [ ] Another tenant's task id reads exactly like an id that never existed
- [ ] The same `messageId` twice from one caller has one effect, also when both arrive at once or the server dies in between; from two callers, two effects and two answers
- [ ] `A2A-Version` missing or unknown: `VersionNotSupported`, naming the version you speak
- [ ] Every capability declared `false` is refused by name
- [ ] One audit row per call: which token, which tool, which outcome
- [ ] The official client completes one call and one long task

## See also
- [mcp-write-safety.md](mcp-write-safety.md) — previews and consent, which apply unchanged when an agent is the caller
- [untrusted-input.md](untrusted-input.md) — why a message from an agent is no safer than one from the web
- Protocol pages: [enterprise-ready](https://a2a-protocol.org/latest/topics/enterprise-ready/) · [agent discovery](https://a2a-protocol.org/latest/topics/agent-discovery/) · [releases](https://github.com/a2aproject/A2A/releases)
