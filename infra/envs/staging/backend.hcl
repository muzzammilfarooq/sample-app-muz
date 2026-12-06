# Used as: terraform init -backend-config=../envs/staging/backend.hcl -backend-config="bucket=<state bucket>"
key          = "staging/terraform.tfstate"
region       = "us-east-1"
encrypt      = true
use_lockfile = true # S3 native lock file, no DynamoDB table needed
