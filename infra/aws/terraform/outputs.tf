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
  value = local.frontend_tileserver_url
}

output "data_artifacts_bucket" {
  value = aws_s3_bucket.data_artifacts.bucket
}

output "ecs_cluster_name" {
  value = aws_ecs_cluster.this.name
}

output "frontend_ecr_repo_url" {
  value = aws_ecr_repository.frontend.repository_url
}

output "backend_ecr_repo_url" {
  value = aws_ecr_repository.backend.repository_url
}
