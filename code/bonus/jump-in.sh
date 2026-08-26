#!/bin/bash
# =============================================================================
# Bonus Module Jump-In — Creates GP + Directory buckets for benchmarking
# Workshop Edition
# =============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../setup.sh" 2>/dev/null || { echo "run: source code/setup.sh first"; exit 1; }

echo "  bonus module jump-in: creating benchmark buckets..."
echo ""

# Prompt for AZ ID if not set
if [[ "${AZ_ID}" == "usw2-az1" ]]; then
  echo "  using default AZ_ID: ${AZ_ID}"
  echo "  to change: export AZ_ID=usw2-azN before running this script"
  echo ""
  echo "  available AZs:"
  aws ec2 describe-availability-zones \
    --profile ${AWS_PROFILE} --region ${AWS_REGION} \
    --query "AvailabilityZones[*].[ZoneName, ZoneId]" \
    --output table
  echo ""
fi

DIR_BUCKET="workshop-comfyui-hot--${AZ_ID}--x-s3"

# Create GP bucket (for comparison)
echo "  creating GP bucket: ${GP_BUCKET_WORKSHOP}"
aws s3api create-bucket \
  --bucket ${GP_BUCKET_WORKSHOP} \
  --region ${AWS_REGION} \
  --profile ${AWS_PROFILE} \
  --create-bucket-configuration LocationConstraint=${AWS_REGION} 2>/dev/null || echo "  (already exists)"

# Create Directory bucket
echo "  creating directory bucket: ${DIR_BUCKET}"
aws s3api create-bucket \
  --bucket ${DIR_BUCKET} \
  --region ${AWS_REGION} \
  --profile ${AWS_PROFILE} \
  --create-bucket-configuration \
    "Location={Type=AvailabilityZone,Name=${AZ_ID}},Bucket={DataRedundancy=SingleAvailabilityZone,Type=Directory}" 2>/dev/null || echo "  (already exists)"

# Upload test data to GP bucket
echo "  uploading sample data to GP bucket..."
aws s3 cp "${SCRIPT_DIR}/../sample-data/images/" \
  "s3://${GP_BUCKET_WORKSHOP}/uploads/" \
  --recursive --profile ${AWS_PROFILE} --quiet

echo ""
echo "  jump-in complete. run the benchmark:"
echo ""
echo "    python3 code/bonus/benchmark-buckets.py \\"
echo "      --gp-bucket ${GP_BUCKET_WORKSHOP} \\"
echo "      --dir-bucket ${DIR_BUCKET} \\"
echo "      --iterations 50"
echo ""
echo "  export AZ_ID=\"${AZ_ID}\""
echo "  export DIR_BUCKET=\"${DIR_BUCKET}\""
export DIR_BUCKET
