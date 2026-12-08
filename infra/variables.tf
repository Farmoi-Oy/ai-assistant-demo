# One variables file per customer (see demo.tfvars.example). Nothing here is a secret except
# `usage_report_secret`, which is better given as TF_VAR_usage_report_secret.

variable "name" {
  description = "Prefix of every resource, and the value of the Project tag. Lower case, short."
  type        = string
  default     = "assistant"
}

variable "region" {
  description = "AWS region. It must offer the Bedrock models below."
  type        = string
}

variable "tags" {
  description = "Extra tags for every resource."
  type        = map(string)
  default     = {}
}

# ---------- Addresses and certificates ----------
# No DNS zone is managed here: the customer keeps DNS wherever it is, and creates the records of the
# `dns_records` output (scripts/up.sh prints them and waits for them).

variable "agent_hostname" {
  description = "For https between the services, the name the platform service reaches the agent service by, such as agent.assistant.example.com, in a domain the customer controls. Empty: plain http on the internal load balancer's own name, inside the VPC, and no domain is needed. Set it where the customer's policy requires encryption inside the VPC."
  type        = string
  default     = ""
}

variable "agent_certificate_arn" {
  description = "An issued ACM certificate in this region that covers agent_hostname, if the customer has one. Empty: a free ACM certificate is created and validated through DNS."
  type        = string
  default     = ""
  validation {
    condition     = var.agent_certificate_arn == "" || var.agent_hostname != ""
    error_message = "agent_certificate_arn needs agent_hostname."
  }
}

variable "public_hostname" {
  description = "The customer's public name for the assistant, such as assistant.example.com. Empty: CloudFront's own https://<id>.cloudfront.net."
  type        = string
  default     = ""
}

variable "public_certificate_arn" {
  description = "An issued ACM certificate in us-east-1 (where CloudFront takes them from) that covers public_hostname. Required with public_hostname."
  type        = string
  default     = ""
  validation {
    condition     = (var.public_hostname == "") == (var.public_certificate_arn == "")
    error_message = "Set public_hostname and public_certificate_arn together, or neither."
  }
  validation {
    condition     = var.public_certificate_arn == "" || can(regex("^arn:aws[a-z-]*:acm:us-east-1:", var.public_certificate_arn))
    error_message = "CloudFront takes certificates from us-east-1 only."
  }
}

variable "allowed_cidrs" {
  description = "Who may use the assistant, as IPv4 CIDRs, checked at CloudFront. No default, so opening it to the world is a decision: [\"0.0.0.0/0\"]. Restricted, the stack takes IPv4 viewers only. There is no WAF or rate limit; /embed and the web host's proxy are reachable without a token, and everything else needs one."
  type        = list(string)
  validation {
    condition     = alltrue([for c in var.allowed_cidrs : can(cidrnetmask(c))])
    error_message = "allowed_cidrs takes IPv4 CIDRs only, such as 203.0.113.0/24."
  }
}

variable "cloudfront_price_class" {
  description = "Which CloudFront edge locations serve the assistant. PriceClass_100 is North America and Europe."
  type        = string
  default     = "PriceClass_100"
}

# ---------- Images ----------

variable "image_tag" {
  description = "The version of every image. One tag for all of them (scripts/push-images.sh)."
  type        = string
}

variable "services_enabled" {
  description = "False creates the infrastructure with no running tasks, so images can be pushed and the database provisioned first (scripts/up.sh does the steps)."
  type        = bool
  default     = true
}

# ---------- Network ----------

variable "nat_gateway" {
  description = "Put tasks in private subnets behind a NAT gateway (about 33 USD a month). False runs them in public subnets with public addresses, reachable only from the load balancers, which is what the demo does."
  type        = bool
  default     = false
}

# ---------- Database ----------

variable "aurora_engine_version" {
  description = "Aurora PostgreSQL version. pgvector 0.8 (iterative index scans) needs 16.6 or later."
  type        = string
  default     = "16.14"
}

variable "aurora_min_acu" {
  description = "Smallest capacity of Aurora Serverless v2. 0 lets it pause when idle, with a cold start; the smallest always-on size is 0.5."
  type        = number
  default     = 0.5
}

variable "aurora_max_acu" {
  type    = number
  default = 2
}

variable "destroyable" {
  description = "True: terraform destroy removes everything, the database and the documents included, with no final snapshot. False keeps a final snapshot and protects the database. Use true for demos only."
  type        = bool
  default     = false
}

# ---------- Models ----------

variable "bedrock_model" {
  description = "Chat model or inference profile id, for example an eu.anthropic.* profile."
  type        = string
}

variable "bedrock_prompt_cache" {
  description = "Whether that model caches prompt prefixes (Claude and Nova do)."
  type        = bool
  default     = true
}

variable "embedding_model" {
  type    = string
  default = "amazon.titan-embed-text-v2:0"
}

variable "bedrock_resource_arns" {
  description = "What the services may invoke. The default is every foundation model and inference profile of the account; narrow it to the models above."
  type        = list(string)
  default     = []
}

