variable "aws_region" {
  type    = string
  default = "eu-west-2"
}

variable "project_name" {
  type    = string
  default = "homedive"
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "backend_image" {
  description = "Digest-pinned ECR image URI for backend Lambda"
  type        = string

  validation {
    condition     = can(regex("@sha256:", var.backend_image))
    error_message = "backend_image must be digest-pinned with @sha256:."
  }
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
  description = "Canonical public frontend URL"
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+$", var.frontend_domain))
    error_message = "frontend_domain must be an https URL without a trailing slash."
  }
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

variable "max_search_length_chars" {
  description = "Maximum search query length enforced by both frontend and backend"
  type        = number
  default     = 1000
}

variable "backend_gemini_model" {
  description = "Backend Gemini model"
  type        = string
  default     = "gemini-3.6-flash"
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

variable "supabase_keepalive_schedule_expression" {
  description = "EventBridge schedule for the Supabase keep-alive. Every 3 days gives 2x margin against the ~7-day free-tier pause window."
  type        = string
  default     = "rate(3 days)"
}

variable "supabase_keepalive_alert_email" {
  description = "Optional email address notified when the Supabase keep-alive fails. Empty disables the subscription (the SNS topic and alarm are still created)."
  type        = string
  default     = ""
}
