terraform {
  # 1.11: write-only arguments (secrets passed to AWS without being stored in the state).
  required_version = ">= 1.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Backend blocks cannot use variables: the bucket name must match terraform/bootstrap (name_suffix).
  # use_lockfile: an S3 lock file stops two people from applying at the same time.
  backend "s3" {
    bucket       = "ivpds-tfstate-cs26"
    key          = "base/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = "ivpds", Stack = "base", ManagedBy = "terraform" }
  }
}

# CloudFront only accepts certificates from us-east-1.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
  default_tags {
    tags = { Project = "ivpds", Stack = "base", ManagedBy = "terraform" }
  }
}

data "aws_caller_identity" "current" {}
