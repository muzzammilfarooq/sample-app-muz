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

variable "github_oidc_sub_prefix" {
  description = "Immutable OIDC subject prefix, if the repo uses one, e.g. repo:owner@123/name@456. Get it from: gh api repos/OWNER/REPO/actions/oidc/customization/sub (sub_claim_prefix). Empty = classic format only."
  type        = string
  default     = ""
}

variable "create_github_oidc_provider" {
  description = "false if this AWS account already has the token.actions.githubusercontent.com provider (only one is allowed per account)."
  type        = bool
  default     = true
}
