variable "name" {
  description = "DB identifier and name prefix, e.g. learning-app-staging."
  type        = string
}

variable "secret_prefix" {
  description = "Secrets Manager name prefix, e.g. learning-app/staging."
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "private_subnet_ids" {
  type = list(string)
}

variable "engine_version" {
  type    = string
  default = "8.4"
}

variable "instance_class" {
  type = string
}

variable "allocated_storage_gb" {
  type    = number
  default = 20
}

variable "max_allocated_storage_gb" {
  type    = number
  default = 100
}

variable "db_name" {
  type    = string
  default = "orders"
}

variable "username" {
  type    = string
  default = "orders"
}

variable "multi_az" {
  type = bool
}

variable "backup_retention_days" {
  description = "Automated backup retention, 1-35 days. Also the point-in-time restore window."
  type        = number

  validation {
    condition     = var.backup_retention_days >= 1 && var.backup_retention_days <= 35
    error_message = "backup_retention_days must be 1-35 (0 would disable backups and PITR)."
  }
}

variable "deletion_protection" {
  type = bool
}

variable "skip_final_snapshot" {
  type = bool
}

variable "apply_immediately" {
  type    = bool
  default = false
}

variable "secret_recovery_window_days" {
  type    = number
  default = 7
}
