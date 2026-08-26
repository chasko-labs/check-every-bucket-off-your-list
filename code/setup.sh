#!/bin/bash
# =============================================================================
# Check Every Bucket Off Your List — Workshop Local Environment Setup
# =============================================================================
# Source this file before running any workshop code:
#   source ~/workshops/ceboyl/code/setup.sh
#
# Configures AWS profiles, regions, and resource names for the workshop
# 3-account environment (bare-metal workshop-host, no EC2/IMDS).
# =============================================================================
set -euo pipefail

echo "------------------------------------------------------------"
echo "  Check Every Bucket Off Your List — Workshop Edition"
echo "------------------------------------------------------------"

# -----------------------------------------------------------------------------
# 1. Account topology
# -----------------------------------------------------------------------------
export KIRO_ACCOUNT="111111111111"
export KIRO_PROFILE="workshop-ai"
export KIRO_REGION="us-west-2"

export DOMAINS_ACCOUNT="222222222222"
export DOMAINS_PROFILE="workshop-web"
export DOMAINS_REGION="us-east-1"

export JITSI_ACCOUNT="333333333333"
export JITSI_PROFILE="workshop-video"
export JITSI_REGION="us-west-2"

# Default profile for this workshop (AI/ML account — Table Buckets, Vectors, Directory)
export AWS_PROFILE="${KIRO_PROFILE}"
export AWS_REGION="${KIRO_REGION}"
export AWS_DEFAULT_REGION="${KIRO_REGION}"

# -----------------------------------------------------------------------------
# 2. Resource naming (no PREFIX derivation — flat workshop names)
# -----------------------------------------------------------------------------
export PREFIX="workshop"

# Module 1 — General Purpose
export GP_BUCKET_WORKSHOP="workshop-workshop-raw"
export GP_BUCKET_RECORDINGS="video-recordings-abc123"
export CDN_BUCKETS="example.org auth.example.org dev.example.org awsug.example.org quantum.example.org"

# Module 2 — Table Buckets
export TABLE_BUCKET_NAME="workshop-session-telemetry"
export TABLE_NAMESPACE="agents"
export TABLE_NAME="agent_events"
export ATHENA_WORKGROUP="primary"

# Module 3 — Vector Buckets (existing production infrastructure)
export VECTOR_BUCKET="my-vectors"
export VECTOR_INDEX_PRODUCTION="agent-memory"
export VECTOR_INDEX_DEMO="workshop-demo"
export EMBEDDING_MODEL="amazon.nova-embed-multimodal-v1:0"
export EMBEDDING_DIM="3072"
export EMBEDDING_DISTANCE="cosine"

# Bonus — Directory Buckets
# AZ_ID must be set manually (bare-metal, no IMDS)
# Find your AZ: aws ec2 describe-availability-zones --profile workshop-ai --region us-west-2
export AZ_ID="${AZ_ID:-usw2-az1}"
export DIR_BUCKET="workshop-comfyui-hot--${AZ_ID}--x-s3"

# Lambda
export LAMBDA_FUNCTION="workshop-image-processor"
export LAMBDA_ROLE="workshop-lambda-exec"

# -----------------------------------------------------------------------------
# 3. Helper functions
# -----------------------------------------------------------------------------
use_ai() {
  export AWS_PROFILE="${KIRO_PROFILE}"
  export AWS_REGION="${KIRO_REGION}"
  echo "  switched to: ${KIRO_PROFILE} (${KIRO_REGION}) — AI/ML account"
}

use_domains() {
  export AWS_PROFILE="${DOMAINS_PROFILE}"
  export AWS_REGION="${DOMAINS_REGION}"
  echo "  switched to: ${DOMAINS_PROFILE} (${DOMAINS_REGION}) — websites account"
}

use_video() {
  export AWS_PROFILE="${JITSI_PROFILE}"
  export AWS_REGION="${JITSI_REGION}"
  echo "  switched to: ${JITSI_PROFILE} (${JITSI_REGION}) — video account"
}

workshop_info() {
  echo ""
  echo "  workshop workshop environment"
  echo "  ─────────────────────────────────────────────────"
  echo "  active profile:   ${AWS_PROFILE}"
  echo "  active region:    ${AWS_REGION}"
  echo "  ─────────────────────────────────────────────────"
  echo "  ai-ml account:     ${KIRO_ACCOUNT} (${KIRO_REGION})"
  echo "  domains account:  ${DOMAINS_ACCOUNT} (${DOMAINS_REGION})"
  echo "  video-hosting account:    ${JITSI_ACCOUNT} (${JITSI_REGION})"
  echo "  ─────────────────────────────────────────────────"
  echo "  vector bucket:    ${VECTOR_BUCKET} (existing, 3072-dim Nova)"
  echo "  table bucket:     ${TABLE_BUCKET_NAME} (to create)"
  echo "  directory bucket: ${DIR_BUCKET} (to create)"
  echo "  ─────────────────────────────────────────────────"
  echo "  embedding model:  ${EMBEDDING_MODEL}"
  echo "  embedding dim:    ${EMBEDDING_DIM}"
  echo ""
}

# -----------------------------------------------------------------------------
# 4. Dependency check
# -----------------------------------------------------------------------------
echo "  checking dependencies..."
for cmd in jq aws python3; do
  if command -v "$cmd" &>/dev/null; then
    echo "    $cmd: ok"
  else
    echo "    $cmd: NOT FOUND (some modules may not work)"
  fi
done

# Check boto3 version
BOTO3_VER=$(python3 -c "import boto3; print(boto3.__version__)" 2>/dev/null || echo "not installed")
echo "    boto3: ${BOTO3_VER}"

# -----------------------------------------------------------------------------
# 5. Verify AWS access
# -----------------------------------------------------------------------------
echo ""
echo "  verifying AWS access..."
CALLER=$(aws sts get-caller-identity --profile "${KIRO_PROFILE}" --region "${KIRO_REGION}" --query 'Account' --output text 2>/dev/null || echo "FAILED")
if [[ "$CALLER" == "$KIRO_ACCOUNT" ]]; then
  echo "    ai-ml account: authenticated"
else
  echo "    ai-ml account: FAILED — run SSO login first"
fi

echo ""
echo "  ready — run 'workshop_info' to see environment details"
echo "  helpers: use_ai, use_web, use_video"
echo "------------------------------------------------------------"
