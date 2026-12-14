environment     = "production"
instance_type   = "t3.small"
container_image = "ghcr.io/EXAMPLE/devops-assessment-service:1.0.0"
log_retention_days = 30
allowed_cidr    = "0.0.0.0/0" # Restrict to known CIDRs in real use
