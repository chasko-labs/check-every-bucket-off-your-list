#!/usr/bin/env python3
"""
Workshop — Bucket Performance Benchmark
============================================
Compares PUT/GET latency between General Purpose (GP) buckets and
S3 Express One Zone (Directory) buckets.

Our use case: ComfyUI generation pipeline on workshop-host produces hundreds of
intermediate writes per batch. Express One Zone could reduce I/O latency from
~28ms to ~3ms per operation.

Note: workshop-host is bare-metal (no EC2/IMDS). AZ ID must be provided manually.
Find yours with: aws ec2 describe-availability-zones --profile workshop-ai --region us-west-2

Usage:
    source ../setup.sh
    python3 benchmark-buckets.py --gp-bucket workshop-workshop-raw --dir-bucket workshop-comfyui-hot--usw2-az1--x-s3
    python3 benchmark-buckets.py --gp-bucket workshop-workshop-raw --dir-bucket workshop-comfyui-hot--usw2-az1--x-s3 --iterations 100
"""

import argparse
import os
import statistics
import sys
import time
import uuid

import boto3
from botocore.exceptions import ClientError

# Constants
FILE_SIZE = 1024  # 1KB


def percentile(data, p):
    """Calculate percentile value."""
    sorted_data = sorted(data)
    index = (p / 100) * (len(sorted_data) - 1)
    lower = int(index)
    upper = lower + 1
    if upper >= len(sorted_data):
        return sorted_data[-1]
    weight = index - lower
    return sorted_data[lower] * (1 - weight) + sorted_data[upper] * weight


def run_benchmark(s3_client, bucket_name, iterations, label):
    """Run PUT/GET benchmark against a bucket."""
    put_latencies = []
    get_latencies = []
    test_data = os.urandom(FILE_SIZE)
    prefix = f"benchmark-run-{uuid.uuid4().hex[:8]}"

    print(f"\n  running {label} benchmark ({iterations} iterations)...")
    print(f"  bucket: {bucket_name}")
    print(f"  file size: {FILE_SIZE} bytes")
    print("")

    for i in range(iterations):
        key = f"{prefix}/test-{i:04d}.bin"

        # PUT operation
        start = time.perf_counter()
        try:
            s3_client.put_object(
                Bucket=bucket_name,
                Key=key,
                Body=test_data,
            )
        except ClientError as e:
            print(f"  PUT failed at iteration {i}: {e}")
            continue
        put_time = time.perf_counter() - start
        put_latencies.append(put_time * 1000)  # Convert to ms

        # GET operation
        start = time.perf_counter()
        try:
            s3_client.get_object(
                Bucket=bucket_name,
                Key=key,
            )["Body"].read()
        except ClientError as e:
            print(f"  GET failed at iteration {i}: {e}")
            continue
        get_time = time.perf_counter() - start
        get_latencies.append(get_time * 1000)  # Convert to ms

        # Progress indicator
        if (i + 1) % 10 == 0:
            print(f"    {i + 1}/{iterations} complete...")

    # Cleanup benchmark files
    print(f"  cleaning up benchmark files...")
    for i in range(iterations):
        key = f"{prefix}/test-{i:04d}.bin"
        try:
            s3_client.delete_object(Bucket=bucket_name, Key=key)
        except Exception:
            pass

    return put_latencies, get_latencies


