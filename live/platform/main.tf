terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.20"
    }
  }
  backend "s3" {
    bucket       = "tfstate-816069160421-usw2"
    key          = "platform/terraform.tfstate"
    region       = "us-west-2"
    encrypt      = true
    use_lockfile = true
  }
}

module "tags" {
  source      = "../../modules/tagging"
  team        = "platform"
  application = "shared-platform"
  owner_email = "you@example.com"
}

provider "aws" {
  region = "us-west-2"
  default_tags {
    tags = module.tags.tags
  }
}

output "platform_tags" {
  value = module.tags.tags
}

module "platform_budget" {
  source            = "../../modules/team-budget"
  team              = "platform"
  monthly_limit_usd = 10
  alert_emails      = ["you@example.com"]
  tags              = module.tags.tags
}

output "platform_budget" {
  value = module.platform_budget.budget_name
}


module "smoke_agent_role" {
  source     = "../../modules/agent-role"
  team       = "platform"
  agent_name = "smoke"
  tags       = module.tags.tags
}

output "smoke_role_arn" {
  value = module.smoke_agent_role.role_arn
}

module "guardrail" {
  source = "../../modules/guardrail"
  name   = "platform-default"
  tags   = module.tags.tags
}

output "guardrail_id" {
  value = module.guardrail.guardrail_id
}

output "guardrail_version" {
  value = module.guardrail.guardrail_version
}

module "gateway" {
  source            = "../../modules/model-gateway"
  name              = "model-gateway"
  guardrail_id      = module.guardrail.guardrail_id
  guardrail_arn     = module.guardrail.guardrail_arn
  guardrail_version = module.guardrail.guardrail_version
  approved_models = {
    "nova-micro" = "us.amazon.nova-micro-v1:0"
    "nova-lite"  = "us.amazon.nova-lite-v1:0"
  }
  team_quotas = {
    platform = 100000
    finance  = 50000
    it       = 2000 # small on purpose for the quota demo
  }
  tags = module.tags.tags
  team_rate_limits = {
    it = { rps = 1, burst = 1 } # tight on purpose for the throttle demo
  }
}

output "gateway_function" {
  value = module.gateway.function_name
}
output "usage_table" {
  value = module.gateway.usage_table
}
output "gateway_url" {
  value = module.gateway.api_url
}
output "team_invoke_arns" {
  value = module.gateway.team_invoke_arns
}
