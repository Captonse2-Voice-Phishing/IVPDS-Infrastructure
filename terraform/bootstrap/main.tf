# Stack "bootstrap": the S3 bucket that stores the Terraform state of the "base" and "app" stacks.
# Run once per AWS account. Its own state stays on the machine that ran it (terraform.tfstate, git-ignored):
# it only describes this one bucket, and is needed again only to delete the bucket at the very end.

terraform {
  required_version = ">= 1.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

variable "region" {
  description = "AWS region for every IVPDS resource (except the CloudFront certificate, which must be in us-east-1)."
  type        = string
  default     = "ap-southeast-1"
}

variable "name_suffix" {
  description = "Suffix that makes the globally unique S3 bucket names unique. Must match the backend blocks of base and app."
  type        = string
  default     = "cs26"
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = "ivpds", Stack = "bootstrap", ManagedBy = "terraform" }
  }
}

resource "aws_s3_bucket" "tfstate" {
  bucket = "ivpds-tfstate-${var.name_suffix}"
}

resource "aws_s3_bucket_ownership_controls" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket                  = aws_s3_bucket.tfstate.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Every state change keeps the previous version, so a broken apply can be rolled back by hand.
resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }
}

output "state_bucket" {
  description = "Bucket named in the backend blocks of terraform/base and terraform/app."
  value       = aws_s3_bucket.tfstate.bucket
}
