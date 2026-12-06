# Copy these into GitHub: Settings -> Secrets and variables -> Actions -> Variables.
# None of them is secret: role ARNs and bucket names are useless without the
# OIDC trust, which only this repository's workflows satisfy.

output "github_variables" {
  value = {
    AWS_REGION            = var.region
    TF_STATE_BUCKET       = aws_s3_bucket.tfstate.bucket
    ECR_REGISTRY          = "${local.account_id}.dkr.ecr.${var.region}.amazonaws.com"
    AWS_PLAN_ROLE_ARN     = aws_iam_role.plan.arn
    AWS_ECR_PUSH_ROLE_ARN = aws_iam_role.ecr_push.arn
    AWS_DEPLOY_ROLE_ARN   = aws_iam_role.deploy.arn
  }
}

output "ecr_repository_urls" {
  value = { for k, r in aws_ecr_repository.service : k => r.repository_url }
}
