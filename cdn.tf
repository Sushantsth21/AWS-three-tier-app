resource "aws_s3_bucket" "main" {
  bucket_prefix = "${var.project}-bucket-"
  force_destroy = true #lab only, not recommended for production

  #checkov:skip=CKV_AWS_18:no log bucket in lab
  #checkov:skip=CKV_AWS_21:files are in git
  #checkov:skip=CKV_AWS_144:not needed for lab
  #checkov:skip=CKV_AWS_145:SSE-S3 is enough
  #checkov:skip=CKV2_AWS_61:one small file
  #checkov:skip=CKV2_AWS_62:not needed

  tags = {
    Name = "${var.project}-bucket"
  }
}

resource "aws_s3_bucket_public_access_block" "main" {
  bucket = aws_s3_bucket.main.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_object" "main" {
  bucket       = aws_s3_bucket.main.id
  content_type = "text/html"
  key          = "static/hello.html"
  source       = "${path.module}/static/hello.html"
  etag         = filemd5("${path.module}/static/hello.html")
}

resource "aws_cloudfront_origin_access_control" "main" {
  name                              = "${var.project}-oac"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

# AWS managed security headers
data "aws_cloudfront_response_headers_policy" "security_headers" {
  name = "Managed-SecurityHeadersPolicy"
}

resource "aws_cloudfront_distribution" "main" {
  #checkov:skip=CKV_AWS_68:WAF costs money
  #checkov:skip=CKV_AWS_174:no custom domain
  #checkov:skip=CKV_AWS_374:no geo block needed
  #checkov:skip=CKV_AWS_86:no log bucket in lab
  #checkov:skip=CKV_AWS_310:only one bucket
  #checkov:skip=CKV2_AWS_42:no custom domain
  #checkov:skip=CKV2_AWS_47:no WAF

  origin {
    domain_name = aws_s3_bucket.main.bucket_regional_domain_name
    origin_id   = "S3-${aws_s3_bucket.main.id}"

    origin_access_control_id = aws_cloudfront_origin_access_control.main.id
  }

  enabled             = true
  is_ipv6_enabled     = true
  comment             = "${var.project}-distribution"
  default_root_object = "static/hello.html"

  default_cache_behavior {
    allowed_methods  = ["GET", "HEAD"]
    cached_methods   = ["GET", "HEAD"]
    target_origin_id = "S3-${aws_s3_bucket.main.id}"
    cache_policy_id  = data.aws_cloudfront_cache_policy.caching_optimized.id

    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security_headers.id

    viewer_protocol_policy = "redirect-to-https"
  }

  price_class = "PriceClass_100"

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  tags = {
    Name = "${var.project}-distribution"
  }
}

data "aws_iam_policy_document" "cloudfront_access" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.main.arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.main.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "main" {
  bucket = aws_s3_bucket.main.id
  policy = data.aws_iam_policy_document.cloudfront_access.json
}
