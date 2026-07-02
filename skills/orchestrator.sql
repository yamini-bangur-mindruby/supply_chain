-- Orchestrator: Chains all 3 skills into an end-to-end autonomous workflow
-- Co-authored with CoCo

-- ============================================================
-- SP_RUN_SUPPLY_CHAIN_WORKFLOW
-- The main entry point for the Autonomous Supply Chain Agent.
-- Chains: Monitor → Decide → Execute with decision branches and error handling.
--
-- Decision Branches:
--   1. No risks detected → exit early (NO_ACTION)
--   2. Risk is LOW → exit after analysis (NO_ACTION)
--   3. Risk HIGH/CRITICAL → evaluate options → route governance → execute
--
-- Error Handling:
--   EXCEPTION block catches any failure, logs to AUDIT_LOGS, returns error context
--
-- Usage:
--   CALL SUPPLY_CHAIN_DB.SCM.SP_RUN_SUPPLY_CHAIN_WORKFLOW();
-- ============================================================

CREATE OR REPLACE PROCEDURE SUPPLY_CHAIN_DB.SCM.SP_RUN_SUPPLY_CHAIN_WORKFLOW()
RETURNS VARIANT
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
DECLARE
    v_monitor_output VARIANT;
    v_decision_output VARIANT;
    v_execute_output VARIANT;
    v_final_output VARIANT;
    v_status VARCHAR;
    v_session_id VARCHAR DEFAULT UUID_STRING();
    v_log_msg VARCHAR;
    v_start_time TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP();
    v_elapsed_ms INT;
BEGIN
    -- ============================================================
    -- WORKFLOW START
    -- ============================================================
    v_log_msg := '=== WORKFLOW STARTED === Session: ' || :v_session_id;
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
    VALUES ('ORCHESTRATOR', 'INFO', :v_log_msg, :v_session_id);

    -- ============================================================
    -- SKILL 1: MONITOR (Detect + Investigate + Root Cause)
    -- ============================================================
    CALL SUPPLY_CHAIN_DB.SCM.SP_SUPPLY_CHAIN_MONITOR();
    v_monitor_output := (SELECT * FROM TABLE(RESULT_SCAN(LAST_QUERY_ID())));

    v_status := (SELECT :v_monitor_output:status::VARCHAR);

    -- DECISION BRANCH: No risks → exit
    IF (v_status = 'NO_RISKS') THEN
        v_log_msg := '=== WORKFLOW COMPLETE === No risks detected.';
        INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
        VALUES ('ORCHESTRATOR', 'INFO', :v_log_msg, :v_session_id);
        RETURN OBJECT_CONSTRUCT(
            'workflow_status', 'COMPLETE_NO_ACTION',
            'session_id', :v_session_id,
            'message', 'No supply chain risks detected. All operations normal.'
        );
    END IF;

    v_log_msg := 'Skill 1 complete: Risk detected - ' || COALESCE(:v_monitor_output:analysis:risk_level::VARCHAR, 'UNKNOWN');
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
    VALUES ('ORCHESTRATOR', 'INFO', :v_log_msg, :v_session_id);

    -- ============================================================
    -- SKILL 2: DECIDE (Evaluate Options + Governance)
    -- ============================================================
    CALL SUPPLY_CHAIN_DB.SCM.SP_SUPPLY_CHAIN_DECIDE(:v_monitor_output);
    v_decision_output := (SELECT * FROM TABLE(RESULT_SCAN(LAST_QUERY_ID())));

    v_status := (SELECT :v_decision_output:status::VARCHAR);

    -- DECISION BRANCH: LOW risk assessed → no action
    IF (v_status = 'NO_ACTION') THEN
        v_log_msg := '=== WORKFLOW COMPLETE === Risk assessed LOW. No action.';
        INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
        VALUES ('ORCHESTRATOR', 'INFO', :v_log_msg, :v_session_id);
        RETURN OBJECT_CONSTRUCT(
            'workflow_status', 'COMPLETE_NO_ACTION',
            'session_id', :v_session_id,
            'message', 'Risk assessed as LOW. Monitoring continues.',
            'monitor_output', :v_monitor_output
        );
    END IF;

    v_log_msg := 'Skill 2 complete: Action=' || COALESCE(:v_decision_output:recommended_action::VARCHAR, '?') || ' | Tier=' || COALESCE(:v_decision_output:approval_tier::VARCHAR, '?');
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
    VALUES ('ORCHESTRATOR', 'INFO', :v_log_msg, :v_session_id);

    -- ============================================================
    -- SKILL 3: EXECUTE (Act + Verify + Learn + Report)
    -- ============================================================
    CALL SUPPLY_CHAIN_DB.SCM.SP_SUPPLY_CHAIN_EXECUTE(:v_decision_output);
    v_execute_output := (SELECT * FROM TABLE(RESULT_SCAN(LAST_QUERY_ID())));

    -- ============================================================
    -- WORKFLOW COMPLETE
    -- ============================================================
    v_elapsed_ms := (SELECT DATEDIFF(millisecond, :v_start_time, CURRENT_TIMESTAMP()));
    v_log_msg := '=== WORKFLOW COMPLETE === Time: ' || :v_elapsed_ms::VARCHAR || 'ms. Action: ' || COALESCE(:v_execute_output:action_taken::VARCHAR, 'unknown');
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, execution_time_ms, session_id)
    VALUES ('ORCHESTRATOR', 'INFO', :v_log_msg, :v_elapsed_ms, :v_session_id);

    -- FINAL OUTPUT
    v_final_output := (SELECT OBJECT_CONSTRUCT(
        'workflow_status', 'COMPLETE',
        'session_id', :v_session_id,
        'execution_time_ms', :v_elapsed_ms,
        'skill_1_monitor', OBJECT_CONSTRUCT(
            'risk_detected', :v_monitor_output:analysis:risk_level,
            'confidence', :v_monitor_output:analysis:confidence,
            'root_cause', :v_monitor_output:analysis:root_cause,
            'po_id', :v_monitor_output:po_id,
            'supplier', :v_monitor_output:supplier,
            'days_overdue', :v_monitor_output:days_overdue,
            'days_of_stock', :v_monitor_output:days_of_stock
        ),
        'skill_2_decision', OBJECT_CONSTRUCT(
            'action', :v_decision_output:recommended_action,
            'confidence', :v_decision_output:confidence,
            'cost_usd', :v_decision_output:cost_usd,
            'net_benefit_usd', :v_decision_output:net_benefit_usd,
            'approval_tier', :v_decision_output:approval_tier
        ),
        'skill_3_execution', OBJECT_CONSTRUCT(
            'action_taken', :v_execute_output:action_taken,
            'verification', :v_execute_output:verification_result,
            'executive_report', :v_execute_output:executive_report
        )
    ));

    RETURN :v_final_output;

EXCEPTION
    WHEN OTHER THEN
        v_log_msg := '=== WORKFLOW FAILED === Error: ' || SQLERRM;
        INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, error_message, session_id)
        VALUES ('ORCHESTRATOR', 'CRITICAL', :v_log_msg, SQLERRM, :v_session_id);
        RETURN OBJECT_CONSTRUCT(
            'workflow_status', 'FAILED',
            'session_id', :v_session_id,
            'error', SQLERRM,
            'message', 'Workflow failed. See AUDIT_LOGS for session: ' || :v_session_id
        );
END;
$$;
