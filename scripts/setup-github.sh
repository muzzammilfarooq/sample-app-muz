#!/usr/bin/env bash
# One-time GitHub setup after `terraform apply` in infra/bootstrap.
#
#   ./scripts/setup-github.sh owner/repo
#
# Reads values from the bootstrap Terraform outputs and pipes them straight
# into `gh`, so nothing is printed or written to disk. Needs: gh (logged in
# with admin on the repo), terraform, jq.
#
# Creates:
#   secrets   TF_STATE_BUCKET ECR_REGISTRY AWS_PLAN_ROLE_ARN AWS_ECR_PUSH_ROLE_ARN AWS_DEPLOY_ROLE_ARN
#   variables AWS_REGION AWS_ENABLED=true
#   environments staging (main only) and production (main only, you as required reviewer)
set -euo pipefail

REPO="${1:?usage: $0 owner/repo}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

OUT="$(terraform -chdir="$ROOT/infra/bootstrap" output -json github_variables)"

for key in TF_STATE_BUCKET ECR_REGISTRY AWS_PLAN_ROLE_ARN AWS_ECR_PUSH_ROLE_ARN AWS_DEPLOY_ROLE_ARN; do
  jq -r ".${key}" <<<"$OUT" | gh secret set "$key" -R "$REPO" >/dev/null
  echo "secret   $key"
done

gh variable set AWS_REGION -R "$REPO" -b "$(jq -r .AWS_REGION <<<"$OUT")"
gh variable set AWS_ENABLED -R "$REPO" -b true
echo "variable AWS_REGION, AWS_ENABLED"

# Environments. Deployments only from main. Production waits for you to approve.
reviewer_id="$(gh api user --jq .id)"
branch_policy='"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}'

gh api -X PUT "repos/$REPO/environments/staging" --input - <<<"{${branch_policy}}" >/dev/null
gh api -X PUT "repos/$REPO/environments/production" --input - \
  <<<"{\"reviewers\":[{\"type\":\"User\",\"id\":${reviewer_id}}],${branch_policy}}" >/dev/null

for env in staging production; do
  gh api -X POST "repos/$REPO/environments/$env/deployment-branch-policies" \
    -f name=main -f type=branch >/dev/null 2>&1 || true # already exists on re-run
  echo "environment $env (branch: main)"
done
echo "production requires approval from: $(gh api user --jq .login)"
