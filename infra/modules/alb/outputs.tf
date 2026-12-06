output "dns_name" {
  value = aws_lb.this.dns_name
}

output "arn_suffix" {
  description = "Used as the LoadBalancer dimension in CloudWatch metrics."
  value       = aws_lb.this.arn_suffix
}

output "https_listener_arn" {
  value = aws_lb_listener.https.arn
}

output "security_group_id" {
  value = aws_security_group.alb.id
}

output "base_url" {
  value = var.domain_name != "" ? "https://${var.domain_name}" : "https://${aws_lb.this.dns_name}"
}
