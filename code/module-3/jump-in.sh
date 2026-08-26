#!/bin/bash
# =============================================================================
# Module 3 Jump-In — Creates demo vector index in existing my-vectors bucket
# Workshop Edition
# =============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../setup.sh" 2>/dev/null || { echo "run: source code/setup.sh first"; exit 1; }

echo "  module 3 jump-in: creating workshop demo index..."
echo "  bucket: ${VECTOR_BUCKET} (existing production bucket)"
echo "  index: ${VECTOR_INDEX_DEMO} (workshop-only, safe to delete)"
echo "  model: ${EMBEDDING_MODEL} (${EMBEDDING_DIM} dimensions)"
echo ""

# Create demo index (will not collide with production indexes)
echo "  creating index: ${VECTOR_INDEX_DEMO}"
aws s3vectors create-index \
  --vector-bucket-name ${VECTOR_BUCKET} \
  --index-name ${VECTOR_INDEX_DEMO} \
  --dimension ${EMBEDDING_DIM} \
  --distance-metric ${EMBEDDING_DISTANCE} \
  --metadata-configuration '{"fields":{"category":{"type":"string"},"image_id":{"type":"string"}}}' \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} 2>/dev/null || echo "  (already exists)"

# Generate embeddings and store them
echo "  generating embeddings with ${EMBEDDING_MODEL}..."
python3 "${SCRIPT_DIR}/generate-embeddings.py" \
  --input "${SCRIPT_DIR}/../sample-data/image-descriptions.json" \
  --output /tmp/workshop-embeddings.json \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}

echo ""
echo "  jump-in complete. next steps:"
echo "    python3 code/module-3/search-vectors.py \"ocean at dusk\" --bucket ${VECTOR_BUCKET} --index ${VECTOR_INDEX_DEMO}"
echo ""
echo "  to clean up later:"
echo "    aws s3vectors delete-index --vector-bucket-name ${VECTOR_BUCKET} --index-name ${VECTOR_INDEX_DEMO} --profile ${AWS_PROFILE} --region ${AWS_REGION}"
