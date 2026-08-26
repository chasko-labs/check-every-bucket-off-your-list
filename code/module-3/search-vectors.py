#!/usr/bin/env python3
"""
Workshop — Vector Similarity Search
========================================
Performs semantic similarity search against S3 Vectors.

In production, our MCP layer wraps this same query_vectors call:
  mcp_s3vectors_find(query="ocean at dusk")

This script shows the raw boto3 equivalent for learning purposes.
Our production indexes use 3072-dim Nova Multimodal embeddings.

Usage:
    source ../setup.sh
    python3 search-vectors.py "beautiful sunset over mountains"
    python3 search-vectors.py "portrait of a cat" --top-k 10
    python3 search-vectors.py "nature landscape" --bucket my-vectors --index agent-memory
"""

import argparse
import json
import os
import sys
import time

import boto3
from botocore.exceptions import ClientError

# Configuration — workshop production values
MODEL_ID = "amazon.nova-embed-multimodal-v1:0"
DIMENSIONS = 3072
MAX_RETRIES = 5
BASE_DELAY = 1.0


def generate_query_embedding(client, query_text):
    """Generate embedding for the search query with retry logic."""
    for attempt in range(MAX_RETRIES):
        try:
            body = {
                "inputText": query_text,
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
            if error_code in ("ThrottlingException", "TooManyRequestsException"):
                delay = BASE_DELAY * (2 ** attempt)
                print(f"  rate limited, retrying in {delay:.1f}s...")
                time.sleep(delay)
            else:
                raise

    raise RuntimeError("failed to generate query embedding after retries")


def search_vectors(s3vectors_client, bucket_name, index_name, query_vector, top_k):
    """
    Query the vector index for similar vectors.

    This is the same call our MCP server wraps:
      mcp_s3vectors_find → s3vectors.query_vectors(...)
    """
    try:
        response = s3vectors_client.query_vectors(
            vectorBucketName=bucket_name,
            indexName=index_name,
            queryVector={"float32": query_vector},
            topK=top_k,
            includeMetadata=True,
        )
        return response.get("vectors", [])
    except ClientError as e:
        print(f"vector search error: {e.response['Error']['Message']}")
        raise


def format_results(results, query_text):
    """Format and display search results."""
    print("")
    print("  vector similarity search results")
    print("  " + "-" * 56)
    print(f"  query: \"{query_text}\"")
    print(f"  results: {len(results)} matches")
    print("")

    for i, match in enumerate(results, 1):
        key = match.get("key", "unknown")
        # Convert distance to similarity (cosine distance -> similarity)
        distance = match.get("distance", 0)
        similarity = 1 - distance
        metadata = match.get("metadata", {})
        description = metadata.get("description", metadata.get("information", "N/A"))

        # Truncate for display
        desc_display = description[:60] + "..." if len(description) > 60 else description

        # Similarity indicator
        if similarity >= 0.8:
            indicator = "HIGH"
        elif similarity >= 0.6:
            indicator = "MED "
        else:
            indicator = "LOW "

        print(f"  {i}. [{indicator} {similarity:.4f}] {key}")
        print(f"     {desc_display}")
        print("")

    # Show detailed metadata for top result
    if results:
        top = results[0]
        top_meta = top.get("metadata", {})
        print("  top match details:")
        print(f"    key:        {top.get('key', 'N/A')}")
        print(f"    similarity: {1 - top.get('distance', 0):.6f}")
        for k, v in top_meta.items():
            if k != "description" and k != "information":
                print(f"    {k}: {v}")
    print("")


def main():
    parser = argparse.ArgumentParser(
        description="Search for similar content using natural language queries"
    )
    parser.add_argument(
        "query",
        help="Natural language search query (e.g., 'sunset over mountains')"
    )
    parser.add_argument(
        "--top-k", "-k",
        type=int,
        default=5,
        help="Number of results to return (default: 5)"
    )
    parser.add_argument(
        "--bucket", "-b",
        default=os.environ.get("VECTOR_BUCKET", "my-vectors"),
        help="Vector bucket name (default: my-vectors)"
    )
    parser.add_argument(
        "--index", "-i",
        default=os.environ.get("VECTOR_INDEX_DEMO", "workshop-demo"),
        help="Index name (default: workshop-demo)"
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
    parser.add_argument(
        "--filter", "-f",
        default=None,
        help="Metadata filter as JSON string (e.g., '{\"category\": \"nature\"}')"
    )
    args = parser.parse_args()

    print(f"  generating query embedding...")
    print(f"  model: {MODEL_ID} ({DIMENSIONS} dimensions)")

    # Initialize clients
    session = boto3.Session(profile_name=args.profile)
    bedrock_client = session.client("bedrock-runtime", region_name=args.region)
    s3vectors_client = session.client("s3vectors", region_name=args.region)

    # Generate query embedding
    start_time = time.perf_counter()
    query_vector = generate_query_embedding(bedrock_client, args.query)
    embed_time = time.perf_counter() - start_time
    print(f"  embedding generated in {embed_time * 1000:.0f}ms")

    # Search the index
    print(f"  searching index '{args.index}' in bucket '{args.bucket}' for top {args.top_k}...")
    start_time = time.perf_counter()
    results = search_vectors(
        s3vectors_client, args.bucket, args.index, query_vector, args.top_k
    )
    search_time = time.perf_counter() - start_time
    print(f"  search completed in {search_time * 1000:.0f}ms")

    # Display results
    format_results(results, args.query)

    # Performance summary
    print(f"  performance: embed={embed_time*1000:.0f}ms, search={search_time*1000:.0f}ms, "
          f"total={((embed_time+search_time)*1000):.0f}ms")
    print("")
    print("  comparison: in production, our MCP server (port 8180) wraps this same")
    print("  query_vectors call. agents call mcp_s3vectors_find() — never boto3 directly.")


if __name__ == "__main__":
    main()
