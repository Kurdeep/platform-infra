variable "team" {
  type = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,15}$", var.team))
    error_message = "team: lowercase letters/digits only (AgentCore names disallow hyphens)."
  }
}

variable "agent_name" {
  type = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9_]{1,30}$", var.agent_name))
    error_message = "agent_name: lowercase letters, digits, underscore."
  }
}

variable "gateway_invoke_arns" {
  type        = list(string)
  default     = []
  description = "execute-api ARNs this agent may call (model gateway)"
}

variable "knowledge_base_arns" {
  type    = list(string)
  default = []
}

variable "tags" {
  type    = map(string)
  default = {}
}

data "aws_caller_identity" "me" {}
data "aws_region" "current" {}

locals {
  acct    = data.aws_caller_identity.me.account_id
  region  = data.aws_region.current.region
  runtime = "${var.team}_${var.agent_name}"
  lg      = "arn:aws:logs:${local.region}:${local.acct}:log-group:/aws/bedrock-agentcore/runtimes/${local.runtime}-*"
}

data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["bedrock-agentcore.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.acct]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:bedrock-agentcore:${local.region}:${local.acct}:*"]
    }
  }
}

data "aws_iam_policy_document" "perms" {
  statement {
    sid       = "PullOwnTeamImages"
    actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
    resources = ["arn:aws:ecr:${local.region}:${local.acct}:repository/agent-${var.team}-*"]
  }
  statement {
    sid       = "EcrToken"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    sid       = "OwnLogGroup"
    actions   = ["logs:CreateLogGroup", "logs:DescribeLogStreams", "logs:PutResourcePolicy"]
    resources = [local.lg]
  }
  statement {
    sid       = "OwnLogStreams"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${local.lg}:log-stream:*"]
  }
  statement {
    sid       = "DescribeLogGroups"
    actions   = ["logs:DescribeLogGroups"]
    resources = ["arn:aws:logs:${local.region}:${local.acct}:log-group:*"]
  }
  statement {
    sid = "Tracing"
    actions = ["xray:PutTraceSegments", "xray:PutTelemetryRecords",
    "xray:GetSamplingRules", "xray:GetSamplingTargets"]
    resources = ["*"]
  }
  statement {
    sid       = "AgentCoreMetrics"
    actions   = ["cloudwatch:PutMetricData"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "cloudwatch:namespace"
      values   = ["bedrock-agentcore"]
    }
  }
  statement {
    sid     = "WorkloadToken"
    actions = ["bedrock-agentcore:GetWorkloadAccessToken", "bedrock-agentcore:GetWorkloadAccessTokenForJWT"]
    resources = [
      "arn:aws:bedrock-agentcore:${local.region}:${local.acct}:workload-identity-directory/default",
      "arn:aws:bedrock-agentcore:${local.region}:${local.acct}:workload-identity-directory/default/workload-identity/${local.runtime}-*",
    ]
  }
  dynamic "statement" {
    for_each = length(var.gateway_invoke_arns) > 0 ? [1] : []
    content {
      sid       = "CallModelGateway"
      actions   = ["execute-api:Invoke"]
      resources = var.gateway_invoke_arns
    }
  }
  dynamic "statement" {
    for_each = length(var.knowledge_base_arns) > 0 ? [1] : []
    content {
      sid       = "ReadOwnKnowledgeBase"
      actions   = ["bedrock:Retrieve"]
      resources = var.knowledge_base_arns
    }
  }
  statement {
    sid       = "DenyDirectModelAccess"
    effect    = "Deny"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = ["*"]
  }
}

resource "aws_iam_role" "agent" {
  name               = "agentcore-${var.team}-${replace(var.agent_name, "_", "-")}"
  assume_role_policy = data.aws_iam_policy_document.trust.json
  tags               = var.tags
}

resource "aws_iam_role_policy" "agent" {
  name   = "least-privilege"
  role   = aws_iam_role.agent.id
  policy = data.aws_iam_policy_document.perms.json
}

output "role_arn" {
  value = aws_iam_role.agent.arn
}

output "runtime_name" {
  value = local.runtime
}
