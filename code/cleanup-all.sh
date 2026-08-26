#!/usr/bin/env bash
###############################################################################
# Check Every Bucket Off Your List - Master Cleanup Script
# =========================================================
# Removes ALL workshop resources for a participant. Run this at the end
# of the workshop or to reset a participant's environment.
#
# Resources cleaned:
#   - General Purpose bucket (emptied + deleted)
#   - Lambda function + S3 notification
#   - Table Bucket (table → namespace → bucket)
#   - Vector Bucket (index → bucket)
#   - Directory Bucket (emptied + deleted)
###############################################################################
set -euo pipefail

# Load environment variables
source /etc/profile.d/workshop.sh

# Derived names
GP_BUCKET="${STACK_NAME}-${PARTICIPANT_REF}-medialens-gp"
LAMBDA_FUNCTION="${STACK_NAME}-${PARTICIPANT_REF}-medialens-processor"
TABLE_BUCKET_NAME="${STACK_NAME}-${PARTICIPANT_REF}-medialens-analytics"
VECTOR_BUCKET_NAME="${STACK_NAME}-${PARTICIPANT_REF}-medialens-vectors"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

echo "╔══════════════════════════════════════════════════════════════╗"
echo "║  🧹 Workshop Cleanup - Removing All Resources               ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""
echo "  Participant: ${PARTICIPANT_REF}"
echo "  Stack:       ${STACK_NAME}"
echo "  Region:      ${AWS_REGION}"
echo ""
echo "  ⚠️  This will delete ALL workshop resources!"
echo ""
read -p "  Continue? (y/N) " -n 1 -r
echo ""
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "  Cancelled."
    exit 0
fi
echo ""

# Track results
SUCCESSES=0
FAILURES=0
SKIPPED=0

report_status() {
    local resource="$1"
    local status="$2"
    case "${status}" in
        success)
            echo "  ✅ ${resource}"
            SUCCESSES=$((SUCCESSES + 1))
            ;;
        failed)
            echo "  ❌ ${resource}"
            FAILURES=$((FAILURES + 1))
            ;;
        skipped)
            echo "  ⏭️  ${resource} (not found)"
            SKIPPED=$((SKIPPED + 1))
            ;;
    esac
}

# ─── 1. Delete Lambda Function ──────────────────────────────────────────────
echo "⏳ [1/6] Removing Lambda function..."

if aws lambda get-function --function-name "${LAMBDA_FUNCTION}" --region "${AWS_REGION}" > /dev/null 2>&1; then
    # Remove S3 notification first
    aws s3api put-bucket-notification-configuration \
        --bucket "${GP_BUCKET}" \
        --notification-configuration '{"LambdaFunctionConfigurations":[]}' \
        --region "${AWS_REGION}" 2>/dev/null || true

    aws lambda delete-function \
        --function-name "${LAMBDA_FUNCTION}" \
        --region "${AWS_REGION}" 2>/dev/null && \
        report_status "Lambda: ${LAMBDA_FUNCTION}" "success" || \
        report_status "Lambda: ${LAMBDA_FUNCTION}" "failed"
else
    report_status "Lambda: ${LAMBDA_FUNCTION}" "skipped"
fi

# ─── 2. Empty and Delete GP Bucket ─────────────────────────────────────────
echo "⏳ [2/6] Removing General Purpose bucket..."

if aws s3api head-bucket --bucket "${GP_BUCKET}" 2>/dev/null; then
    echo "   Emptying bucket..."
    aws s3 rm "s3://${GP_BUCKET}" --recursive --region "${AWS_REGION}" --quiet 2>/dev/null || true

    # Also delete any versioned objects
    VERSIONS=$(aws s3api list-object-versions \
        --bucket "${GP_BUCKET}" \
        --region "${AWS_REGION}" \
        --query '{Objects: [Versions,DeleteMarkers][].{Key:Key,VersionId:VersionId}}' \
        --output json 2>/dev/null || echo '{"Objects":[]}')

    if echo "${VERSIONS}" | jq -e '.Objects | length > 0' > /dev/null 2>&1; then
        echo "   Removing versioned objects..."
        echo "${VERSIONS}" | jq '{Objects: .Objects, Quiet: true}' | \
            aws s3api delete-objects \
                --bucket "${GP_BUCKET}" \
                --delete file:///dev/stdin \
                --region "${AWS_REGION}" > /dev/null 2>&1 || true
    fi

    aws s3api delete-bucket \
        --bucket "${GP_BUCKET}" \
        --region "${AWS_REGION}" 2>/dev/null && \
        report_status "GP Bucket: ${GP_BUCKET}" "success" || \
        report_status "GP Bucket: ${GP_BUCKET}" "failed"
else
    report_status "GP Bucket: ${GP_BUCKET}" "skipped"
fi

# ─── 3. Delete Table Bucket ────────────────────────────────────────────────
echo "⏳ [3/6] Removing Table Bucket..."

TABLE_BUCKET_ARN=$(aws s3tables list-table-buckets \
    --region "${AWS_REGION}" \
    --query "tableBuckets[?name=='${TABLE_BUCKET_NAME}'].arn" \
    --output text 2>/dev/null || echo "")

