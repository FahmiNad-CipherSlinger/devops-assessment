terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
  }

  # Remote state in S3 with DynamoDB locking
  # Uncomment and configure after creating the backend resources manually once.
  # backend "s3" {
  #   bucket         = "devops-assessment-tfstate"
  #   key            = "env/terraform.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "devops-assessment-tf-lock"
  #   encrypt        = true
  # }
}
