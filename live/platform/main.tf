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