if [ -n "${TABLE_BUCKET_ARN}" ] && [ "${TABLE_BUCKET_ARN}" != "None" ]; then
    # Delete tables first
    echo "   Deleting tables..."
    TABLES=$(aws s3tables list-tables \
        --table-bucket-arn "${TABLE_BUCKET_ARN}" \
        --namespace "medialens" \
        --region "${AWS_REGION}" \
        --query 'tables[].name' --output text 2>/dev/null || echo "")

    for TABLE in ${TABLES}; do
        aws s3tables delete-table \
            --table-bucket-arn "${TABLE_BUCKET_ARN}" \
            --namespace "medialens" \
            --name "${TABLE}" \
            --region "${AWS_REGION}" 2>/dev/null || true
        echo "   ✓ Deleted table: ${TABLE}"
    done

    # Delete namespace
    echo "   Deleting namespace..."
    aws s3tables delete-namespace \
        --table-bucket-arn "${TABLE_BUCKET_ARN}" \
        --namespace "medialens" \
        --region "${AWS_REGION}" 2>/dev/null || true

    # Delete table bucket
    aws s3tables delete-table-bucket \
        --table-bucket-arn "${TABLE_BUCKET_ARN}" \
        --region "${AWS_REGION}" 2>/dev/null && \
        report_status "Table Bucket: ${TABLE_BUCKET_NAME}" "success" || \
        report_status "Table Bucket: ${TABLE_BUCKET_NAME}" "failed"
else
    report_status "Table Bucket: ${TABLE_BUCKET_NAME}" "skipped"
fi

# ─── 4. Delete Vector Bucket ──────────────────────────────────────────────
echo "⏳ [4/6] Removing Vector Bucket..."

VECTOR_BUCKET_EXISTS=$(aws s3vectors list-vector-buckets \
    --region "${AWS_REGION}" \
    --query "vectorBuckets[?name=='${VECTOR_BUCKET_NAME}'].name" \
    --output text 2>/dev/null || echo "")

if [ -n "${VECTOR_BUCKET_EXISTS}" ] && [ "${VECTOR_BUCKET_EXISTS}" != "None" ]; then
    # Delete indexes first
    echo "   Deleting vector indexes..."
    INDEXES=$(aws s3vectors list-vector-bucket-indexes \
        --vector-bucket-name "${VECTOR_BUCKET_NAME}" \
        --region "${AWS_REGION}" \
        --query 'indexes[].indexName' --output text 2>/dev/null || echo "")

    for INDEX in ${INDEXES}; do
        aws s3vectors delete-index \
            --vector-bucket-name "${VECTOR_BUCKET_NAME}" \
            --index-name "${INDEX}" \
            --region "${AWS_REGION}" 2>/dev/null || true
        echo "   ✓ Deleted index: ${INDEX}"
    done

    # Wait briefly for index deletion
    sleep 3

    # Delete vector bucket
    aws s3vectors delete-vector-bucket \
        --vector-bucket-name "${VECTOR_BUCKET_NAME}" \
        --region "${AWS_REGION}" 2>/dev/null && \
        report_status "Vector Bucket: ${VECTOR_BUCKET_NAME}" "success" || \
        report_status "Vector Bucket: ${VECTOR_BUCKET_NAME}" "failed"
else
    report_status "Vector Bucket: ${VECTOR_BUCKET_NAME}" "skipped"
fi

# ─── 5. Delete Directory Bucket ────────────────────────────────────────────
echo "⏳ [5/6] Removing Directory Bucket..."

# Detect AZ ID for directory bucket name
TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" \
    -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" 2>/dev/null || echo "")

if [ -n "${TOKEN}" ]; then
    INSTANCE_AZ=$(curl -s -H "X-aws-ec2-metadata-token: ${TOKEN}" \
        "http://169.254.169.254/latest/meta-data/placement/availability-zone" 2>/dev/null || echo "")

    if [ -n "${INSTANCE_AZ}" ]; then
        AZ_ID=$(aws ec2 describe-availability-zones \
            --zone-names "${INSTANCE_AZ}" \
            --region "${AWS_REGION}" \
            --query 'AvailabilityZones[0].ZoneId' --output text 2>/dev/null || echo "use1-az4")
    else
        AZ_ID="use1-az4"
    fi
else
    AZ_ID="use1-az4"
fi

DIR_BUCKET="${STACK_NAME}-${PARTICIPANT_REF}-medialens-hot--${AZ_ID}--x-s3"

if aws s3api head-bucket --bucket "${DIR_BUCKET}" 2>/dev/null; then
    echo "   Emptying directory bucket..."
    aws s3 rm "s3://${DIR_BUCKET}" --recursive --region "${AWS_REGION}" --quiet 2>/dev/null || true

    aws s3api delete-bucket \
        --bucket "${DIR_BUCKET}" \
        --region "${AWS_REGION}" 2>/dev/null && \
        report_status "Directory Bucket: ${DIR_BUCKET}" "success" || \
        report_status "Directory Bucket: ${DIR_BUCKET}" "failed"
else
    report_status "Directory Bucket: ${DIR_BUCKET}" "skipped"
fi

# ─── 6. Remove local workshop files ────────────────────────────────────────
echo "⏳ [6/6] Cleaning local files..."

rm -f /tmp/embeddings-${PARTICIPANT_REF}.json 2>/dev/null || true
rm -rf /tmp/workshop-benchmark-${PARTICIPANT_REF} 2>/dev/null || true
report_status "Local temp files" "success"

# ─── Summary ───────────────────────────────────────────────────────────────
echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║  🧹 Cleanup Complete                                        ║"
echo "╠══════════════════════════════════════════════════════════════╣"
echo "║                                                              ║"
echo "║  ✅ Succeeded: ${SUCCESSES}"
echo "║  ❌ Failed:    ${FAILURES}"
echo "║  ⏭️  Skipped:   ${SKIPPED}"
echo "║                                                              ║"
if [ ${FAILURES} -gt 0 ]; then
echo "║  ⚠️  Some resources failed to delete.                        ║"
echo "║     Check AWS Console for remaining resources.               ║"
else
echo "║  All workshop resources have been removed! 🎉               ║"
fi
echo "║                                                              ║"
echo "╚══════════════════════════════════════════════════════════════╝"
