# Runbook

Two procedures:

1. [Roll back a bad release](#1-roll-back-a-bad-release)
2. [Point-in-time database restore](#2-point-in-time-database-restore)

Set these once in your shell for every command below:

```bash
export AWS_REGION=us-east-1
export ENV=production                       # or staging
export CLUSTER=learning-app-$ENV
export DB=learning-app-$ENV
```

---

## 1. Roll back a bad release

### How to tell you need it

- Alarm `learning-app-<env>-<service>-5xx-rate` or `-unhealthy-targets` fired right after a deploy.
- The Deploy workflow's smoke test failed.
- Logs: CloudWatch → Log groups → `/ecs/learning-app-<env>/<service>`.

### 0. ECS may already have done it

Every service has the deployment circuit breaker with rollback on. If the new tasks never became healthy, ECS stopped the deploy and put the previous task definition back, and the Deploy workflow is red. Check:

```bash
aws ecs describe-services --cluster $CLUSTER --services orders-api notify-svc \
  --query 'services[].{svc:serviceName,taskDef:taskDefinition,rollout:deployments[0].rolloutState,reason:deployments[0].rolloutStateReason}'
```

If `rollout` is `COMPLETED` on the old task definition, you are already back. You still need step B: Terraform state says the new tag, so the next apply would try the bad release again.

The circuit breaker does **not** help when the new tasks are healthy but wrong (500s on `/orders`, bad data). Use A or B.

### A. Find the previous good image tag

Image tags are git commit SHAs. Any of these work:

```bash
# Tag Terraform thinks is deployed now
terraform -chdir=infra/stack output -raw image_tag

# Recent images in ECR, newest last
aws ecr describe-images --repository-name learning-app/orders-api \
  --query 'sort_by(imageDetails,&imagePushedAt)[-5:].[imageTags[0],imagePushedAt]' --output table

# Commits on main, newest first
git log --first-parent main --format='%H %ad %s' --date=short -n 10
```

Or open **Actions → Deploy**, find the last green run before the bad one, and copy the SHA from its summary.

### B. Roll back through the pipeline (normal path)

1. GitHub → **Actions → Deploy → Run workflow**, branch `main`.
2. `image_tag` = the previous good full SHA.
3. The run skips the build, checks both images exist in ECR, deploys to staging, then waits for approval for production. Read the production plan: it should only change the two task definitions and services (image and `APP_VERSION`). Approve.
4. The apply waits for ECS to be stable, then the smoke test runs.

Takes about 5-8 minutes. Both services go back together because they share one tag.

### C. Emergency rollback from the CLI (pipeline unavailable)

Point the services at their previous task definition revision:

```bash
for svc in orders-api notify-svc; do
  FAMILY=learning-app-$ENV-$svc
  aws ecs list-task-definitions --family-prefix $FAMILY --sort DESC --max-items 3 --query 'taskDefinitionArns' --output text
done

# Pick the revision before the bad one, e.g. :41 if :42 is bad
aws ecs update-service --cluster $CLUSTER --service orders-api --task-definition learning-app-$ENV-orders-api:41
aws ecs update-service --cluster $CLUSTER --service notify-svc --task-definition learning-app-$ENV-notify-svc:17

aws ecs wait services-stable --cluster $CLUSTER --services orders-api notify-svc
```

Then **always** run B with the matching SHA once the pipeline works. Until then Terraform state still points at the bad tag, and the next merge or apply would deploy it again. Do not merge to `main` until B is done.

### Database migrations and rollback

Rolling back changes the code, not the schema. Old code has to run against the new schema, so every migration must be backward compatible (expand, then contract in a later release):

- Add columns as nullable or with a default. Do not rename or drop a column in the same release that stops using it.
- If a release did ship a breaking migration, roll the code back first, then decide whether a reverse migration (`python manage.py migrate orders <previous_migration>`, run as a one-off task like in section 2, step 3) or a point-in-time restore is safer.

### After

- Confirm alarms are back to OK and `/orders`, `/notify` answer.
- Revert or fix the bad commit on `main` through a normal PR.

---

## 2. Point-in-time database restore

Use this when data was damaged or deleted (bad migration, bug, manual mistake) and you need the database as it was at a given time. RDS cannot restore in place. It always creates a **new** instance. Here we restore to a new instance, check it, then swap names so the app's endpoint does not change.

Expect `/orders` to fail for about 10 minutes during the swap (step 4). Tell people before you start.

### 1. Pick the restore time

Choose a moment just **before** the damage, in UTC. Check it is inside the restore window (production keeps 14 days, staging 3):

```bash
aws rds describe-db-instances --db-instance-identifier $DB \
  --query 'DBInstances[0].{latest:LatestRestorableTime,retentionDays:BackupRetentionPeriod}'

export RESTORE_TIME=2026-12-06T09:55:00Z
```

Pause deploys: do not merge to `main` until this is finished.

### 2. Restore to a new instance

Same subnet group and security group as the live DB, so orders-api can reach it:

```bash
SG=$(aws rds describe-db-instances --db-instance-identifier $DB \
  --query 'DBInstances[0].VpcSecurityGroups[0].VpcSecurityGroupId' --output text)
CLASS=$(aws rds describe-db-instances --db-instance-identifier $DB \
  --query 'DBInstances[0].DBInstanceClass' --output text)

aws rds restore-db-instance-to-point-in-time \
  --source-db-instance-identifier $DB \
  --target-db-instance-identifier $DB-restored \
  --restore-time $RESTORE_TIME \
  --db-subnet-group-name $DB \
  --vpc-security-group-ids $SG \
  --db-instance-class $CLASS \
  --storage-type gp3 \
  --no-publicly-accessible \
  --copy-tags-to-snapshot \
  --multi-az                     # production only; use --no-multi-az for staging

aws rds wait db-instance-available --db-instance-identifier $DB-restored   # 10-20 minutes
```

The password is the same as the source at that time. It has not changed, because Terraform does not rotate it, so the existing secret still works.

### 3. Check the restored data

The DB is private, so check it from inside the VPC with a one-off orders-api task pointed at the restored endpoint. The entrypoint runs any command you pass instead of starting the server:

```bash
RESTORED=$(aws rds describe-db-instances --db-instance-identifier $DB-restored \
  --query 'DBInstances[0].Endpoint.Address' --output text)
NET=$(aws ecs describe-services --cluster $CLUSTER --services orders-api \
  --query 'services[0].networkConfiguration' --output json)
TASKDEF=$(aws ecs describe-services --cluster $CLUSTER --services orders-api \
  --query 'services[0].taskDefinition' --output text)

aws ecs run-task --cluster $CLUSTER --launch-type FARGATE --task-definition $TASKDEF \
  --network-configuration "$NET" \
  --overrides "{\"containerOverrides\":[{\"name\":\"orders-api\",
    \"environment\":[{\"name\":\"DB_HOST\",\"value\":\"$RESTORED\"}],
    \"command\":[\"python\",\"manage.py\",\"shell\",\"-c\",
      \"from orders.models import Order; print('rows', Order.objects.count()); print(list(Order.objects.order_by('-id').values()[:5]))\"]}]}"
```

Read the output in CloudWatch Logs, group `/ecs/learning-app-$ENV/orders-api`, newest stream. If the data is not right, delete `$DB-restored` and go back to step 1 with a different time.

**Only some rows lost?** You may not need the swap at all. Export just those rows from the restored instance and re-insert them into the live DB, then delete the restored instance. That keeps all writes made since the damage.

### 4. Swap the instances

Rename the live DB out of the way, then give the restored one the original name. The endpoint hostname comes from the identifier, so after the swap the app connects to the restored data without any config change.

```bash
aws rds modify-db-instance --db-instance-identifier $DB --new-db-instance-identifier $DB-old --apply-immediately
sleep 60
aws rds wait db-instance-available --db-instance-identifier $DB-old

aws rds modify-db-instance --db-instance-identifier $DB-restored --new-db-instance-identifier $DB --apply-immediately
sleep 60
aws rds wait db-instance-available --db-instance-identifier $DB

# Drop pooled connections to the old instance
aws ecs update-service --cluster $CLUSTER --service orders-api --force-new-deployment
aws ecs wait services-stable --cluster $CLUSTER --services orders-api
```

Check `curl -k https://<alb>/orders`.

### 5. Bring Terraform back in line

State still points at the old instance (now `$DB-old`). Re-point it at the restored one:

```bash
cd infra/stack
terraform init -reconfigure -backend-config=../envs/$ENV/backend.hcl -backend-config="bucket=<TF_STATE_BUCKET>"
TAG=$(terraform output -raw image_tag)

terraform state rm module.rds.aws_db_instance.this
terraform import -var-file=../envs/$ENV/terraform.tfvars -var="image_tag=$TAG" \
  module.rds.aws_db_instance.this $DB

terraform plan -var-file=../envs/$ENV/terraform.tfvars -var="image_tag=$TAG"
```

The plan should show only in-place updates on `aws_db_instance.this`: settings the restore did not copy (backup window, maintenance window, deletion protection, CloudWatch log exports) and `password`, which Terraform cannot read back and sets to the same value. No `destroy`/`replace`. If it says replace, stop and check which argument causes it. Then apply (or merge any PR and let the pipeline apply).

### 6. Clean up (after a few days)

Keep `$DB-old` until you are sure, since it holds any writes made after the restore time. Then:

```bash
aws rds modify-db-instance --db-instance-identifier $DB-old --no-deletion-protection --apply-immediately
aws rds delete-db-instance --db-instance-identifier $DB-old --final-db-snapshot-identifier $DB-old-final
```

Note: automated backups of the restored instance start from its creation. The restore window rebuilds over the next 14 days.