def format_results_table(gp_put, gp_get, dir_put, dir_get):
    """Format a comparison table of results."""
    print("\n")
    print("  bucket performance comparison results")
    print("  " + "=" * 56)
    print("")
    print("  PUT operations (write 1KB file)")
    print("  " + "-" * 56)
    print(f"  {'bucket type':<20} {'avg':>8} {'p50':>8} {'p95':>8} {'p99':>8}")
    print("  " + "-" * 56)

    if gp_put:
        gp_avg = statistics.mean(gp_put)
        gp_p50 = percentile(gp_put, 50)
        gp_p95 = percentile(gp_put, 95)
        gp_p99 = percentile(gp_put, 99)
        print(f"  {'general purpose':<20} {gp_avg:>6.1f}ms {gp_p50:>6.1f}ms {gp_p95:>6.1f}ms {gp_p99:>6.1f}ms")

    if dir_put:
        dir_avg = statistics.mean(dir_put)
        dir_p50 = percentile(dir_put, 50)
        dir_p95 = percentile(dir_put, 95)
        dir_p99 = percentile(dir_put, 99)
        print(f"  {'directory (express)':<20} {dir_avg:>6.1f}ms {dir_p50:>6.1f}ms {dir_p95:>6.1f}ms {dir_p99:>6.1f}ms")

    if gp_put and dir_put:
        speedup = statistics.mean(gp_put) / statistics.mean(dir_put)
        print(f"\n  express one zone PUT is {speedup:.1f}x faster on average")

    print("")
    print("  GET operations (read 1KB file)")
    print("  " + "-" * 56)
    print(f"  {'bucket type':<20} {'avg':>8} {'p50':>8} {'p95':>8} {'p99':>8}")
    print("  " + "-" * 56)

    if gp_get:
        gp_avg = statistics.mean(gp_get)
        gp_p50 = percentile(gp_get, 50)
        gp_p95 = percentile(gp_get, 95)
        gp_p99 = percentile(gp_get, 99)
        print(f"  {'general purpose':<20} {gp_avg:>6.1f}ms {gp_p50:>6.1f}ms {gp_p95:>6.1f}ms {gp_p99:>6.1f}ms")

    if dir_get:
        dir_avg = statistics.mean(dir_get)
        dir_p50 = percentile(dir_get, 50)
        dir_p95 = percentile(dir_get, 95)
        dir_p99 = percentile(dir_get, 99)
        print(f"  {'directory (express)':<20} {dir_avg:>6.1f}ms {dir_p50:>6.1f}ms {dir_p95:>6.1f}ms {dir_p99:>6.1f}ms")

    if gp_get and dir_get:
        speedup = statistics.mean(gp_get) / statistics.mean(dir_get)
        print(f"\n  express one zone GET is {speedup:.1f}x faster on average")

    print("")
    print("  note: bare-metal (workshop-host) is not in a VPC co-located with S3.")
    print("  for true 1-5ms Express One Zone latency, compute must be in the same AZ.")
    print("  benchmark still shows the improvement from session-based auth + single-AZ replication.")
    print("")


def main():
    parser = argparse.ArgumentParser(
        description="Benchmark S3 GP vs Directory Bucket latency (workshop edition)"
    )
    parser.add_argument(
        "--gp-bucket",
        required=True,
        help="General Purpose bucket name (e.g., workshop-workshop-raw)"
    )
    parser.add_argument(
        "--dir-bucket",
        required=True,
        help="Directory bucket name (e.g., workshop-comfyui-hot--usw2-az1--x-s3)"
    )
    parser.add_argument(
        "--iterations", "-n",
        type=int,
        default=50,
        help="Number of iterations per bucket type (default: 50)"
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

    print("  S3 bucket performance benchmark — workshop edition")
    print("  " + "=" * 56)
    print("")
    print(f"  GP bucket:        {args.gp_bucket}")
    print(f"  directory bucket: {args.dir_bucket}")
    print(f"  iterations:       {args.iterations}")
    print(f"  file size:        {FILE_SIZE} bytes (1KB)")
    print(f"  profile:          {args.profile}")
    print(f"  region:           {args.region}")

    # Initialize S3 client
    session = boto3.Session(profile_name=args.profile)
    s3_client = session.client("s3", region_name=args.region)

    # Verify buckets exist
    print("\n  verifying buckets...")
    try:
        s3_client.head_bucket(Bucket=args.gp_bucket)
        print(f"    GP bucket: accessible")
    except ClientError:
        print(f"    GP bucket NOT FOUND: {args.gp_bucket}")
        print(f"    create it first: aws s3api create-bucket --bucket {args.gp_bucket} --region {args.region} --profile {args.profile}")
        sys.exit(1)

    try:
        s3_client.head_bucket(Bucket=args.dir_bucket)
        print(f"    directory bucket: accessible")
    except ClientError:
        print(f"    directory bucket NOT FOUND: {args.dir_bucket}")
        print(f"    create it first with the express one zone configuration")
        sys.exit(1)

    # Run benchmarks
    print("\n" + "=" * 60)
    gp_put, gp_get = run_benchmark(
        s3_client, args.gp_bucket, args.iterations, "general purpose"
    )

    print("\n" + "=" * 60)
    dir_put, dir_get = run_benchmark(
        s3_client, args.dir_bucket, args.iterations, "directory (express one zone)"
    )

    # Display results
    format_results_table(gp_put, gp_get, dir_put, dir_get)


if __name__ == "__main__":
    main()
