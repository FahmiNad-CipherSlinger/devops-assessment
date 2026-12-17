provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "devops-assessment"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# Security group - only required ports
resource "aws_security_group" "app" {
  name_prefix = "devops-assessment-${var.environment}-"
  description = "Security group for DevOps assessment EC2"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "Application port"
    from_port   = var.app_port
    to_port     = var.app_port
    protocol    = "tcp"
    cidr_blocks = [var.allowed_cidr]
  }

  # Optional SSH - prefer SSM Session Manager
  dynamic "ingress" {
    for_each = var.key_name != null ? [1] : []
    content {
      description = "SSH"
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [var.allowed_cidr]
    }
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "devops-assessment-${var.environment}"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# IAM role for EC2 - least privilege
resource "aws_iam_role" "ec2" {
  name_prefix = "devops-assessment-ec2-${var.environment}-"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "ec2" {
  name_prefix = "devops-assessment-"
  role        = aws_iam_role.ec2.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CloudWatchLogs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "logs:DescribeLogStreams"
        ]
        Resource = [
          "arn:aws:logs:${var.aws_region}:*:log-group:/devops-assessment/${var.environment}/*"
        ]
      },
      {
        Sid    = "ECRPull"
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken",
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage"
        ]
        Resource = "*"
      },
      {
        Sid    = "SSM"
        Effect = "Allow"
        Action = [
          "ssm:UpdateInstanceInformation",
          "ssmmessages:CreateControlChannel",
          "ssmmessages:CreateDataChannel",
          "ssmmessages:OpenControlChannel",
          "ssmmessages:OpenDataChannel"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_instance_profile" "ec2" {
  name_prefix = "devops-assessment-${var.environment}-"
  role        = aws_iam_role.ec2.name
}

# CloudWatch Log Group
resource "aws_cloudwatch_log_group" "app" {
  name              = "/devops-assessment/${var.environment}/app"
  retention_in_days = var.log_retention_days
}

# User data - install Docker and run container
locals {
  user_data = <<-EOF
    #!/bin/bash
    set -euo pipefail

    # Install Docker
    dnf update -y
    dnf install -y docker amazon-cloudwatch-agent
    systemctl enable docker
    systemctl start docker
    usermod -aG docker ec2-user

    # Login to GHCR if token provided via SSM parameter (optional)
    # For public images this is not required.

    # Run the application container
    docker pull ${var.container_image} || true
    docker rm -f devops-app 2>/dev/null || true
    docker run -d \
      --name devops-app \
      --restart unless-stopped \
      -p ${var.app_port}:8080 \
      -e ENVIRONMENT=${var.environment} \
      -e LOG_LEVEL=INFO \
      -e APP_VERSION=1.0.0 \
      --log-driver=awslogs \
      --log-opt awslogs-group=${aws_cloudwatch_log_group.app.name} \
      --log-opt awslogs-region=${var.aws_region} \
      --log-opt awslogs-create-group=true \
      ${var.container_image}

    # Simple health check loop
    for i in {1..30}; do
      if curl -sf http://localhost:${var.app_port}/health >/dev/null; then
        echo "Application is healthy"
        exit 0
      fi
      sleep 2
    done
    echo "Application failed to become healthy"
    exit 1
  EOF
}

resource "aws_instance" "app" {
  ami                    = data.aws_ami.amazon_linux_2023.id
  instance_type          = var.instance_type
  subnet_id              = data.aws_subnets.default.ids[0]
  vpc_security_group_ids = [aws_security_group.app.id]
  iam_instance_profile   = aws_iam_instance_profile.ec2.name
  key_name               = var.key_name
  user_data              = local.user_data

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2
    http_put_response_hop_limit = 1
  }

  tags = {
    Name = "devops-assessment-${var.environment}"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# Optional Elastic IP for stable addressing
resource "aws_eip" "app" {
  domain   = "vpc"
  instance = aws_instance.app.id

  tags = {
    Name = "devops-assessment-${var.environment}"
  }
}


resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}
