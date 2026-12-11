variable "team" {
  type        = string
  description = "Owning team, e.g. platform, finance, it"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.team))
    error_message = "team must be lowercase letters, digits or hyphens (2-21 chars)."
  }
}

variable "application" {
  type        = string
  description = "Agent or component name"
}

variable "environment" {
  type    = string
  default = "dev"
  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be dev or prod."
  }
}

variable "owner_email" {
  type = string
}

locals {
  tags = {
    Project     = "ai-agent-platform"
    Team        = var.team
    Application = var.application
    Environment = var.environment
    Owner       = var.owner_email
    ManagedBy   = "terraform"
  }
}

output "tags" {
  value = local.tags
}
