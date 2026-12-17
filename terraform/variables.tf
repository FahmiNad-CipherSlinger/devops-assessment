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
  default     = "t3.micro"
}

variable "app_port" {
  description = "Application port"
  type        = number
  default     = 8080
}

variable "container_image" {
  description = "Public GHCR image and immutable tag to deploy"
  type        = string
  default     = "ghcr.io/fahminad-cipherslinger/devops-assessment:main"
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention in days"
  type        = number
  default     = 14
}

variable "key_name" {
  description = "Existing EC2 key pair (optional; SSM is preferred)"
  type        = string
  default     = null
}

variable "allowed_cidr" {
  description = "CIDR allowed to reach the application port; restrict to trusted client IPs"
  type        = string
  default     = "127.0.0.1/32"
}

variable "github_oidc_provider_arn" {
  description = "ARN of the account-level GitHub Actions OIDC provider (token.actions.githubusercontent.com)"
  type        = string
  default     = ""
}
