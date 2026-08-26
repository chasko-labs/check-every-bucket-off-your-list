-- =============================================================================
-- Create agent_events table using Apache Iceberg format
-- For use with S3 Tables (Module 2) — Workshop Session Telemetry
-- =============================================================================
-- Target: Table Bucket "workshop-session-telemetry", namespace "agents"
-- Account: 111111111111 (workshop-ai), Region: us-west-2
-- =============================================================================

CREATE TABLE agents.agent_events (
    ts              TIMESTAMP   COMMENT 'Event timestamp (ISO8601)',
    event           STRING      COMMENT 'Event type: agentSpawn, stop, delegate',
    agent           STRING      COMMENT 'Agent slug (e.g., ci-agent)',
    model           STRING      COMMENT 'Model used (e.g., claude-sonnet-4.6, auto)',
    host            STRING      COMMENT 'Execution host (workshop-host, secondary-host)',
    parent          STRING      COMMENT 'Parent agent slug (for delegate events only)',
    target          STRING      COMMENT 'Target agent slug (for delegate events only)',
    session_id      STRING      COMMENT 'Kiro session identifier',
    cwd             STRING      COMMENT 'Working directory at event time'
)
COMMENT 'Workshop agents session telemetry — agent lifecycle events'
TBLPROPERTIES (
    'table_type' = 'ICEBERG',
    'format' = 'parquet',
    'write_compression' = 'zstd'
);
