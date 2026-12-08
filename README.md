# Launchpad assistant: trial kit

Try the embeddable AI assistant for 14 days with your own model, your own documents and a sample
product to connect it to. Your data stays in your account or on your machine.

Two ways to run it, both with the same trial key from
https://launchpadstudio.net/assistant/trial (your e-mail is all it takes; the key appears at once):

- **In your own AWS account** (recommended): the same stack a customer runs, with Amazon Bedrock
  as the model. When the trial ends, subscribe on AWS Marketplace and keep the deployment.
- **On your laptop** with Docker: the quickest look, with OpenAI, Anthropic, Bedrock or a local
  Ollama model.

## In your AWS account

You need the AWS CLI signed in to your account, Terraform 1.10 or newer, and access to a Bedrock
chat model and `amazon.titan-embed-text-v2:0` in your region (Bedrock console, "Model access").
The stack costs about 7 USD a day plus the model.

```bash
git clone https://github.com/Farmoi-Oy/launchpad-trial-kit && cd launchpad-trial-kit
infra/scripts/create-state-bucket.sh my-assistant-trial-state eu-central-1   # once
terraform -chdir=infra init -backend-config=bucket=my-assistant-trial-state \
  -backend-config=region=eu-central-1 -backend-config=key=trial/terraform.tfstate
cp infra/trial.tfvars.example trial.tfvars                                    # set region, model, e-mail
export TF_VAR_license_key=aia1...                                             # your trial key
infra/scripts/up.sh --no-build trial.tfvars
```

It takes about 20 minutes and prints the assistant's URLs. The dev tokens listed under "Start"
below are its users. `infra/scripts/destroy.sh trial.tfvars` removes everything.

**To buy:** subscribe to the Launchpad assistant on AWS Marketplace, set
`marketplace_product_sku` in `trial.tfvars` in place of the key, and run `up.sh --no-build` again.
Your data and settings stay.

## On your laptop

### What you need

- Docker with Compose v2, about 4 GB of free memory (8 GB more for a local model).
- Your trial key (above).
- A model. Pick the preset that fits what you have:

| Preset | Keys you need | Notes |
| --- | --- | --- |
| `openai` (default) | one OpenAI key | Quickest start: chat and documents on one key |
| `bedrock` | none beyond your AWS account | Enable the model in the Bedrock console first; closest to production |
| `anthropic` | an Anthropic key and an OpenAI key | Best answers; Anthropic has no embeddings, so documents use OpenAI |
| `ollama` | none | Runs locally; slower and weaker with tools, needs ~8 GB more memory |

### Start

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

### Explore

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

### Stop, reset

`docker compose down` stops it and keeps your data; `docker compose down -v` deletes it.

## After the trial

After 14 days the assistant stops taking new questions; your chats and documents stay. To keep
it, subscribe on AWS Marketplace (above). For help fitting it to one of your real workflows,
book a pilot: https://launchpadstudio.net/assistant. A pilot is four weeks with our help,
credited against setup.

## Terms

This kit's files (compose file, Terraform, presets, configs, this README) are MIT licensed: change them as
you like. The images they run are not: they are licensed to you for evaluation under
[TRIAL-LICENSE.md](TRIAL-LICENSE.md).
