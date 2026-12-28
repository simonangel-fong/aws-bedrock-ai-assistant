# cloudflare.tf

# ##############################
# ACM
# ##############################
resource "aws_acm_certificate" "web" {
  provider = aws.us_east_1

  domain_name       = local.web_domain
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_acm_certificate_validation" "web" {
  provider = aws.us_east_1

  certificate_arn         = aws_acm_certificate.web.arn
  validation_record_fqdns = [for record in cloudflare_dns_record.web_cert : record.name]
}

# ##############################
# Cloudflare
# ##############################
# certificate validation, also needed for renewal
resource "cloudflare_dns_record" "web_cert" {
  for_each = {
    for option in aws_acm_certificate.web.domain_validation_options : option.domain_name => option
  }

  zone_id = var.cloudflare_zone_id
  name    = trimsuffix(each.value.resource_record_name, ".")
  type    = each.value.resource_record_type
  content = trimsuffix(each.value.resource_record_value, ".")
  ttl     = 1
  proxied = false
}

# web address: DNS only, CloudFront is the CDN
resource "cloudflare_dns_record" "web" {
  zone_id = var.cloudflare_zone_id
  name    = local.web_domain
  type    = "CNAME"
  content = aws_cloudfront_distribution.web.domain_name
  ttl     = 1
  proxied = false
}
