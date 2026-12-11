terraform {
  # 1.11: write-only arguments; the DB password goes from Parameter Store to RDS without being stored in the state.
  required_version = ">= 1.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  backend "s3" {
    bucket       = "ivpds-tfstate-cs26"
    key          = "app/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }
}

# Everything app needs from base: security groups, Elastic IP, instance profile, bucket names.
data "terraform_remote_state" "base" {
  backend = "s3"
  config = {
    bucket = "ivpds-tfstate-cs26"
    key    = "base/terraform.tfstate"
    region = "ap-southeast-1"
  }
}

locals {
  base = data.terraform_remote_state.base.outputs
}

provider "aws" {
  region = local.base.region
  default_tags {
    tags = { Project = "ivpds", Stack = "app", ManagedBy = "terraform" }
  }
}
