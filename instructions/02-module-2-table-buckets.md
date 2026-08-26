# Module 2: Table Buckets + Athena (Session Telemetry)

| | |
|---|---|
| **Duration** | 35 minutes |
| **Level** | Intermediate |
| **Theme** | *Structured analytics via managed Iceberg tables — our session telemetry use case* |
| **Original workshop table** | `medialens.image_metadata` (image catalog) |
| **Our version** | `agents.agent_events` (agent session telemetry) |

---

## Module Overview

A Table Bucket is a purpose-built S3 bucket type for storing tabular data as fully managed Apache Iceberg tables. You write via SQL (Athena, Spark, Redshift) — not via PUT/GET. The bucket handles compaction, snapshot management, and cleanup automatically.

**Why this matters for us:** We currently store agent session events in `~/.agent-config/usage-log.jsonl` — a flat file that grows forever, is only queryable via grep, and has no schema evolution or time travel. A Table Bucket gives us SQL over agent activity with zero infrastructure.

### Original workshop vs our use case

| Aspect | Original (MediaLens) | Workshop |
|---|---|---|
| Table | `image_metadata` | `agent_events` |
| Namespace | `medialens` | `agents` |
| Use case | image catalog (dimensions, format, status) | agent lifecycle (spawn, stop, delegate events) |
| Data source | synthetic image uploads | real ai-ml-cli usage-log.jsonl |
| Query examples | "count by format", "recent uploads" | "delegations per agent", "model usage", "session duration" |

### Cost model

| Component | Cost | Note |
|---|---|---|
| Storage | Standard S3 rates | plus Iceberg metadata overhead |
| Athena queries | $5.00 per TB scanned | minimum: 10 MB per query = ~$0.00005 |
| Automatic maintenance | included | compaction, snapshots, unreferenced file cleanup |
| **This workshop** | **fractions of a cent** | 50 rows of sample data |

### What Table Buckets give us that raw Parquet-in-GP does not

| Feature | Old pattern (Parquet in GP bucket) | Table Bucket (Iceberg) |
|---|---|---|
| Schema changes | rebuild table or SerDe tricks | `ALTER TABLE ADD COLUMNS` |
| Inserts | write new Parquet files, hope discovery finds them | `INSERT INTO` via SQL — atomic |
| Updates/deletes | impossible without full rewrite | `UPDATE WHERE`, `DELETE WHERE` |
| Time travel | not available | `SELECT * FROM table FOR TIMESTAMP AS OF '2026-08-20'` |
| Compaction | manual `OPTIMIZE` or custom pipeline | automatic |
| Snapshot cleanup | custom lifecycle | automatic |

---

## Hands-On Steps

### Step 2.1 — Create a Table Bucket

*Original: `${PREFIX}-medialens-analytics`*
*Ours: `workshop-session-telemetry`*

```bash
source ~/workshops/ceboyl/code/setup.sh

aws s3tables create-table-bucket \
  --name ${TABLE_BUCKET_NAME} \
  --region ${AWS_REGION} \
  --profile ${AWS_PROFILE}

# Capture the ARN
TABLE_BUCKET_ARN=$(aws s3tables list-table-buckets \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} \
  --query "tableBuckets[?name=='${TABLE_BUCKET_NAME}'].arn" \
  --output text)
echo "table bucket ARN: $TABLE_BUCKET_ARN"
```

Note: this is a new API namespace — `aws s3tables`, not `aws s3api` or `aws s3`.

---

### Step 2.2 — Create Glue Integration

The Table Bucket needs a Glue Data Catalog integration so Athena can discover and query tables. This currently requires the console:

1. Navigate to **S3** → **Table buckets** → click `workshop-session-telemetry`
2. Go to **Integrations** tab → **Create integration**
3. This creates a Glue database that Athena discovers automatically

Verify via CLI:

```bash
aws glue get-databases \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} \
  --query "DatabaseList[*].Name"
```

---

### Step 2.3 — Create Namespace and Table

*Original: namespace `medialens`, table `image_metadata`*
*Ours: namespace `agents`, table `agent_events`*

```bash
# Create namespace
aws s3tables create-namespace \
  --table-bucket-arn $TABLE_BUCKET_ARN \
  --namespace ${TABLE_NAMESPACE} \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}

# Create table
aws s3tables create-table \
  --table-bucket-arn $TABLE_BUCKET_ARN \
  --namespace ${TABLE_NAMESPACE} \
  --name ${TABLE_NAME} \
  --format ICEBERG \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}
```

Hierarchy: Table Bucket → Namespace → Table. Like a database server → schema → table.

---

### Step 2.4 — Define Schema and Insert Data via Athena

Our schema (`code/sample-data/sql/create-session-telemetry.sql`):

```sql
CREATE TABLE agents.agent_events (
    ts              TIMESTAMP   COMMENT 'Event timestamp (ISO8601)',
    event           STRING      COMMENT 'Event type: agentSpawn, stop, delegate',
    agent           STRING      COMMENT 'Agent slug (e.g., ci-agent)',
    model           STRING      COMMENT 'Model used (e.g., claude-sonnet-4.6, auto)',
    host            STRING      COMMENT 'Execution host (workshop-host, secondary-host)',
    parent          STRING      COMMENT 'Parent agent slug (for delegate events)',
    target          STRING      COMMENT 'Target agent slug (for delegate events)',
    session_id      STRING      COMMENT 'Kiro session identifier',
    cwd             STRING      COMMENT 'Working directory at event time'
)
COMMENT 'Workshop agents session telemetry — agent lifecycle events'
TBLPROPERTIES (
    'table_type' = 'ICEBERG',
    'format' = 'parquet',
    'write_compression' = 'zstd'
);
```

