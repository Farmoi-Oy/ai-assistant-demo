# Aurora Serverless v2 (PostgreSQL with pgvector), the document bucket, the ingest queue with its
# dead-letter queue, and the secrets that hold the database passwords.

variable "name" { type = string }
variable "private_subnet_ids" { type = list(string) }
variable "database_sg_id" { type = string }
variable "engine_version" { type = string }
variable "min_acu" { type = number }
variable "max_acu" { type = number }
variable "destroyable" { type = bool }
variable "kms_key_arn" {
  description = "The customer-managed key everything is encrypted with. Null: the AWS-managed defaults."
  type        = string
  default     = null
}
variable "upload_origins" {
  description = "Origins whose pages upload straight to the bucket."
  type        = list(string)
}
variable "alarm_email" {
  description = "Who the alarms (documents in the dead-letter queue) are mailed to; empty creates the topic only."
  type        = string
  default     = ""
}
variable "ingest_max_receives" {
  type    = number
  default = 3
}

data "aws_caller_identity" "current" {}

locals {
  database = "aia"
  # Each service connects as its own least-privilege role; aia_owner only migrates.
  roles = ["aia_owner", "agent_rw", "platform_rw", "ingest_rw", "reporter_rw"]
  queue = "${var.name}-ingest"
}

# ---------- Aurora ----------

resource "aws_db_subnet_group" "this" {
  name       = var.name
  subnet_ids = var.private_subnet_ids
}

resource "random_password" "admin" {
  length  = 32
  special = false
}

resource "random_password" "role" {
  for_each = toset(local.roles)
  length   = 32
  special  = false # goes into a URL
}

resource "aws_rds_cluster" "this" {
  cluster_identifier     = var.name
  engine                 = "aurora-postgresql"
  engine_mode            = "provisioned"
  engine_version         = var.engine_version
  database_name          = local.database
  master_username        = "aia_admin"
  master_password        = random_password.admin.result
  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [var.database_sg_id]
  storage_encrypted      = true
  kms_key_id             = var.kms_key_arn

  skip_final_snapshot       = var.destroyable
  final_snapshot_identifier = var.destroyable ? null : "${var.name}-final"
  deletion_protection       = !var.destroyable
  backup_retention_period   = var.destroyable ? 1 : 7
  apply_immediately         = true

  # The key an Aurora cluster is encrypted with cannot change: a different kms_key_id would
  # replace the cluster and its data. So the first apply decides, and a later change of
  # kms_enabled is left alone here and reported by the check below.
  lifecycle {
    ignore_changes = [kms_key_id]
  }

  serverlessv2_scaling_configuration {
    min_capacity = var.min_acu
    max_capacity = var.max_acu
  }
}

# Shown by plan and apply when kms_enabled was changed after the database existed. To change it,
# restore a snapshot into a new cluster encrypted with the key.
check "database_encryption_matches_kms_enabled" {
  assert {
    condition     = var.kms_key_arn == null ? true : aws_rds_cluster.this.kms_key_id == var.kms_key_arn
    error_message = "The database was created with another key than kms_key. kms_enabled must be chosen at the first apply: an existing database stays encrypted as it was until it is restored from a snapshot into a new cluster."
  }
}

resource "aws_rds_cluster_instance" "this" {
  identifier         = "${var.name}-1"
  cluster_identifier = aws_rds_cluster.this.id
  engine             = aws_rds_cluster.this.engine
  engine_version     = aws_rds_cluster.this.engine_version
  instance_class     = "db.serverless"
}

# A role's secret holds its whole connection URL, which is what a service reads (AIA_DATABASE_URL)
# and what the provisioning task reads to set the role's password. sslmode=require encrypts it.
resource "aws_secretsmanager_secret" "database" {
  for_each                = toset(concat(["admin"], local.roles))
  name                    = "${var.name}/database/${each.key}"
  kms_key_id              = var.kms_key_arn
  recovery_window_in_days = 0 # a removed stack must leave nothing, not a secret held for a week
}

resource "aws_secretsmanager_secret_version" "database" {
  for_each  = aws_secretsmanager_secret.database
  secret_id = each.value.id
  secret_string = format(
    "postgresql://%s:%s@%s:5432/%s?sslmode=require",
    each.key == "admin" ? "aia_admin" : each.key,
    each.key == "admin" ? random_password.admin.result : random_password.role[each.key].result,
    aws_rds_cluster.this.endpoint,
    local.database,
  )
}

# ---------- Documents ----------

resource "aws_s3_bucket" "documents" {
  bucket        = "${var.name}-documents-${data.aws_caller_identity.current.account_id}"
  force_destroy = var.destroyable
}

