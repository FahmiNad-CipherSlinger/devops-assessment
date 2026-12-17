environment        = "production"
instance_type      = "t3.small"
container_image    = "ghcr.io/fahminad-cipherslinger/devops-assessment:main"
log_retention_days = 30
allowed_cidr       = "127.0.0.1/32" # Override with a trusted CIDR; do not expose publicly by default
