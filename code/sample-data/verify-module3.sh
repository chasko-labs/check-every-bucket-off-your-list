#!/bin/bash
# =============================================================================
# Module 3 Prerequisite Verification — Bedrock + S3 Vectors
# =============================================================================
# Verifies that the participant's environment is ready for Module 3:
#   - Environment variables are set
#   - Bedrock Titan Embed V2 model is accessible
#   - S3 Vectors API is accessible
# =============================================================================
set -euo pipefail

# Load workshop environment
source /etc/profile.d/workshop.sh 2>/dev/null || true

echo ""
echo "┌─────────────────────────────────────────────────────────────┐"
echo "│  Module 3: S3 Vectors — Prerequisite Check                  │"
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

# --- Check 4: Bedrock Titan Embeddings V2 ---
echo ""
echo "  Checking Bedrock Titan Embed V2 access..."
echo "  (This sends a small test embedding request)"

# Create a minimal test payload
TEST_PAYLOAD='{"inputText": "test", "dimensions": 256, "normalize": true}'
TEMP_FILE=$(mktemp)

if aws bedrock-runtime invoke-model \
    --region "${AWS_REGION:-us-east-1}" \
    --model-id "amazon.titan-embed-text-v2:0" \
    --content-type "application/json" \
    --accept "application/json" \
    --body "$TEST_PAYLOAD" \
    "$TEMP_FILE" &>/dev/null; then
    
    # Verify we got a valid embedding back
    if jq -e '.embedding' "$TEMP_FILE" &>/dev/null; then
        EMBED_DIM=$(jq '.embedding | length' "$TEMP_FILE")
        check "Bedrock Titan Embed V2 (returned ${EMBED_DIM}-dim vector)" "pass"
    else
        check "Bedrock Titan Embed V2 — model responded but no embedding in output" "fail"
    fi
else
    check "Bedrock Titan Embed V2 — ensure model access is enabled in Bedrock console" "fail"
fi
rm -f "$TEMP_FILE"

# --- Check 5: S3 Vectors API access ---
echo "  Checking S3 Vectors API access..."
if aws s3vectors list-vector-buckets --region "${AWS_REGION:-us-east-1}" --max-vector-buckets 1 &>/dev/null; then
    check "S3 Vectors API (s3vectors:ListVectorBuckets)" "pass"
else
    check "S3 Vectors API (s3vectors:ListVectorBuckets) — do you have the right IAM permissions?" "fail"
fi

# --- Summary ---
echo ""
echo "─────────────────────────────────────────────────────────────"
TOTAL=$((PASS + FAIL))
echo "  Results: ${PASS}/${TOTAL} checks passed"
echo ""

if [[ $FAIL -eq 0 ]]; then
    echo "  🎉 All checks passed! You're ready for Module 3."
    echo ""
    exit 0
else
    echo "  ⚠️  Some checks failed. Please resolve before continuing."
    echo "  💡 Tips:"
    echo "     - Bedrock model access: AWS Console → Bedrock → Model access"
    echo "     - S3 Vectors: Ensure your region supports S3 Vectors"
    echo "     - Run 'workshop-info' to see your current environment."
    echo ""
    exit 1
fi
