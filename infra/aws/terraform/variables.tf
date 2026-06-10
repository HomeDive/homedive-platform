variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "project_name" {
  type    = string
  default = "homedive"
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "public_subnet_ids" {
  description = "Two public subnet IDs used by the ALB and ECS services"
  type        = list(string)
}

variable "frontend_image" {
  description = "ECR image URI for frontend"
  type        = string
}

variable "backend_image" {
  description = "Digest-pinned ECR image URI for backend Lambda"
  type        = string

  validation {
    condition     = can(regex("@sha256:", var.backend_image))
    error_message = "backend_image must be digest-pinned with @sha256:."
  }
}

variable "frontend_desired_count" {
  type    = number
  default = 1
}

variable "frontend_cpu" {
  type    = number
  default = 256
}

variable "frontend_memory" {
  type    = number
  default = 512
}

variable "backend_lambda_memory_size" {
  type    = number
  default = 1024
}

variable "backend_lambda_timeout_seconds" {
  type    = number
  default = 900
}

variable "frontend_domain" {
  description = "Public frontend URL used by backend CORS and frontend links"
  type        = string
  default     = ""
}

variable "frontend_acm_certificate_arn" {
  description = "ACM certificate ARN for the public frontend HTTPS listener"
  type        = string
  default     = ""
}

variable "data_directory" {
  description = "Path inside backend runtime where data bundle is expected"
  type        = string
  default     = "/app/data/current"
}

variable "data_version" {
  description = "Manifest release_version for the data bundle stored under releases/<data_version>/"
  type        = string
  default     = "dev"
}

variable "supabase_url" {
  description = "Shared Supabase URL used by frontend and backend"
  type        = string
}

variable "frontend_api_base_url" {
  description = "Backend base URL used by the frontend container"
  type        = string
  default     = ""
}

variable "frontend_enable_mock_search" {
  description = "Whether the frontend should use mocked search responses"
  type        = bool
  default     = false
}

variable "max_search_length_chars" {
  description = "Maximum search query length enforced by both frontend and backend"
  type        = number
  default     = 1000
}

variable "backend_gemini_model" {
  description = "Backend Gemini model"
  type        = string
  default     = "gemini-3.5-flash"
}

variable "backend_database_dev_or_prod" {
  description = "Backend database mode"
  type        = string
  default     = "PROD"
}

variable "backend_log_level" {
  description = "Backend log level"
  type        = string
  default     = "INFO"
}

variable "backend_enable_telemetry" {
  description = "Whether the backend should emit OpenTelemetry data"
  type        = bool
  default     = false
}

variable "backend_otel_service_name" {
  description = "Backend OpenTelemetry service name"
  type        = string
  default     = ""
}

variable "backend_otel_exporter_otlp_endpoint" {
  description = "Backend OpenTelemetry OTLP endpoint"
  type        = string
  default     = ""
}

variable "backend_search_cache_ttl_seconds" {
  description = "Backend in-memory search cache TTL in seconds"
  type        = number
  default     = 2592000
}

variable "backend_search_cache_max_entries" {
  description = "Backend in-memory search cache maximum entry count"
  type        = number
  default     = 1000
}

variable "backend_tier_a_search_limit" {
  description = "Backend lifetime search limit for Tier A anonymous users"
  type        = number
  default     = 2
}

variable "backend_tier_b_search_limit" {
  description = "Backend monthly search limit for Tier B users"
  type        = number
  default     = 5
}

variable "backend_tier_c_search_limit" {
  description = "Backend monthly search limit for Tier C users"
  type        = number
  default     = 1000
}

variable "backend_stripe_price_id" {
  description = "Stripe recurring price ID for HomeDive+"
  type        = string
  default     = ""
}
