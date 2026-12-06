# Production: same code as staging, sized for availability.

environment = "production"
region      = "us-east-1"

vpc_cidr           = "10.20.0.0/16"
single_nat_gateway = false # NAT per AZ: losing one AZ does not cut egress for the other

enable_container_insights = true
orders_desired_count      = 2 # one task per AZ
orders_max_count          = 6
notify_desired_count      = 2
notify_max_count          = 4
log_retention_days        = 90

db_instance_class        = "db.t4g.small"
db_multi_az              = true # synchronous standby in the second AZ, automatic failover
db_backup_retention_days = 14   # see README "Backup retention" for the reasoning
db_deletion_protection   = true

# domain_name     = "app.example.com"
# route53_zone_id = "Z0123456789ABCDEFGHIJ"

# alarm_email = "oncall@example.com"
