variable "team" {
  type = string
}
variable "agent_name" {
  type = string
}
variable "code_bucket" {
  type = string
}
variable "code_key" {
  type = string
}
variable "gateway_url" {
  type = string
}
variable "gateway_invoke_arn" {
  type = string
}
variable "env" {
  type    = map(string)
  default = {}
}
variable "tags" {
  type    = map(string)
  default = {}
}

module "role" {
  source              = "../agent-role"
  team                = var.team
  agent_name          = var.agent_name
  gateway_invoke_arns = [var.gateway_invoke_arn]
  tags                = var.tags
}

resource "aws_bedrockagentcore_agent_runtime" "this" {
  agent_runtime_name = module.role.runtime_name
  description        = "${var.team} agent ${var.agent_name} (platform template)"
  role_arn           = module.role.role_arn

  agent_runtime_artifact {
    code_configuration {
      entry_point = ["main.py"]
      runtime     = "PYTHON_3_13"
      code {
        s3 {
          bucket = var.code_bucket
          prefix = var.code_key
        }
      }
    }
  }

  network_configuration {
    network_mode = "PUBLIC"
  }

  environment_variables = merge({ GATEWAY_URL = var.gateway_url }, var.env)
  tags                  = var.tags

  lifecycle {
    ignore_changes = [agent_runtime_artifact] # code is deployed by the app pipeline
  }
}

output "runtime_arn" {
  value = aws_bedrockagentcore_agent_runtime.this.agent_runtime_arn
}
output "runtime_id" {
  value = aws_bedrockagentcore_agent_runtime.this.agent_runtime_id
}
output "role_arn" {
  value = module.role.role_arn
}
