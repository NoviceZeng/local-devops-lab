resource "aws_acm_certificate" "cloud" {
  count = var.enable_acm ? 1 : 0

  domain_name       = "cloud.local"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}
