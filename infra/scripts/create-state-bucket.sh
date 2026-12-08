#!/usr/bin/env bash
# Creates the S3 bucket that holds Terraform's state. Run once per account and region. It is kept
# apart from the stack on purpose: terraform destroy must never delete its own state.
#
#   scripts/create-state-bucket.sh <bucket name> <region>
set -euo pipefail
bucket=${1:?bucket name} region=${2:?region}

if [ "$region" = us-east-1 ]; then
  aws s3api create-bucket --bucket "$bucket" --region "$region"
else
  aws s3api create-bucket --bucket "$bucket" --region "$region" \
    --create-bucket-configuration "LocationConstraint=$region"
fi
aws s3api put-bucket-versioning --bucket "$bucket" --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket "$bucket" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
echo "State bucket ready: terraform init -backend-config=bucket=$bucket -backend-config=region=$region"