resource "aws_s3_bucket_public_access_block" "documents" {
  bucket                  = aws_s3_bucket.documents.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "documents" {
  bucket = aws_s3_bucket.documents.id
  rule {
    # A bucket key keeps the number of requests to the key (and its cost) low.
    bucket_key_enabled = var.kms_key_arn != null
    apply_server_side_encryption_by_default {
      sse_algorithm     = var.kms_key_arn == null ? "AES256" : "aws:kms"
      kms_master_key_id = var.kms_key_arn
    }
  }
}

# Nothing may reach the bucket over plain http.
data "aws_iam_policy_document" "documents" {
  statement {
    sid       = "TlsOnly"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.documents.arn, "${aws_s3_bucket.documents.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "documents" {
  bucket     = aws_s3_bucket.documents.id
  policy     = data.aws_iam_policy_document.documents.json
  depends_on = [aws_s3_bucket_public_access_block.documents]
}

# The browser sends a file straight to the bucket with a presigned URL.
resource "aws_s3_bucket_cors_configuration" "documents" {
  bucket = aws_s3_bucket.documents.id
  cors_rule {
    allowed_methods = ["PUT"]
    allowed_origins = var.upload_origins
    allowed_headers = ["*"]
    max_age_seconds = 3000
  }
}

# The platform service deletes an upload that was never completed (the sweeper). This is the net
# under it for what S3 itself leaves behind: parts of a multipart upload that never finished.
resource "aws_s3_bucket_lifecycle_configuration" "documents" {
  bucket = aws_s3_bucket.documents.id
  rule {
    id     = "abort-incomplete-multipart"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload { days_after_initiation = 1 }
  }
}

# ---------- Queue ----------

resource "aws_sqs_queue" "dead_letter" {
  name                      = "${local.queue}-dlq" # the name the SQS adapter derives
  message_retention_seconds = 1209600
  kms_master_key_id         = var.kms_key_arn
}

# A message in the dead-letter queue is a document whose worker died on it three times (issue #82):
# the platform's sweep fails the document, and this tells an operator that it happened.
resource "aws_sns_topic" "alarms" {
  name = "${var.name}-alarms"
}

resource "aws_sns_topic_subscription" "alarm_email" {
  count     = var.alarm_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

resource "aws_cloudwatch_metric_alarm" "ingest_dead_letters" {
  alarm_name          = "${var.name}-ingest-dead-letters"
  alarm_description   = "Documents the ingest worker could not finish are in ${aws_sqs_queue.dead_letter.name}."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = aws_sqs_queue.dead_letter.name }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alarms.arn]
}

resource "aws_sqs_queue" "ingest" {
  name              = local.queue
  kms_master_key_id = var.kms_key_arn
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dead_letter.arn
    maxReceiveCount     = var.ingest_max_receives
  })
}

# Whoever puts a file in a tenant's `knowledge/` folder, replaces it or deletes it tells the ingest
# worker through the same queue as everything else, and its sweep heals a notification that never
# came.
#
# Known cost: S3 filters on the start or the end of a key only, and the folder sits in the middle
# (`<tenant>/knowledge/`), so the bucket notifies for EVERY object: attachments, privacy exports and
# the flood of removals when a tenant is erased. The worker drops what is not knowledge, which costs
# one queue message and one receive each. Putting knowledge under a top-level `knowledge/<tenant>/`
# would allow a real prefix filter, but is a bigger change (keys, erase, export).
#
# `aws_s3_bucket_notification` and `aws_sqs_queue_policy` replace whatever else is set on the bucket
# or the queue: a later EventBridge or second notification must be added to these, not beside them.
#
# The key's statement for S3 (modules/kms) names the account, not this bucket, because the key
# cannot name a bucket that depends on it without a cycle. Do not "tighten" it to the bucket.
data "aws_iam_policy_document" "bucket_to_queue" {
  statement {
    sid       = "BucketNotifications"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.ingest.arn]
    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_s3_bucket.documents.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_sqs_queue_policy" "ingest" {
  queue_url = aws_sqs_queue.ingest.id
  policy    = data.aws_iam_policy_document.bucket_to_queue.json
}

resource "aws_s3_bucket_notification" "knowledge" {
  bucket = aws_s3_bucket.documents.id
  queue {
    queue_arn = aws_sqs_queue.ingest.arn
    events    = ["s3:ObjectCreated:*", "s3:ObjectRemoved:*"]
  }
  depends_on = [aws_sqs_queue_policy.ingest]
}

output "database_secret_arns" { value = { for k, s in aws_secretsmanager_secret.database : k => s.arn } }
output "bucket_name" { value = aws_s3_bucket.documents.bucket }
output "bucket_arn" { value = aws_s3_bucket.documents.arn }
output "queue_name" { value = aws_sqs_queue.ingest.name }
output "queue_arn" { value = aws_sqs_queue.ingest.arn }
output "cluster_endpoint" { value = aws_rds_cluster.this.endpoint }
