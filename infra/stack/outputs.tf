output "base_url" {
  value = module.alb.base_url
}

output "orders_url" {
  value = "${module.alb.base_url}/orders"
}

output "notify_url" {
  value = "${module.alb.base_url}/notify"
}

output "image_tag" {
  description = "Image tag currently deployed. Handy when picking a rollback target."
  value       = var.image_tag
}

output "ecs_cluster_name" {
  value = aws_ecs_cluster.this.name
}

output "ecs_services" {
  value = [module.orders_api.service_name, module.notify_svc.service_name]
}

output "log_groups" {
  value = [module.orders_api.log_group_name, module.notify_svc.log_group_name]
}

output "rds_identifier" {
  value = module.rds.identifier
}

output "rds_address" {
  value = module.rds.address
}

output "db_password_secret_arn" {
  value = module.rds.password_secret_arn
}

output "alarm_topic_arn" {
  value = aws_sns_topic.alarms.arn
}
