# learning-app

Two small services on AWS ECS Fargate, built and deployed by GitHub Actions with Terraform.

| Service | Stack | Endpoints |
|---|---|---|
| `orders-api` | Python 3.12, Django 5.2, gunicorn | `GET /health`, `GET /orders` (reads MySQL) |
| `notify-svc` | Node.js 22, no runtime dependencies | `GET /health`, `GET /notify` (logs one JSON line per request) |

## Repository layout

```
apps/
  orders-api/          Django app, Dockerfile (multi-stage, non-root)
  notify-svc/          Node app, Dockerfile (multi-stage, non-root)
infra/
  bootstrap/           one-time: state bucket, ECR repos, GitHub OIDC roles (local state)
  modules/
    network/           VPC, 2 AZs, public + private subnets, NAT, S3 endpoint
    alb/               ALB, HTTPS listener (ACM), HTTP->HTTPS redirect, ALB 5xx alarm
    rds/               MySQL 8.4, private, password in Secrets Manager
    ecs-service/       one service: task def, IAM, SG, target group, path rule, autoscaling, alarms
  stack/               root module that wires the modules together (one codebase)
  envs/
    staging/           terraform.tfvars + backend.hcl
    production/        terraform.tfvars + backend.hcl
.github/workflows/
  ci.yml               pull request: lint, test, build images, terraform plan
  deploy.yml           merge to main: push images, staging, approval, production. Manual run = rollback
  terraform-deploy.yml reusable: plan + apply for one environment
docker-compose.yml     both services + MySQL locally
RUNBOOK.md             point-in-time DB restore, rolling back a bad release
```

## Architecture

![AWS architecture](docs/architecture.png)

![CI/CD pipeline](docs/cicd.png)

Both images are generated from [docs/architecture.py](docs/architecture.py) (`pip install diagrams`, needs Graphviz). Same picture as text:

```mermaid
flowchart TB
  user([Client]) -->|HTTPS 443<br/>HTTP 80 redirects| alb

  subgraph vpc[VPC 10.x.0.0/16, 2 availability zones]
    subgraph public[Public subnets]
      alb[Application Load Balancer<br/>ACM certificate]
      nat[NAT gateway<br/>1 in staging, 1 per AZ in prod]
    end
    subgraph private[Private subnets]
      orders[ECS Fargate<br/>orders-api :8000]
      notify[ECS Fargate<br/>notify-svc :3000]
      rds[(RDS MySQL 8.4<br/>Multi-AZ in prod)]
    end
  end

  alb -->|/orders, /orders/*| orders
  alb -->|/notify, /notify/*| notify
  orders -->|3306| rds
  orders & notify -->|443 via NAT| aws[ECR, Secrets Manager,<br/>CloudWatch Logs]

  sm[Secrets Manager<br/>db-password, django-secret-key] -.injected at task start.-> orders
  cw[CloudWatch alarms<br/>5xx rate, CPU, unhealthy targets] --> sns[SNS topic -> email]
```

Security groups, each one allowing only the next hop:

| From | To | Port |
|---|---|---|
| Internet | ALB | 80, 443 |
| ALB | orders-api / notify-svc | 8000 / 3000 |
| orders-api | RDS | 3306 |
| tasks | anywhere | 443 (AWS APIs) |

Nothing else reaches RDS. notify-svc cannot reach RDS. The default VPC security group has no rules.

## Run locally

Needs Docker.

```bash
docker compose up --build
```

```bash
curl localhost:8000/health
curl localhost:8000/orders
curl localhost:3000/notify
```

Migrations run on container start and seed three orders. Stop with `docker compose down` (add `-v` to wipe the MySQL volume).

Run the tests and linters without Docker:

```bash
cd apps/notify-svc && npm ci && npm run lint && npm test
```

```bash
cd apps/orders-api && pip install -r requirements-dev.txt && ruff check . && python manage.py test
```

With no `DB_HOST` set, the Django tests use SQLite. CI runs them against a real MySQL 8.4.

## Deploy

### 1. Bootstrap (once per AWS account)

```bash
cd infra/bootstrap
cp terraform.tfvars.example terraform.tfvars   # set github_repository = "you/learning-app"
terraform init
terraform apply
terraform output github_variables
```