**Compare to original workshop schema** which had: image_id, filename, upload_timestamp, width, height, file_size_bytes, format, processing_status, tags ARRAY. Same Iceberg table properties, different domain.

Run via Athena:

```bash
DB_NAME="<your-glue-database-name>"  # from step 2.2

# Create table schema
QUERY_ID=$(aws athena start-query-execution \
  --query-string "$(cat ~/workshops/ceboyl/code/sample-data/sql/create-session-telemetry.sql)" \
  --work-group ${ATHENA_WORKGROUP} \
  --query-execution-context Database=${DB_NAME} \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} \
  --query 'QueryExecutionId' --output text)

sleep 5
aws athena get-query-execution --query-execution-id $QUERY_ID \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} \
  --query 'QueryExecution.Status.State' --output text

# Insert sample data (~50 rows of realistic agent events)
INSERT_ID=$(aws athena start-query-execution \
  --query-string "$(cat ~/workshops/ceboyl/code/sample-data/sql/insert-session-telemetry.sql)" \
  --work-group ${ATHENA_WORKGROUP} \
  --query-execution-context Database=${DB_NAME} \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} \
  --query 'QueryExecutionId' --output text)

sleep 10
aws athena get-query-execution --query-execution-id $INSERT_ID \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} \
  --query 'QueryExecution.Status.State' --output text
```

---

### Step 2.5 — Query the Table with Athena

The real value — SQL over agent session data:

```sql
-- Which agents spawn most?
SELECT agent, COUNT(*) AS spawn_count
FROM agents.agent_events
WHERE event = 'agentSpawn'
GROUP BY agent
ORDER BY spawn_count DESC;

-- Delegation chains — who delegates to whom?
SELECT parent, target, COUNT(*) AS count
FROM agents.agent_events
WHERE event = 'delegate'
GROUP BY parent, target
ORDER BY count DESC;

-- Model usage breakdown
SELECT model, COUNT(*) AS event_count, COUNT(DISTINCT agent) AS unique_agents
FROM agents.agent_events
GROUP BY model
ORDER BY event_count DESC;

-- Recent 24h activity
SELECT ts, event, agent, model
FROM agents.agent_events
WHERE ts > current_timestamp - INTERVAL '24' HOUR
ORDER BY ts DESC LIMIT 20;
```

These queries are in `code/sample-data/sql/queries/`:
- `basic-select.sql` — first 10 events
- `delegation-chains.sql` — parent→target delegation frequency
- `model-summary.sql` — model usage across agents
- `recent-events.sql` — last 24h activity

Run any of them:

```bash
QUERY_ID=$(aws athena start-query-execution \
  --query-string "$(cat ~/workshops/ceboyl/code/sample-data/sql/queries/delegation-chains.sql)" \
  --work-group ${ATHENA_WORKGROUP} \
  --query-execution-context Database=${DB_NAME} \
  --profile ${AWS_PROFILE} --region ${AWS_REGION} \
  --query 'QueryExecutionId' --output text)

sleep 5
aws athena get-query-results --query-execution-id $QUERY_ID \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}
```

**Iceberg bonus — time travel** (not available with raw Parquet):

```sql
-- What did the delegation pattern look like yesterday?
SELECT parent, target, COUNT(*) AS count
FROM agents.agent_events
FOR TIMESTAMP AS OF TIMESTAMP '2026-08-24 00:00:00'
WHERE event = 'delegate'
GROUP BY parent, target;
```

---

### Step 2.6 — Production Integration Path

To make this real (beyond workshop demo):

1. **Ingest pipeline:** modify `~/.agent-config/hooks/usage-tracker.sh` to write events to the Table Bucket via Athena INSERT or a lightweight Lambda that receives the JSONL line and inserts
2. **Schema evolution:** add columns later without rewriting data: `ALTER TABLE agents.agent_events ADD COLUMNS (duration_ms BIGINT)`
3. **Partitioning:** partition by date for efficient time-range queries: recreate table with `PARTITIONED BY (day(ts))`
4. **Lake Formation:** add column-level security if we ever share this data cross-account

---

### Step 2.7 — Cleanup

```bash
aws s3tables delete-table \
  --table-bucket-arn $TABLE_BUCKET_ARN \
  --namespace ${TABLE_NAMESPACE} --name ${TABLE_NAME} \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}

aws s3tables delete-namespace \
  --table-bucket-arn $TABLE_BUCKET_ARN \
  --namespace ${TABLE_NAMESPACE} \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}

aws s3tables delete-table-bucket \
  --table-bucket-arn $TABLE_BUCKET_ARN \
  --profile ${AWS_PROFILE} --region ${AWS_REGION}
```

Order matters: tables → namespaces → bucket.

---

## Module 2 Complete

**What we learned:** Table Buckets give us SQL over structured data with zero infrastructure — automatic compaction, time travel, schema evolution. The session telemetry use case replaces our current grep-a-jsonl pattern with proper analytics.

**Action item:** Evaluate whether the usage-tracker hook should pipe events to a Table Bucket instead of (or in addition to) the flat JSONL file.

---

Proceed to **[Module 3: Vector Buckets + Bedrock](03-module-3-vector-buckets.md)**
