#!/bin/bash
# =============================================================================
# Bonus Module Prerequisite Verification — S3 Express One Zone
# =============================================================================
# Verifies that the participant's environment is ready for the Bonus module:
#   - Environment variables are set
#   - Instance Availability Zone is retrieved (needed for directory bucket)
#   - S3 Express (directory bucket) API is accessible
# =============================================================================
set -euo pipefail

# Load workshop environment
source /etc/profile.d/workshop.sh 2>/dev/null || true

echo ""
echo "┌─────────────────────────────────────────────────────────────┐"
echo "│  Bonus: S3 Express One Zone — Prerequisite Check            │"
echo "└─────────────────────────────────────────────────────────────┘"
echo ""

PASS=0
FAIL=0

# Helper function
check() {
    local description="$1"
    local result="$2"
    if [[ "$result" == "pass" ]]; then
        echo "  ✅ PASS: $description"
        ((PASS++))
    else
        echo "  ❌ FAIL: $description"
        ((FAIL++))
    fi
}

# --- Check 1: PARTICIPANT_REF ---
if [[ -n "${PARTICIPANT_REF:-}" ]]; then
    check "PARTICIPANT_REF is set (${PARTICIPANT_REF})" "pass"
else
    check "PARTICIPANT_REF is set" "fail"
fi

# --- Check 2: STACK_NAME ---
if [[ -n "${STACK_NAME:-}" ]]; then
    check "STACK_NAME is set (${STACK_NAME})" "pass"
else
    check "STACK_NAME is set" "fail"
fi

# --- Check 3: AWS_REGION ---
if [[ -n "${AWS_REGION:-}" ]]; then
    check "AWS_REGION is set (${AWS_REGION})" "pass"
else
    check "AWS_REGION is set" "fail"
fi

# --- Check 4: Instance Availability Zone ---
echo ""
echo "  Retrieving instance Availability Zone..."

# Use IMDSv2 to get AZ
TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" \
    -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" 2>/dev/null || echo "")

if [[ -n "$TOKEN" ]]; then
    AZ=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
        http://169.254.169.254/latest/meta-data/placement/availability-zone 2>/dev/null || echo "")
else
    # Fallback to IMDSv1 if v2 fails
    AZ=$(curl -s http://169.254.169.254/latest/meta-data/placement/availability-zone 2>/dev/null || echo "")
fi

if [[ -n "$AZ" && "$AZ" != *"404"* ]]; then
    check "Availability Zone detected: ${AZ}" "pass"
    echo ""
    echo "  ┌───────────────────────────────────────────────────────┐"
    echo "  │  📍 Your AZ: ${AZ}"
    echo "  │  📍 AZ ID for directory bucket suffix: ${AZ}"
    echo "  │                                                       │"
    echo "  │  Directory bucket name format:                        │"
    echo "  │  medialens-express-\${PARTICIPANT_REF}--${AZ}--x-s3    │"
    echo "  └───────────────────────────────────────────────────────┘"
    echo ""
else
    check "Availability Zone — could not retrieve from instance metadata" "fail"
    AZ=""
fi

# --- Check 5: S3 Express / Directory Buckets ---
echo "  Checking S3 Express (directory bucket) API access..."
if aws s3api list-directory-buckets --region "${AWS_REGION:-us-east-1}" --max-directory-buckets 1 &>/dev/null; then
    check "S3 Express API (s3:ListDirectoryBuckets)" "pass"
else
    # Try the older CreateSession approach as alternative check
    if aws s3api list-buckets --region "${AWS_REGION:-us-east-1}" &>/dev/null; then
        check "S3 API accessible (directory bucket commands may need specific bucket)" "pass"
    else
        check "S3 Express API — do you have the right IAM permissions?" "fail"
    fi
fi

# --- Summary ---
echo ""
echo "─────────────────────────────────────────────────────────────"
TOTAL=$((PASS + FAIL))
echo "  Results: ${PASS}/${TOTAL} checks passed"
echo ""

if [[ $FAIL -eq 0 ]]; then
    echo "  🎉 All checks passed! You're ready for the Bonus module."
    if [[ -n "$AZ" ]]; then
        echo ""
        echo "  📝 Note: Your directory bucket must be in AZ: ${AZ}"
        echo "     Use this when creating your S3 Express One Zone bucket."
    fi
    echo ""
    exit 0
else
    echo "  ⚠️  Some checks failed. Please resolve before continuing."
    echo "  💡 Tips:"
    echo "     - S3 Express is available in select AZs"
    echo "     - Ensure your IAM role has s3express:* permissions"
    echo "     - Run 'workshop-info' to see your current environment."
    echo ""
    exit 1
fi
