# web.tf
#
# UI and API behind one CloudFront address:
#
#   /        web/ folder of the app bucket
#   /api/*   API Gateway (stage "api")

locals {
  web_dir   = "${path.root}/../../../web"
  web_url   = "https://${aws_cloudfront_distribution.web.domain_name}/"
  login_url = "https://${aws_cognito_user_pool_domain.main.domain}.auth.${local.region}.amazoncognito.com"

  web_content_types = {
    css  = "text/css"
    html = "text/html; charset=utf-8"
    js   = "text/javascript"
    svg  = "image/svg+xml"
  }
}

# ##############################
# Files
# ##############################
resource "aws_s3_object" "web" {
  # checkov:skip=CKV_AWS_186:SSE-S3 until the project KMS key exists
  for_each = fileset(local.web_dir, "*.{css,html,js,svg}")

  bucket        = aws_s3_bucket.app.id
  key           = "web/${each.value}"
  source        = "${local.web_dir}/${each.value}"
  source_hash   = filemd5("${local.web_dir}/${each.value}")
  content_type  = local.web_content_types[element(split(".", each.value), -1)]
  cache_control = "no-cache" # always check for a new version

  depends_on = [
    aws_s3_bucket_versioning.app,
    aws_s3_bucket_server_side_encryption_configuration.app,
  ]
}

# Public values only: they are visible in the browser.
resource "aws_s3_object" "web_config" {
  # checkov:skip=CKV_AWS_186:SSE-S3 until the project KMS key exists
  bucket        = aws_s3_bucket.app.id
  key           = "web/config.js"
  content_type  = local.web_content_types["js"]
  cache_control = "no-cache"
  content = "export const config = ${jsonencode({
    loginUrl = local.login_url
    clientId = aws_cognito_user_pool_client.web.id
  })};\n"
}

# ##############################
# CloudFront
# ##############################
data "aws_cloudfront_cache_policy" "web" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_cache_policy" "none" {
  name = "Managed-CachingDisabled"
}

# Forwards the Authorization header. API Gateway needs its own Host header.
data "aws_cloudfront_origin_request_policy" "api" {
  name = "Managed-AllViewerExceptHostHeader"
}

resource "aws_cloudfront_origin_access_control" "web" {
  name                              = "${local.name_prefix}-web"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_response_headers_policy" "web" {
  name = "${local.name_prefix}-web"

  security_headers_config {
    content_security_policy {
      override = true
      content_security_policy = join("; ", [
        "default-src 'none'",
        "script-src 'self'",
        "style-src 'self'",
        "img-src 'self'",
        "connect-src 'self' ${local.login_url}",
        "base-uri 'none'",
        "form-action 'none'",
        "frame-ancestors 'none'",
      ])
    }

    strict_transport_security {
      override                   = true
      access_control_max_age_sec = 31536000
      include_subdomains         = true
      preload                    = true
    }

    content_type_options {
      override = true
    }

    frame_options {
      override     = true
      frame_option = "DENY"
    }

    referrer_policy {
      override        = true
      referrer_policy = "no-referrer"
    }
  }
}

resource "aws_cloudfront_distribution" "web" {
  # checkov:skip=CKV_AWS_68:WAF not needed for dev, the API requires sign-in
  # checkov:skip=CKV_AWS_86:Access logs belong to the logging phase
  # checkov:skip=CKV_AWS_174:The default CloudFront certificate sets the minimum TLS version
  # checkov:skip=CKV_AWS_310:One region, no failover origin
  # checkov:skip=CKV_AWS_374:No country restriction, access is controlled by sign-in
  # checkov:skip=CKV2_AWS_42:No custom domain
  # checkov:skip=CKV2_AWS_47:WAF not needed for dev
  enabled             = true
  comment             = "${local.name_prefix} UI and API"
  default_root_object = "index.html"
  price_class         = "PriceClass_100"
  http_version        = "http2and3"

  origin {
    origin_id                = "web"
    domain_name              = aws_s3_bucket.app.bucket_regional_domain_name
    origin_path              = "/web"
    origin_access_control_id = aws_cloudfront_origin_access_control.web.id
  }

  origin {
    origin_id   = "api"
    domain_name = "${aws_api_gateway_rest_api.main.id}.execute-api.${local.region}.amazonaws.com"

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
      origin_read_timeout    = 30 # API Gateway answers within 29 s
    }
  }

  default_cache_behavior {
    target_origin_id           = "web"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.web.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.web.id
  }

  ordered_cache_behavior {
    path_pattern               = "/${aws_api_gateway_stage.main.stage_name}/*"
    target_origin_id           = "api"
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    cache_policy_id            = data.aws_cloudfront_cache_policy.none.id
    origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.api.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.web.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}
