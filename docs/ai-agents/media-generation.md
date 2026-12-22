# 🎬 Media Generation — OpenRouter or Kubeez

**One provider layer for all media; never one integration per model vendor.** Two good choices:

| Pick | When |
|---|---|
| **OpenRouter** | the app already calls it for text; images or video are one more model id |
| **Kubeez** | media is the product: music, dubbing, captions, voice, stem separation, background removal, or an agent that makes assets by itself |

## Why route through OpenRouter
- **One API + one key** for text, images, video, audio, embeddings, rerankers — swap models by changing a string.
- **Best-of-breed per modality** — top image, video, and audio models behind a single OpenAI-compatible surface.
- **Same provider layer** you already use for the [agent loop](agent-sdk.md) and [orchestration](orchestration.md) — no new SDK.
- **Async video API** with configurable resolution, aspect ratio, duration, and optional reference images (text-to-video and image-to-video).

## Modalities
| Modality | Use |
|---|---|
| 🖼️ Image | thumbnails, assets, avatars, product shots |
| 🎥 Video | text-to-video, image-to-video clips |
| 🎵 Audio / music | soundtracks, jingles |
| 🗣️ Speech | TTS narration, voiceovers |
| 🔤 Text | the LLM tiers ([orchestration](orchestration.md)) |

## Pattern: a thin media SDK
Wrap media calls the same way you wrap LLM calls — one client, model id per modality, provider behind it (an "OpenRouter for media" pattern: a single TS SDK routing to many models across providers):
```ts
// packages/media/src/client.ts  — SRP: routing only
export async function generateImage(prompt: string, opts?: { model?: string }) {
  return mediaClient.create({ modality: "image", model: opts?.model ?? IMAGE_MODEL, prompt });
}
export async function generateVideo(prompt: string, opts?: { durationSec?: number; aspect?: string; ref?: string }) {
  // video is async: kick off, then poll the job to completion
  const job = await mediaClient.createVideo({ model: VIDEO_MODEL, prompt, ...opts });
  return pollUntilDone(job.id);
}
```
- **Store outputs in [R2](../stack/databases.md)** (S3-compatible, no egress) and keep only the key/URL in Postgres.
- **Video is asynchronous** — model it as a [BullMQ job](../stack/backend-bun-hono.md) (enqueue → poll → persist → notify), not a blocking request.
- **Keep keys in [sealed secrets / Vaultwarden](../infrastructure/secrets.md)**.

## 🎨 Kubeez — one wallet for every modality

Hosted, paid by credits; what we use for decks, videos and game assets. `As of 2026-12`.

| Way in | Use for |
|---|---|
| **MCP** `https://mcp.kubeez.com/mcp` (OAuth) | an agent that makes its own images, clips and music while it builds |
| **CLI** `npx ai-media-cli` | scripts and one-offs; `--wait` polls for you, `--json` for parsing → [source](https://github.com/sebyx07/js-ai-image-cli) |
| **REST** `https://api.kubeez.com` | product code. The spec is the truth: [openapi.json](https://api.kubeez.com/openapi.json) |

```bash
claude mcp add --transport http kubeez https://mcp.kubeez.com/mcp
npx ai-media-cli models --type video --json          # ids and prices, live: never from memory
npx ai-media-cli generate -p "a harbour at dawn, wide shot" -m nano-banana-2 --wait
```

| Endpoint | Makes |
|---|---|
| `POST /v1/generate/media` | images and video, from text or from a reference |
| `POST /v1/generate/music` · `/sound` · `/dialogue` | music, effects, voices |
| `POST /v1/generate/captions` · `/dubbing` · `/separation` | work on a file you have |
| `POST /v1/generate/remove-background` | a cut-out |
| `GET /v1/models` · `/v1/balance` | what exists, what it costs, what is left |

- **Everything is a job.** `POST` returns a `generation_id`; poll every 4–5 s: `GET /v1/generate/music/{id}` for music, `GET /v1/generate/separation/{id}` for separation, `GET /v1/generate/media/{id}` for the rest.
- **Three ways to stop:** done (`completed` **and** `outputs[].url` is not null: it reads `processing` with empty URLs while the file uploads), `failed`, or your own deadline. A loop that waits only for `completed` never ends on a failed job.
- **Never pay twice.** Cache by a hash of the **whole request**: provider, endpoint, every parameter sent (duration too), and the content hash of each reference file; commit the file with a manifest line (prompt, model, id, credits).
- **Copy the output to your own storage.** Do not serve a customer from a provider's URL.
- The key goes in the environment, never on the command line, where it lands in shell history.

Finish the cut in the browser: [KubeezCut](https://github.com/KubeezMedia/KubeezCut), a free, open-source editor, live at [editor.kubeez.com](https://editor.kubeez.com/). Walkthrough in code: [Generate AI Images, Videos, Music & Speech with JavaScript](https://dev.to/sebyx07/how-to-generate-ai-images-videos-music-speech-programmatically-with-javascript-ggj).

## Rules
- **Route media through one provider layer** — don't hand-integrate each model vendor.
- **Async for video/long audio** — job + poll, never block a request.
- **Persist to object storage**, reference by URL; never inline blobs in the DB.
- **Same cost tracking** as LLM calls ([orchestration](orchestration.md#cost--safety)).

Sources: [OpenRouter video generation](https://openrouter.ai/docs/guides/overview/multimodal/video-generation) · [OpenRouter multimodal overview](https://openrouter.ai/docs/guides/overview/multimodal/overview) · [kubeez.com](https://editor.kubeez.com/)
