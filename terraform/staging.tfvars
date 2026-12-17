environment       = "staging"
instance_type     = "t3.micro"
container_image   = "ghcr.io/fahminad-cipherslinger/devops-assessment:main"
log_retention_days = 7
allowed_cidr      = "0.0.0.0/0" # Replace with your public IP/32 for testing
