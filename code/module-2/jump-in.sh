#!/bin/bash
# =============================================================================
# Module 2 Jump-In — Creates Table Bucket prerequisites
# Workshop Edition
# =============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../setup.sh" 2>/dev/null || { echo "run: source code/setup.sh first"; exit 1; }

echo "  module 2 jump-in: creating table bucket prerequisites..."

# Create the table bucket
echo "  creating table bucket: ${TABLE_BUCKET_NAME}"
aws s3tables create-table-bucket \
  --name ${TABLE_BUCKET_NAME} \
  --region ${AWS_REGION} \
  --profile ${AWS_PROFILE} 2>/dev/null || echo "  (already exists)"

# Get the ARN
TABLE_BUCKET_ARN=$(aws s3tables list-table-buckets \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} \
  --query "tableBuckets[?name=='${TABLE_BUCKET_NAME}'].arn" \
  --output text)

echo "  table bucket ARN: $TABLE_BUCKET_ARN"

# Create namespace
echo "  creating namespace: ${TABLE_NAMESPACE}"
aws s3tables create-namespace \
  --table-bucket-arn $TABLE_BUCKET_ARN \
  --namespace ${TABLE_NAMESPACE} \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} 2>/dev/null || echo "  (already exists)"

# Create table
echo "  creating table: ${TABLE_NAME}"
aws s3tables create-table \
  --table-bucket-arn $TABLE_BUCKET_ARN \
  --namespace ${TABLE_NAMESPACE} \
  --name ${TABLE_NAME} \
  --format ICEBERG \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} 2>/dev/null || echo "  (already exists)"

echo ""
echo "  jump-in complete. next steps:"
echo "    1. create glue integration via console (S3 → Table buckets → Integrations)"
echo "    2. run athena queries from code/sample-data/sql/"
echo ""
echo "  export TABLE_BUCKET_ARN=\"${TABLE_BUCKET_ARN}\""
export TABLE_BUCKET_ARN
