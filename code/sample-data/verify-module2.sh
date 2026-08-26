#!/bin/bash
# =============================================================================
# Module 2 Prerequisite Verification — S3 Tables + Athena
# =============================================================================
# Verifies that the participant's environment is ready for Module 2:
#   - Environment variables are set
#   - S3 Tables API is accessible
#   - Athena API is accessible
# =============================================================================
set -euo pipefail

# Load workshop environment
source /etc/profile.d/workshop.sh 2>/dev/null || true

echo ""
echo "┌─────────────────────────────────────────────────────────────┐"
echo "│  Module 2: S3 Tables — Prerequisite Check                   │"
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

# --- Check 4: S3 Tables API access ---
echo ""
echo "  Checking S3 Tables API access..."
if aws s3tables list-table-buckets --region "${AWS_REGION:-us-east-1}" --max-buckets 1 &>/dev/null; then
    check "S3 Tables API (s3tables:ListTableBuckets)" "pass"
else
    check "S3 Tables API (s3tables:ListTableBuckets) — do you have the right IAM permissions?" "fail"
fi

# --- Check 5: Athena API access ---
echo "  Checking Athena API access..."
if aws athena list-work-groups --region "${AWS_REGION:-us-east-1}" --max-results 1 &>/dev/null; then
    check "Athena API (athena:ListWorkGroups)" "pass"
else
    check "Athena API (athena:ListWorkGroups) — do you have the right IAM permissions?" "fail"
fi

# --- Summary ---
echo ""
echo "─────────────────────────────────────────────────────────────"
TOTAL=$((PASS + FAIL))
echo "  Results: ${PASS}/${TOTAL} checks passed"
echo ""

if [[ $FAIL -eq 0 ]]; then
    echo "  🎉 All checks passed! You're ready for Module 2."
    echo ""
    exit 0
else
    echo "  ⚠️  Some checks failed. Please resolve before continuing."
    echo "  💡 Tip: Run 'workshop-info' to see your current environment."
    echo ""
    exit 1
fi
