variable "environment" {
  description = "Environment name (staging or production)"
  type        = string
  default     = "staging"

  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be 'staging' or 'production'."
  }
}

variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro" # Free-tier eligible
}

variable "app_port" {
  description = "Application port"
  type        = number
  default     = 8080
}

variable "container_image" {
  description = "Container image to run (including tag)"
  type        = string
  default     = "ghcr.io/EXAMPLE/devops-assessment-service:1.0.0"
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention in days"
  type        = number
  default     = 14
}

variable "key_name" {
  description = "Name of an existing EC2 key pair (optional, for SSH). Prefer SSM."
  type        = string
  default     = null
}

variable "allowed_cidr" {
  description = "CIDR allowed to reach the application port"
  type        = string
  default     = "0.0.0.0/0" # Restrict in production
}
