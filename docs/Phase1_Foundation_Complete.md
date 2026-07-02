# Phase 1 & 2: Foundation + Core Skills — Complete Documentation

## Autonomous Supply Chain Operations Agent — Hackathon 2026

**Date:** June 30, 2026  
**Account:** mjb30490  
**Database:** SUPPLY_CHAIN_DB  
**Schema:** SCM  
**Warehouse:** SUPPLY_CHAIN_WH (XS)  
**Status:** Phase 1 ✓ Complete | Phase 2 ✓ Complete

---

## Overview

Phase 1 establishes the data foundation for the Autonomous Supply Chain Operations Agent. It includes platform validation, schema creation, demo data seeding, and verification of Snowflake Cortex AI services (Cortex COMPLETE and Cortex Search).

Phase 2 builds the 3 modular stored procedures (skills) and the orchestrator, demonstrating a fully working end-to-end autonomous workflow.

---

## 1. Platform Validation

### Original Plan vs. Actual Snowflake Capabilities

| Feature | Original Proposal | Actual Snowflake Support |
|---------|------------------|--------------------------|
| Agent definition | Custom `skill.yaml` (CoCo CLI) | `CREATE AGENT ... FROM SPECIFICATION $$...$$` |
| Tool types | Custom types (`snowflake_sql`, `http`) | `cortex_analyst_text_to_sql`, `cortex_search`, `data_to_chart` |
| Orchestration | Custom `decision_branches`, `condition` | Built-in budget (seconds/tokens), instructions |
| Workflow chaining | Custom `workflow.yaml` with steps | Snowflake Tasks with DAG dependencies |
| Triggers | Custom `trigger: scheduled` | Snowflake Tasks (cron, stream-based WHEN clause) |
| Semantic search | Cortex Search (syntax slightly off) | `CREATE CORTEX SEARCH SERVICE ... ON <col> ATTRIBUTES ... AS <query>` |
| LLM reasoning | Cortex COMPLETE | `SNOWFLAKE.CORTEX.COMPLETE(model, messages, options)` — confirmed working |

### Revised Architecture

Instead of fictional "CoCo CLI skills," the hackathon will use:

1. **Snowflake Cortex Agent** — for the intelligent reasoning layer (root cause, decisions)
2. **Snowflake Tasks (DAG)** — for workflow orchestration and scheduling
3. **Stored Procedures** — for the execution logic of each agent step
4. **Cortex Search Service** — for semantic retrieval over past incidents
5. **Cortex COMPLETE** — for LLM reasoning (root cause analysis, decision evaluation)

---

## 2. Schema Created

### Database Objects

| Object | Type | Purpose |
|--------|------|---------|
| `SUPPLY_CHAIN_DB` | Database | Top-level container |
| `SUPPLY_CHAIN_DB.SCM` | Schema | All agent tables and objects |
| `SUPPLY_CHAIN_WH` | Warehouse (XS) | Dedicated compute for agent workloads |

### Tables (8 Core)

| # | Table | Purpose | Rows Seeded |
|---|-------|---------|-------------|
| 1 | `SUPPLIERS` | Master supplier registry with risk scores | 5 |
| 2 | `INVENTORY` | Current stock levels with reorder thresholds | 5 |
| 3 | `PURCHASE_ORDERS` | Active and historical procurement orders | 5 |
| 4 | `SUPPLIER_EVENTS` | Historical incidents (feeds Cortex Search) | 6 |
| 5 | `AI_DECISIONS` | Every decision with full explainability | 0 (agent populates) |
| 6 | `WORKFLOW_ACTIONS` | Execution log of all actions taken | 0 (agent populates) |
| 7 | `LEARNING_HISTORY` | Outcome tracking for continuous improvement | 4 |
| 8 | `AUDIT_LOGS` | Complete audit trail for governance | 0 (agent populates) |

### Views

| View | Purpose |
|------|---------|
| `V_ACTIVE_RISKS` | Joins POs + Suppliers + Inventory to surface active risk scenarios |

### Functions

| Function | Purpose |
|----------|---------|
| `PARSE_CORTEX_RESPONSE(VARIANT)` | Extracts JSON from Cortex COMPLETE response (strips markdown code blocks) |

### Cortex Search Service

| Service | Purpose |
|---------|---------|
| `INCIDENT_SEARCH_SERVICE` | Semantic search over supplier events + learning history. Used by Root Cause Agent. |

---

## 3. Demo Scenario (Seeded Data)

### The Critical Path

```
SUP-001 (GlobalParts Ltd, Shanghai)
    ↓
PO-2025-0901: 5000 Microcontrollers, $62.5K order
    ↓
18 DAYS OVERDUE (expected delivery missed)
    ↓
SKU-CHIP-01: Only 120 units left (consuming 40/day)
    ↓
3 DAYS OF STOCK REMAINING → CRITICAL
    ↓
Production line stops → $125K revenue at risk
```

