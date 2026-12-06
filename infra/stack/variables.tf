# Every difference between staging and production is a variable here, with
# its value set in envs/<env>/terraform.tfvars. Same code, different inputs.

variable "project" {
  type    = string
  default = "learning-app"
}

variable "environment" {
  type = string

  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be staging or production."
  }
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "image_tag" {
  description = "Image tag (git SHA) to run for both services. Set by the pipeline. No default on purpose."
  type        = string
}

# ---------- network ----------

variable "vpc_cidr" {
  type = string
}

variable "single_nat_gateway" {
  type = bool
}

# ---------- ALB / TLS ----------

variable "domain_name" {
  description = "Optional hostname for a real ACM cert. Empty = self-signed cert."
  type        = string
  default     = ""
}

variable "route53_zone_id" {
  type    = string
  default = ""
}

# ---------- ECS ----------

variable "enable_container_insights" {
  type    = bool
  default = false
}

variable "orders_desired_count" {
  type = number
}

variable "orders_max_count" {
  type = number
}

variable "notify_desired_count" {
  type = number
}

variable "notify_max_count" {
  type = number
}

variable "log_retention_days" {
  type = number
}

# ---------- RDS ----------

variable "db_instance_class" {
  type = string
}

variable "db_multi_az" {
  type = bool
}

variable "db_backup_retention_days" {
  type = number
}

variable "db_deletion_protection" {
  type = bool
}

# ---------- alerts ----------

variable "alarm_email" {
  description = "Email subscribed to the alarm topic. Empty = no subscription. AWS sends a confirm link."
  type        = string
  default     = ""
}
