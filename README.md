# Check Every Bucket Off Your List — Multi-Account Edition

Contributor rules and the command list: [CONTRIBUTING.md](CONTRIBUTING.md).

Four S3 bucket types. Three AWS accounts. Real-world patterns.

A customized walkthrough of the AWS "Check Every Bucket Off Your List" workshop, adapted for a multi-account environment with production-grade patterns including:

- 3072-dimension Nova Multimodal embeddings (vs the original 1024-dim Titan V2)
- Multi-account topology with separate profiles per account
- Session telemetry as a Table Bucket use case (Iceberg tables for agent activity)
- Directory Bucket hot-tier for GPU generation pipelines
- Bare-metal compute considerations (no EC2/IMDS assumptions)

## Quick start

```bash
source code/setup.sh
```

Then follow the instructions in order:

1. `instructions/00-preamble.md` — environment setup and account topology
2. `instructions/01-module-1-general-purpose.md` — GP buckets, lifecycle policies, S3 Files
3. `instructions/02-module-2-table-buckets.md` — Table Buckets with session telemetry schema
4. `instructions/03-module-3-vector-buckets.md` — Vector Buckets with Nova 3072-dim embeddings
5. `instructions/04-wrap-up.md` — architecture review and implementation roadmap
6. `instructions/05-bonus-directory-buckets.md` — Express One Zone for low-latency workloads

## What you need

- AWS CLI v2 configured with SSO profiles for your accounts
- Python 3.12+ with boto3
- Bedrock model access for `amazon.nova-embed-multimodal-v1:0`
- jq

## Module status by bucket type

| Bucket Type                  | Module   | Status                                        |
| ---------------------------- | -------- | --------------------------------------------- |
| General Purpose              | Module 1 | review — standard patterns + S3 Files (new)   |
| Table (S3 Tables)            | Module 2 | new — Iceberg tables for structured analytics |
| Vector (S3 Vectors)          | Module 3 | review — production implementation comparison |
| Directory (Express One Zone) | Bonus    | new — low-latency hot-tier pattern            |

## Original workshop

Based on "Check Every Bucket Off Your List" from [Keep Austin Cloudy](https://keepawstincloudy.org). Original workshop designed for a shared single-account environment with the Kiro Workshop Platform.

## Customizations

- Multi-account topology (AI/ML, web hosting, video hosting)
- Nova Multimodal Embeddings (3072-dim) instead of Titan Embed V2 (1024-dim)
- Session telemetry SQL schema instead of image metadata catalog
- Bare-metal compute adaptations (no IMDS, manual AZ selection)
- MCP integration patterns for vector search
- Lifecycle policy gap analysis on existing infrastructure
- Production comparison notes throughout each module

## License

Workshop content adapted for educational purposes. Original workshop by AWS.
