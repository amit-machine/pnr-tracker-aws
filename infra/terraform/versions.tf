terraform {
  # >= 1.11 is required for native S3 state locking (use_lockfile): no DynamoDB lock table.
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }

  backend "s3" {
    bucket       = "pnr-tracker-tfstate-237004326230" # created by ./bootstrap
    key          = "pnr-tracker/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true # S3 conditional writes; replaces the DynamoDB lock table
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "pnr-tracker"
      ManagedBy = "terraform"
    }
  }
}
