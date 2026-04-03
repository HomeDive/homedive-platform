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

variable "frontend_image" {
  description = "ECR image URI for frontend"
  type        = string
}

variable "backend_image" {
  description = "ECR image URI for backend"
  type        = string
}

variable "tileserver_image" {
  description = "Container image URI for tileserver"
  type        = string
  default     = "maptiler/tileserver-gl:latest"
}

variable "frontend_desired_count" {
  type    = number
  default = 1
}

variable "backend_desired_count" {
  type    = number
  default = 1
}

variable "tileserver_desired_count" {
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

variable "backend_cpu" {
  type    = number
  default = 512
}

variable "backend_memory" {
  type    = number
  default = 1024
}

variable "tileserver_cpu" {
  type    = number
  default = 256
}

variable "tileserver_memory" {
  type    = number
  default = 512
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
  description = "Path inside backend container where data bundle is expected"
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
  description = "Private backend base URL used by the frontend container"
  type        = string
  default     = ""
}

variable "frontend_tileserver_internal_base_url" {
  description = "Private tileserver base URL used by the frontend container"
  type        = string
  default     = ""
}

variable "frontend_enable_mock_search" {
  description = "Whether the frontend should use mocked search responses"
  type        = bool
  default     = false
}

variable "frontend_enable_telemetry" {
  description = "Whether the frontend should emit PostHog and Grafana Faro telemetry"
  type        = bool
  default     = false
}

variable "frontend_posthog_token" {
  description = "PostHog project token exposed to the frontend"
  type        = string
  default     = ""
}

variable "frontend_posthog_host" {
  description = "PostHog host exposed to the frontend"
  type        = string
  default     = ""
}

variable "frontend_grafana_faro_url" {
  description = "Grafana Faro collector URL exposed to the frontend"
  type        = string
  default     = ""
}

variable "frontend_grafana_faro_app_name" {
  description = "Grafana Faro application name exposed to the frontend"
  type        = string
  default     = ""
}

variable "max_search_length_chars" {
  description = "Maximum search query length enforced by both frontend and backend"
  type        = number
  default     = 1000
}

variable "backend_llm_provider" {
  description = "Backend LLM provider"
  type        = string
  default     = "gemini"
}

variable "backend_ollama_base_url" {
  description = "Backend Ollama base URL when using the ollama provider"
  type        = string
  default     = ""
}

variable "backend_ollama_model" {
  description = "Backend Ollama model when using the ollama provider"
  type        = string
  default     = ""
}

variable "backend_gemini_model" {
  description = "Backend Gemini model"
  type        = string
  default     = "gemini-2.0-flash"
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

variable "backend_search_cache_url" {
  description = "Backend Redis-compatible cache URL"
  type        = string
  default     = ""
}

variable "backend_search_cache_namespace" {
  description = "Backend search cache namespace/version prefix"
  type        = string
  default     = "homedive-search-cache:v1"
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
