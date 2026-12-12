variable "team_rate_limits" {
  type        = map(object({ rps = number, burst = number }))
  default     = {}
  description = "team => API Gateway throttling; teams not listed get 5 rps / 10 burst"
}

locals {
  teams  = toset(keys(var.team_quotas))
  limits = { for t in local.teams : t => lookup(var.team_rate_limits, t, { rps = 5, burst = 10 }) }
}

resource "aws_api_gateway_rest_api" "this" {
  name        = var.name
  description = "Internal model gateway: approved models, quotas, guardrails"
  endpoint_configuration {
    types = ["REGIONAL"]
  }
  tags = var.tags
}

resource "aws_api_gateway_resource" "teams" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = "teams"
}

resource "aws_api_gateway_resource" "team" {
  for_each    = local.teams
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.teams.id
  path_part   = each.key
}

resource "aws_api_gateway_resource" "invoke" {
  for_each    = local.teams
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.team[each.key].id
  path_part   = "invoke"
}

resource "aws_api_gateway_method" "invoke" {
  for_each      = local.teams
  rest_api_id   = aws_api_gateway_rest_api.this.id
  resource_id   = aws_api_gateway_resource.invoke[each.key].id
  http_method   = "POST"
  authorization = "AWS_IAM"
}

resource "aws_api_gateway_integration" "invoke" {
  for_each                = local.teams
  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_resource.invoke[each.key].id
  http_method             = aws_api_gateway_method.invoke[each.key].http_method
  type                    = "AWS_PROXY"
  integration_http_method = "POST"
  uri                     = aws_lambda_function.fn.invoke_arn
}

resource "aws_lambda_permission" "apigw" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.fn.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this.execution_arn}/*/POST/teams/*/invoke"
}

resource "aws_api_gateway_deployment" "this" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  triggers = {
    redeploy = sha1(jsonencode([
      aws_api_gateway_resource.team,
      aws_api_gateway_resource.invoke,
      aws_api_gateway_method.invoke,
      aws_api_gateway_integration.invoke,
    ]))
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "v1" {
  rest_api_id          = aws_api_gateway_rest_api.this.id
  deployment_id        = aws_api_gateway_deployment.this.id
  stage_name           = "v1"
  xray_tracing_enabled = true
  tags                 = var.tags
}

resource "aws_api_gateway_method_settings" "team" {
  for_each    = local.teams
  rest_api_id = aws_api_gateway_rest_api.this.id
  stage_name  = aws_api_gateway_stage.v1.stage_name
  method_path = "teams/${each.key}/invoke/POST"
  settings {
    throttling_rate_limit  = local.limits[each.key].rps
    throttling_burst_limit = local.limits[each.key].burst
  }
}

output "api_url" {
  value = aws_api_gateway_stage.v1.invoke_url
}

output "team_invoke_arns" {
  value = { for t in local.teams :
  t => "${aws_api_gateway_rest_api.this.execution_arn}/${aws_api_gateway_stage.v1.stage_name}/POST/teams/${t}/invoke" }
}
