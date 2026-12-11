# Read by terraform/app (terraform_remote_state) and by the person running the next steps.

output "region" {
  value = var.region
}

output "ssm_prefix" {
  value = var.ssm_prefix
}

output "elastic_ip" {
  description = "Value of the A record \"api\" to add at Nhân Hòa."
  value       = aws_eip.api.public_ip
}

output "elastic_ip_allocation_id" {
  value = aws_eip.api.allocation_id
}

output "web_security_group_id" {
  value = aws_security_group.web.id
}

output "db_security_group_id" {
  value = aws_security_group.db.id
}

output "ec2_instance_profile" {
  value = aws_iam_instance_profile.ec2.name
}

output "buckets" {
  value = { for key, bucket in aws_s3_bucket.this : key => bucket.bucket }
}

output "api_domain" {
  value = local.api_host
}

output "admin_domain" {
  value = local.admin_host
}

output "acm_validation_record" {
  description = "CNAME to add at Nhân Hòa for the admin certificate (host = name without the trailing .<domain>.)."
  value = local.admin_cert ? [
    for option in aws_acm_certificate.admin[0].domain_validation_options : {
      type  = option.resource_record_type
      name  = option.resource_record_name
      value = option.resource_record_value
    }
  ] : null
}

output "cloudfront_domain" {
  description = "Value of the CNAME record \"admin\" to add at Nhân Hòa."
  value       = local.admin_web_live ? aws_cloudfront_distribution.admin[0].domain_name : null
}

output "cloudfront_id" {
  description = "Needed for: aws cloudfront create-invalidation --distribution-id <id> --paths \"/*\"."
  value       = local.admin_web_live ? aws_cloudfront_distribution.admin[0].id : null
}
