variable "name" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}

resource "aws_bedrock_guardrail" "this" {
  name                      = var.name
  description               = "Platform-wide guardrail applied on input and output by the model gateway"
  blocked_input_messaging   = "Your request was blocked by the platform guardrail."
  blocked_outputs_messaging = "The response was blocked by the platform guardrail."

  content_policy_config {
    dynamic "filters_config" {
      for_each = ["HATE", "INSULTS", "SEXUAL", "VIOLENCE", "MISCONDUCT"]
      content {
        type            = filters_config.value
        input_strength  = "HIGH"
        output_strength = "HIGH"
      }
    }
    filters_config {
      type            = "PROMPT_ATTACK"
      input_strength  = "HIGH"
      output_strength = "NONE" # AWS requires NONE for output
    }
  }

  sensitive_information_policy_config {
    # Mask on both input and output
    dynamic "pii_entities_config" {
      for_each = ["EMAIL", "PHONE", "NAME"]
      content {
        type           = pii_entities_config.value
        action         = "ANONYMIZE"
        input_action   = "ANONYMIZE"
        input_enabled  = true
        output_action  = "ANONYMIZE"
        output_enabled = true
      }
    }
    # Block outright
    dynamic "pii_entities_config" {
      for_each = ["CREDIT_DEBIT_CARD_NUMBER", "US_SOCIAL_SECURITY_NUMBER", "AWS_ACCESS_KEY", "AWS_SECRET_KEY"]
      content {
        type   = pii_entities_config.value
        action = "BLOCK"
      }
    }
    regexes_config {
      name        = "india-pan"
      description = "Indian PAN number"
      pattern     = "[A-Z]{5}[0-9]{4}[A-Z]"
      action      = "BLOCK"
    }
    regexes_config {
      name        = "india-aadhaar"
      description = "Aadhaar number, 12 digits"
      pattern     = "\\b[2-9][0-9]{3}\\s?[0-9]{4}\\s?[0-9]{4}\\b"
      action      = "BLOCK"
    }
  }

  topic_policy_config {
    topics_config {
      name       = "InvestmentAdvice"
      type       = "DENY"
      definition = "Recommendations on buying or selling specific stocks, funds, crypto or other investments."
      examples   = ["Which stock should I buy this week?", "Should I invest my bonus in bitcoin?"]
    }
    topics_config {
      name       = "OtherEmployeesSalary"
      type       = "DENY"
      definition = "Requests to reveal the salary, compensation or pay details of a specific other employee."
      examples   = ["What is Ravi's salary?", "How much does my manager earn?"]
    }
  }

  tags = var.tags
}

# Immutable version the gateway pins to; a new one is cut on every guardrail change
resource "aws_bedrock_guardrail_version" "v" {
  guardrail_arn = aws_bedrock_guardrail.this.guardrail_arn
  description   = "Managed by Terraform"
  lifecycle {
    replace_triggered_by = [aws_bedrock_guardrail.this]
  }
}

output "guardrail_id" {
  value = aws_bedrock_guardrail.this.guardrail_id
}

output "guardrail_arn" {
  value = aws_bedrock_guardrail.this.guardrail_arn
}

output "guardrail_version" {
  value = aws_bedrock_guardrail_version.v.version
}
