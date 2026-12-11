variable "team" {
  type = string
}

variable "monthly_limit_usd" {
  type = number
  validation {
    condition     = var.monthly_limit_usd > 0 && var.monthly_limit_usd <= 100
    error_message = "Lab limit: budget must be between 1 and 100 USD."
  }
}

variable "alert_emails" {
  type = list(string)
}

variable "tags" {
  type    = map(string)
  default = {}
}

resource "aws_budgets_budget" "team" {
  name         = "team-${var.team}-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_limit_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  cost_filter {
    name   = "TagKeyValue"
    values = ["user:Team$${var.team}"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = var.alert_emails
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = var.alert_emails
  }

  tags = var.tags
}

output "budget_name" {
  value = aws_budgets_budget.team.name
}
