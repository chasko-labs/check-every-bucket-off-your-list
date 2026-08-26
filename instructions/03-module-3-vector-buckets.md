# Module 3: Vector Buckets + Bedrock (We're Already Ahead)

| | |
|---|---|
| **Duration** | 35 minutes |
| **Level** | Advanced |
| **Theme** | *Comparison exercise — our production 3072-dim vs workshop's beginner 1024-dim* |
| **Original workshop model** | Titan Embed V2 (1024 dimensions) |
| **Our production model** | Nova Multimodal Embeddings (3072 dimensions) |

---

## Module Overview

This module is **pure review** — we are running production S3 Vectors with superior embeddings, multiple collections, and MCP integration that the workshop participants won't have by the end of their session.

The value of walking through this: understanding exactly how the workshop's pattern maps to our architecture, and seeing the raw boto3 calls that our MCP layer abstracts away.

### Our production vs workshop comparison

| Aspect | Original Workshop | Workshop Production |
|---|---|---|
| Embedding model | `amazon.titan-embed-text-v2:0` | `amazon.nova-embed-multimodal-v1:0` |
| Dimensions | 1024 | 3072 (3x resolution) |
| Distance metric | cosine | cosine (same) |
| Vector bucket | workshop throwaway | `my-vectors` (persistent) |
| Index count | 1 (image-descriptions) | multiple (agent-memory, prompt-transcripts, etc.) |
| Access pattern | raw Python scripts | MCP server (port 8180) wrapping same API |
| Agent integration | none — manual scripts | every agents agent via `mcp_s3vectors_find` / `mcp_s3vectors_store` |
| Metadata schema | category + format | agent slug, session_id, domain-specific fields per collection |

### How our MCP layer wraps the same API

The workshop teaches raw boto3 calls. Our production wraps them:

```
Agent calls mcp_s3vectors_store(information="...", metadata={...})
    ↓
MCP server at port 8180 (infra-project docker container)
    ↓
boto3 s3vectors client → put_vectors() to my-vectors bucket
    ↓
S3 Vectors stores the 3072-dim embedding with metadata
```

The MCP bridge (`mcp-launchers/s3vectors-bridge.sh`):

```bash
#!/usr/bin/env bash
# s3vectors-bridge.sh — stdio bridge to S3 Vectors MCP (port 8180)
set -euo pipefail
S3VECTORS_URL="http://localhost:8180/mcp/"

# Wait for upstream health
S3VECTORS_HEALTH="http://localhost:8180/"
attempts=0
while ! curl -s -o /dev/null --max-time 2 "$S3VECTORS_HEALTH" 2>/dev/null; do
  attempts=$((attempts + 1))
  if [ $attempts -ge 20 ]; then
    echo "s3vectors-bridge: upstream not reachable after 30s" >&2
    exit 1
  fi
  sleep 1.5
done

exec supergateway --streamableHttp "$S3VECTORS_URL"
```

---

## Hands-On Steps (comparison exercise)

### Step 3.1 — Examine our existing Vector Bucket

We already have `my-vectors`. Let's look at what's there:

```bash
source ~/workshops/ceboyl/code/setup.sh

# List vector buckets in our account
aws s3vectors list-vector-buckets \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}

# List indexes in our bucket
aws s3vectors list-indexes \
  --vector-bucket-name ${VECTOR_BUCKET} \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}
```

**Original workshop** would create a new bucket here. We skip that — the bucket exists and has production data.

---

### Step 3.2 — Create a Workshop Demo Index (safe sandbox)

Instead of using our production indexes, create a demo index for experimentation:

```bash
# Create a workshop-only demo index (won't collide with production)
aws s3vectors create-index \
  --vector-bucket-name ${VECTOR_BUCKET} \
  --index-name ${VECTOR_INDEX_DEMO} \
  --dimension ${EMBEDDING_DIM} \
  --distance-metric ${EMBEDDING_DISTANCE} \
  --metadata-configuration '{"fields":{"category":{"type":"string"},"image_id":{"type":"string"}}}' \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}

# Verify
aws s3vectors list-indexes \
  --vector-bucket-name ${VECTOR_BUCKET} \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}
```

**Original workshop:** 1024 dimensions, Titan V2.
**Ours:** 3072 dimensions, Nova Multimodal. The extra resolution captures more semantic nuance per vector.

