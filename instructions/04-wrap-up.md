# Wrap-Up: The Complete Workshop S3 Architecture

| | |
|---|---|
| **Duration** | 10 minutes |
| **Level** | All |
| **Theme** | *All S3 bucket types, mapped across three accounts* |

---

## Full Architecture Review

Over the course of this workshop, we mapped every S3 bucket type to our production workshop infrastructure:

| Layer | Bucket Type | Workshop Role | Account |
|---|---|---|---|
| static sites | General Purpose | CloudFront origins (example.org, example.com) | web-hosting (222222222222) |
| recordings | General Purpose | video-hosting video recordings (needs lifecycle policy) | video-hosting (333333333333) |
| file access | GP + S3 Files | theoretical: NFS mount for ComfyUI pipeline | ai-ml (111111111111) |
| telemetry | Table Bucket | agent session events as Iceberg tables, SQL via Athena | ai-ml (111111111111) |
| AI search | Vector Bucket | production agent-memory (3072-dim Nova Multimodal) | ai-ml (111111111111) |
| hot tier | Directory Bucket | ComfyUI generation batch staging (Express One Zone) | ai-ml (111111111111) |

---

## Bucket Type Comparison

| Aspect | General Purpose | Table (S3 Tables) | Vector (S3 Vectors) | Directory (Express One Zone) |
|---|---|---|---|---|
| API | Standard S3 | s3tables + query engines | s3vectors only | Standard S3 + CreateSession |
| Data model | Objects (key + bytes) | Iceberg tables (rows/cols) | Vectors (key + float[] + metadata) | Objects (flat namespace) |
| Access pattern | GET / PUT / LIST | SQL via Athena / Spark | Similarity search | GET / PUT / LIST (session) |
| Durability | 11 nines (multi-AZ) | 11 nines (multi-AZ) | 11 nines (multi-AZ) | High (single AZ only) |
| Latency | ~10-50ms | Query-dependent (seconds) | ~100ms to subsecond | ~1-5ms (same AZ only) |
| Best for | Unstructured data, files | Structured analytics, SQL | AI search, RAG, embeddings | Performance-critical co-located |

---

## Decision Framework

```
storing files, images, videos, or arbitrary bytes?
  → General Purpose Bucket

need to mount storage as a file system?
  → General Purpose + S3 Files

storing structured data you need to query with SQL?
  → Table Bucket

storing vectors or need semantic/AI-powered search?
  → Vector Bucket

need lowest possible latency, same-AZ co-location?
  → Directory Bucket

none fits perfectly?
  → start with General Purpose; specialize as needed
```

---

## Workshop Implementation Roadmap

### Immediate (could do today)

- **Lifecycle on video recordings bucket** — apply `lifecycle-recordings.json` (IA@30d, Glacier@90d, expire@365d). The bucket has been accumulating without cleanup. This is the `code/sample-data/config/lifecycle-recordings.json` file.

### Near-term (next sprint)

- **Table Bucket for session telemetry** — replace `~/.agent-config/usage-log.jsonl` with a Table Bucket. Schema at `code/sample-data/sql/create-session-telemetry.sql`. Benefits: SQL queries over agent activity, time travel, automatic compaction, zero infra to manage.

### Future (requires architectural decision)

- **Directory Bucket for ComfyUI hot-tier** — only valuable if we move ComfyUI to EC2 in the same AZ. Bare-metal workshop-host won't get the full 8-10x improvement because it's not in the VPC. Would need to benchmark actual latency from our network path.

- **S3 Files for asset pipeline** — requires our bucket to be same-region AND the mount point to be in a VPC. Not feasible from bare-metal without a VPC endpoint or EC2 relay.

---

## What We Already Have (production, running now)

| Component | Implementation | Status |
|---|---|---|
| S3 Vectors MCP | port 8180, stdio bridge, 3072-dim Nova Multimodal | production |
| GP buckets for static sites | 5 buckets behind CloudFront, CodeBuild deploy | production |
| GP bucket for recordings | video-recordings-abc123 | production (no lifecycle) |
| S3 Vectors collections | agent-memory, prompt-transcripts, etc. | production |
| Event-driven Lambda | various (image processing, session management) | production |

---

## Cleanup

This workshop's resources are all in the ai-ml account (111111111111). To remove workshop-only resources:

```bash
source ~/workshops/ceboyl/code/setup.sh

# Delete the workshop GP bucket (if created)
aws s3 rb s3://${GP_BUCKET_WORKSHOP} --force --profile $AWS_PROFILE --region $AWS_REGION

# Delete the workshop Lambda (if deployed)
aws lambda delete-function --function-name $LAMBDA_FUNCTION --profile $AWS_PROFILE --region $AWS_REGION

# Delete the workshop vector index (if created) — NOT the bucket
aws s3vectors delete-index \
  --vector-bucket-name $VECTOR_BUCKET \
  --index-name $VECTOR_INDEX_DEMO \
  --profile $AWS_PROFILE --region $AWS_REGION

# Delete the table bucket (if created)
aws s3tables delete-table --table-bucket-arn $TABLE_BUCKET_ARN --namespace agents --name agent_events --profile $AWS_PROFILE --region $AWS_REGION
aws s3tables delete-namespace --table-bucket-arn $TABLE_BUCKET_ARN --namespace agents --profile $AWS_PROFILE --region $AWS_REGION
aws s3tables delete-table-bucket --table-bucket-arn $TABLE_BUCKET_ARN --profile $AWS_PROFILE --region $AWS_REGION

# Delete directory bucket (if created)
aws s3 rm s3://${DIR_BUCKET}/ --recursive --profile $AWS_PROFILE --region $AWS_REGION
aws s3api delete-bucket --bucket $DIR_BUCKET --profile $AWS_PROFILE --region $AWS_REGION
```

**Do NOT delete:** `my-vectors` (production), any web-hosting static site buckets, or the video recordings bucket.

---

## Further Learning

| Resource | Type | Topic |
|---|---|---|
| [Getting Started with Amazon S3 Tables](https://explore.skillbuilder.aws/) | Skill Builder | Table Buckets hands-on |
| [Getting Started with Amazon S3 Vectors](https://explore.skillbuilder.aws/) | Skill Builder | Vector Buckets hands-on |
| [S3 User Guide — Bucket Types](https://docs.aws.amazon.com/AmazonS3/latest/userguide/) | AWS Documentation | Official comparison |

---

[Module 3: Vector Buckets](03-module-3-vector-buckets.md) | [Bonus: Directory Buckets](05-bonus-directory-buckets.md)
