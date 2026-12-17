environment        = "staging"
instance_type      = "t3.micro"
container_image    = "ghcr.io/fahminad-cipherslinger/devops-assessment:main"
log_retention_days = 7
allowed_cidr       = "127.0.0.1/32" # Override with your trusted public IP/32 when applying