Dimension and distance metric CANNOT be changed after creation. If you need to change them, delete and recreate the index.

---

### Step 3.3 — Generate Embeddings with Nova Multimodal

*Original workshop: `generate-embeddings.py` with Titan V2*
*Ours: same script updated for Nova Multimodal 3072-dim*

Key difference in the API call:

```python
# Original (Titan V2):
body = {"inputText": text, "dimensions": 1024}

# Ours (Nova Multimodal):
body = {"inputText": text, "embeddingConfig": {"outputEmbeddingLength": 3072}}
```

Run it:

```bash
python3 ~/workshops/ceboyl/code/module-3/generate-embeddings.py \
  --input ~/workshops/ceboyl/code/sample-data/image-descriptions.json \
  --output /tmp/embeddings-nova-3072.json \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}
```

This generates 10 embeddings from the sample descriptions using our production model. Compare the output file size to a 1024-dim equivalent — 3x larger vectors, 3x more semantic resolution.

---

### Step 3.4 — Perform Semantic Search

*Original workshop: "ocean at dusk" → finds "sunset over ocean"*
*Same concept, higher quality with 3072 dimensions*

```bash
python3 ~/workshops/ceboyl/code/module-3/search-vectors.py \
  "ocean at dusk" \
  --bucket ${VECTOR_BUCKET} \
  --index ${VECTOR_INDEX_DEMO} \
  --profile ${AWS_PROFILE}

python3 ~/workshops/ceboyl/code/module-3/search-vectors.py \
  "insects on flowers" \
  --bucket ${VECTOR_BUCKET} \
  --index ${VECTOR_INDEX_DEMO} \
  --profile ${AWS_PROFILE}

python3 ~/workshops/ceboyl/code/module-3/search-vectors.py \
  "busy city at night" \
  --bucket ${VECTOR_BUCKET} \
  --index ${VECTOR_INDEX_DEMO} \
  --profile ${AWS_PROFILE}
```

**Why "ocean at dusk" matches "sunset over ocean":** The embedding model maps semantically similar phrases to nearby regions in 3072-dimensional vector space — even when exact words differ. This is the foundation of RAG: retrieve relevant context by meaning, not keywords. Our agents use this for session memory retrieval.

---

### Step 3.5 — Metadata Filtering

Same pattern as workshop, with our fields:

```bash
# Search with metadata filter
python3 ~/workshops/ceboyl/code/module-3/search-vectors.py \
  "nature landscape" \
  --bucket ${VECTOR_BUCKET} \
  --index ${VECTOR_INDEX_DEMO} \
  --filter '{"category": "nature"}' \
  --profile ${AWS_PROFILE}
```

Metadata filters narrow the candidate set BEFORE similarity calculation — O(filtered_count) distance computations instead of O(total_count). We use this in production when querying agent-memory with agent-slug filters.

---

### Step 3.6 — Compare: raw boto3 vs MCP tool

The raw `query_vectors` call (what the script does under the hood):

```python
response = s3vectors_client.query_vectors(
    vectorBucketName="my-vectors",
    indexName="agent-memory",
    queryVector={"float32": query_vector},  # 3072 floats
    topK=5,
    includeMetadata=True,
)
```

The MCP equivalent (what our agents actually call):

```
mcp_s3vectors_find(query="ocean at dusk")
```

The MCP server handles:
- Embedding generation (calls Bedrock internally)
- Vector bucket/index selection
- Result formatting
- Retry logic

Agents never touch boto3 directly.

---

### Step 3.7 — Cleanup (demo index only)

```bash
# Delete the workshop demo index — NOT production indexes
aws s3vectors delete-index \
  --vector-bucket-name ${VECTOR_BUCKET} \
  --index-name ${VECTOR_INDEX_DEMO} \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}
```

Do NOT delete the `my-vectors` bucket or any production indexes.

---

## Module 3 Complete

**What we confirmed:** We're running production S3 Vectors with 3072-dim Nova Multimodal embeddings, multiple collections, and MCP integration. The workshop teaches the basic pattern at 1024 dimensions — we've already surpassed it.

**Key concepts that are the same regardless of dimension count:**
- `query_vectors` with cosine distance
- metadata filtering for pre-search narrowing
- exponential backoff on Bedrock throttling
- immutable dimension + distance metric after index creation

---

Proceed to **[Wrap-Up: Full Architecture Review](04-wrap-up.md)**
