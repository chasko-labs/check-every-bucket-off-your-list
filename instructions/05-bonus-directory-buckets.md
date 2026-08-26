# Bonus Module: Directory Buckets (Express One Zone) — ComfyUI Hot Tier

| | |
|---|---|
| **Duration** | 30 minutes |
| **Level** | Extra Credit |
| **Theme** | *Low-latency hot tier for active generation batches* |
| **Original workshop use case** | Image editor hot-tier check-out/check-in |
| **Our use case** | ComfyUI SDXL generation staging on workshop-host |

---

## Module Overview

A Directory Bucket (Express One Zone) is a single-AZ S3 bucket optimized for lowest possible latency (~1-5ms) when compute and storage are co-located.

**Trade-offs:**
- Single AZ only — NOT 11 nines of durability
- ~8-10x faster PUT/GET from co-located compute
- Session-based authentication (`CreateSession` instead of per-request SigV4)
- Required naming suffix: `--{az-id}--x-s3`
- No lifecycle policies — ephemeral by design

**Our use case — ComfyUI generation pipeline:**

Current pattern:
1. ComfyUI reads ControlNet depth maps, SDXL checkpoints from local disk
2. Generates 4-seed batches (~12 min/image on RX 6700 XT)
3. Intermediate outputs land in /tmp
4. Final approved renders `aws s3 cp` to `dev.example.org/_previews/`

Proposed with Directory Bucket:
1. Stage large assets (depth maps, checkpoints) in Express One Zone for fast read
2. Intermediate generation artifacts write at 1-5ms instead of 10-50ms
3. Final renders promote to GP bucket for durable storage
4. Directory bucket cleared after batch completes

**Constraint for us:** workshop-host is bare-metal (not EC2 in a VPC). The full 1-5ms benefit requires same-AZ co-location. From bare-metal, we'll still see improvement from session-based auth and single-AZ replication, but latency depends on our network path to the S3 endpoint.

---

## Hands-On Steps

### Step B.1 — Identify the Availability Zone

*Original workshop: uses IMDS on EC2 instance*
*Our version: query available AZs directly (bare-metal has no IMDS)*

```bash
source ~/workshops/ceboyl/code/setup.sh

# List available AZs in us-west-2
aws ec2 describe-availability-zones \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} \
  --query "AvailabilityZones[*].[ZoneName, ZoneId]" \
  --output table
```

Expected output:
```
us-west-2a    usw2-az2
us-west-2b    usw2-az1
us-west-2c    usw2-az3
us-west-2d    usw2-az4
```

Pick an AZ (the closest to your network path — for most us-west-2 workloads, `usw2-az1` or `usw2-az2` is fine):

```bash
export AZ_ID="usw2-az1"  # set this to your chosen AZ
export DIR_BUCKET="workshop-comfyui-hot--${AZ_ID}--x-s3"
echo "directory bucket will be: $DIR_BUCKET"
```

**AZ ID vs AZ Name:** AZ Names (`us-west-2a`) map to different physical zones per account. AZ IDs (`usw2-az1`) are consistent across all accounts. Directory Buckets use the AZ ID.

---

### Step B.2 — Create the Directory Bucket

*Original: `${PREFIX}-medialens-hot--${AZ_ID}--x-s3`*
*Ours: `workshop-comfyui-hot--${AZ_ID}--x-s3`*

```bash
aws s3api create-bucket \
  --bucket ${DIR_BUCKET} \
  --region ${AWS_REGION} \
  --profile ${AWS_PROFILE} \
  --create-bucket-configuration \
    Location={Type=AvailabilityZone,Name=${AZ_ID}},Bucket={DataRedundancy=SingleAvailabilityZone,Type=Directory}

# Verify
aws s3api head-bucket --bucket ${DIR_BUCKET} --profile ${AWS_PROFILE}
```

The naming suffix `--{az-id}--x-s3` is mandatory and enforced by the API.

---

### Step B.3 — Upload Objects

```bash
# Upload sample files (simulating ComfyUI staging)
aws s3 cp ~/workshops/ceboyl/code/sample-data/images/ \
  s3://${DIR_BUCKET}/active/ \
  --recursive --profile ${AWS_PROFILE}

# List objects
aws s3api list-objects-v2 \
  --bucket ${DIR_BUCKET} \
  --profile ${AWS_PROFILE}
```

**IAM note:** Directory Buckets use `s3express:CreateSession` in IAM policies instead of `s3:GetObject`/`s3:PutObject`. The SDK handles session creation transparently, but your IAM role needs the `s3express:*` permissions.

---

### Step B.4 — Performance Benchmarking

*This is the key experiment: measuring the actual latency difference from our network path.*

First, create a GP bucket for comparison (if not already created in Module 1):

```bash
# Ensure we have the workshop GP bucket
aws s3api head-bucket --bucket ${GP_BUCKET_WORKSHOP} --profile ${AWS_PROFILE} 2>/dev/null || \
  aws s3api create-bucket \
    --bucket ${GP_BUCKET_WORKSHOP} \
    --region ${AWS_REGION} \
    --profile ${AWS_PROFILE} \
    --create-bucket-configuration LocationConstraint=${AWS_REGION}
```

