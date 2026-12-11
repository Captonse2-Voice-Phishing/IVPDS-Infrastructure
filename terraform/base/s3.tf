# Three private buckets. Nothing is ever public: the backend reads audio with its own key, the server reads models with
# its instance role, and only the CloudFront distribution reads the admin web (bucket policy in admin_web.tf).

locals {
  buckets = {
    # Call audio. Versioning: an object deleted or overwritten by mistake can be restored for 30 days.
    audio = { name = "ivpds-audio-${var.name_suffix}", versioning = true, noncurrent_days = 30 }
    # AI models, one folder per version (PLAN_DEPLOY_AWS.md section 8). Never overwritten; versioning as a safety net.
    models = { name = "ivpds-models-${var.name_suffix}", versioning = true, noncurrent_days = 90 }
    # Built admin web (dist/). Rebuilt from git at any time, so no versioning.
    admin_web = { name = "ivpds-admin-web-${var.name_suffix}", versioning = false, noncurrent_days = 0 }
  }
}

resource "aws_s3_bucket" "this" {
  for_each = local.buckets
  bucket   = each.value.name
}

resource "aws_s3_bucket_ownership_controls" "this" {
  for_each = aws_s3_bucket.this
  bucket   = each.value.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  for_each                = aws_s3_bucket.this
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  for_each = aws_s3_bucket.this
  bucket   = each.value.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "this" {
  for_each = { for key, bucket in local.buckets : key => bucket if bucket.versioning }
  bucket   = aws_s3_bucket.this[each.key].id
  versioning_configuration {
    status = "Enabled"
  }
}

# Old versions are kept for a while, then deleted so they do not cost money forever.
resource "aws_s3_bucket_lifecycle_configuration" "this" {
  for_each   = { for key, bucket in local.buckets : key => bucket if bucket.versioning }
  bucket     = aws_s3_bucket.this[each.key].id
  depends_on = [aws_s3_bucket_versioning.this]

  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = each.value.noncurrent_days
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}
