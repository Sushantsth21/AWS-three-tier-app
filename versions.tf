terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket       = "three-tier-tfstate-20261210043238966100000001"
    key          = "three-tier/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region

  # Every resource gets these tags, so cost reports can filter by project.
  default_tags {
    tags = {
      project    = var.project
      managed_by = "terraform"
    }
  }
}
