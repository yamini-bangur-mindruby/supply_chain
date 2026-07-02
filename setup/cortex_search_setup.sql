-- Cortex Search Service setup for Supply Chain Incident Search
-- Co-authored with CoCo

USE DATABASE SUPPLY_CHAIN_DB;
USE SCHEMA SCM;

-- ============================================================
-- WAREHOUSE (dedicated for agent workloads)
-- ============================================================
CREATE WAREHOUSE IF NOT EXISTS SUPPLY_CHAIN_WH
    WAREHOUSE_SIZE = 'XSMALL'
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE
    COMMENT = 'Warehouse for Supply Chain Autonomous Agent (Hackathon 2026)';

-- ============================================================
-- CORTEX SEARCH SERVICE
-- Indexes supplier events + learning history for semantic retrieval.
-- The Root Cause Agent queries this to find similar past incidents.
-- ============================================================
CREATE OR REPLACE CORTEX SEARCH SERVICE SUPPLY_CHAIN_DB.SCM.INCIDENT_SEARCH_SERVICE
    ON incident_summary
    ATTRIBUTES supplier_id, event_type, severity, root_cause, resolution, outcome
    WAREHOUSE = SUPPLY_CHAIN_WH
    TARGET_LAG = '1 hour'
AS (
    SELECT 
        se.event_id AS doc_id,
        se.supplier_id,
        se.event_type,
        se.severity,
        se.description || ' Root cause: ' || COALESCE(se.root_cause, 'Unknown') || 
            '. Resolution: ' || COALESCE(se.resolution, 'Pending') ||
            COALESCE('. Outcome: ' || lh.outcome || '. Lessons: ' || lh.lessons_learned, '') 
            AS incident_summary,
        se.root_cause,
        se.resolution,
        COALESCE(lh.outcome, 'NO_HISTORY') AS outcome,
        COALESCE(lh.success_rate_for_action, 0) AS historical_success_rate,
        se.financial_impact,
        se.created_at
    FROM SUPPLY_CHAIN_DB.SCM.SUPPLIER_EVENTS se
    LEFT JOIN SUPPLY_CHAIN_DB.SCM.LEARNING_HISTORY lh 
        ON se.event_id = lh.event_id
);

-- ============================================================
-- HELPER UDF: Parse Cortex COMPLETE JSON responses
-- Strips markdown code blocks and extracts the JSON payload.
-- ============================================================
CREATE OR REPLACE FUNCTION SUPPLY_CHAIN_DB.SCM.PARSE_CORTEX_RESPONSE(raw_response VARIANT)
RETURNS VARIANT
LANGUAGE SQL
AS
$$
    TRY_PARSE_JSON(
        TRIM(REGEXP_REPLACE(
            raw_response:choices[0]:messages::VARCHAR,
            '```json|```', ''
        ))
    )
$$;
