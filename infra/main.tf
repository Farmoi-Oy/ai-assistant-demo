# The whole stack. See doc/deployment.md for what it builds, what it costs and how to run it.

check "identity_endpoint_is_chosen" {
  assert {
    condition     = var.identity_url != "" || var.deploy_mock_identity
    error_message = "Set identity_url to the vendor's identity endpoint, or deploy_mock_identity for a demo."
  }
}

locals {
  kms_key_arn = one(module.kms[*].key_arn) # null without a customer-managed key
  # The guardrail the agent may apply: the one its config names, nothing else. Empty: none.
  guardrail_id = var.guardrails_config_json == "" ? "" : jsondecode(var.guardrails_config_json).guardrail_id

  public_url = module.edge.public_url
  # Without agent_hostname the agent hop is http inside the VPC (doc/deployment.md).
  agent_https  = var.agent_hostname != ""
  identity_url = var.identity_url != "" ? var.identity_url : module.edge.identity_url

  # Settings of every Python service. The roles and the model are the vendor's choice; the
  # addresses and names come from what Terraform built, so no setting can drift from it.
  app_env = merge(
    {
      AIA_PROFILE               = "aws"
      AIA_AWS_REGION            = var.region
      AIA_S3_BUCKET             = module.data.bucket_name
      AIA_INGEST_QUEUE          = module.data.queue_name
      AIA_IDENTITY_URL          = local.identity_url
      AIA_AGENT_URL             = module.edge.agent_url
      AIA_INTERNAL_HTTP_ALLOWED = tostring(!local.agent_https)
      AIA_ADMIN_ROLES           = join(",", var.admin_roles)
      AIA_BEDROCK_MODEL         = var.bedrock_model
      AIA_BEDROCK_PROMPT_CACHE  = tostring(var.bedrock_prompt_cache)
      AIA_EMBEDDING_MODEL       = var.embedding_model
      # Both services read it: each lets its own data expire (doc/privacy.md).
      AIA_RETENTION_CONFIG_JSON = var.retention_config_json
      # Both read it too: the agent for caps and instructions, the platform for trace content.
      AIA_TENANT_SETTINGS_CONFIG_JSON = var.tenant_settings_config_json
    },
    var.extra_env
  )
  agent_env = {
    AIA_TOOLS_CONFIG_JSON      = var.tools_config_json
    AIA_HOOKS_CONFIG_JSON      = var.hooks_config_json
    AIA_GUARDRAILS_CONFIG_JSON = var.guardrails_config_json
    AIA_TOOL_INTERNAL_NETWORKS = join(",", var.tool_internal_networks)
  }
  # A Marketplace buyer's license comes from AWS License Manager instead of a key.
  marketplace_env = var.marketplace_product_sku == "" ? {} : { AIA_MARKETPLACE_PRODUCT_SKU = var.marketplace_product_sku }
  platform_env = {
    AIA_CORS_ORIGINS = join(",", var.cors_origins)
  }
  web_env = {
    # The web host reaches the platform API the way any browser does.
    PLATFORM_URL          = local.public_url
    ASSISTANT_CONFIG_JSON = var.assistant_config_json
  }
}

module "network" {
  source        = "./modules/network"
  name          = var.name
  nat_gateway   = var.nat_gateway
  internal_port = local.agent_https ? 443 : 80
}

module "kms" {
  count       = var.kms_enabled ? 1 : 0
  source      = "./modules/kms"
  name        = var.name
  region      = var.region
  destroyable = var.destroyable
}

module "data" {
  source             = "./modules/data"
  name               = var.name
  private_subnet_ids = module.network.private_subnet_ids
  database_sg_id     = module.network.database_sg_id
  engine_version     = var.aurora_engine_version
  min_acu            = var.aurora_min_acu
  max_acu            = var.aurora_max_acu
  destroyable        = var.destroyable
  kms_key_arn        = local.kms_key_arn
  upload_origins     = distinct(concat([local.public_url], var.cors_origins))
  alarm_email        = var.budget_email
}

module "edge" {
  source                 = "./modules/edge"
  name                   = var.name
  vpc_id                 = module.network.vpc_id
  public_subnet_ids      = module.network.public_subnet_ids
  private_subnet_ids     = module.network.private_subnet_ids
  alb_public_sg_id       = module.network.alb_public_sg_id
  alb_internal_sg_id     = module.network.alb_internal_sg_id
  agent_hostname         = var.agent_hostname
  agent_certificate_arn  = var.agent_certificate_arn
  public_hostname        = var.public_hostname
  public_certificate_arn = var.public_certificate_arn
  allowed_cidrs          = var.allowed_cidrs
  price_class            = var.cloudfront_price_class
  mock_identity          = var.deploy_mock_identity
}

module "services" {
  source                = "./modules/services"
  name                  = var.name
  region                = var.region
  image_tag             = var.image_tag
  enabled               = var.services_enabled
  subnet_ids            = module.network.task_subnet_ids
  assign_public_ip      = module.network.assign_public_ip
  service_sg_ids        = module.network.service_sg_ids
  target_group_arns     = module.edge.target_group_arns
  database_secret_arns  = module.data.database_secret_arns
  bucket_name           = module.data.bucket_name
  bucket_arn            = module.data.bucket_arn
  queue_name            = module.data.queue_name
  queue_arn             = module.data.queue_arn
  agent_url             = module.edge.agent_url
  mock_identity         = var.deploy_mock_identity
  bedrock_resource_arns = var.bedrock_resource_arns
  bedrock_model         = var.bedrock_model
  embedding_model       = var.embedding_model
  app_env               = local.app_env
  agent_env             = merge(local.agent_env, local.marketplace_env)
  guardrail_id          = local.guardrail_id
  kms_key_arn           = local.kms_key_arn
  immutable_image_tags  = var.immutable_image_tags
  image_registry        = var.image_registry
  platform_env          = local.platform_env
  web_env               = local.web_env
  usage_report_url      = var.usage_report_url
  usage_report_secret   = var.usage_report_secret
  license_key           = var.license_key
  marketplace           = var.marketplace_product_sku != ""
  sizes                 = var.sizes

  # A service may only be created once its target group hangs on a listener.
  depends_on = [module.edge, module.data]
}

module "budget" {
  source    = "./modules/budget"
  name      = var.name
  limit_usd = var.budget_usd
  email     = var.budget_email
}
