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
