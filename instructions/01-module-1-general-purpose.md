# Module 1: General Purpose Buckets + S3 Files

| | |
|---|---|
| **Duration** | 45 minutes |
| **Level** | Beginner |
| **Theme** | *The raw storage layer — what we already run, plus S3 Files (new)* |
| **Original workshop bucket** | `${PREFIX}-medialens-raw` |
| **Our equivalent** | `example.org` (static), `video-recordings-abc123` (recordings) |

---

## Module Overview

General Purpose is the original S3 bucket type — flat-namespace object store with 11 nines of durability and the broadest feature set. We have 7+ GP buckets across 3 accounts already.

**S3 Files** (GA April 2025) is the genuinely new capability here — native NFS v4.2 file system access on top of a GP bucket, letting legacy tools and S3 API share the same objects simultaneously.

### Our existing GP buckets

| Bucket | Account | Purpose | Lifecycle policy? |
|---|---|---|---|
| `example.org` | web-hosting | main site CloudFront origin | no (sync --delete on deploy) |
| `auth.example.org` | web-hosting | auth site origin | no |
| `dev.example.org` | web-hosting | preview/dev origin | no |
| `awsug.example.org` | web-hosting | user group site | no |
| `quantum.example.org` | web-hosting | quantum site | no |
| `video-recordings-abc123` | video-hosting | video recordings | NO — gap to fix |
| `my-vectors` (backing store) | ai-ml | s3 vectors metadata | managed by S3 Vectors |

### Cost model (review)

| Component | Cost | Note |
|---|---|---|
| Storage (Standard) | $0.023/GB/month | free tier: first 5 GB/month (12 months) |
| PUT/COPY/POST | $0.005 per 1,000 | |
| GET | $0.0004 per 1,000 | |
| S3 Files access | ~$0.30/GB accessed | 32 KB metering minimum per I/O — new |

### Anti-patterns we already avoid

- public bucket with no Block Public Access — all our buckets enforce this
- no lifecycle policies — we get away with it on static sites because `--delete` sync acts as implicit lifecycle. but video-hosting recordings have no cleanup at all
- storing secrets in objects — we use SSM Parameter Store exclusively
- S3 as a database — we use Table Buckets (Module 2) and DynamoDB where needed

---

## Hands-On Steps

### Step 1.1 — Create a Workshop GP Bucket (review)

*Original workshop: `${PREFIX}-medialens-raw` in us-east-1*
*Our version: `workshop-workshop-raw` in us-west-2*

```bash
source ~/workshops/ceboyl/code/setup.sh

aws s3api create-bucket \
  --bucket ${GP_BUCKET_WORKSHOP} \
  --region ${AWS_REGION} \
  --profile ${AWS_PROFILE} \
  --create-bucket-configuration LocationConstraint=${AWS_REGION}

# Verify
aws s3api head-bucket --bucket ${GP_BUCKET_WORKSHOP} --profile ${AWS_PROFILE}
```

Note: `--create-bucket-configuration LocationConstraint=us-west-2` is required for non-us-east-1 regions. The original workshop used us-east-1 which doesn't need it.

**Compare to our production pattern** — our CDN buckets were created via terraform or console years ago. Same defaults (SSE-S3, Block Public Access, bucket owner enforced). The CLI command above is identical to what terraform `aws_s3_bucket` does under the hood.

---

### Step 1.2 — Upload Objects (review)

*Original workshop: uploads sample images to `uploads/` prefix*
*Our equivalent: CodeBuild deploys site assets via `aws s3 sync`*

```bash
# Workshop pattern — manual upload
aws s3 cp ~/workshops/ceboyl/code/sample-data/images/ \
  s3://${GP_BUCKET_WORKSHOP}/uploads/ \
  --recursive --profile ${AWS_PROFILE}

aws s3 cp ~/workshops/ceboyl/code/sample-data/manifest.json \
  s3://${GP_BUCKET_WORKSHOP}/metadata/ \
  --profile ${AWS_PROFILE}

# List what we uploaded
aws s3 ls s3://${GP_BUCKET_WORKSHOP}/ --recursive --profile ${AWS_PROFILE}
```

**Our production pattern** (from `website-project/buildspec.yml`):

```bash
# Immutable hashed assets — cache forever
aws s3 sync lib/assets/ s3://example.org/assets/ \
  --delete --exact-timestamps \
  --cache-control "public, max-age=31536000, immutable"

# HTML — no cache (revalidate on every request)
aws s3 sync lib/ s3://example.org/ \
  --delete --exact-timestamps \
  --exclude "host-app/*" --exclude "host-embed/*" \
  --cache-control "no-cache"
```

Key differences:
- Workshop uses `s3 cp --recursive` (additive). We use `s3 sync --delete` (destructive sync — removes objects not in source)
- We split cache-control headers by content type (vite-hashed assets = immutable, HTML = no-cache)
- `--exclude` flags protect persistent subdirs (`host-app/`, `host-embed/`) from being wiped by `--delete`

---

### Step 1.3 — Configure a Lifecycle Policy (gap identified)

*Original workshop: Standard-IA after 30 days for uploads/, expire tmp/ after 7 days*
*Our gap: video recordings bucket has NO lifecycle policy*

The workshop's lifecycle JSON (`code/sample-data/config/lifecycle.json`):

```json
{
  "Rules": [
    {"ID": "TransitionUploadsToIA", "Filter": {"Prefix": "uploads/"},
     "Transitions": [{"Days": 30, "StorageClass": "STANDARD_IA"}]},
    {"ID": "ExpireTempFiles", "Filter": {"Prefix": "tmp/"},
     "Expiration": {"Days": 7}}
  ]
}
```

**Our proposed policy for video-hosting recordings** (`code/sample-data/config/lifecycle-recordings.json`):

