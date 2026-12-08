# One customer-managed key for everything the stack stores: the database, the document bucket, the
# queue, the secrets, the logs and the image repositories. Annual rotation is on. The customer
# controls it (and can revoke the assistant's access to all its data by disabling it), which is the
# point of having a key of their own instead of the AWS-managed defaults.

variable "name" { type = string }
variable "region" { type = string }
variable "destroyable" { type = bool }

data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "key" {
  # Access is given through IAM policies of the principals that use the key, as the account root
  # allows. Nobody gets a standing grant here beyond the account's own administrators.
  statement {
    sid       = "AccountAdministration"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
  # The bucket sends a notification to the encrypted ingest queue for every change in a tenant's
  # knowledge folder, and S3 can do that only if the key lets it.
  statement {
    sid       = "BucketNotificationsToTheQueue"
    actions   = ["kms:GenerateDataKey*", "kms:Decrypt"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
  # CloudWatch Logs encrypts a log group with a key only when the key's policy lets the service.
  statement {
    sid       = "LogGroupsOfTheStack"
    actions   = ["kms:Encrypt*", "kms:Decrypt*", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:Describe*"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["logs.${var.region}.amazonaws.com"]
    }
    condition {
      test     = "ArnLike"
      variable = "kms:EncryptionContext:aws:logs:arn"
      values   = ["arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/${var.name}/*"]
    }
  }
}

resource "aws_kms_key" "this" {
  description             = "${var.name}: database, documents, queue, secrets, logs and images"
  enable_key_rotation     = true
  deletion_window_in_days = var.destroyable ? 7 : 30
  policy                  = data.aws_iam_policy_document.key.json
}

resource "aws_kms_alias" "this" {
  name          = "alias/${var.name}"
  target_key_id = aws_kms_key.this.key_id
}

output "key_arn" { value = aws_kms_key.this.arn }
