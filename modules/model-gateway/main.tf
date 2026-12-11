variable "name" {
  type = string
}
variable "guardrail_id" {
  type = string
}
variable "guardrail_arn" {
  type = string
}
variable "guardrail_version" {
  type = string
}
variable "approved_models" {
  type        = map(string)
  description = "alias => cross-region inference profile id"
}
variable "team_quotas" {
  type        = map(number)
  description = "team => monthly token quota"
}
variable "max_output_tokens" {
  type    = number
  default = 512
}
variable "tags" {
  type    = map(string)
  default = {}
}

data "aws_caller_identity" "me" {}
data "aws_region" "current" {}

locals {
  acct   = data.aws_caller_identity.me.account_id
  region = data.aws_region.current.region
  profile_arns = [for id in values(var.approved_models) :
  "arn:aws:bedrock:${local.region}:${local.acct}:inference-profile/${id}"]
  model_arns = [for id in values(var.approved_models) :
  "arn:aws:bedrock:*::foundation-model/${trimprefix(id, "us.")}"]
}

resource "aws_dynamodb_table" "usage" {
  name         = "${var.name}-usage"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "team"
  range_key    = "period"
  attribute {
    name = "team"
    type = "S"
  }
  attribute {
    name = "period"
    type = "S"
  }
  point_in_time_recovery {
    enabled = true
  }
  tags = var.tags
}

data "archive_file" "fn" {
  type        = "zip"
  source_file = "${path.module}/src/handler.py"
  output_path = "${path.module}/build/handler.zip"
}

data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "perms" {
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.fn.arn}:*"]
  }
  statement {
    sid       = "Tracing"
    actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
    resources = ["*"]
  }
  statement {
    sid       = "ApplyPlatformGuardrail"
    actions   = ["bedrock:ApplyGuardrail"]
    resources = [var.guardrail_arn]
  }
  statement {
    sid       = "InvokeApprovedModelsOnly"
    actions   = ["bedrock:InvokeModel"]
    resources = concat(local.profile_arns, local.model_arns)
  }
  statement {
    sid       = "UsageTable"
    actions   = ["dynamodb:GetItem", "dynamodb:UpdateItem"]
    resources = [aws_dynamodb_table.usage.arn]
  }
}

resource "aws_iam_role" "fn" {
  name               = "${var.name}-lambda"
  assume_role_policy = data.aws_iam_policy_document.trust.json
  tags               = var.tags
}

resource "aws_iam_role_policy" "fn" {
  name   = "least-privilege"
  role   = aws_iam_role.fn.id
  policy = data.aws_iam_policy_document.perms.json
}

resource "aws_cloudwatch_log_group" "fn" {
  name              = "/aws/lambda/${var.name}"
  retention_in_days = 14
  tags              = var.tags
}

resource "aws_lambda_function" "fn" {
  function_name                  = var.name
  role                           = aws_iam_role.fn.arn
  runtime                        = "python3.13"
  handler                        = "handler.handler"
  filename                       = data.archive_file.fn.output_path
  source_code_hash               = data.archive_file.fn.output_base64sha256
  timeout                        = 30
  memory_size                    = 256

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = {
      USAGE_TABLE       = aws_dynamodb_table.usage.name
      GUARDRAIL_ID      = var.guardrail_id
      GUARDRAIL_VERSION = var.guardrail_version
      APPROVED_MODELS   = jsonencode(var.approved_models)
      TEAM_QUOTAS       = jsonencode(var.team_quotas)
      MAX_OUTPUT_TOKENS = tostring(var.max_output_tokens)
    }
  }

  depends_on = [aws_cloudwatch_log_group.fn, aws_iam_role_policy.fn]
  tags       = var.tags
}

output "function_name" {
  value = aws_lambda_function.fn.function_name
}
output "function_arn" {
  value = aws_lambda_function.fn.arn
}
output "invoke_arn" {
  value = aws_lambda_function.fn.invoke_arn
}
output "usage_table" {
  value = aws_dynamodb_table.usage.name
}
