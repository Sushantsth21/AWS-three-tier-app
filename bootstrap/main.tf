terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"

  default_tags {
    tags = {
      project    = "three-tier"
      managed_by = "terraform"
      component  = "bootstrap"
    }
  }
}


resource "aws_s3_bucket" "tfstate" {
  bucket_prefix = "three-tier-tfstate-"

  lifecycle {
    prevent_destroy = true
  }

  #checkov:skip=CKV_AWS_18:no log bucket
  #checkov:skip=CKV_AWS_144:not needed
  #checkov:skip=CKV_AWS_145:SSE-S3 is enough
  #checkov:skip=CKV2_AWS_62:not needed
}

# delete old state versions after 90 days
resource "aws_s3_bucket_lifecycle_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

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

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "state_bucket_name" {
  description = "Paste this into the backend \"s3\" block in ../versions.tf"
  value       = aws_s3_bucket.tfstate.bucket
}
