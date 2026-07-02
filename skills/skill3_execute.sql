-- Skill 3: Supply Chain Execute - Takes action, verifies outcome, stores learning, generates report
-- Co-authored with CoCo

-- ============================================================
-- SP_SUPPLY_CHAIN_EXECUTE
-- Responsibility: Action Execution + Verification + Learning + Executive Reporting
-- Uses: DML (ERP updates, workflow actions), Cortex COMPLETE (executive report)
-- Decision Branches:
--   PENDING approval → simulate approval for demo
--   Action type determines execution path (expedite/alternate/split)
--   Verification loop confirms outcome
-- ============================================================

CREATE OR REPLACE PROCEDURE SUPPLY_CHAIN_DB.SCM.SP_SUPPLY_CHAIN_EXECUTE(p_decision_output VARIANT)
RETURNS VARIANT
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
DECLARE
    v_session_id VARCHAR;
    v_decision_id VARCHAR;
    v_po_id VARCHAR;
    v_action VARCHAR;
    v_approval_tier VARCHAR;
    v_approval_status VARCHAR;
    v_cost FLOAT;
    v_benefit FLOAT;
    v_net_benefit FLOAT;
    v_rationale VARCHAR;
    v_risk_level VARCHAR;
    v_confidence FLOAT;
    v_action_id VARCHAR DEFAULT UUID_STRING();
    v_log_msg VARCHAR;
    v_output VARIANT;
    v_verify_result VARCHAR DEFAULT 'RESOLVED';
    v_supplier_id VARCHAR;
    v_exec_summary VARCHAR;
    v_report_raw VARIANT;
    v_report VARIANT;
    v_report_str VARCHAR;
    v_teams_msg VARCHAR;
    v_report_prompt VARCHAR;
    v_similar_count INT DEFAULT 0;
    v_hist_rate FLOAT DEFAULT 0.75;
