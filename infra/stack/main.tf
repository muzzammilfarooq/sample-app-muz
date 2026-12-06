locals {
  name          = "${var.project}-${var.environment}" # learning-app-staging
  secret_prefix = "${var.project}/${var.environment}" # learning-app/staging
  is_production = var.environment == "production"
}

# ---------- shared pieces ----------

module "network" {
  source = "../modules/network"

  name               = local.name
  region             = var.region
  cidr               = var.vpc_cidr
  az_count           = 2
  single_nat_gateway = var.single_nat_gateway
}

resource "aws_sns_topic" "alarms" {
  name = "${local.name}-alarms"
}

resource "aws_sns_topic_subscription" "alarm_email" {
  count = var.alarm_email == "" ? 0 : 1

  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

module "alb" {
  source = "../modules/alb"

  name                = local.name
  vpc_id              = module.network.vpc_id
  public_subnet_ids   = module.network.public_subnet_ids
  domain_name         = var.domain_name
  route53_zone_id     = var.route53_zone_id
  deletion_protection = local.is_production
  alarm_topic_arn     = aws_sns_topic.alarms.arn
}

resource "aws_ecs_cluster" "this" {
  name = local.name

  setting {
    name  = "containerInsights"
    value = var.enable_container_insights ? "enabled" : "disabled"
  }
}

# ECR repositories are created once by infra/bootstrap and shared by both
# environments: the exact image tested in staging is the one promoted to prod.
data "aws_ecr_repository" "orders_api" {
  name = "${var.project}/orders-api"
}

data "aws_ecr_repository" "notify_svc" {
  name = "${var.project}/notify-svc"
}

# ---------- database ----------

module "rds" {
  source = "../modules/rds"

  name                        = local.name
  secret_prefix               = local.secret_prefix
  vpc_id                      = module.network.vpc_id
  private_subnet_ids          = module.network.private_subnet_ids
  instance_class              = var.db_instance_class
  multi_az                    = var.db_multi_az
  backup_retention_days       = var.db_backup_retention_days
  deletion_protection         = var.db_deletion_protection
  skip_final_snapshot         = !local.is_production
  apply_immediately           = !local.is_production
  secret_recovery_window_days = local.is_production ? 7 : 0
}

# orders-api -> RDS on 3306, and nothing else may reach RDS.
resource "aws_vpc_security_group_ingress_rule" "db_from_orders" {
  security_group_id            = module.rds.security_group_id
  description                  = "MySQL from orders-api tasks"
  referenced_security_group_id = module.orders_api.security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

resource "aws_vpc_security_group_egress_rule" "orders_to_db" {
  security_group_id            = module.orders_api.security_group_id
  description                  = "MySQL to RDS"
  referenced_security_group_id = module.rds.security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

# Django SECRET_KEY: also a secret, also injected at runtime.
resource "random_password" "django_secret_key" {
  length  = 50
  special = false
}

resource "aws_secretsmanager_secret" "django_secret_key" {
  name                    = "${local.secret_prefix}/django-secret-key"
  recovery_window_in_days = local.is_production ? 7 : 0
}

resource "aws_secretsmanager_secret_version" "django_secret_key" {
  secret_id     = aws_secretsmanager_secret.django_secret_key.id
  secret_string = random_password.django_secret_key.result
}

# ---------- services ----------

module "orders_api" {
  source = "../modules/ecs-service"

  name_prefix        = local.name
  environment        = var.environment
  service            = "orders-api"
  region             = var.region
  cluster_arn        = aws_ecs_cluster.this.arn
  cluster_name       = aws_ecs_cluster.this.name
  vpc_id             = module.network.vpc_id
  private_subnet_ids = module.network.private_subnet_ids

  image              = "${data.aws_ecr_repository.orders_api.repository_url}:${var.image_tag}"
  ecr_repository_arn = data.aws_ecr_repository.orders_api.arn
  container_port     = 8000
  desired_count      = var.orders_desired_count
  max_count          = var.orders_max_count

  environment_variables = {
    DB_HOST          = module.rds.address
    DB_PORT          = tostring(module.rds.port)
    DB_NAME          = module.rds.db_name
    DB_USER          = module.rds.username
    GUNICORN_WORKERS = "2"
    APP_VERSION      = var.image_tag
  }
  secrets = {
    DB_PASSWORD       = module.rds.password_secret_arn
    DJANGO_SECRET_KEY = aws_secretsmanager_secret.django_secret_key.arn
  }

  log_retention_days     = var.log_retention_days
  alb_listener_arn       = module.alb.https_listener_arn
  alb_security_group_id  = module.alb.security_group_id
  alb_arn_suffix         = module.alb.arn_suffix
  path_patterns          = ["/orders", "/orders/*"]
  listener_rule_priority = 10
  alarm_topic_arn        = aws_sns_topic.alarms.arn

  # No module-level depends_on on the secret versions: that would defer every
  # data source inside the module to apply time and show a diff on every plan.
  # The service already waits for module.rds.address (RDS takes ~10 minutes),
  # so both secret values exist long before the first task starts.
}

module "notify_svc" {
  source = "../modules/ecs-service"

  name_prefix        = local.name
  environment        = var.environment
  service            = "notify-svc"
  region             = var.region
  cluster_arn        = aws_ecs_cluster.this.arn
  cluster_name       = aws_ecs_cluster.this.name
  vpc_id             = module.network.vpc_id
  private_subnet_ids = module.network.private_subnet_ids

  image              = "${data.aws_ecr_repository.notify_svc.repository_url}:${var.image_tag}"
  ecr_repository_arn = data.aws_ecr_repository.notify_svc.arn
  container_port     = 3000
  desired_count      = var.notify_desired_count
  max_count          = var.notify_max_count

  environment_variables = {
    PORT        = "3000"
    APP_VERSION = var.image_tag
  }
  # notify-svc needs no secrets, so its execution role gets no Secrets Manager access.

  log_retention_days     = var.log_retention_days
  alb_listener_arn       = module.alb.https_listener_arn
  alb_security_group_id  = module.alb.security_group_id
  alb_arn_suffix         = module.alb.arn_suffix
  path_patterns          = ["/notify", "/notify/*"]
  listener_rule_priority = 20
  alarm_topic_arn        = aws_sns_topic.alarms.arn
}
