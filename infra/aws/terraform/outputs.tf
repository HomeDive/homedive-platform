output "alb_dns_name" {
  value = aws_lb.this.dns_name
}

output "frontend_url" {
  value = local.frontend_public_url
}

output "backend_url" {
  value = local.frontend_api_base_url
}

output "tileserver_url" {
  value = local.frontend_tileserver_internal_base_url
}

output "redis_url" {
  value = local.backend_search_cache_url
}

output "tiles_proxy_url" {
  value = local.frontend_tiles_proxy_url
}

output "data_artifacts_bucket" {
  value = local.data_artifacts_bucket_name
}

output "ecs_cluster_name" {
  value = aws_ecs_cluster.this.name
}

output "frontend_ecr_repo_url" {
  value = local.frontend_ecr_repo_url
}

output "backend_ecr_repo_url" {
  value = local.backend_ecr_repo_url
}
