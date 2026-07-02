-- Supply Chain Autonomous Agent - Foundation Schema (8 core tables)
-- Co-authored with CoCo

-- ============================================================
-- DATABASE & SCHEMA
-- ============================================================
CREATE DATABASE IF NOT EXISTS SUPPLY_CHAIN_DB;
CREATE SCHEMA IF NOT EXISTS SUPPLY_CHAIN_DB.SCM;

USE DATABASE SUPPLY_CHAIN_DB;
USE SCHEMA SCM;

-- ============================================================
-- TABLE 1: SUPPLIERS
-- Master supplier registry with real-time risk scoring
-- ============================================================
CREATE OR REPLACE TABLE SUPPLIERS (
    supplier_id VARCHAR(10) PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    location VARCHAR(100),
    category VARCHAR(50),
    status VARCHAR(10) DEFAULT 'ACTIVE',        -- ACTIVE | INACTIVE | BLOCKED
    risk_score FLOAT DEFAULT 0.5,               -- 0.0 = high risk, 1.0 = reliable
    avg_lead_time_days INT DEFAULT 14,
    on_time_delivery_rate FLOAT DEFAULT 0.90,
    last_evaluated_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================
-- TABLE 2: INVENTORY
-- Current stock levels with reorder thresholds
-- ============================================================
CREATE OR REPLACE TABLE INVENTORY (
    sku_id VARCHAR(20) PRIMARY KEY,
    description VARCHAR(200),
    supplier_id VARCHAR(10) REFERENCES SUPPLIERS(supplier_id),
    current_stock INT NOT NULL,
    reorder_point INT NOT NULL,
    safety_stock INT DEFAULT 0,
    daily_consumption_rate INT DEFAULT 10,
    days_of_stock FLOAT,                        -- computed: current_stock / daily_consumption_rate
    unit_cost FLOAT,
    status VARCHAR(10),                         -- HEALTHY | LOW | CRITICAL
    last_updated TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================
-- TABLE 3: PURCHASE_ORDERS
-- Active and historical procurement orders
-- ============================================================
CREATE OR REPLACE TABLE PURCHASE_ORDERS (
    po_id VARCHAR(20) PRIMARY KEY,
    supplier_id VARCHAR(10) REFERENCES SUPPLIERS(supplier_id),
    sku_id VARCHAR(20) REFERENCES INVENTORY(sku_id),
    quantity INT,
    unit_price FLOAT,
    total_value FLOAT,
    order_date DATE,
    expected_date DATE,
    actual_date DATE,
    delay_days INT DEFAULT 0,
    status VARCHAR(20) DEFAULT 'OPEN',          -- OPEN | ON_TIME | DELAYED | CRITICAL | DELIVERED
    delay_reason VARCHAR(100),
    created_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================
-- TABLE 4: SUPPLIER_EVENTS
-- Historical incidents, delays, quality issues (feeds Cortex Search)
-- ============================================================
CREATE OR REPLACE TABLE SUPPLIER_EVENTS (
    event_id VARCHAR(20) PRIMARY KEY,
    supplier_id VARCHAR(10) REFERENCES SUPPLIERS(supplier_id),
    event_type VARCHAR(30),                     -- DELIVERY_DELAY | QUALITY_ISSUE | PRICE_CHANGE | CAPACITY_ALERT
    severity VARCHAR(10),                       -- LOW | MEDIUM | HIGH | CRITICAL
    description TEXT,                           -- Free text - indexed by Cortex Search
    root_cause VARCHAR(100),
    resolution VARCHAR(100),
    financial_impact FLOAT DEFAULT 0,
    created_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================
-- TABLE 5: AI_DECISIONS
-- Every decision made by the agent with full explainability
-- ============================================================
CREATE OR REPLACE TABLE AI_DECISIONS (
    decision_id VARCHAR(36) PRIMARY KEY DEFAULT UUID_STRING(),
    po_id VARCHAR(20),
    supplier_id VARCHAR(10),
    risk_level VARCHAR(10),                     -- LOW | MEDIUM | HIGH | CRITICAL
    confidence FLOAT,                           -- 0.0 to 1.0
    root_cause TEXT,
    alternatives_considered TEXT,               -- JSON array of options evaluated
    action_chosen VARCHAR(50),
    action_rationale TEXT,
    financial_impact_usd FLOAT,
    cost_of_action_usd FLOAT,
    net_benefit_usd FLOAT,
    approval_tier VARCHAR(10),                  -- AUTO | MANAGER | DIRECTOR
    approval_status VARCHAR(20) DEFAULT 'PENDING', -- PENDING | APPROVED | REJECTED | EXPIRED
    approved_by VARCHAR(50),
    data_sources_used TEXT,                     -- JSON array of sources consulted
    created_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================
-- TABLE 6: WORKFLOW_ACTIONS
-- Execution log of all actions taken by the agent
-- ============================================================
CREATE OR REPLACE TABLE WORKFLOW_ACTIONS (
    action_id VARCHAR(36) PRIMARY KEY DEFAULT UUID_STRING(),
    decision_id VARCHAR(36) REFERENCES AI_DECISIONS(decision_id),
    action_type VARCHAR(30),                    -- JIRA_TICKET | TEAMS_ALERT | ERP_UPDATE | EMAIL | PROCUREMENT_REQUEST
    action_payload TEXT,                        -- JSON payload sent
    target_system VARCHAR(30),                  -- JIRA | TEAMS | ERP | EMAIL
    status VARCHAR(20) DEFAULT 'PENDING',       -- PENDING | EXECUTED | FAILED | VERIFIED
    response_payload TEXT,
    executed_at TIMESTAMP_NTZ,
    verified_at TIMESTAMP_NTZ,
    verification_result VARCHAR(20)             -- RESOLVED | PARTIAL | FAILED | PENDING
);

-- ============================================================
-- TABLE 7: LEARNING_HISTORY
-- Outcome tracking for continuous improvement
-- ============================================================
CREATE OR REPLACE TABLE LEARNING_HISTORY (
    learning_id VARCHAR(36) PRIMARY KEY DEFAULT UUID_STRING(),
    event_id VARCHAR(20),
    supplier_id VARCHAR(10),
    decision_id VARCHAR(36),
    action_taken VARCHAR(50),
    outcome VARCHAR(20),                        -- RESOLVED | PARTIAL | FAILED | ESCALATED
    resolution_time_hours FLOAT,
    confidence_delta FLOAT,                     -- How much to adjust future confidence
    lessons_learned TEXT,
    similar_event_count INT DEFAULT 0,
    success_rate_for_action FLOAT,              -- Historical success rate of this action type
    created_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================
-- TABLE 8: AUDIT_LOGS
-- Complete audit trail for governance and compliance
-- ============================================================
CREATE OR REPLACE TABLE AUDIT_LOGS (
    log_id VARCHAR(36) PRIMARY KEY DEFAULT UUID_STRING(),
    agent_step VARCHAR(30),                     -- MONITOR | DETECT | RCA | FINANCIAL | DECISION | GOVERNANCE | EXECUTE | VERIFY | LEARN | REPORT
    severity VARCHAR(10),
    message TEXT,
    input_payload TEXT,                         -- JSON
    output_payload TEXT,                        -- JSON
    execution_time_ms INT,
    error_message TEXT,
    session_id VARCHAR(36),                     -- Groups all logs for one workflow run
    created_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================
-- HELPER VIEW: Active risks requiring attention
-- ============================================================
CREATE OR REPLACE VIEW V_ACTIVE_RISKS AS
SELECT
    po.po_id,
    s.name AS supplier_name,
    s.location AS supplier_location,
    i.description AS item_description,
    po.quantity,
    po.expected_date,
    DATEDIFF(day, po.expected_date, CURRENT_DATE()) AS days_overdue,
    i.current_stock,
    i.reorder_point,
    i.days_of_stock,
    i.status AS inventory_status,
    s.risk_score AS supplier_risk_score,
    po.delay_reason
FROM PURCHASE_ORDERS po
JOIN SUPPLIERS s ON po.supplier_id = s.supplier_id
JOIN INVENTORY i ON po.sku_id = i.sku_id
WHERE po.status IN ('DELAYED', 'CRITICAL')
  AND po.actual_date IS NULL;
