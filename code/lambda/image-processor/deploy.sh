#!/usr/bin/env bash
###############################################################################
# Workshop Image Processor — Lambda Deployment Script
# ========================================================
# Packages and deploys the image processor Lambda function, configures S3
# event notifications.
#
# In production, this Lambda would sit in account 222222222222 (web-hosting)
# behind the CloudFront distribution for dev.example.org.
# For the workshop, we deploy to 111111111111 (workshop-ai, us-west-2).
#
# Usage:
#   source ../setup.sh
#   ./deploy.sh [bucket-name]
###############################################################################
set -euo pipefail

# Configuration — workshop values (no workshop platform env vars)
AWS_PROFILE="${AWS_PROFILE:-workshop-ai}"
AWS_REGION="${AWS_REGION:-us-west-2}"
FUNCTION_NAME="${LAMBDA_FUNCTION:-workshop-image-processor}"
ROLE_NAME="${LAMBDA_ROLE:-workshop-lambda-exec}"
BUCKET_NAME="${1:-${GP_BUCKET_WORKSHOP:-workshop-workshop-raw}}"
ACCOUNT_ID=$(aws sts get-caller-identity --profile "$AWS_PROFILE" --region "$AWS_REGION" --query Account --output text)
ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${ROLE_NAME}"

echo "------------------------------------------------------------"
echo "  workshop image processor — lambda deployment"
echo "------------------------------------------------------------"
echo ""
echo "  profile:   ${AWS_PROFILE}"
echo "  region:    ${AWS_REGION}"
echo "  function:  ${FUNCTION_NAME}"
echo "  bucket:    ${BUCKET_NAME}"
echo "  role:      ${ROLE_NAME}"
echo ""

# --- Step 1: Package the Lambda function ---
echo "  step 1: packaging lambda function..."

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_DIR=$(mktemp -d)
ZIP_FILE="${PACKAGE_DIR}/function.zip"

cp "${SCRIPT_DIR}/index.py" "${PACKAGE_DIR}/"
cd "${PACKAGE_DIR}"
zip -j "${ZIP_FILE}" index.py > /dev/null 2>&1

echo "    package created: $(du -h "${ZIP_FILE}" | cut -f1)"

# --- Step 2: Create or update the Lambda function ---
echo "  step 2: creating/updating lambda function..."

if aws lambda get-function --function-name "${FUNCTION_NAME}" --region "${AWS_REGION}" --profile "${AWS_PROFILE}" > /dev/null 2>&1; then
    echo "    function exists, updating code..."
    aws lambda update-function-code \
        --function-name "${FUNCTION_NAME}" \
        --zip-file "fileb://${ZIP_FILE}" \
        --region "${AWS_REGION}" \
        --profile "${AWS_PROFILE}" \
        --output text --query 'FunctionArn' > /dev/null

    aws lambda wait function-updated \
        --function-name "${FUNCTION_NAME}" \
        --region "${AWS_REGION}" \
        --profile "${AWS_PROFILE}"

    echo "    function updated"
else
    echo "    creating new function..."
    aws lambda create-function \
        --function-name "${FUNCTION_NAME}" \
        --runtime python3.12 \
        --handler index.lambda_handler \
        --role "${ROLE_ARN}" \
        --zip-file "fileb://${ZIP_FILE}" \
        --timeout 30 \
        --memory-size 256 \
        --region "${AWS_REGION}" \
        --profile "${AWS_PROFILE}" \
        --description "Workshop image processor — workshop demo" \
        --output text --query 'FunctionArn' > /dev/null

    aws lambda wait function-active-v2 \
        --function-name "${FUNCTION_NAME}" \
        --region "${AWS_REGION}" \
        --profile "${AWS_PROFILE}"

    echo "    function created"
fi

FUNCTION_ARN=$(aws lambda get-function \
    --function-name "${FUNCTION_NAME}" \
    --region "${AWS_REGION}" \
    --profile "${AWS_PROFILE}" \
    --query 'Configuration.FunctionArn' --output text)

