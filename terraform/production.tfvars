environment       = "production"
instance_type     = "t3.small"
container_image   = "ghcr.io/fahminad-cipherslinger/devops-assessment:main"
log_retention_days = 30
allowed_cidr      = "0.0.0.0/0" # Restrict to trusted CIDRs before production use
