output "alb_dns_name" {
  value = aws_lb.this.dns_name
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

output "tileserver_ecr_repo_url" {
  value = aws_ecr_repository.tileserver.repository_url
}