# ---------- Who the users are ----------

variable "identity_url" {
  description = "The vendor's identity endpoint (https). Leave empty with deploy_mock_identity for a demo."
  type        = string
  default     = ""
  validation {
    condition     = var.identity_url == "" || startswith(lower(var.identity_url), "https://")
    error_message = "identity_url must be https: the user's token is sent to it."
  }
}

variable "deploy_mock_identity" {
  description = "Run the development identity endpoint, inside the VPC, which accepts the dev- tokens of dev/mock-identity. For demos and evals only: anyone who knows a token is that user."
  type        = bool
  default     = false
}

variable "admin_roles" {
  description = "Roles that read document status and run the privacy jobs (erase, export)."
  type        = list(string)
}

variable "cors_origins" {
  description = "Vendor pages that call the platform API straight from a browser (the component installed into their page). Bare origins."
  type        = list(string)
  default     = []
}

# ---------- Configuration files, as JSON (Fargate has no file mounts) ----------

variable "tools_config_json" {
  description = "The content of the tools config file (doc/tools.md). Empty: no tools."
  type        = string
  default     = ""
}

variable "hooks_config_json" {
  description = "The content of the hooks config file (doc/hooks.md). Empty: no hooks."
  type        = string
  default     = ""
}

variable "guardrails_config_json" {
  description = "The content of the guardrails config file (doc/guardrails.md). Empty: no guardrails."
  type        = string
  default     = ""
}

variable "retention_config_json" {
  description = "The content of the retention file (doc/privacy.md): how long chats, attachments and traces are kept, per tenant. Empty: nothing expires."
  type        = string
  default     = ""
}

variable "tenant_settings_config_json" {
  description = "The content of the tenant settings file (doc/limits.md): extra instructions, token caps and trace content, for all tenants and per tenant. Empty: the defaults. It travels as an ECS environment value (the task definition is limited to about 8 KB for all variables, and the text lands in Terraform state), so many tenants with long instructions will outgrow it; the way out is to read the file from S3 or Secrets Manager at start."
  type        = string
  default     = ""
}

variable "assistant_config_json" {
  description = "The content of the web host's config file (doc/web.md): theme and allowed origins of embedding pages. Empty: the defaults."
  type        = string
  default     = ""
}

variable "tool_internal_networks" {
  description = "CIDRs of the vendor's own servers that tools may reach. Never the VPC."
  type        = list(string)
  default     = []
}

variable "usage_report_url" {
  description = "The vendor's webhook for usage reports. Empty: no usage-reporter task."
  type        = string
  default     = ""
}

variable "kms_enabled" {
  description = "Encrypt the database, documents, queue, secrets, logs and image repositories with a customer-managed key (rotated yearly) instead of the AWS-managed defaults. Costs about 1 USD a month plus requests."
  type        = bool
  default     = false
}

variable "immutable_image_tags" {
  description = "Refuse to overwrite an image tag in the repositories of this stack. Every customer release has its own tag, so leave it true for a customer; the demo repeats a tag."
  type        = bool
  default     = false
}

variable "image_registry" {
  description = "Pull the images from this registry path instead of repositories of this stack: the vendor's registry (infra/distribution), such as 111111111111.dkr.ecr.eu-central-1.amazonaws.com/assistant-release. Empty: the stack makes its own repositories (scripts/push-images.sh)."
  type        = string
  default     = ""
}

variable "license_key" {
  description = "The license key we issued (doc/license.md). The agent refuses to start without a valid one. Not needed with marketplace_product_sku."
  type        = string
  sensitive   = true
  default     = ""
  validation {
    condition     = var.license_key != "" || var.marketplace_product_sku != ""
    error_message = "Set license_key, or marketplace_product_sku for an AWS Marketplace subscription."
  }
}

variable "marketplace_product_sku" {
  description = "For a buyer subscribed on AWS Marketplace: the product SKU. The license is then read from AWS License Manager with the agent's task role, and no license_key is needed."
  type        = string
  default     = ""
}

variable "usage_report_secret" {
  description = "The key that signs usage reports."
  type        = string
  default     = ""
  sensitive   = true
}

variable "extra_env" {
  description = "Further AIA_* settings for the Python services, such as AIA_USER_DAILY_HARD_TOKENS."
  type        = map(string)
  default     = {}
}

variable "sizes" {
  description = "CPU and memory per service (Fargate sizes), and how many tasks. Merged over the defaults."
  type        = map(object({ cpu = number, memory = number, count = number }))
  default     = {}
}

# ---------- Cost ----------

variable "budget_usd" {
  description = "Monthly budget, for the whole account and for the tagged stack. The stack's own floor is about 200 USD a month (see doc/deployment.md), so the default is that plus room for Bedrock. Alerts at 50 and 80 percent, and when the forecast passes the whole. A budget alerts and never stops anything: infra/scripts/destroy.sh does."
  type        = number
  default     = 250
}

variable "budget_email" {
  description = "Who the budget alerts go to."
  type        = string
}