echo "    arn: ${FUNCTION_ARN}"

# --- Step 3: Add S3 invoke permission ---
echo "  step 3: configuring S3 invoke permission..."

aws lambda remove-permission \
    --function-name "${FUNCTION_NAME}" \
    --statement-id "s3-invoke-workshop" \
    --region "${AWS_REGION}" \
    --profile "${AWS_PROFILE}" 2>/dev/null || true

aws lambda add-permission \
    --function-name "${FUNCTION_NAME}" \
    --statement-id "s3-invoke-workshop" \
    --action "lambda:InvokeFunction" \
    --principal s3.amazonaws.com \
    --source-arn "arn:aws:s3:::${BUCKET_NAME}" \
    --source-account "${ACCOUNT_ID}" \
    --region "${AWS_REGION}" \
    --profile "${AWS_PROFILE}" \
    --output text > /dev/null

echo "    permission granted"

# --- Step 4: Configure S3 event notification ---
echo "  step 4: configuring S3 event notifications..."

NOTIFICATION_CONFIG=$(cat <<EOF
{
    "LambdaFunctionConfigurations": [
        {
            "Id": "workshop-image-upload-png",
            "LambdaFunctionArn": "${FUNCTION_ARN}",
            "Events": ["s3:ObjectCreated:Put", "s3:ObjectCreated:CompleteMultipartUpload"],
            "Filter": {
                "Key": {
                    "FilterRules": [
                        {"Name": "prefix", "Value": "uploads/"},
                        {"Name": "suffix", "Value": ".png"}
                    ]
                }
            }
        },
        {
            "Id": "workshop-image-upload-jpg",
            "LambdaFunctionArn": "${FUNCTION_ARN}",
            "Events": ["s3:ObjectCreated:Put", "s3:ObjectCreated:CompleteMultipartUpload"],
            "Filter": {
                "Key": {
                    "FilterRules": [
                        {"Name": "prefix", "Value": "uploads/"},
                        {"Name": "suffix", "Value": ".jpg"}
                    ]
                }
            }
        },
        {
            "Id": "workshop-image-upload-webp",
            "LambdaFunctionArn": "${FUNCTION_ARN}",
            "Events": ["s3:ObjectCreated:Put", "s3:ObjectCreated:CompleteMultipartUpload"],
            "Filter": {
                "Key": {
                    "FilterRules": [
                        {"Name": "prefix", "Value": "uploads/"},
                        {"Name": "suffix", "Value": ".webp"}
                    ]
                }
            }
        }
    ]
}
EOF
)

aws s3api put-bucket-notification-configuration \
    --bucket "${BUCKET_NAME}" \
    --notification-configuration "${NOTIFICATION_CONFIG}" \
    --region "${AWS_REGION}" \
    --profile "${AWS_PROFILE}"

echo "    notifications configured (uploads/*.png, *.jpg, *.webp)"

# --- Step 5: Verify ---
echo ""
echo "  step 5: verifying..."

STATUS=$(aws lambda get-function \
    --function-name "${FUNCTION_NAME}" \
    --region "${AWS_REGION}" \
    --profile "${AWS_PROFILE}" \
    --query 'Configuration.State' --output text)

if [ "${STATUS}" = "Active" ]; then
    echo "    lambda function is active and ready"
else
    echo "    lambda function state: ${STATUS} (may need a moment)"
fi

# Cleanup temp files
rm -rf "${PACKAGE_DIR}"

echo ""
echo "------------------------------------------------------------"
echo "  deployment complete"
echo ""
echo "  test it:"
echo "    aws s3 cp ~/workshops/ceboyl/code/sample-data/images/medialens-001.png \\"
echo "      s3://${BUCKET_NAME}/uploads/test.png --profile ${AWS_PROFILE}"
echo ""
echo "  check logs:"
echo "    aws logs tail /aws/lambda/${FUNCTION_NAME} --since 2m \\"
echo "      --profile ${AWS_PROFILE} --region ${AWS_REGION}"
echo "------------------------------------------------------------"
