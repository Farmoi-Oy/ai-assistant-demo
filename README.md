<div align="center">

# Launchpad Assistant: Demo Kit

**An embeddable AI assistant for software products, running on your machine in five minutes.**

Answers from your documents with citations · acts through your product's API with confirmation ·
multi-tenant · works with your own model

[![Kit license: MIT](https://img.shields.io/badge/kit%20license-MIT-blue.svg)](LICENSE)
[![Images: 14-day trial](https://img.shields.io/badge/images-14--day%20trial-orange.svg)](TRIAL-LICENSE.md)
[![Docker Compose](https://img.shields.io/badge/runs%20with-Docker%20Compose-2496ED.svg?logo=docker&logoColor=white)](https://docs.docker.com/compose/)
[![Models](https://img.shields.io/badge/models-OpenAI%20%7C%20Bedrock%20%7C%20Anthropic%20%7C%20Ollama-6f42c1.svg)](#choose-a-model)

[Get a trial key](https://launchpadstudio.net/assistant/trial) ·
[Product page](https://launchpadstudio.net/assistant) ·
[Book a pilot](https://launchpadstudio.net/assistant) ·
[Report an issue](../../issues)

</div>

---

## Contents

- [What you get](#what-you-get)
- [Quick start](#quick-start)
- [Choose a model](#choose-a-model)
- [Try it](#try-it)
- [How it fits together](#how-it-fits-together)
- [Configuration](#configuration)
- [Add your own documents](#add-your-own-documents)
- [Connect your own product](#connect-your-own-product)
- [Troubleshooting](#troubleshooting)
- [Stop and reset](#stop-and-reset)
- [After the trial](#after-the-trial)
- [Privacy](#privacy)
- [License](#license)

## What you get

The Launchpad Assistant is an AI assistant that software vendors embed in their own product. This
kit runs the full product locally, next to a sample product it is already connected to, so you can
judge it on your own questions, documents and model.

| | |
| --- | --- |
| **Knowledge with citations** | Answers from PDFs, Word, Markdown and text files, and shows the passage it used. Folders can be limited to roles. |
| **Actions in your product** | Calls your product's API as the signed-in user, through your own permissions. Writes ask the user to confirm first. |
| **Multi-tenant** | Each tenant has its own chats, documents, instructions and limits. |
| **Your model** | OpenAI, Claude on Amazon Bedrock, the Anthropic API, or a local model with Ollama. |
| **Controls** | Per-user token caps, run limits, tool allow-lists, and tracing to your own Langfuse. |
| **Standalone API** | Everything the chat panel does is a documented HTTP API your product can call directly. |

## Quick start

**Requirements:** Docker with Compose v2, about 4 GB of free memory (8 GB more for a local
model), and a trial key.

1. **Get a trial key.** Enter your work email at
   [launchpadstudio.net/assistant/trial](https://launchpadstudio.net/assistant/trial). The key is
   shown at once and is valid for 14 days.

2. **Clone and configure.**

   ```bash
   git clone https://github.com/Farmoi-Oy/ai-assistant-demo
   cd ai-assistant-demo
   cp .env.example .env
   ```

   In `.env`, paste your trial key into `AIA_LICENSE_KEY` (step 1) and an OpenAI key into
   `AIA_OPENAI_API_KEY` (step 2). For another provider, see [Choose a model](#choose-a-model).

3. **Start.**

   ```bash
   docker compose up -d --wait
   ```

   The first start downloads the images, which takes a few minutes.

4. **Open [http://localhost:8005/demo](http://localhost:8005/demo).**

## Choose a model

Each preset in [`presets/`](presets) is a block to copy over step 2 of `.env`.

| Preset | You need | Best for |
| --- | --- | --- |
| [`openai`](presets/openai.env) *(default)* | One OpenAI key | The quickest start: chat and documents on one key |
| [`bedrock`](presets/bedrock.env) | An AWS account with the model enabled in the Bedrock console | The setup closest to production on AWS |
| [`anthropic`](presets/anthropic.env) | An Anthropic key, plus an OpenAI key for document search | The best answers and tool use |
| [`ollama`](presets/ollama.env) | Nothing extra; about 8 GB more memory | Fully offline use; slower and less reliable with tools |

With `ollama`, start with `docker compose --profile ollama up -d --wait`. The model is pulled on
the first start.

With `bedrock`, your `~/.aws` folder is mounted read-only into the two services that call the
model, and into nothing else.

## Try it

The demo page is a sample product with the assistant embedded. Ask:

- *"What are my open tasks?"* to see it read from the product's API.
- *"Create a task to review the Q3 plan"* to see a write that asks for confirmation first.
- A question about one of your own documents, after [adding it](#add-your-own-documents).

The page switches between a member and an admin of the tenant `acme`. The API accepts these
tokens too:

| Token | Tenant | Roles |
| --- | --- | --- |
| `dev-acme-member` | acme | member |
| `dev-acme-admin` | acme | member, admin |
| `dev-globex-member` | globex | member |

Tenants are fully separated: switch to `globex` and the chats, documents and tasks of `acme` are
out of reach.

**API reference:** [http://localhost:8002/docs](http://localhost:8002/docs). Click *Authorize*
and use one of the tokens above.

## How it fits together

```mermaid
flowchart LR
  user([User]) --> web["Chat panel<br/>web-host :8005"]
  demo["Sample product<br/>demo-app :8004"] -. embeds .-> web
  web --> api["Platform API<br/>:8002"]
  api --> agent["Agent service"]
  agent --> model[("Your model<br/>OpenAI · Bedrock · Anthropic · Ollama")]
  agent -- "tools, as the user" --> demo
  api --> id["Identity endpoint<br/>mock-identity"]
  ingest["Ingest worker"] --> db[("Postgres + pgvector")]
  agent --> db
  api --> db
  s3[("Document storage<br/>local S3 :4566")] --> ingest
```

| Service | Role | Port (localhost only) |
| --- | --- | --- |
| `web-host` | The chat panel your product embeds | 8005 |
| `platform-service` | The public API: chats, runs, documents, privacy | 8002 |
| `agent-service` | Runs the assistant: model, tools, knowledge search | internal |
| `ingest-worker` | Reads, chunks and indexes documents | internal |
| `demo-app` | A sample product with tasks, standing in for yours | 8004 |
| `mock-identity` | Stands in for your identity endpoint, which tells the assistant who a token belongs to | internal |
| `postgres` | Chats, runs and the vector index | internal |
| `aws-emulator` | Local S3 and queues for documents | 4566 |

In production, your product replaces `demo-app`, your identity endpoint replaces `mock-identity`,
and the same images run in your own cloud account or cluster.

## Configuration

| To change | Edit | Then |
| --- | --- | --- |
| The model or provider | `.env` step 2, or a preset | `docker compose up -d` |
| Instructions, token caps and folder access per tenant | [`config/tenant-settings.json`](config/tenant-settings.json) | `docker compose restart` |
| Tools the assistant may call (HTTP APIs, MCP servers) | [`config/tools.json`](config/tools.json), [`config/demo-skill.json`](config/demo-skill.json) | `docker compose restart` |
| Knowledge search, tools, caps, run limits, uploads, tracing | `.env` step 3, every setting listed with its default and a hint | `docker compose up -d` |
| A specific release instead of the latest | `AIA_VERSION` in `.env` | `docker compose up -d` |

**Tips for the best results**

- **Model.** Claude Sonnet, on Anthropic or Bedrock, gives the best answers and tool use. Small
  local models answer well but call tools less reliably.
- **Instructions.** Two or three sentences about your product and its users, in `instructions`,
  go a long way.
- **Knowledge.** Clean, current documents beat many documents. If answers cite unrelated text,
  raise `AIA_KNOWLEDGE_MIN_SCORE`.

## Add your own documents

Copy files into a tenant's knowledge folder. They are indexed within 30 seconds:

```bash
aws --endpoint-url http://localhost:4566 s3 cp handbook.pdf s3://aia-documents/acme/knowledge/
```

Files under `knowledge/managers/` are readable only by the `admin` role (`knowledge_roles` in
`config/tenant-settings.json`). Ask the member and the admin the same question to see the
difference. Users can also attach files to a single chat.

If you change the embedding model (`AIA_EMBEDDING_MODEL`), index the documents again: run
`docker compose down -v`, start again, and copy them in once more.

## Connect your own product

Copy [`config/demo-skill.json`](config/demo-skill.json), point it at your product's API, and add
it to [`config/tools.json`](config/tools.json). The assistant then works in your product with the
signed-in user's own permissions. Remote MCP servers are configured in the same file.

## Troubleshooting

<details>
<summary><b>An image fails to download ("failed to resolve reference" or "no matching manifest")</b></summary>

Run `docker compose pull` to get the latest images. If you set `AIA_REGISTRY` or `AIA_VERSION` in
`.env`, check that they name a registry and release that exist, or remove them to use the defaults.
</details>

<details>
<summary><b>The assistant says the license is invalid or has expired</b></summary>

Check that `AIA_LICENSE_KEY` in `.env` holds the whole key on one line, then run
`docker compose up -d`. Keys last 14 days from issue; for more time, [book a pilot](https://launchpadstudio.net/assistant).
</details>

<details>
<summary><b>Bedrock returns AccessDenied</b></summary>

Enable the model in the Bedrock console for the region in `.env`, and check that your `~/.aws`
profile can call it: `aws bedrock-runtime converse --model-id <model> --messages '[{"role":"user","content":[{"text":"hi"}]}]'`.
</details>

<details>
<summary><b>A port is already in use</b></summary>

Another program is using 8002, 8004, 8005 or 4566. Stop it, or change the left-hand port under
`ports:` in `compose.yaml`.
</details>

<details>
<summary><b>Answers are slow or tools are not called (Ollama)</b></summary>

Local models are slower and less reliable with tools. Try a larger model in `.env`, or one of the
hosted presets for a fair comparison.
</details>

<details>
<summary><b>Something else</b></summary>

`docker compose ps` shows which service is unhealthy, and `docker compose logs <service>` shows
why. If you are stuck, [open an issue](../../issues) with the output.
</details>

## Stop and reset

```bash
docker compose down      # stop, keep your chats and documents
docker compose down -v   # stop and delete everything
```

## After the trial

When the key expires, the assistant stops answering new questions; your data stays where it is.

To run it for your users, in your own cloud, [book a pilot](https://launchpadstudio.net/assistant):
four weeks on one of your real workflows, with our help, credited against setup. Licenses are a
flat yearly price per product with unlimited users.

## Privacy

Everything runs on your machine and listens on `127.0.0.1` only. The kit sends your data to the
model provider you configure and to nobody else; the license check runs locally.

## License

The files in this repository (compose file, presets, configuration and this README) are
[MIT licensed](LICENSE): adapt them freely.

The container images they run are proprietary and licensed for evaluation under the
[trial license](TRIAL-LICENSE.md) and our [Software License Terms](https://launchpadstudio.net/legal/eula).

---

<div align="center">
Made by <a href="https://launchpadstudio.net">Launchpad Studio</a> · Espoo, Finland
</div>