This uses local state, so keep `infra/bootstrap/terraform.tfstate` safe. You can move it into the new bucket afterwards with a `backend "s3"` block and `terraform init -migrate-state`.

### 2. GitHub settings

1. **Settings → Secrets and variables → Actions**:
   - **Secrets**: `TF_STATE_BUCKET`, `ECR_REGISTRY`, `AWS_PLAN_ROLE_ARN`, `AWS_ECR_PUSH_ROLE_ARN`, `AWS_DEPLOY_ROLE_ARN` (values from `terraform output github_variables`). They are not dangerous on their own, but they contain the AWS account ID, and secrets are masked in Actions logs. On a public repo the logs are public.
   - **Variables**: `AWS_REGION` = `us-east-1`, and `AWS_ENABLED` = `true` (turns on the Terraform plan in CI).
   - There are no AWS keys anywhere: GitHub gets short-lived credentials through OIDC. The workflows also mask the account ID (`mask-aws-account-id`) and strip it from plan summaries.
2. **Settings → Environments**: create `staging` and `production`.
   - `production`: add yourself under **Required reviewers**. This is the manual approval gate.
   - Both: **Deployment branches** = `main` only.
   - Required reviewers are free on public repos. Private repos need a paid GitHub plan for them.
3. **Settings → Branches**: protect `main` and require the CI checks to pass.

### 3. Ship

Open a PR. CI lints, tests, builds both images and posts a Terraform plan for both environments in the run summary. Merge it, and `deploy.yml`:

1. builds both images and pushes them to ECR, tagged with the commit SHA (tags are immutable)
2. **staging**: plan, apply, waits for ECS to be stable, smoke tests `/orders` and `/notify`
3. **production**: plan (shown in the run summary), **waits for your approval**, apply, smoke test

The first deploy takes about 15 minutes, mostly RDS creation.

Deploy by hand from a laptop:

```bash
cd infra/stack
terraform init -backend-config=../envs/staging/backend.hcl -backend-config="bucket=<TF_STATE_BUCKET>"
terraform plan -var-file=../envs/staging/terraform.tfvars -var="image_tag=<git sha in ECR>"
```

Tear down staging when you are not using it:

```bash
terraform destroy -var-file=../envs/staging/terraform.tfvars -var="image_tag=<any sha>"
```

### Rollback

Short version: **Actions → Deploy → Run workflow**, paste the previous good commit SHA. Same pipeline, no build, same approval for production. ECS also rolls back on its own when new tasks never get healthy (deployment circuit breaker). Full steps, including the emergency CLI path, are in [RUNBOOK.md](RUNBOOK.md).

## Staging vs production

Same code in `infra/stack`, different `envs/<env>/terraform.tfvars`, different state file.

| | staging | production |
|---|---|---|
| VPC CIDR | 10.10.0.0/16 | 10.20.0.0/16 |
| NAT gateways | 1 | 2 (one per AZ) |
| Tasks per service (min / max) | 1 / 2 | 2 / 4-6 |
| RDS | db.t4g.micro, single-AZ | db.t4g.small, Multi-AZ |
| Backup retention | 3 days | 14 days |
| Deletion protection (ALB, RDS) | off | on |
| Final snapshot on destroy | no | yes |
| Log retention | 14 days | 90 days |
| Container Insights | off | on |

### Backup retention

Automated backups take a daily snapshot and ship transaction logs every 5 minutes. Together they let you restore to any second inside the retention window.

- **Production: 14 days.** Most data damage is a bad migration or a bug writing wrong values, and it often goes unnoticed for days. 14 days covers "found it at the next weekly review" with a week to spare. Backup storage up to the size of the database is free, so for a 20 GB database the extra days cost almost nothing. More than 35 days is not possible with automated backups. Longer-term or compliance copies belong in AWS Backup (see below).
- **Staging: 3 days.** The data is disposable. 3 days is enough to undo a bad test migration over a weekend.

## Trade-offs

