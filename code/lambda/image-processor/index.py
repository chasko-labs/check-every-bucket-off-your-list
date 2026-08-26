"""
MediaLens Image Processor - Lambda Function
============================================
Triggered by S3 PutObject events on the participant's General Purpose bucket.
Processes uploaded images by extracting metadata and copying to processed/ prefix.

Part of the "Check Every Bucket Off Your List" S3 Workshop - Module 1
"""

import json
import logging
import os
import urllib.parse
from datetime import datetime, timezone

import boto3
from botocore.exceptions import ClientError

# Configure logging
logger = logging.getLogger()
logger.setLevel(logging.INFO)

# Initialize S3 client
s3_client = boto3.client("s3")


def lambda_handler(event, context):
    """
    Process S3 PutObject events for uploaded images.

    Extracts metadata, logs it to CloudWatch, and copies the image
    to the processed/ prefix with a metadata tag added.
    """
    logger.info("🎯 Image processor triggered")
    logger.info(f"Event: {json.dumps(event, indent=2)}")

    # Process each record in the event (usually just one)
    results = []
    for record in event.get("Records", []):
        try:
            result = process_image(record)
            results.append(result)
        except Exception as e:
            logger.error(f"❌ Error processing record: {str(e)}")
            results.append({"status": "error", "error": str(e)})

    response = {
        "statusCode": 200,
        "body": json.dumps(
            {
                "message": f"Processed {len(results)} image(s)",
                "results": results,
            }
        ),
    }

    logger.info(f"✅ Processing complete: {json.dumps(response)}")
    return response


def process_image(record):
    """Process a single S3 event record."""

    # Extract bucket and key from the event
    bucket_name = record["s3"]["bucket"]["name"]
    object_key = urllib.parse.unquote_plus(record["s3"]["object"]["key"])
    object_size = record["s3"]["object"].get("size", 0)
    event_time = record.get("eventTime", datetime.now(timezone.utc).isoformat())

    logger.info(f"⏳ Processing: s3://{bucket_name}/{object_key}")

    # Get the object metadata from S3
    try:
        head_response = s3_client.head_object(Bucket=bucket_name, Key=object_key)
    except ClientError as e:
        logger.error(f"❌ Failed to get object metadata: {e}")
        raise

    # Extract image metadata
    content_type = head_response.get("ContentType", "unknown")
    last_modified = head_response.get("LastModified", "")
    filename = os.path.basename(object_key)

    metadata = {
        "filename": filename,
        "bucket": bucket_name,
        "key": object_key,
        "size_bytes": object_size,
        "size_human": format_file_size(object_size),
        "content_type": content_type,
        "upload_time": event_time,
        "last_modified": str(last_modified),
        "processed_at": datetime.now(timezone.utc).isoformat(),
    }

    # Log metadata to CloudWatch
    logger.info(f"📋 Image Metadata: {json.dumps(metadata, indent=2)}")

    # Copy to processed/ prefix with metadata tag
    destination_key = object_key.replace("uploads/", "processed/", 1)

    try:
        s3_client.copy_object(
            Bucket=bucket_name,
            CopySource={"Bucket": bucket_name, "Key": object_key},
            Key=destination_key,
            Tagging="processed=true&processor=medialens-lambda",
            TaggingDirective="REPLACE",
            MetadataDirective="COPY",
        )
        logger.info(f"✅ Copied to: s3://{bucket_name}/{destination_key}")
    except ClientError as e:
        logger.error(f"❌ Failed to copy object: {e}")
        raise

    return {
        "status": "success",
        "source": f"s3://{bucket_name}/{object_key}",
        "destination": f"s3://{bucket_name}/{destination_key}",
        "metadata": metadata,
    }


def format_file_size(size_bytes):
    """Convert bytes to human-readable format."""
    if size_bytes == 0:
        return "0 B"
    units = ["B", "KB", "MB", "GB"]
    for unit in units:
        if size_bytes < 1024:
            return f"{size_bytes:.1f} {unit}"
        size_bytes /= 1024
    return f"{size_bytes:.1f} TB"
