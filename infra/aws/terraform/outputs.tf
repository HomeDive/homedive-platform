output "frontend_url" {
  value = local.frontend_public_url
}

output "backend_url" {
  value = aws_lambda_function_url.backend.function_url
}

output "tiles_url" {
  value = "${local.frontend_public_url}/tiles/constituencies.pmtiles"
}

output "frontend_static_bucket" {
  value = aws_s3_bucket.frontend_static.bucket
}

output "cloudfront_distribution_id" {
  value = aws_cloudfront_distribution.frontend.id
}

output "cloudfront_domain_name" {
  value = aws_cloudfront_distribution.frontend.domain_name
}

output "data_artifacts_bucket" {
  value = aws_s3_bucket.data_artifacts.bucket
}

output "backend_ecr_repo_url" {
  value = aws_ecr_repository.backend.repository_url
}
