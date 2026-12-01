#!/usr/bin/env bash
set -euo pipefail

endpoint="${AWS_ENDPOINT_URL:-http://localhost:4566}"
region="${AWS_DEFAULT_REGION:-us-east-1}"
bucket="${TF_STATE_BUCKET:-local-devops-lab-terraform-state}"
table="${TF_STATE_LOCK_TABLE:-local-devops-lab-terraform-locks}"

if ! aws --endpoint-url "$endpoint" s3api head-bucket --bucket "$bucket" >/dev/null 2>&1; then
  aws --endpoint-url "$endpoint" s3api create-bucket --bucket "$bucket" \
    --region "$region" >/dev/null
fi

if ! aws --endpoint-url "$endpoint" dynamodb describe-table \
  --table-name "$table" >/dev/null 2>&1; then
  aws --endpoint-url "$endpoint" dynamodb create-table \
    --table-name "$table" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST >/dev/null
  aws --endpoint-url "$endpoint" dynamodb wait table-exists --table-name "$table"
fi
