variable "project" {
  type    = string
  default = "learning-app"
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "github_repository" {
  description = "GitHub repo allowed to assume the CI roles, as owner/name."
  type        = string
}

variable "create_github_oidc_provider" {
  description = "false if this AWS account already has the token.actions.githubusercontent.com provider (only one is allowed per account)."
  type        = bool
  default     = true
}
