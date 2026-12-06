# Staging: cheapest setup that still matches production's shape
# (same modules, 2 AZs, HTTPS, private subnets).

environment = "staging"
region      = "us-east-1"

vpc_cidr           = "10.10.0.0/16"
single_nat_gateway = true # one NAT (~$33/mo) instead of two

enable_container_insights = false
orders_desired_count      = 1
orders_max_count          = 2
notify_desired_count      = 1
notify_max_count          = 2
log_retention_days        = 14

db_instance_class        = "db.t4g.micro"
db_multi_az              = false
db_backup_retention_days = 3 # enough to undo a bad test migration; staging data is disposable
db_deletion_protection   = false

# Optional: real certificate instead of self-signed.
# domain_name     = "staging.example.com"
# route53_zone_id = "Z0123456789ABCDEFGHIJ"

# alarm_email = "you@example.com"
