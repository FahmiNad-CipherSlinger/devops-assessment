# Backend Bootstrap (one-time)

Create the S3 bucket and DynamoDB table for remote state before enabling the backend block in `versions.tf`.

```bash
AWS_REGION=us-east-1
BUCKET=devops-assessment-tfstate-$(aws sts get-caller-identity --query Account --output text)
TABLE=devops-assessment-tf-lock

aws s3api create-bucket --bucket "$BUCKET" --region "$AWS_REGION"
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption --bucket "$BUCKET" \
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
aws s3api put-public-access-block --bucket "$BUCKET" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

aws dynamodb create-table \
  --table-name "$TABLE" \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST \
  --region "$AWS_REGION"
```

Then update the backend block in `versions.tf` with the real bucket name and run `terraform init -migrate-state`.