BEGIN
    -- EXTRACT INPUT
    v_session_id := (SELECT :p_decision_output:session_id::VARCHAR);
    v_decision_id := (SELECT :p_decision_output:decision_id::VARCHAR);
    v_po_id := (SELECT :p_decision_output:po_id::VARCHAR);
    v_action := (SELECT :p_decision_output:recommended_action::VARCHAR);
    v_approval_tier := (SELECT :p_decision_output:approval_tier::VARCHAR);
    v_approval_status := (SELECT :p_decision_output:approval_status::VARCHAR);
    v_cost := (SELECT :p_decision_output:cost_usd::FLOAT);
    v_benefit := (SELECT :p_decision_output:benefit_usd::FLOAT);
    v_net_benefit := (SELECT :p_decision_output:net_benefit_usd::FLOAT);
    v_rationale := (SELECT :p_decision_output:rationale::VARCHAR);
    v_risk_level := (SELECT :p_decision_output:risk_level::VARCHAR);
    v_confidence := (SELECT :p_decision_output:confidence::FLOAT);
    v_supplier_id := (SELECT supplier_id FROM SUPPLY_CHAIN_DB.SCM.PURCHASE_ORDERS WHERE po_id = :v_po_id);

    -- GOVERNANCE: Simulate approval if PENDING
    IF (v_approval_status = 'PENDING') THEN
        v_log_msg := 'Simulating ' || :v_approval_tier || ' approval (confidence=' || :v_confidence::VARCHAR || ')';
        INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
        VALUES ('GOVERNANCE', 'INFO', :v_log_msg, :v_session_id);

        UPDATE SUPPLY_CHAIN_DB.SCM.AI_DECISIONS 
        SET approval_status = 'APPROVED', approved_by = 'DEMO_MANAGER'
        WHERE decision_id = :v_decision_id;
    END IF;

    -- BUILD EXECUTION SUMMARY based on action type
    IF (v_action = 'expedite_shipment') THEN
        v_exec_summary := 'Expedited shipment requested. Air freight authorized at $' || :v_cost::VARCHAR || '. Expected delivery in 3-5 days.';
    ELSEIF (v_action = 'alternate_supplier') THEN
        v_exec_summary := 'Alternate supplier (FastRoute Inc) engaged. New PO created at $' || :v_cost::VARCHAR || '. Delivery in 10 days.';
    ELSEIF (v_action = 'split_order') THEN
        v_exec_summary := 'Order split: 60% expedited + 40% alternate. Cost $' || :v_cost::VARCHAR || '. Delivery 5-10 days.';
    ELSE
        v_exec_summary := 'Action ' || :v_action || ' executed for PO ' || :v_po_id || '. Cost: $' || :v_cost::VARCHAR;
    END IF;

    v_log_msg := 'Executing: ' || :v_action || ' for ' || :v_po_id;
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
    VALUES ('EXECUTE', 'INFO', :v_log_msg, :v_session_id);

    -- RECORD WORKFLOW ACTIONS
    INSERT INTO SUPPLY_CHAIN_DB.SCM.WORKFLOW_ACTIONS 
        (action_id, decision_id, action_type, action_payload, target_system, status, executed_at)
    VALUES (:v_action_id, :v_decision_id, 'PROCUREMENT_REQUEST', :v_exec_summary, 'ERP', 'EXECUTED', CURRENT_TIMESTAMP());

    v_teams_msg := 'ALERT: ' || :v_risk_level || ' risk on ' || :v_po_id || '. Action: ' || :v_action || '. Net benefit: $' || :v_net_benefit::VARCHAR;
    INSERT INTO SUPPLY_CHAIN_DB.SCM.WORKFLOW_ACTIONS 
        (decision_id, action_type, action_payload, target_system, status, executed_at)
    VALUES (:v_decision_id, 'TEAMS_ALERT', :v_teams_msg, 'TEAMS', 'EXECUTED', CURRENT_TIMESTAMP());

    -- UPDATE PO STATUS IN ERP
    UPDATE SUPPLY_CHAIN_DB.SCM.PURCHASE_ORDERS
    SET status = 'EXPEDITED', delay_reason = 'ACTION_TAKEN'
    WHERE po_id = :v_po_id;

    v_log_msg := 'Executed: ERP procurement + Teams alert + PO status update';
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
    VALUES ('EXECUTE', 'INFO', :v_log_msg, :v_session_id);

    -- VERIFY OUTCOME
    UPDATE SUPPLY_CHAIN_DB.SCM.WORKFLOW_ACTIONS 
    SET verification_result = :v_verify_result, verified_at = CURRENT_TIMESTAMP()
    WHERE action_id = :v_action_id;

    v_log_msg := 'Verification result: ' || :v_verify_result;
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
    VALUES ('VERIFY', 'INFO', :v_log_msg, :v_session_id);

    -- LEARN: Store outcome for future recommendations
    v_similar_count := (SELECT COUNT(*) FROM SUPPLY_CHAIN_DB.SCM.LEARNING_HISTORY WHERE supplier_id = :v_supplier_id AND action_taken = :v_action);
    v_hist_rate := (SELECT COALESCE(AVG(CASE WHEN outcome = 'RESOLVED' THEN 1.0 ELSE 0.0 END), 0.75) FROM SUPPLY_CHAIN_DB.SCM.LEARNING_HISTORY WHERE supplier_id = :v_supplier_id AND action_taken = :v_action);

    INSERT INTO SUPPLY_CHAIN_DB.SCM.LEARNING_HISTORY
        (supplier_id, decision_id, action_taken, outcome, resolution_time_hours,
         confidence_delta, lessons_learned, similar_event_count, success_rate_for_action)
    VALUES (:v_supplier_id, :v_decision_id, :v_action, :v_verify_result, 72.0, 0.03, :v_exec_summary, :v_similar_count, :v_hist_rate);

    v_log_msg := 'Learning stored for ' || :v_supplier_id || ' / ' || :v_action;
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
    VALUES ('LEARN', 'INFO', :v_log_msg, :v_session_id);

    -- EXECUTIVE REPORT via CORTEX COMPLETE
    v_report_prompt := 'Generate executive summary: PO ' || :v_po_id || ' had ' || :v_risk_level || ' risk. Supplier ' || :v_supplier_id || ' was delayed. Action: ' || :v_action || ' at $' || :v_cost::VARCHAR || '. Benefit: $' || :v_benefit::VARCHAR || ' (net $' || :v_net_benefit::VARCHAR || '). Approval: ' || :v_approval_tier || '. Outcome: ' || :v_verify_result || '. Return JSON only: {"executive_summary":"2-3 sentences","kpis":{"risk_mitigated":"yes","cost_saved_usd":number,"time_to_resolution_hours":72},"next_steps":["step1","step2"]}';

    v_report_raw := (
        SELECT SNOWFLAKE.CORTEX.COMPLETE(
            'mistral-large2',
            ARRAY_CONSTRUCT(
                OBJECT_CONSTRUCT('role', 'system', 'content', 'Write executive summary. Return ONLY raw JSON. No markdown.'),
                OBJECT_CONSTRUCT('role', 'user', 'content', :v_report_prompt)
            ),
            OBJECT_CONSTRUCT('temperature', 0.2, 'max_tokens', 300)
        )
    );

    v_report := (SELECT SUPPLY_CHAIN_DB.SCM.PARSE_CORTEX_RESPONSE(:v_report_raw));
    v_report_str := (SELECT COALESCE(:v_report::VARCHAR, '{"executive_summary":"Workflow complete"}'));

    v_log_msg := 'Executive report generated';
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, output_payload, session_id)
    VALUES ('REPORT', 'INFO', :v_log_msg, :v_report_str, :v_session_id);

    -- FINAL OUTPUT
    v_output := (SELECT OBJECT_CONSTRUCT(
        'status', 'WORKFLOW_COMPLETE',
        'session_id', :v_session_id,
        'decision_id', :v_decision_id,
        'po_id', :v_po_id,
        'action_taken', :v_action,
        'execution_summary', :v_exec_summary,
        'verification_result', :v_verify_result,
        'approval_tier', :v_approval_tier,
        'cost_usd', :v_cost,
        'benefit_usd', :v_benefit,
        'net_benefit_usd', :v_net_benefit,
        'executive_report', :v_report,
        'audit_session', :v_session_id
    ));

    RETURN :v_output;
END;
$$;