```json
{
  "Rules": [
    {"ID": "RecordingsToIA", "Filter": {"Prefix": "recordings/"},
     "Transitions": [
       {"Days": 30, "StorageClass": "STANDARD_IA"},
       {"Days": 90, "StorageClass": "GLACIER"}
     ]},
    {"ID": "ExpireOldRecordings", "Filter": {"Prefix": "recordings/"},
     "Expiration": {"Days": 365}}
  ]
}
```

Apply to the workshop bucket (practice):

```bash
aws s3api put-bucket-lifecycle-configuration \
  --bucket ${GP_BUCKET_WORKSHOP} \
  --lifecycle-configuration file://~/workshops/ceboyl/code/sample-data/config/lifecycle.json \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}

# Verify
aws s3api get-bucket-lifecycle-configuration \
  --bucket ${GP_BUCKET_WORKSHOP} \
  --profile ${AWS_PROFILE}
```

To apply to the video recordings bucket (production change — do this deliberately):

```bash
use_video-hosting  # switches to workshop-video profile

aws s3api put-bucket-lifecycle-configuration \
  --bucket ${GP_BUCKET_RECORDINGS} \
  --lifecycle-configuration file://~/workshops/ceboyl/code/sample-data/config/lifecycle-recordings.json \
  --profile ${JITSI_PROFILE} --region ${JITSI_REGION}
```

**Storage class ladder** (unchanged from workshop — this is good reference material):

```
Standard ($0.023/GB) → Standard-IA ($0.0125/GB) → Glacier Instant ($0.004/GB)
  → Glacier ($0.0036/GB) → Deep Archive ($0.00099/GB)
```

Intelligent-Tiering automatically moves objects between tiers based on access patterns. Consider it for the recordings bucket if access patterns are unpredictable.

---

### Step 1.4 — Deploy the Event Processor Lambda (review)

*Original workshop: `${PREFIX}-medialens-processor` triggered by S3 uploads*
*Our version: `workshop-image-processor` in account 111111111111*

The Lambda code (`code/lambda/image-processor/index.py`) does:
1. Receives S3 ObjectCreated event
2. Calls `head_object` for metadata
3. Copies object from `uploads/` to `processed/` prefix with tagging
4. Logs to CloudWatch

Deploy it:

```bash
use_ai-ml  # ensure we're in the ai-ml account
~/workshops/ceboyl/code/lambda/image-processor/deploy.sh ${GP_BUCKET_WORKSHOP}
```

The deploy script handles:
- idempotent create/update (checks if function exists first)
- `lambda wait function-active-v2` for readiness
- permission grant (`lambda:InvokeFunction` from S3)
- notification configuration (3 rules: .png, .jpg, .webp on `uploads/` prefix)

**Our production equivalent:** the `website-project` CodeBuild pipeline triggers on push (not S3 events). But the Jitsi recording flow is event-driven in a similar way — ECS task writes to S3, downstream consumers react.

---

### Step 1.5 — Test the Event Pipeline (review)

```bash
# Upload a test image
aws s3 cp ~/workshops/ceboyl/code/sample-data/images/medialens-001.png \
  s3://${GP_BUCKET_WORKSHOP}/uploads/trigger-test.png \
  --profile ${AWS_PROFILE}

# Wait for Lambda
sleep 5

# Check CloudWatch Logs
aws logs tail /aws/lambda/${LAMBDA_FUNCTION} --since 2m \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}
```

If you see log output with bucket name and key, the event pipeline works.

---

### Step 1.6 — S3 Files and NFS Mount (NEW — theoretical for us)

*This is the one genuinely new capability we haven't used.*

**What S3 Files does:** Enables NFS v4.2 mount on a GP bucket. Same objects accessible via both S3 API and POSIX file operations simultaneously. Zero replication lag.

```bash
# Workshop pattern (requires EC2 in a VPC):
sudo mkdir -p /mnt/medialens
sudo mount -t nfs4 -o nfsvers=4.2 ${NFS_DNS}:/ /mnt/medialens

# List objects via NFS — same files as S3 API
ls /mnt/medialens/uploads/

# Write via NFS — appears in S3 instantly
echo "processed-by-legacy-tool" > /mnt/medialens/uploads/nfs-created.txt

# Verify via S3 API
aws s3 ls s3://bucket/uploads/nfs-created.txt
aws s3 cp s3://bucket/uploads/nfs-created.txt -
```

**Why we can't do this today:**

- S3 Files requires the mount point to be in a VPC (EC2, ECS, etc.)
- workshop-host is bare-metal — not in a VPC
- Our static site buckets are in us-east-1 (web-hosting); mounting from us-west-2 would need a cross-region solution

**Where it would help us if we moved to cloud compute:**

- ComfyUI output bucket mounted as NFS on a GPU instance — scripts write images directly, S3 API serves them to CloudFront simultaneously
- CodeBuild artifact staging — build outputs written via NFS, deploy reads via S3 API
- Legacy image processing tools that only read from filesystem

**Cost consideration:** $0.30/GB accessed with 32KB minimum per I/O. A ComfyUI batch generating 4 images at 5MB each = $0.006 for the reads. Cheap for large files, expensive for many small config/metadata files.

---

## Module 1 Complete

**What we confirmed:**
- GP bucket patterns are fully baked in our production (5+ buckets across 3 accounts)
- Lifecycle policies are the one gap — specifically the video recordings bucket
- S3 event notifications → Lambda is a known pattern we use
- S3 Files is genuinely new and would require cloud compute (EC2) to adopt

**Action item:** Apply `lifecycle-recordings.json` to the video recordings bucket.

---

Proceed to **[Module 2: Table Buckets + Athena](02-module-2-table-buckets.md)**
