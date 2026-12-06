variable "name_prefix" {
  description = "e.g. learning-app-staging"
  type        = string
}

variable "environment" {
  description = "staging or production (used in short names like the target group)."
  type        = string
}

variable "service" {
  description = "Service name, e.g. orders-api. Also the container name."
  type        = string
}

variable "region" {
  type = string
}

variable "cluster_arn" {
  type = string
}

variable "cluster_name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "private_subnet_ids" {
  type = list(string)
}

variable "additional_security_group_ids" {
  description = "Extra SGs to attach to the tasks."
  type        = list(string)
  default     = []
}

variable "image" {
  description = "Full image URI with tag, e.g. 123.dkr.ecr.us-east-1.amazonaws.com/learning-app/orders-api:<git-sha>"
  type        = string
}

variable "ecr_repository_arn" {
  description = "The execution role may pull from this repository only."
  type        = string
}

variable "container_port" {
  type = number
}

variable "cpu" {
  description = "Fargate task CPU units (256 = 0.25 vCPU)."
  type        = number
  default     = 256
}

variable "memory" {
  description = "Fargate task memory in MiB."
  type        = number
  default     = 512
}

variable "desired_count" {
  description = "Tasks to run at minimum (also the autoscaling floor)."
  type        = number
}

variable "max_count" {
  description = "Autoscaling ceiling."
  type        = number
}

variable "environment_variables" {
  description = "Plain env vars for the container."
  type        = map(string)
  default     = {}
}

variable "secrets" {
  description = "Env var name => Secrets Manager secret ARN. Injected at task start."
  type        = map(string)
  default     = {}
}

variable "log_retention_days" {
  type = number
}

variable "alb_listener_arn" {
  type = string
}

variable "alb_security_group_id" {
  type = string
}

variable "alb_arn_suffix" {
  type = string
}

variable "path_patterns" {
  description = "ALB path patterns routed to this service, e.g. [\"/orders\", \"/orders/*\"]."
  type        = list(string)
}

variable "listener_rule_priority" {
  description = "Unique per listener. Lower number = evaluated first."
  type        = number
}

variable "health_check_path" {
  type    = string
  default = "/health"
}

variable "alarm_topic_arn" {
  type = string
}

variable "alarm_5xx_rate_percent" {
  type    = number
  default = 5
}

variable "alarm_cpu_percent" {
  type    = number
  default = 80
}