Run the benchmark:

```bash
python3 ~/workshops/ceboyl/code/bonus/benchmark-buckets.py \
  --gp-bucket ${GP_BUCKET_WORKSHOP} \
  --dir-bucket ${DIR_BUCKET} \
  --iterations 50 \
  --profile ${AWS_PROFILE} \
  --region ${AWS_REGION}
```

**Expected results from EC2 (workshop reference):** ~8-10x improvement
```
  general purpose       28.3ms   28.0ms   45.7ms   52.1ms
  directory (express)    3.1ms    2.9ms    5.2ms    6.8ms
```

**Expected from bare-metal workshop-host:** improvement will be less dramatic because we're not in the same VPC/AZ. Session-based auth still saves per-request signing overhead, and single-AZ replication is still faster than multi-AZ. Expect 2-4x improvement rather than 8-10x.

---

### Step B.5 — The Hot-Tier Workflow Pattern

*Original workshop: "editor checks out images, works at low latency, checks back in"*
*Our version: "ComfyUI stages assets, generates at low latency, promotes results"*

```bash
# STAGE IN: GP (durable) → Directory (fast)
# Simulate staging a ControlNet depth map for generation
aws s3 cp \
  s3://${GP_BUCKET_WORKSHOP}/uploads/ \
  s3://${DIR_BUCKET}/active/ \
  --recursive --profile ${AWS_PROFILE}

echo "--- ComfyUI generates at low latency ---"

# Simulate generation output
aws s3api put-object \
  --bucket ${DIR_BUCKET} \
  --key processed/batch-001-seed-42.png \
  --body <(echo "generated-image-placeholder") \
  --profile ${AWS_PROFILE}

# PROMOTE: Directory (fast) → GP (durable)
aws s3 cp \
  s3://${DIR_BUCKET}/processed/ \
  s3://${GP_BUCKET_WORKSHOP}/processed/ \
  --recursive --profile ${AWS_PROFILE}

# RELEASE: Clear the hot tier
aws s3 rm s3://${DIR_BUCKET}/ --recursive --profile ${AWS_PROFILE}
```

**The mental model:** Directory Buckets are a high-speed working directory, not archival storage.
1. Copy data IN for active processing
2. Process at low latency
3. Copy results BACK to GP for durable storage
4. Delete from Directory when done

**No lifecycle policies exist for Directory Buckets** — this enforces the ephemeral pattern architecturally. If you forget to clean up, data just sits there at $0.11/GB/month (5x Standard).

---

### Step B.6 — ComfyUI Integration Notes

For real integration with our ComfyUI pipeline:

**What would stage into the Directory Bucket:**
- ControlNet depth maps (5-50MB each)
- Reference images for img2img (1-10MB each)
- SDXL checkpoint VAE cache slices (if using split-loading)

**What would NOT stage here:**
- Full SDXL checkpoints (2-7GB) — too expensive at $0.11/GB/month, keep local
- Training data — belongs in GP with lifecycle

**Integration script pattern:**

```bash
#!/bin/bash
# comfyui-batch-stage.sh — stage assets for a generation batch
BATCH_ID=$(date +%s)
DIR_BUCKET="workshop-comfyui-hot--usw2-az1--x-s3"
GP_BUCKET="dev.example.org"

# Stage depth maps
aws s3 sync ./controlnet-inputs/ s3://${DIR_BUCKET}/batch-${BATCH_ID}/inputs/ --profile workshop-ai

# ... ComfyUI generates ...

# Promote approved renders
aws s3 cp s3://${DIR_BUCKET}/batch-${BATCH_ID}/outputs/approved.png \
  s3://${GP_BUCKET}/_previews/latest.png --profile workshop-web --region us-east-1

# Cleanup
aws s3 rm s3://${DIR_BUCKET}/batch-${BATCH_ID}/ --recursive --profile workshop-ai
```

---

### Step B.7 — Cleanup

```bash
# Empty the bucket first
aws s3 rm s3://${DIR_BUCKET}/ --recursive --profile ${AWS_PROFILE}

# Delete the bucket
aws s3api delete-bucket --bucket ${DIR_BUCKET} --profile ${AWS_PROFILE}
```

---

## Bonus Module Complete

**What we learned:** Express One Zone gives dramatic latency improvement when compute is co-located. From bare-metal, the improvement is less extreme but still meaningful for session auth and single-AZ replication. The hot-tier workflow pattern (stage → process → promote → release) maps directly to our ComfyUI generation pipeline.

**Decision point:** Worth pursuing only if we move GPU workloads to EC2 in the same AZ, OR if benchmarking from bare-metal still shows meaningful improvement for our batch sizes.

---

[Wrap-Up](04-wrap-up.md) | [Preamble](00-preamble.md)
