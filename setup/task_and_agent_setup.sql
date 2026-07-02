-- Snowflake Task and Cortex Agent setup for autonomous scheduling
-- Co-authored with CoCo

USE DATABASE SUPPLY_CHAIN_DB;
USE SCHEMA SCM;

-- ============================================================
-- SNOWFLAKE TASK: Scheduled automation (every 15 minutes)
-- Runs the full autonomous workflow on a schedule.
-- Created in SUSPENDED state - resume when ready for continuous operation.
-- ============================================================
CREATE OR REPLACE TASK SUPPLY_CHAIN_DB.SCM.SUPPLY_CHAIN_MONITOR_TASK
    WAREHOUSE = SUPPLY_CHAIN_WH
    SCHEDULE = '15 MINUTE'
    COMMENT = 'Autonomous Supply Chain Agent - runs every 15 minutes to detect and resolve risks'
AS
    CALL SUPPLY_CHAIN_DB.SCM.SP_RUN_SUPPLY_CHAIN_WORKFLOW();

-- To activate: ALTER TASK SUPPLY_CHAIN_DB.SCM.SUPPLY_CHAIN_MONITOR_TASK RESUME;
-- To pause:    ALTER TASK SUPPLY_CHAIN_DB.SCM.SUPPLY_CHAIN_MONITOR_TASK SUSPEND;

-- ============================================================
-- CORTEX AGENT: Natural language interface to supply chain data
-- Combines Cortex Search (past incidents) + Cortex Analyst (operational queries)
-- ============================================================
CREATE OR REPLACE AGENT SUPPLY_CHAIN_DB.SCM.SUPPLY_CHAIN_AGENT
    COMMENT = 'Autonomous Supply Chain Operations Agent - natural language queries over risks, suppliers, decisions'
    FROM SPECIFICATION
$$
orchestration:
  budget:
    seconds: 60
    tokens: 32000

instructions:
  response: "You are an Autonomous Supply Chain Operations Agent. Answer questions about supply chain risks, supplier performance, inventory status, AI decisions, and workflow execution. Be concise and data-driven."
  orchestration: "Use Search for investigating past incidents. Use Analyst for querying current operational data."
  sample_questions:
    - question: "What are the current supply chain risks?"
    - question: "What action did the AI recommend for PO-2025-0901?"
    - question: "Show me the audit trail from the last workflow run"

tools:
  - tool_spec:
      type: "cortex_search"
      name: "IncidentSearch"
      description: "Searches historical supplier events, delivery delays, quality issues, and past resolutions."
  - tool_spec:
      type: "cortex_analyst_text_to_sql"
      name: "SupplyChainAnalyst"
      description: "Queries supply chain data including risks, inventory, suppliers, AI decisions, and audit logs."

tool_resources:
  IncidentSearch:
    name: "SUPPLY_CHAIN_DB.SCM.INCIDENT_SEARCH_SERVICE"
    max_results: "5"
  SupplyChainAnalyst:
    semantic_view: "SUPPLY_CHAIN_DB.SCM.SUPPLY_CHAIN_SEMANTIC_VIEW"
    execution_environment:
      warehouse: "SUPPLY_CHAIN_WH"
$$;