- **ECS Fargate, not EKS.** Two small services do not justify a control plane ($73/month) and the cluster add-ons to maintain. Fargate means no nodes to patch.
- **Terraform drives deploys** (`image_tag` variable) instead of the pipeline registering task definitions on its own. State always matches what runs, and rollback is the same code path as deploy. The cost: every deploy is a full `terraform apply`, which is slower (about 2-4 minutes) and means the deploy role is broad.
- **Deploy role uses AdministratorAccess.** Terraform creates IAM roles, VPCs and RDS, so a tight policy is long and fragile. It is fenced by who can assume it: only jobs running in the `staging`/`production` GitHub environments, from `main`, and production needs a human approval. PRs only get the read-only plan role. With more time: a custom policy plus a permissions boundary on the roles it creates.
- **The apply job re-plans instead of applying the reviewed plan file.** A saved plan contains secret values, and workflow artifacts are readable by anyone with repo read access. The risk is that something changes between the reviewed plan and the apply. With one deploy at a time (concurrency group) that window is small.
- **DB password generated by Terraform**, so it sits in the (encrypted, private) state. The alternative, `manage_master_user_password`, keeps it out of state, but RDS rotates that secret every 7 days and ECS only reads secrets when a task starts, so running tasks would break on the next new connection. Fixing that needs a rotation hook that restarts the service. Not worth it here.
- **App connects as the RDS master user.** A separate `orders_app` user with only `SELECT/INSERT/UPDATE/DELETE` on `orders` would be better. Needs a bootstrap step that runs SQL.
- **Migrations run on container start**, protected by a MySQL named lock (`migrate_with_lock`), so two tasks starting together do not race. Simple, but a slow migration delays startup and every migration must be backward compatible with the previous release (needed for rollback anyway).
- **`/health` does not check the DB.** A database blip should not make the ALB kill every task. DB failures show up as 5xx on `/orders` and trigger the 5xx alarm.
- **Self-signed certificate by default**, so HTTPS works without owning a domain. Set `domain_name` and `route53_zone_id` to get a real ACM certificate and DNS record. The smoke test uses `curl -k` until then.
- **x86_64 images.** Graviton (ARM64) Fargate is about 20% cheaper. GitHub's ARM runners or QEMU builds would be needed.
- **NAT gateway for AWS API traffic.** VPC interface endpoints (ECR, Secrets Manager, Logs) remove the NAT dependency but cost about $7/month each per AZ, more than the NAT data they save at this size. The free S3 gateway endpoint is in place, so image layer pulls skip the NAT.

## What I would add for production

- WAF on the ALB (AWS managed rule groups, rate limiting)
- ALB access logs and VPC flow logs to S3
- Separate AWS accounts for staging and production (AWS Organizations), with a role per account
- RDS: `require_secure_transport`, a least-privilege app user, Performance Insights, a free-storage alarm, and AWS Backup with monthly copies to a second region or account
- Secret rotation, with a hook that forces a new ECS deployment
- Blue/green deploys (ECS native blue/green or CodeDeploy) with automatic rollback on the 5xx alarm
- Image signing and a vulnerability gate on the ECR scan results before deploy
- A dashboard and SLOs (availability, p99 latency) instead of only threshold alarms
- Pin GitHub Actions to commit SHAs and let Dependabot update them
- ECS Exec (with a task role policy and audit logging) for debugging

## Estimated monthly cost (us-east-1, on-demand, always on)

| Item | staging | production |
|---|---|---|
| ALB (hours + light LCU use) | $18 | $20 |
| NAT gateways (hours, light data) | $34 | $68 |
| Public IPv4 addresses (ALB + NAT EIPs) | $11 | $15 |
| Fargate tasks (0.25 vCPU, 0.5 GB, $9 each) | $18 (2 tasks) | $36 (4 tasks) |
| RDS instance | $12 (t4g.micro) | $47 (t4g.small Multi-AZ) |
| RDS storage 20 GB gp3 + backups | $2 | $6 |
| CloudWatch (logs, alarms, Container Insights) | $2 | $8 |
| Secrets Manager (2 secrets) | $1 | $1 |
| **Total** | **~$98** | **~$201** |

Shared: ECR storage and the state bucket, about $1. Autoscaling above the minimum adds $9 per extra task. Biggest levers: NAT gateways are a third of the bill (VPC endpoints or IPv6 egress only pay off at larger scale), Graviton saves about 20% on Fargate, and Savings Plans or reserved instances cut Fargate and RDS by 30-50%. For learning, run staging only and `terraform destroy` it when done: about $0.13/hour.
