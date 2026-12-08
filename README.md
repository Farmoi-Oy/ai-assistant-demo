# Launchpad assistant: trial kit

Run the embeddable AI assistant on your own machine for 14 days, with your own model, your own
documents and a sample product to connect it to. Everything runs locally in Docker; nothing is
sent to us.

## What you need

- Docker with Compose v2, about 4 GB of free memory (8 GB more for a local model).
- A trial key: enter your e-mail at https://launchpadstudio.net/assistant/trial and it is shown
  at once. No account, no waiting.
- A model. Pick the preset that fits what you have:

| Preset | Keys you need | Notes |
| --- | --- | --- |
| `openai` (default) | one OpenAI key | Quickest start: chat and documents on one key |
| `bedrock` | none beyond your AWS account | Enable the model in the Bedrock console first; closest to production |
| `anthropic` | an Anthropic key and an OpenAI key | Best answers; Anthropic has no embeddings, so documents use OpenAI |
| `ollama` | none | Runs locally; slower and weaker with tools, needs ~8 GB more memory |

## Start

About five minutes, plus the first image download.

```bash
git clone https://github.com/Farmoi-Oy/launchpad-trial-kit && cd launchpad-trial-kit
cp .env.example .env   # paste your trial key (step 1) and your OpenAI key (step 2)
docker compose up -d --wait
```

For another preset, copy its block from `presets/` over step 2 of `.env`. With the `ollama`
preset, start with `docker compose --profile ollama up -d --wait`.

Everything listens on 127.0.0.1 only. Your `~/.aws` is mounted read-only into the two services
that call a model (for the `bedrock` preset) and nowhere else.

Then open **http://localhost:8005/demo**: a sample product with the assistant embedded. Ask it
"what are my open tasks?" or "create a task to review the Q3 plan": writes ask you to confirm first.

The demo page switches between a member and an admin of the tenant `acme`. The API takes these
tokens too:

| Token | Tenant | Roles |
| --- | --- | --- |
| `dev-acme-member` | acme | member |
| `dev-acme-admin` | acme | member, admin |
| `dev-globex-member` | globex | member |

Tenants never see each other's chats, documents or tasks.

## Explore

| Try | Where |
| --- | --- |
| Another model or provider | `.env` step 2, or a block from `presets/` |
| What the assistant is told, per tenant; token caps | `config/tenant-settings.json` |
| Tools it may call (HTTP APIs, MCP servers) | `config/tools.json`, `config/demo-skill.json` |
| Knowledge search, tools, caps, run limits, tracing | `.env` step 3 (every setting with a hint) |
| The API your product would call | http://localhost:8002/docs (Authorize with a token above) |

After editing a file in `config/` run `docker compose restart`; after `.env`, `docker compose up -d`.

### Knowledge

Put documents (PDF, Word, Markdown, text) in a tenant's knowledge folder and the assistant answers
from them, citing the passage:

```bash
aws --endpoint-url http://localhost:4566 s3 cp handbook.pdf s3://aia-documents/acme/knowledge/
```

They are indexed within 30 seconds. Files under `knowledge/managers/` are readable only by the
`admin` role (`knowledge_roles` in `config/tenant-settings.json`): ask the member and the admin
the same question to see the difference. Users can also attach files to a chat.

Changing the embedding model (`AIA_EMBEDDING_MODEL`) needs the documents indexed again: start
fresh with `docker compose down -v` and copy them in once more.

### Hints for the best experience

- **Model.** Claude Sonnet (Anthropic or Bedrock) gives the best answers and tool use. Small local
  models answer well but call tools less reliably.
- **Instructions.** Two or three sentences about your product and its users in
  `instructions` go a long way.
- **Tools.** Point a skill manifest at your own product's API (copy `config/demo-skill.json`):
  the assistant then acts as the signed-in user, through your API's own permissions.
- **Knowledge.** Clean, current documents beat many documents. If answers cite unrelated text,
  raise `AIA_KNOWLEDGE_MIN_SCORE`.

## Stop, reset

`docker compose down` stops it and keeps your data; `docker compose down -v` deletes it.

## After the trial

The license ends after 14 days: new questions are refused, nothing else changes. To keep it, or
to run it in your own cloud for your users, book a pilot: https://launchpadstudio.net/assistant.
A pilot is four weeks on one of your real workflows, with our help, credited against setup.

## Terms

This kit's files (compose file, presets, configs, this README) are MIT licensed: change them as
you like. The images they run are not: they are licensed to you for evaluation under
[TRIAL-LICENSE.md](TRIAL-LICENSE.md).