### Supporting Data

- **5 suppliers** with varying reliability (SUP-001 has lowest on-time rate at 78%)
- **5 inventory items** (1 CRITICAL, 1 LOW, 3 HEALTHY)
- **5 purchase orders** (1 CRITICAL delay, 1 minor delay, 1 delivered, 2 open)
- **6 historical events** (4 for SUP-001 showing pattern of delays)
- **4 learning records** (showing past resolutions and success rates)

### Secondary Scenario

```
SUP-004 (PacificMfg Co, Shenzhen)
    ↓
PO-2025-0904: 2000 Injection Mold Housings, $4.2K order
    ↓
5 DAYS OVERDUE (customs hold)
    ↓
SKU-PLAS-01: 380 units (12.7 days stock) → LOW
```

---

## 4. Cortex COMPLETE — Validated

### Root Cause Analysis Prompt (Tested)

**Input context provided to LLM:**
- Supplier details (name, location, risk score, on-time rate)
- Delay specifics (18 days, inventory critical)
- Historical incidents from Cortex Search
- Financial exposure

**Output (confirmed valid JSON):**
```json
{
  "risk_level": "CRITICAL",
  "confidence": 0.93,
  "root_cause": "Supplier delay at Shanghai port",
  "contributing_factors": ["Port congestion", "Holiday delays", "Quality issues"],
  "financial_impact_usd": 125000,
  "urgency": "IMMEDIATE",
  "recommended_action": "Expedite shipment via air freight",
  "data_sources_used": ["Supplier performance data", "Inventory levels", "Historical incidents"]
}
```

### Decision Agent Prompt (Tested)

**Input:** Risk payload + 3 mitigation options with cost/benefit data

**Output (confirmed valid JSON):**
```json
{
  "recommended_action": "expedite_shipment",
  "confidence": 0.94,
  "cost_usd": 20000,
  "benefit_usd": 125000,
  "net_benefit_usd": 105000,
  "rationale": "Highest ROI at 650%. Historical success rate 75%. Lowest risk.",
  "alternatives": [
    {"action": "alternate_supplier", "reason_rejected": "Longer lead time and lower prevented loss"},
    {"action": "delay_orders", "reason_rejected": "High risk of losing revenue and customer trust"}
  ],
  "approval_tier": "MANAGER"
}
```

### Key Finding: JSON Parsing

Cortex COMPLETE wraps JSON output in markdown code blocks (` ```json ... ``` `) even when instructed not to. The `PARSE_CORTEX_RESPONSE` UDF handles this reliably:

```sql
-- Extracts clean VARIANT from Cortex COMPLETE response
SELECT PARSE_CORTEX_RESPONSE(raw):risk_level::VARCHAR AS risk_level
```

---

## 5. Cortex Search — Validated

### Service Configuration

```sql
CREATE CORTEX SEARCH SERVICE INCIDENT_SEARCH_SERVICE
    ON incident_summary
    ATTRIBUTES supplier_id, event_type, severity, root_cause, resolution, outcome
    WAREHOUSE = SUPPLY_CHAIN_WH
    TARGET_LAG = '1 hour'
```

### Test Query

**Search:** "supplier delivery delay port congestion Shanghai microcontroller"

### Results (Top 3)

| Rank | Cosine Similarity | Event | Resolution | Outcome |
|------|-------------------|-------|------------|---------|
| 1 | 0.759 | Shanghai port congestion, 18-day delay | Expedited air freight | RESOLVED |
| 2 | 0.489 | Chinese New Year capacity constraint | Split order with alternate | RESOLVED |
| 3 | 0.417 | Customs clearance delay (Mumbai) | Corrected HS codes | NO_HISTORY |

The top result is a near-exact match to the current scenario — proving the Root Cause Agent can retrieve evidence-based recommendations from historical data.

---

## 6. Files in Workspace

```
supply_chain/
├── README.md                          ← Project overview + quick start
├── docs/
│   └── Phase1_Foundation_Complete.md  ← This document (detailed documentation)
├── setup/
│   ├── snowflake_schema.sql           ← 8 tables + view DDL
│   ├── seed_data.sql                  ← Demo scenario data
│   └── cortex_search_setup.sql        ← Warehouse + Search Service + UDF
└── skills/
    ├── skill1_monitor.sql             ← Skill 1: Detect + Search + Root Cause
    ├── skill2_decide.sql              ← Skill 2: Evaluate + Governance
    ├── skill3_execute.sql             ← Skill 3: Execute + Verify + Learn + Report
    └── orchestrator.sql               ← End-to-end workflow chaining all 3 skills
```

---

## 7. Verification Queries

Run these to confirm everything is in place:

```sql
-- Check all tables exist
SHOW TABLES IN SCHEMA SUPPLY_CHAIN_DB.SCM;

-- Verify the critical scenario
SELECT * FROM SUPPLY_CHAIN_DB.SCM.V_ACTIVE_RISKS ORDER BY days_overdue DESC;

-- Test Cortex Search
SELECT PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'SUPPLY_CHAIN_DB.SCM.INCIDENT_SEARCH_SERVICE',
    '{"query": "supplier delay Shanghai", "columns": ["supplier_id", "root_cause", "resolution", "outcome"], "limit": 3}'
)) AS results;

-- Test Cortex COMPLETE + parser
SELECT SUPPLY_CHAIN_DB.SCM.PARSE_CORTEX_RESPONSE(
    SNOWFLAKE.CORTEX.COMPLETE('mistral-large2',
        [{'role': 'user', 'content': 'Return JSON: {"status": "ok", "phase": 1}'}],
        {'temperature': 0.1}
    )
):status::VARCHAR AS test_status;
```

---

## 8. Revised Architecture (Aligned with Hackathon Judging Criteria)

### Official Requirements
- Build **2-3 modular Agent Skills** (not 10 agents)
- Orchestrate into a **complete agentic workflow**
- Execute through **CoCo CLI** end-to-end
- Demonstrate **decision branches** and **error handling**
- Solve a **clearly defined business problem with measurable impact**

### Restructured 3-Skill Design

| Skill | Responsibility | Snowflake Features Used |
|-------|---------------|------------------------|
| **Skill 1: `supply_chain_monitor`** | Detect anomalies + investigate root cause | SQL queries, Cortex Search, Cortex COMPLETE |
| **Skill 2: `supply_chain_decide`** | Evaluate options + apply governance | Cortex COMPLETE, decision branches |
| **Skill 3: `supply_chain_execute`** | Act + verify + learn + report | DML, audit logging, verification loop |

### End-to-End CLI Flow
```
CoCo CLI → Skill 1 (monitor) → detects CRITICAL risk
         → Skill 2 (decide)  → recommends action, routes governance
         → Skill 3 (execute) → takes action, verifies, stores learning
         → Returns executive summary with audit trail
```

### Decision Branches (Judging Criteria: Technical Execution)
- Risk LOW → No action, log and exit
- Risk HIGH + Confidence ≥ 95% → Auto-execute
- Risk HIGH + Confidence 80-95% → Manager approval required
- Risk HIGH + Confidence < 80% → Director escalation
- Execution fails → Fallback strategy + escalation

---

## 9. Phase 2 Complete: Skills Built & Tested

### Stored Procedures Created

| Procedure | Role | Tested |
|-----------|------|--------|
| `SP_SUPPLY_CHAIN_MONITOR()` | Skill 1: Detect + Cortex Search + Root Cause | Yes |
| `SP_SUPPLY_CHAIN_DECIDE(VARIANT)` | Skill 2: Cost/benefit + Governance routing | Yes |
| `SP_SUPPLY_CHAIN_EXECUTE(VARIANT)` | Skill 3: Execute + Verify + Learn + Report | Yes |
| `SP_RUN_SUPPLY_CHAIN_WORKFLOW()` | Orchestrator: Chains all 3 with error handling | Yes |

### End-to-End Test Result

- **Execution time:** 42 seconds
- **Risk detected:** CRITICAL (PO-2025-0901, 19 days overdue, 3 days stock)
- **Root cause:** Global semiconductor shortage (via Cortex COMPLETE)
- **Similar incidents:** 3 found (via Cortex Search)
- **Decision:** expedite_shipment at $20K (net benefit $40K)
- **Governance:** DIRECTOR approval required (confidence 0.62)
- **Outcome:** RESOLVED after simulated approval + execution
- **Audit trail:** 15 entries logged with full traceability

### Decision Branches Demonstrated

1. No risks detected → early exit (NO_ACTION)
2. Risk is LOW → exit after analysis
3. Confidence ≥ 0.95 → AUTO execute (no human)
4. Confidence 0.80–0.95 → MANAGER approval
5. Confidence < 0.80 → DIRECTOR escalation
6. Exception → error logged + graceful failure

### How to Run

```sql
-- Reset and re-run
UPDATE SUPPLY_CHAIN_DB.SCM.PURCHASE_ORDERS 
SET status='CRITICAL', delay_reason='DELAYED_SUPPLIER' WHERE po_id='PO-2025-0901';
TRUNCATE TABLE SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS;

-- Execute
CALL SUPPLY_CHAIN_DB.SCM.SP_RUN_SUPPLY_CHAIN_WORKFLOW();

-- View audit trail
SELECT agent_step, severity, message, created_at 
FROM SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS ORDER BY created_at;
```

---

## 10. Next Steps — Phase 3

- [ ] Streamlit dashboard for live demo visualization
- [ ] Snowflake Task for scheduled automation (every 15 min)
- [ ] Cortex Agent wrapping the workflow for natural language invocation
- [ ] Polish demo script for 10-minute presentation

---

*Phase 1 & 2 completed successfully. Foundation operational. All 3 skills + orchestrator built and tested end-to-end.*
