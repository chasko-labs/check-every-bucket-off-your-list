#!/usr/bin/env python3
"""
Workshop — Generate Vector Embeddings
==========================================
Generates vector embeddings using Amazon Bedrock Nova Multimodal Embeddings.

Our production implementation uses 3072 dimensions (vs the original workshop's
1024-dim Titan V2). This gives ~3x the semantic resolution per vector.

The MCP layer (mcp_s3vectors_store) wraps this same pattern — agents never
call boto3 directly. This script is the manual equivalent for learning.

Usage:
    source ../setup.sh
    python3 generate-embeddings.py --input ../sample-data/image-descriptions.json --output embeddings.json
    python3 generate-embeddings.py --input ../sample-data/image-descriptions.json --output embeddings.json --profile workshop-ai
"""

import argparse
import json
import os
import sys
import time
from datetime import datetime, timezone

import boto3
from botocore.exceptions import ClientError

# Configuration — workshop production values
# Original workshop: amazon.titan-embed-text-v2:0 at 1024 dimensions
# Our production: amazon.nova-embed-multimodal-v1:0 at 3072 dimensions
MODEL_ID = "amazon.nova-embed-multimodal-v1:0"
DIMENSIONS = 3072
MAX_RETRIES = 7
BASE_DELAY = 1.0  # seconds


def get_bedrock_client(profile=None, region=None):
    """Initialize Bedrock Runtime client with optional profile."""
    region = region or os.environ.get("AWS_REGION", "us-west-2")
    kwargs = {"region_name": region}
    if profile:
        session = boto3.Session(profile_name=profile)
        return session.client("bedrock-runtime", **kwargs)
    return boto3.client("bedrock-runtime", **kwargs)


def generate_embedding(client, text, retries=MAX_RETRIES):
    """
    Generate an embedding for the given text with exponential backoff.

    Nova Multimodal Embeddings API format differs from Titan V2:
    - Titan V2:  {"inputText": text, "dimensions": 1024}
    - Nova:      {"inputText": text, "embeddingConfig": {"outputEmbeddingLength": 3072}}

    Returns:
        List of floats representing the 3072-dimensional embedding vector
    """
    for attempt in range(retries):
        try:
            # Nova Multimodal embedding request format
            body = {
                "inputText": text,
                "embeddingConfig": {
                    "outputEmbeddingLength": DIMENSIONS,
                },
            }

            response = client.invoke_model(
                modelId=MODEL_ID,
                body=json.dumps(body),
            )
            result = json.loads(response["body"].read())
            return result["embedding"]

        except ClientError as e:
            error_code = e.response["Error"]["Code"]

            if error_code in ("ThrottlingException", "TooManyRequestsException",
                              "ServiceUnavailableException"):
                # Exponential backoff with jitter
                delay = BASE_DELAY * (2 ** attempt) + (time.time() % 1)
                print(f"  rate limited (attempt {attempt + 1}/{retries}), "
                      f"waiting {delay:.1f}s...")
                time.sleep(delay)
            else:
                print(f"  bedrock error: {error_code} - {e.response['Error']['Message']}")
                raise

        except Exception as e:
            if attempt < retries - 1:
                delay = BASE_DELAY * (2 ** attempt)
                print(f"  unexpected error (attempt {attempt + 1}/{retries}): {e}")
                print(f"     retrying in {delay:.1f}s...")
                time.sleep(delay)
            else:
                raise

    raise RuntimeError(f"failed to generate embedding after {retries} attempts")


def main():
    parser = argparse.ArgumentParser(
        description="Generate embeddings using Bedrock Nova Multimodal (3072-dim)"
    )
    parser.add_argument(
        "--input", "-i",
        required=True,
        help="Path to JSON file with image descriptions"
    )
    parser.add_argument(
        "--output", "-o",
        required=True,
        help="Path to output JSON file for embeddings"
    )
    parser.add_argument(
        "--profile", "-p",
        default=os.environ.get("AWS_PROFILE", "workshop-ai"),
        help="AWS profile (default: workshop-ai)"
    )
    parser.add_argument(
        "--region", "-r",
        default=os.environ.get("AWS_REGION", "us-west-2"),
        help="AWS region (default: us-west-2)"
    )
    args = parser.parse_args()

    # Load image descriptions
    print(f"loading descriptions from: {args.input}")
    try:
        with open(args.input, "r") as f:
            descriptions = json.load(f)
    except FileNotFoundError:
        print(f"file not found: {args.input}")
        sys.exit(1)
    except json.JSONDecodeError as e:
        print(f"invalid JSON: {e}")
        sys.exit(1)

    items = descriptions.get("images", descriptions) if isinstance(descriptions, dict) else descriptions
    total = len(items)
    print(f"found {total} descriptions to process")
    print(f"model: {MODEL_ID} ({DIMENSIONS} dimensions)")
    print(f"profile: {args.profile}, region: {args.region}")
    print("")

    # Initialize Bedrock client
    client = get_bedrock_client(profile=args.profile, region=args.region)

    # Generate embeddings
    embeddings = []
    start_time = time.time()

    for i, item in enumerate(items, 1):
        # Support both flat list of strings and objects with description field
        if isinstance(item, str):
            description = item
            image_id = f"image-{i:03d}"
            metadata = {"description": description}
        else:
            description = item.get("description", item.get("text", ""))
            image_id = item.get("id", item.get("image_id", f"image-{i:03d}"))
            metadata = {
                "description": description,
                "filename": item.get("filename", f"{image_id}.jpg"),
                "category": item.get("category", "general"),
                "tags": item.get("tags", []),
            }

        print(f"  [{i}/{total}] {image_id}: \"{description[:60]}{'...' if len(description) > 60 else ''}\"")

        vector = generate_embedding(client, description)

        embeddings.append({
            "id": image_id,
            "vector": vector,
            "metadata": metadata,
        })

        # Small delay between requests to avoid throttling
        if i < total:
            time.sleep(0.3)

    elapsed = time.time() - start_time

    # Write output
    output_data = {
        "model": MODEL_ID,
        "dimensions": DIMENSIONS,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "count": len(embeddings),
        "embeddings": embeddings,
    }

    with open(args.output, "w") as f:
        json.dump(output_data, f, indent=2)

    print("")
    print(f"generated {len(embeddings)} embeddings in {elapsed:.1f}s")
    print(f"output saved to: {args.output}")
    print(f"file size: {os.path.getsize(args.output) / 1024:.1f} KB")
    print("")
    print("comparison: original workshop used Titan V2 at 1024 dimensions")
    print(f"            we use Nova Multimodal at {DIMENSIONS} dimensions (3x resolution)")


if __name__ == "__main__":
    main()
