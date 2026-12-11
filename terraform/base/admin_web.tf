# Admin web: private S3 bucket behind CloudFront at admin.<domain>. The admin web calls /api/v1 on its own origin, so
# CloudFront forwards /api/* to the backend at api.<domain>: no CORS needed. Enabled with var.admin_web (variables.tf).

locals {
  admin_host     = "admin.${var.domain}"
  api_host       = "api.${var.domain}"
  admin_cert     = var.admin_web != "off"
  admin_web_live = var.admin_web == "on"
}

resource "aws_acm_certificate" "admin" {
  count             = local.admin_cert ? 1 : 0
  provider          = aws.us_east_1
  domain_name       = local.admin_host
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

# Waits until ACM sees the validation record at Nhân Hòa (up to the timeout below).
resource "aws_acm_certificate_validation" "admin" {
  count           = local.admin_web_live ? 1 : 0
  provider        = aws.us_east_1
  certificate_arn = aws_acm_certificate.admin[0].arn

  timeouts {
    create = "45m"
  }
}

# Paths without a file extension (/users/123) are routes of the single-page app: serve index.html.
# Attached to the default behaviour only, so /api/* answers (404, 403...) reach the client unchanged.
resource "aws_cloudfront_function" "spa_rewrite" {
  count   = local.admin_web_live ? 1 : 0
  name    = "ivpds-spa-rewrite"
  runtime = "cloudfront-js-2.0"
  comment = "IVPDS admin web: serve index.html for SPA routes"
  publish = true
  code    = file("${path.module}/../functions/spa-rewrite.js")
}

resource "aws_cloudfront_origin_access_control" "admin" {
  count                             = local.admin_web_live ? 1 : 0
  name                              = "ivpds-admin-web"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_origin_request_policy" "all_viewer_except_host" {
  name = "Managed-AllViewerExceptHostHeader"
}

resource "aws_cloudfront_distribution" "admin" {
  count               = local.admin_web_live ? 1 : 0
  enabled             = true
  comment             = "IVPDS admin web"
  aliases             = [local.admin_host]
  default_root_object = "index.html"
  http_version        = "http2and3"
  is_ipv6_enabled     = true
  # North America, Europe, Asia (Vietnam included): cheaper than all edge locations.
  price_class = "PriceClass_200"

  origin {
    origin_id                = "admin-web-s3"
    domain_name              = aws_s3_bucket.this["admin_web"].bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.admin[0].id
  }

  origin {
    origin_id   = "backend-api"
    domain_name = local.api_host
    custom_origin_config {
      http_port                = 80
      https_port               = 443
      origin_protocol_policy   = "https-only"
      origin_ssl_protocols     = ["TLSv1.2"]
      origin_read_timeout      = 60
      origin_keepalive_timeout = 5
    }
  }

  default_cache_behavior {
    target_origin_id       = "admin-web-s3"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    cache_policy_id        = data.aws_cloudfront_cache_policy.optimized.id

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.spa_rewrite[0].arn
    }
  }

  ordered_cache_behavior {
    path_pattern             = "/api/*"
    target_origin_id         = "backend-api"
    viewer_protocol_policy   = "https-only"
    allowed_methods          = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods           = ["GET", "HEAD"]
    compress                 = true
    cache_policy_id          = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer_except_host.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.admin[0].certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }
}

data "aws_iam_policy_document" "admin_web_bucket" {
  count = local.admin_web_live ? 1 : 0
  statement {
    sid       = "CloudFrontReadsAdminWeb"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.this["admin_web"].arn}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.admin[0].arn]
    }
  }
}

resource "aws_s3_bucket_policy" "admin_web" {
  count      = local.admin_web_live ? 1 : 0
  bucket     = aws_s3_bucket.this["admin_web"].id
  policy     = data.aws_iam_policy_document.admin_web_bucket[0].json
  depends_on = [aws_s3_bucket_public_access_block.this]
}
