# Used as: terraform init -backend-config=../envs/production/backend.hcl -backend-config="bucket=<state bucket>"
key          = "production/terraform.tfstate"
region       = "us-east-1"
encrypt      = true
use_lockfile = true
