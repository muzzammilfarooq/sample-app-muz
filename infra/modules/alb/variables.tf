variable "name" {
  description = "ALB name (max 32 chars), e.g. learning-app-staging."
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "domain_name" {
  description = "Hostname for the real ACM certificate, e.g. staging.example.com. Empty = self-signed."
  type        = string
  default     = ""
}

variable "route53_zone_id" {
  description = "Route 53 hosted zone that owns domain_name. Needed only when domain_name is set."
  type        = string
  default     = ""
}

variable "deletion_protection" {
  type    = bool
  default = false
}

variable "alarm_topic_arn" {
  description = "SNS topic that receives alarm notifications."
  type        = string
}
