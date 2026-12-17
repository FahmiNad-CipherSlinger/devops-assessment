# AWS + GitHub Actions deployment setup

This repository prepares the Terraform role and CD workflow, but AWS resources cannot be created from GitHub alone. Run these steps in an AWS account where you are authorized to create IAM, EC2, SSM and CloudWatch resources.

## 1. Create the GitHub OIDC provider once per AWS account

In AWS Console, open **IAM → Identity providers → Add provider**:
- Provider type: OpenID Connect
- Provider URL: `https://token.actions.githubusercontent.com`
- Audience: `sts.amazonaws.com`

Copy the provider ARN. Do not create a second provider if it already exists.

## 2. Create the EC2 instance and deployment role

From the repository root:

```bash
cd terraform
terraform init
terraform plan -var-file=staging.tfvars \
  -var="github_oidc_provider_arn=arn:aws:iam::<ACCOUNT_ID>:oidc-provider/token.actions.githubusercontent.com" \
  -var="allowed_cidr=<YOUR_PUBLIC_IP>/32"
terraform apply -var-file=staging.tfvars \
  -var="github_oidc_provider_arn=arn:aws:iam::<ACCOUNT_ID>:oidc-provider/token.actions.githubusercontent.com" \
  -var="allowed_cidr=<YOUR_PUBLIC_IP>/32"
```

Terraform outputs `instance_id`, `app_url` and `github_actions_role_arn`. The EC2 role attaches `AmazonSSMManagedInstanceCore`; no inbound SSH is needed. Restrict the application CIDR to your trusted IP range.

## 3. Configure GitHub environment secrets and variables

In GitHub: **Settings → Environments → production**. Create the `production` environment, then add:

| Name | Type | Value |
|---|---|---|
| `AWS_ROLE_ARN` | Secret | Terraform output `github_actions_role_arn` |
| `EC2_INSTANCE_ID` | Secret | Terraform output `instance_id` |
| `AWS_REGION` | Variable | Same region used by Terraform, e.g. `us-east-1` |

The OIDC trust policy is restricted to this repository's `production` environment. Do not add AWS access keys.

## 4. Make the GHCR image pullable

The EC2 deployment pulls the image without a registry password. In GitHub, open the package created under **Packages → devops-assessment** and set package visibility to **Public**, or modify the deployment script to use a separately managed read-only package credential. Never put a PAT in source code.

## 5. Verify

After pushing to `main`, open **Actions → CD**. Confirm the multi-architecture image build and SSM deployment, then run:

```bash
curl http://<EC2_PUBLIC_IP>:8080/health
```

## 6. Cost and cleanup

EC2, EBS, Elastic IP, CloudWatch Logs and data transfer may incur charges. After evidence collection:

```bash
terraform destroy -var-file=staging.tfvars \
  -var="github_oidc_provider_arn=arn:aws:iam::<ACCOUNT_ID>:oidc-provider/token.actions.githubusercontent.com"
```

Review every Terraform plan before applying or destroying resources.
