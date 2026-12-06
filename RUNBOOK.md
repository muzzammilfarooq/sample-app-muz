# Runbook

1. [Roll back a bad release](#1-roll-back-a-bad-release)
2. [Point-in-time database restore](#2-point-in-time-database-restore)

```bash
export AWS_REGION=us-east-1 ENV=production   # or staging
export CLUSTER=learning-app-$ENV DB=learning-app-$ENV
```

---

## 1. Roll back a bad release

**When:** a `5xx-rate` or `unhealthy-targets` alarm fires after a deploy, or the Deploy smoke test fails.

**Check first: ECS may have rolled back already.** If new tasks never got healthy, the circuit breaker restores the previous task definition:

```bash
aws ecs describe-services --cluster $CLUSTER --services orders-api notify-svc \
  --query 'services[].[serviceName,taskDefinition,deployments[0].rolloutState]' --output table
```

Even then, do step B: Terraform state still holds the bad tag.

### A. Find the last good tag (= git SHA)

- **Actions → Deploy**, the last green run before the bad one, or
- `git log --first-parent main --format='%H %s' -n 10`

### B. Roll back through the pipeline (normal path, ~5 min)

1. **Actions → Deploy → Run workflow**, `image_tag` = last good SHA.
2. It skips the build (image is already in ECR, tags are immutable), deploys staging, then waits for production approval.
3. Check that the production plan only changes the task definitions and services, then approve.

### C. Pipeline down: CLI

```bash
aws ecs list-task-definitions --family-prefix learning-app-$ENV-orders-api --sort DESC --max-items 3
aws ecs update-service --cluster $CLUSTER --service orders-api --task-definition learning-app-$ENV-orders-api:<previous>
# same for notify-svc, then:
aws ecs wait services-stable --cluster $CLUSTER --services orders-api notify-svc
```

Run B once the pipeline works. Don't merge to `main` until then.

### Notes

- Rollback changes code, not the schema. Keep migrations backward compatible (add nullable columns, drop them in a later release).
- After: alarms OK, `/orders` and `/notify` answer, fix or revert the bad commit through a PR.

---

## 2. Point-in-time database restore

**When:** data was damaged or deleted. RDS restores to a **new** instance. We check it, then swap names so the app's endpoint stays the same. Expect ~10 min of `/orders` errors during the swap. Pause merges to `main`.

### 1. Pick a time just before the damage (UTC)

```bash
aws rds describe-db-instances --db-instance-identifier $DB \
  --query 'DBInstances[0].[LatestRestorableTime,BackupRetentionPeriod]'   # prod 14 days, staging 3
export RESTORE_TIME=2026-12-06T09:55:00Z
```

### 2. Restore to `$DB-restored`

```bash
SG=$(aws rds describe-db-instances --db-instance-identifier $DB \
  --query 'DBInstances[0].VpcSecurityGroups[0].VpcSecurityGroupId' --output text)

aws rds restore-db-instance-to-point-in-time \
  --source-db-instance-identifier $DB --target-db-instance-identifier $DB-restored \
  --restore-time $RESTORE_TIME --db-subnet-group-name $DB --vpc-security-group-ids $SG \
  --storage-type gp3 --no-publicly-accessible --multi-az   # --no-multi-az for staging

aws rds wait db-instance-available --db-instance-identifier $DB-restored   # 10-20 min
```

The password is unchanged, so the existing secret works.

### 3. Check the data

The DB is private, so run a one-off orders-api task against the restored endpoint:

```bash
RESTORED=$(aws rds describe-db-instances --db-instance-identifier $DB-restored --query 'DBInstances[0].Endpoint.Address' --output text)
NET=$(aws ecs describe-services --cluster $CLUSTER --services orders-api --query 'services[0].networkConfiguration' --output json)
TASKDEF=$(aws ecs describe-services --cluster $CLUSTER --services orders-api --query 'services[0].taskDefinition' --output text)

aws ecs run-task --cluster $CLUSTER --launch-type FARGATE --task-definition $TASKDEF --network-configuration "$NET" \
  --overrides "{\"containerOverrides\":[{\"name\":\"orders-api\",\"environment\":[{\"name\":\"DB_HOST\",\"value\":\"$RESTORED\"}],
    \"command\":[\"python\",\"manage.py\",\"shell\",\"-c\",\"from orders.models import Order; print(Order.objects.count())\"]}]}"
```

Read the output in log group `/ecs/learning-app-$ENV/orders-api`. Wrong data? Delete `$DB-restored` and retry with another time. Only a few rows lost? Copy just those back and skip the swap.

### 4. Swap names

```bash
aws rds modify-db-instance --db-instance-identifier $DB --new-db-instance-identifier $DB-old --apply-immediately
sleep 60; aws rds wait db-instance-available --db-instance-identifier $DB-old
aws rds modify-db-instance --db-instance-identifier $DB-restored --new-db-instance-identifier $DB --apply-immediately
sleep 60; aws rds wait db-instance-available --db-instance-identifier $DB
aws ecs update-service --cluster $CLUSTER --service orders-api --force-new-deployment   # drop old DB connections
```

### 5. Point Terraform at the new instance

```bash
cd infra/stack
terraform init -reconfigure -backend-config=../envs/$ENV/backend.hcl -backend-config="bucket=<TF_STATE_BUCKET>"
TAG=$(terraform output -raw image_tag)
terraform state rm module.rds.aws_db_instance.this
terraform import -var-file=../envs/$ENV/terraform.tfvars -var="image_tag=$TAG" module.rds.aws_db_instance.this $DB
terraform plan -var-file=../envs/$ENV/terraform.tfvars -var="image_tag=$TAG"
```

The plan should only show in-place updates (backup window, deletion protection, log exports, password). If it says **replace**, stop and find out why.

### 6. Clean up after a few days

```bash
aws rds modify-db-instance --db-instance-identifier $DB-old --no-deletion-protection --apply-immediately
aws rds delete-db-instance --db-instance-identifier $DB-old --final-db-snapshot-identifier $DB-old-final
```
