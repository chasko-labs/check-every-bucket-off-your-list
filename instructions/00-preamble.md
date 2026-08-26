# Preamble: Workshop Environment Setup

| | |
|---|---|
| **Workshop** | Check Every Bucket Off Your List — Workshop Edition |
| **Tagline** | *Four bucket types. Three accounts. Zero excuses.* |
| **Duration** | ~2 hrs 15 min core + 30 min bonus module |
| **Audience** | All levels — beginner through advanced |
| **Platform** | workshop-host (bare-metal Linux) + 3 AWS accounts |
| **Regions** | us-west-2 (primary) / us-east-1 (web-hosting static sites) |

---

## Workshop Summary

Amazon S3 now offers four distinct bucket types — **General Purpose**, **Directory**, **Table**, and **Vector** — each purpose-built for different workloads. This workshop-customized workshop maps each bucket type to our existing production infrastructure and identifies implementation opportunities.

---

## Workshop Account Topology

| Account ID | Profile | Region | Purpose |
|---|---|---|---|
| 111111111111 | `workshop-ai` | us-west-2 | AI/ML, Bedrock, S3 Vectors, Table Buckets, Directory Buckets |
| 222222222222 | `workshop-web` | us-east-1 | Static websites (CloudFront + S3), CodeBuild pipelines |
| 333333333333 | `workshop-video` | us-west-2 | Video conferencing, ECS Fargate, recording storage |

**Region routing rules:**
- workshop-web: ALWAYS `--region us-east-1` (except CodeBuild which is us-west-2)
- workshop-ai: `--region us-west-2` (Bedrock cross-region uses us-east-1)
- workshop-video: `--region us-west-2`

---

## Existing S3 Infrastructure (what we already have)

| Bucket / Resource | Account | Type | Status |
|---|---|---|---|
| `example.org` | web-hosting | GP | static site origin |
| `auth.example.org` | web-hosting | GP | auth site origin |
| `dev.example.org` | web-hosting | GP | preview/dev origin |
| `awsug.example.org` | web-hosting | GP | user group site origin |
| `quantum.example.org` | web-hosting | GP | quantum site origin |
| `video-recordings-abc123` | video-hosting | GP | video recordings (NO lifecycle policy) |
| `my-vectors` | ai-ml | S3 Vectors | production vector store (3072-dim Nova Multimodal) |
| S3 Vectors MCP | ai-ml | service | port 8180 on workshop-host, stdio bridge via supergateway |

---

## What Each Module Teaches Us

| Module | Topic | Our Status | Implementation Opportunity |
|---|---|---|---|
| Module 1 | GP + S3 Files | 90% review, S3 Files is new | lifecycle policy on video-hosting recordings |
| Module 2 | Table Buckets (S3 Tables) | 95% new | session telemetry as Iceberg table |
| Module 3 | Vector Buckets | 100% review — we're ahead | pure comparison exercise |
| Bonus | Directory Buckets | 100% new | ComfyUI hot-tier for generation batches |

---

## Environment Setup

Source the setup script to configure all environment variables:

```bash
source ~/workshops/ceboyl/code/setup.sh
```

This exports:
- AWS profiles and regions for all 3 accounts
- Resource names for each module
- Helper functions: `use_ai-ml`, `use_domains`, `use_video-hosting`
- Dependency verification

### Verify your environment

```bash
# Check all 3 accounts
aws sts get-caller-identity --profile workshop-ai --region us-west-2
aws sts get-caller-identity --profile workshop-web --region us-east-1
aws sts get-caller-identity --profile workshop-video --region us-west-2

# List existing S3 infrastructure
aws s3 ls --profile workshop-web --region us-east-1
aws s3 ls --profile workshop-ai --region us-west-2

# Verify Bedrock model access (needed for Module 3)
aws bedrock list-foundation-models \
  --profile workshop-ai --region us-west-2 \
  --query "modelSummaries[?modelId=='amazon.nova-embed-multimodal-v1:0'].modelId" \
  --output text

# Check S3 Vectors MCP connectivity
curl -s -o /dev/null -w "%{http_code}" http://localhost:8180/
```

**Expected:** three identity JSON objects, bucket listings, the Nova model ID, and a `404` from the S3 Vectors health probe (404 = server is running, /mcp/ is the actual endpoint).

---

## Workshop Roadmap

| Module | Topic | Time | Level |
|---|---|---|---|
| Preamble | Setup and Environment | 10 min | All |
| **Module 1** | General Purpose + S3 Files — Lifecycle, Events, NFS | 45 min | Beginner |
| **Module 2** | Table Buckets — S3 Tables + Athena (session telemetry) | 35 min | Intermediate |
| **Module 3** | Vector Buckets — S3 Vectors + Bedrock (Nova 3072-dim) | 35 min | Advanced |
| Wrap-Up | Full Architecture Review — All bucket types mapped | 10 min | All |
| **Bonus** | Directory Buckets — Express One Zone (ComfyUI hot-tier) | 30 min | Extra Credit |

---

## Key Differences from the Original Workshop

| Aspect | Original Workshop | Workshop Edition |
|---|---|---|
| Account model | shared workshop account with IAM isolation | 3 real accounts (ai-ml, web-hosting, video-hosting) |
| Naming | `${STACK_NAME}-${PARTICIPANT_REF}-medialens-*` | flat `workshop-*` names |
| Embedding model | Titan Embed V2 (1024 dimensions) | Nova Multimodal (3072 dimensions) |
| Vector store | create-then-delete workshop bucket | existing production `my-vectors` |
| Compute | EC2 instance with IMDS | bare-metal workshop-host (no IMDS) |
| IAM | CloudFormation-provisioned Lambda role | terraform or manual `workshop-lambda-exec` |
| Region | us-east-1 only | us-west-2 primary, us-east-1 for web-hosting |

---

Proceed to **[Module 1: General Purpose Buckets + S3 Files](01-module-1-general-purpose.md)**
