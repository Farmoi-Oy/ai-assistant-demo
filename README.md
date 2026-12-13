<div align="center">

# Launchpad Assistant: Free Trial

**An embeddable AI copilot / assistant for your software product. Try it on your machine in five minutes, then deploy it on your own servers.**

[![Kit license: MIT](https://img.shields.io/badge/kit%20license-MIT-blue.svg)](LICENSE)
[![Images: 14-day trial](https://img.shields.io/badge/images-14--day%20trial-orange.svg)](TRIAL-LICENSE.md)
[![Docker Compose](https://img.shields.io/badge/runs%20with-Docker%20Compose-2496ED.svg?logo=docker&logoColor=white)](https://docs.docker.com/compose/)
[![Models](https://img.shields.io/badge/models-OpenAI%20%7C%20Bedrock%20%7C%20Anthropic%20%7C%20Ollama-6f42c1.svg)](#choose-a-model)

[Get a trial key](https://launchpadstudio.net/assistant/trial) ·
[Product page](https://launchpadstudio.net/assistant) ·
[Docs](https://ai-assistant-docs.launchpadstudio.net/latest/) ·
[Releases](../../releases) ·
[Book a pilot](https://launchpadstudio.net/assistant) ·
[Report an issue](../../issues)

<img src="docs/preview.png" alt="The Launchpad Assistant chat panel answering a question with a citation" width="720">

</div>

---

- [Quick start](#quick-start)
- [Try it](#try-it)
- [How it fits together](#how-it-fits-together)
- [Make it yours](#make-it-yours)
- [Choose a model](#choose-a-model)
- [Optional: see it inside a real app (InvenTree)](#optional-see-it-inside-a-real-app-inventree)
- [Troubleshooting](#troubleshooting)
- [After the trial](#after-the-trial)

## What you get

A self-hosted AI copilot you embed in your own app: it answers from your documents, acts through your APIs as the signed-in user, and runs on your servers, in your cloud account or on-premises. This repository is the free 14-day trial.

| | |
| --- | --- |
| **Answers with citations** | From your documents (PDF, Word, Markdown, text). Folders can be limited to roles. |
| **Actions** | Calls your API, MCP servers and functions of the page it is embedded in, as the signed-in user. Writes ask the user first. |
| **Multi-tenant** | Each of your customers has separate chats, documents, instructions and limits. |
| **Your model** | OpenAI, Claude on Amazon Bedrock, the Anthropic API, or a local model with Ollama. |
| **API first** | Everything the chat panel does is a documented HTTP API. |

## Quick start

**Requirements:** Docker with Compose 2.20 or newer (`docker compose version`) and about 4 GB of free memory.

1. **Get a trial key** at [launchpadstudio.net/assistant/trial](https://launchpadstudio.net/assistant/trial). It is shown at once and lasts 14 days.

2. **Configure.**

   ```bash
   git clone https://github.com/Farmoi-Oy/ai-assistant-demo && cd ai-assistant-demo
   cp .env.example .env
   ```

   In `.env`, set `AIA_LICENSE_KEY` and `AIA_OPENAI_API_KEY`. For another provider, see [Choose a model](#choose-a-model).

3. **Start.**

   ```bash
   docker compose up -d --wait
   ```

   The first start downloads the images (a few minutes) and indexes the sample documents.

4. **Open [localhost:8080](http://localhost:8080).**

## Try it

The playground is a plain page with the assistant embedded. Its left panel switches the signed-in user and lists prompts to copy.

| Try | Ask | What happens |
| --- | --- | --- |
| Knowledge | *What can I spend on a hotel in Berlin?* | An answer with a citation from [`knowledge/acme/`](knowledge/acme) |
| Your API | *Save a note: call the Berlin hotel on Friday* | Asks you to confirm, then calls the sample API. Check with *What are my notes?* |
| MCP server | *What time is it in Tokyo?* | Calls `current_datetime` on the sample MCP server |
| Page tools | *Make this page green* · *Show a banner saying the release is ready* | The page itself changes. The banner asks first |
| Roles | Sign in as Ada, ask *What is the salary band for a senior engineer?* | Ada (admin) gets the answer. Alice (member) cannot read the managers' folder |
| Tenants | Any question, as Bob | Bob's company (`globex`) has its own documents, notes and chats |

| User | Token | Tenant | Roles |
| --- | --- | --- | --- |
| Alice | `dev-acme-member` | acme | member |
| Ada | `dev-acme-admin` | acme | member, admin |
| Bob | `dev-globex-member` | globex | member |

**API:** [localhost:8002/api/v1/docs](http://localhost:8002/api/v1/docs). Click *Authorize* and use a token above.

**Docs:** embedding, identity, tools, knowledge and deployment are at [ai-assistant-docs.launchpadstudio.net](https://ai-assistant-docs.launchpadstudio.net/latest/).

**Traces:** uncomment the three `AIA_LANGFUSE_` lines in `.env`, then run `docker compose --profile tracing up -d --wait`. Each run's model calls, tool calls, passages and token counts are at [localhost:3001](http://localhost:3001) (`dev@example.com` / `dev-password`).

## How it fits together

```mermaid
flowchart LR
  page["Your page<br/>playground :8080"] -- "embed.js + user token" --> web["Chat panel<br/>web-host :8005"]
  web --> api["Platform API :8002"]
  api --> id["Identity endpoint<br/>mock-identity"]
  api --> agent["Agent service"]
  agent --> model[("Your model")]
  agent -- "as the user" --> tools["Your API + MCP server<br/>sample-tools"]
  agent --> db[("Postgres + pgvector")]
  docs["knowledge/"] --> s3[("Document storage")] --> ingest["Ingest worker"] --> db
```

| Service | What it is | In production |
| --- | --- | --- |
| `playground` | A page that embeds the assistant ([`playground/index.html`](playground/index.html)) | Your product |
| `web-host` | The chat panel (`/embed`) and the script that connects a page to it (`/embed.js`) | Ours |
| `platform-service` | The public API: chats, runs, documents, privacy | Ours |
| `agent-service` | Runs the assistant: model, tools, knowledge search | Ours |
| `ingest-worker` | Reads, chunks and indexes documents | Ours |
| `mock-identity` | Says who a token belongs to | Your endpoint |
| `sample-tools` | A sample API and MCP server ([`sample-tools/server.py`](sample-tools/server.py)) | Your APIs and MCP servers |
| `knowledge` | Copies [`knowledge/`](knowledge) into document storage, then exits | Your documents |
| `postgres`, `aws-emulator` | Database and local S3 | Your cloud's |

Ports listen on `127.0.0.1` only. In production the same images run on your own servers: your cloud account, your cluster or on-premises.

## Make it yours

### Documents

Put files in `knowledge/<tenant>/` and run `docker compose up knowledge`. They are indexed within seconds. Files under `managers/` are for the `admin` role only (`knowledge_roles` in [`config/tenant-settings.json`](config/tenant-settings.json)). Delete the samples to try only your own.

### Instructions and limits

[`config/tenant-settings.json`](config/tenant-settings.json) holds, per tenant, the instructions (two or three sentences about your product go a long way), token caps and folder access. Run `docker compose restart` after a change.

### Tools

| Kind | Where | Example |
| --- | --- | --- |
| Your HTTP API | A manifest per API, listed in [`config/tools.json`](config/tools.json) | [`config/notes-skill.json`](config/notes-skill.json) |
| MCP server | A URL in [`config/tools.json`](config/tools.json) | The `sample` source in the same file |
| Page tools | Functions of the embedding page, sent with each message | `hostFunctions` in [`playground/index.html`](playground/index.html) |

Server tools receive the verified tenant and user in the `X-Assistant-Tenant` and `X-Assistant-User` headers, or the user's own token with `"auth": {"mode": "user_token"}`. Run `docker compose restart` after changing `config/`. To change the sample server, edit [`sample-tools/server.py`](sample-tools/server.py) and run `docker compose up -d --build sample-tools`.

### Embedding

```html
<iframe id="assistant" src="https://assistant.example.com/embed"></iframe>
<script type="module">
  import { connectAssistantFrame } from "https://assistant.example.com/embed.js";

  connectAssistantFrame(document.getElementById("assistant"), {
    assistantOrigin: "https://assistant.example.com",
    getToken: () => currentUser.token, // your signed-in user's own token
    hostFunctions: [],                 // optional page tools
  });
</script>
```

Add your page's origin to `allowedOrigins` in [`config/assistant.config.json`](config/assistant.config.json). The same file sets the name, colors and suggested prompts.

### Identity

The assistant has no login of its own. It sends the user's token to one endpoint of yours, which answers who the user is:

```json
{
  "user_id": "u_alice",
  "tenant_id": "acme",
  "roles": ["member"],
  "display_name": "Alice",
  "expires_at": "2026-12-31T12:00:00Z"
}
```

Set `AIA_IDENTITY_URL` in `compose.yaml` to your endpoint. The InvenTree example below has a complete one.

### Settings

Step 3 of `.env` lists the useful settings with their defaults: knowledge search, tools, token caps, run limits, uploads and tracing. `AIA_VERSION` pins a release; see the [releases](../../releases) for what changed.

## Choose a model

Copy one preset from [`presets/`](presets) over step 2 of `.env`.

| Preset | You need | Notes |
| --- | --- | --- |
| [`openai`](presets/openai.env) *(default)* | An OpenAI key | Quickest: one key for chat and documents |
| [`anthropic`](presets/anthropic.env) | An Anthropic key and an OpenAI key | Best answers and tool use. OpenAI embeds the documents |
| [`bedrock`](presets/bedrock.env) | An AWS access key, with the model and Titan embeddings enabled | Closest to production on AWS. Steps are in the preset |
| [`ollama`](presets/ollama.env) | About 8 GB more memory | Fully local. Start with `docker compose --profile ollama up -d --wait`. Weaker with tools |

After changing the embedding model, re-index: `docker compose down -v`, then start again.

## Optional: see it inside a real app (InvenTree)

> **Opt-in.** This runs [InvenTree](https://inventree.org), an open-source inventory system (MIT), with its demo dataset and the assistant docked beside it. It needs about 4 GB more memory, and the first start takes 5 to 10 minutes. InvenTree is an independent project, not affiliated with Launchpad Studio.

```bash
inventree/run.sh                                # start; uses the same .env
inventree/reset.sh                              # restore the starting data
docker compose -f inventree/compose.yaml down   # stop; add -v to delete everything
```

Open [build order BO0011](http://localhost:8100/assistant/web/manufacturing/build-order/11) and sign in as `purchaser` / `purchaser-demo-1`.

| Ask | What happens |
| --- | --- |
| *Can we build 20 more of this?* | Checks the bill of materials against stock and lists the short parts |
| *What's our reorder rule for these?* | Answers from the company's reorder policy, with a citation |
| *Order the missing parts from our preferred supplier.* | A confirm card, then a purchase order in InvenTree |
| *Show me everything below minimum stock.* | Opens InvenTree's parts table, filtered |
| Sign in as `viewer` and ask it to order | Explains that the role does not allow it |

The other logins are `viewer`, `planner` and `admin`, each with the password `<login>-demo-1`. Use a strong model here, such as Claude through Anthropic or Bedrock.

[`inventree/`](inventree) is a complete reference integration:

| Part | File |
| --- | --- |
| Identity endpoint: InvenTree user to tenant and roles | [`plugin/inventree_ai_assistant/identity.py`](inventree/plugin/inventree_ai_assistant/identity.py) |
| Server tools over InvenTree's API, as the user | [`plugin/inventree_ai_assistant/tools.py`](inventree/plugin/inventree_ai_assistant/tools.py) |
| Page tools: read the current page, open tables and forms | [`shell/inventree.ts`](inventree/shell/inventree.ts), [`shell/forms.ts`](inventree/shell/forms.ts) |
| The dock beside the app | [`shell/shell.ts`](inventree/shell/shell.ts) |
| Instructions, tools and roles | [`config/`](inventree/config) |

## Troubleshooting

First look at the logs. Most problems show up in the agent or the ingest worker:

```bash
docker compose ps                                     # which service is unhealthy
docker compose logs -f agent-service ingest-worker    # model, tool and indexing errors
```

<details>
<summary><b>Compose says <code>depends_on</code> or <code>required</code> is invalid</b></summary>

The kit needs Docker Compose 2.20 or newer. Check with `docker compose version` and update Docker Desktop or the Compose plugin.
</details>

<details>
<summary><b>An image fails to download</b></summary>

Run `docker compose pull`. If you set `AIA_REGISTRY` or `AIA_VERSION` in `.env`, check them or remove them.
</details>

<details>
<summary><b>The license is invalid or has expired</b></summary>

Check that `AIA_LICENSE_KEY` holds the whole key on one line, then run `docker compose up -d`. For more time, [book a pilot](https://launchpadstudio.net/assistant).
</details>

<details>
<summary><b>The assistant says it found nothing in the documents</b></summary>

1. Check the documents were indexed: `docker compose logs ingest-worker`.
2. Each model scores passages differently, and passages under `AIA_KNOWLEDGE_MIN_SCORE` are dropped. The presets set a value that works. If answers still miss, lower it (try `0.2`), then `docker compose up -d`.
3. Some folders are for certain roles only. The salary bands are for admins: sign in as Ada.
4. After changing the embedding model, re-index: `docker compose down -v`, then start again.
</details>

<details>
<summary><b>Bedrock: "The config profile could not be found"</b></summary>

The containers do not read `~/.aws`. Put an access key in `.env` (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, and `AWS_SESSION_TOKEN` for temporary keys) and remove `AWS_PROFILE`. With AWS SSO, `aws configure export-credentials --format env` prints the values.
</details>

<details>
<summary><b>Bedrock: "on-demand throughput isn't supported"</b></summary>

Use an inference-profile id with the region prefix, such as `eu.amazon.nova-2-lite-v1:0`, in `AIA_BEDROCK_MODEL`. To list yours:

```bash
aws bedrock list-inference-profiles --region eu-central-1 --query 'inferenceProfileSummaries[].inferenceProfileId'
```
</details>

<details>
<summary><b>Bedrock: "extraneous key [cachePoint] is not permitted"</b></summary>

The model does not support prompt caching. Set `AIA_BEDROCK_PROMPT_CACHE=false`. Keep it `true` only for Claude models.
</details>

<details>
<summary><b>Bedrock: AccessDenied</b></summary>

Enable both the chat model and Titan Text Embeddings V2 in the Bedrock console, in the region set in `.env`. Check the key with:

```bash
aws bedrock-runtime converse --region eu-central-1 --model-id <model> --messages '[{"role":"user","content":[{"text":"hi"}]}]'
```
</details>

<details>
<summary><b>Ollama: cannot connect, or the model is not found</b></summary>

Start with `docker compose --profile ollama up -d --wait`. The first start downloads the models (several GB): follow it with `docker compose logs -f ollama-pull`. On a CPU, the first answer can take a minute.

To use an Ollama already running on your machine, set `AIA_OLLAMA_BASE_URL=http://host.docker.internal:11434` in `.env`, start Ollama with `OLLAMA_HOST=0.0.0.0`, and `ollama pull` the two models named in `.env`.
</details>

<details>
<summary><b>A port is already in use</b></summary>

The kit uses 8080, 8002, 8005 and 4566 (InvenTree adds 8100, 8105 and 8106). Stop the other program, or change the left-hand port under `ports:` in the compose file.
</details>

<details>
<summary><b>Anything else</b></summary>

`docker compose logs <service>` shows why a service failed. Still stuck? [Open an issue](../../issues) with the output.
</details>

## Stop and reset

```bash
docker compose down      # stop, keep chats and documents
docker compose down -v   # stop and delete everything
```

## After the trial

When the key expires, the assistant stops taking new questions, and your data stays where it is.

To run it for your users, [book a pilot](https://launchpadstudio.net/assistant): four weeks on one of your real workflows, with our help, credited against setup. Licenses are a flat yearly price per product, with unlimited users.

## Privacy

Everything runs on your machine. Your data goes only to the model provider you configure, and the license check runs offline.

## License

The files in this repository are [MIT licensed](LICENSE). The container images are proprietary and licensed for evaluation under the [trial license](TRIAL-LICENSE.md) and our [Software License Terms](https://launchpadstudio.net/legal/eula).

---

<div align="center">
Made by <a href="https://launchpadstudio.net">Launchpad Studio</a> · Espoo, Finland
</div>
