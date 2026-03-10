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
