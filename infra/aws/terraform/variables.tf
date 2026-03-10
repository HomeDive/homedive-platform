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
  default = "dev"
}

variable "frontend_image" {
  description = "ECR image URI (or any registry URI) for frontend"
  type        = string
}

variable "backend_image" {
  description = "ECR image URI (or any registry URI) for backend"
  type        = string
}

variable "tileserver_image" {
  description = "ECR image URI (or any registry URI) for tileserver"
  type        = string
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
  default = 512
}

variable "frontend_memory" {
  type    = number
  default = 1024
}

variable "backend_cpu" {
  type    = number
  default = 1024
}

variable "backend_memory" {
  type    = number
  default = 2048
}

variable "tileserver_cpu" {
  type    = number
  default = 512
}

variable "tileserver_memory" {
  type    = number
  default = 1024
}

variable "frontend_domain" {
  description = "Frontend URL used by backend CORS"
  type        = string
  default     = "http://localhost:3000"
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
  description = "Backend base URL used by the frontend container"
  type        = string
  default     = ""
}

variable "frontend_next_public_tileserver_url" {
  description = "Tileserver base URL used by the frontend container"
  type        = string
  default     = ""
}

variable "frontend_enable_mock_search" {
  description = "Whether the frontend should use mocked search responses"
  type        = bool
  default     = false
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

variable "backend_supabase_auth_enabled" {
  description = "Whether backend Supabase auth is enabled"
  type        = bool
  default     = false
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
