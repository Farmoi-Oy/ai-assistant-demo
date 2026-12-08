# Two monthly budgets that email when the bill nears the limit. Neither can stop anything: the
# teardown script does, and a demo is meant to be torn down once it has been shown.
#
# - "stack": only what carries the Project tag. Needs the Project cost allocation tag activated in
#   Billing, and it shows up to a day later. It does not see Bedrock tokens, which are untagged.
# - "account": everything in the account, Bedrock included, with no setup. Use a dedicated account
#   for the deployment, or the other workloads count too.

variable "name" { type = string }
variable "limit_usd" { type = number }
variable "email" { type = string }

locals {
  budgets = {
    stack   = [{ name = "TagKeyValue", values = [format("user:Project$%s", var.name)] }]
    account = []
  }
}

resource "aws_budgets_budget" "this" {
  for_each     = local.budgets
  name         = "${var.name}-${each.key}"
  budget_type  = "COST"
  limit_amount = tostring(var.limit_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  dynamic "cost_filter" {
    for_each = each.value
    content {
      name   = cost_filter.value.name
      values = cost_filter.value.values
    }
  }

  dynamic "notification" {
    for_each = [
      { threshold = 50, type = "ACTUAL" },
      { threshold = 80, type = "ACTUAL" },
      { threshold = 100, type = "FORECASTED" },
    ]
    content {
      comparison_operator        = "GREATER_THAN"
      threshold                  = notification.value.threshold
      threshold_type             = "PERCENTAGE"
      notification_type          = notification.value.type
      subscriber_email_addresses = [var.email]
    }
  }
}
