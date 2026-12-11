variable "region" {
  description = "AWS region for every IVPDS resource (except the CloudFront certificate, which is always in us-east-1)."
  type        = string
  default     = "ap-southeast-1"
}

variable "name_suffix" {
  description = "Suffix that makes the S3 bucket names globally unique. Same value as terraform/bootstrap."
  type        = string
  default     = "cs26"
}

variable "domain" {
  description = "Domain bought at Nhân Hòa. DNS stays there; the records are added by hand."
  type        = string
  default     = "captonse.site"
}

variable "ssm_prefix" {
  description = "Parameter Store path holding the runtime secrets (filled by scripts/set-secrets.ps1, never by Terraform)."
  type        = string
  default     = "/ivpds/prod"
}

variable "budget_email" {
  description = "Email that receives the monthly cost alerts."
  type        = string
}

variable "budget_limit_usd" {
  description = "Monthly budget in USD. Alerts at 50%, 80% and 100% of actual cost, and when the forecast passes 100%."
  type        = number
  default     = 50
}

variable "admin_web" {
  description = <<-EOT
    Admin web on CloudFront, in three steps because the certificate is validated through a DNS record added by hand:
    "off"  = nothing (phase 1);
    "cert" = request the certificate and print the validation record to add at Nhân Hòa;
    "on"   = wait for the certificate, then create CloudFront.
  EOT
  type        = string
  default     = "off"
  validation {
    condition     = contains(["off", "cert", "on"], var.admin_web)
    error_message = "admin_web must be \"off\", \"cert\" or \"on\"."
  }
}
