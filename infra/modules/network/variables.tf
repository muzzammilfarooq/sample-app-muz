variable "name" {
  description = "Name prefix for every resource, e.g. learning-app-staging."
  type        = string
}

variable "region" {
  description = "AWS region, used for the S3 endpoint service name."
  type        = string
}

variable "cidr" {
  description = "VPC CIDR block. Must be a /16 so the /24 subnet maths works."
  type        = string
}

variable "az_count" {
  description = "Number of availability zones to spread subnets across."
  type        = number
  default     = 2
}

variable "single_nat_gateway" {
  description = "true = one NAT gateway for all AZs (cheaper). false = one per AZ (resilient)."
  type        = bool
}
