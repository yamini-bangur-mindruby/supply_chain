-- Skill 2: Supply Chain Decision + Governance - Evaluates options, applies confidence-tiered approval
-- Co-authored with CoCo

-- ============================================================
-- SP_SUPPLY_CHAIN_DECIDE
-- Responsibility: Decision Evaluation + Governance Routing
-- Uses: Cortex COMPLETE (cost/benefit analysis), Learning History (success rates)
-- Decision Branches:
--   confidence >= 0.95 → AUTO execute
--   confidence >= 0.80 → MANAGER approval
--   confidence <  0.80 → DIRECTOR escalation
-- ============================================================

CREATE OR REPLACE PROCEDURE SUPPLY_CHAIN_DB.SCM.SP_SUPPLY_CHAIN_DECIDE(p_monitor_output VARIANT)
RETURNS VARIANT
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
DECLARE
    v_session_id VARCHAR;
    v_po_id VARCHAR;
    v_supplier VARCHAR;
    v_supplier_id VARCHAR;
    v_days_overdue INT;
    v_days_stock FLOAT;
    v_risk_level VARCHAR;
    v_confidence FLOAT;
    v_root_cause VARCHAR;
    v_financial_impact FLOAT;
    v_prompt VARCHAR;
    v_decision_raw VARIANT;
    v_decision VARIANT;
    v_action VARCHAR;
    v_action_cost FLOAT;
    v_action_benefit FLOAT;
    v_net_benefit FLOAT;
    v_rationale VARCHAR;
    v_approval_tier VARCHAR;
    v_approval_status VARCHAR;
    v_decision_id VARCHAR DEFAULT UUID_STRING();
    v_log_msg VARCHAR;
    v_output VARIANT;
    v_hist_success_rate FLOAT DEFAULT 0.75;
    v_alt_supplier_rate FLOAT DEFAULT 0.94;
    v_alternatives_str VARCHAR;
    v_decision_str VARCHAR;
BEGIN
    -- EXTRACT INPUT
    v_session_id := (SELECT :p_monitor_output:session_id::VARCHAR);
    v_po_id := (SELECT :p_monitor_output:po_id::VARCHAR);
    v_supplier := (SELECT :p_monitor_output:supplier::VARCHAR);
    v_days_overdue := (SELECT :p_monitor_output:days_overdue::INT);
    v_days_stock := (SELECT :p_monitor_output:days_of_stock::FLOAT);
    v_risk_level := (SELECT COALESCE(:p_monitor_output:analysis:risk_level::VARCHAR, 'HIGH'));
    v_confidence := (SELECT COALESCE(:p_monitor_output:analysis:confidence::FLOAT, 0.85));
    v_root_cause := (SELECT COALESCE(:p_monitor_output:analysis:root_cause::VARCHAR, 'Unknown'));
    v_financial_impact := (SELECT COALESCE(:p_monitor_output:analysis:financial_impact_usd::FLOAT, 100000));

    -- DECISION BRANCH: LOW risk = no action
    IF (v_risk_level = 'LOW') THEN
        v_log_msg := 'Risk level LOW - no action required for ' || :v_po_id;
        INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
        VALUES ('DECISION', 'INFO', :v_log_msg, :v_session_id);
        RETURN OBJECT_CONSTRUCT('status', 'NO_ACTION', 'reason', 'Risk level is LOW', 'session_id', :v_session_id);
    END IF;

    -- Get supplier_id
    v_supplier_id := (SELECT supplier_id FROM SUPPLY_CHAIN_DB.SCM.PURCHASE_ORDERS WHERE po_id = :v_po_id);

    -- Historical success rate from learning
    v_hist_success_rate := (
        SELECT COALESCE(AVG(success_rate_for_action), 0.75)
        FROM SUPPLY_CHAIN_DB.SCM.LEARNING_HISTORY
        WHERE supplier_id = :v_supplier_id AND action_taken = 'expedite_shipment'
    );
    
    v_alt_supplier_rate := (
        SELECT COALESCE(on_time_delivery_rate, 0.90)
        FROM SUPPLY_CHAIN_DB.SCM.SUPPLIERS WHERE supplier_id = 'SUP-002'
    );

    -- CORTEX COMPLETE: Evaluate options
    v_prompt := 'DECISION: PO ' || :v_po_id || '. Supplier: ' || :v_supplier || '. Risk: ' || :v_risk_level || ' (confidence ' || :v_confidence::VARCHAR || '). Root cause: ' || :v_root_cause || '. Impact: $' || :v_financial_impact::VARCHAR || '. Stockout in ' || :v_days_stock::VARCHAR || ' days. OPTIONS: 1) expedite_shipment: cost=$20000, success_rate=' || :v_hist_success_rate::VARCHAR || ', prevents full loss 2) alternate_supplier: cost=$15000, on_time_rate=' || :v_alt_supplier_rate::VARCHAR || ', 10-day lead 3) split_order: cost=$12000, partial from each 4) delay_and_absorb: $0 cost, accept loss. Return ONLY raw JSON: {"recommended_action":"name","confidence":0.0-1.0,"cost_usd":number,"benefit_usd":number,"net_benefit_usd":number,"rationale":"why","alternatives":[{"action":"name","reason_rejected":"why"}]}';

    v_decision_raw := (
        SELECT SNOWFLAKE.CORTEX.COMPLETE(
            'mistral-large2',
            ARRAY_CONSTRUCT(
                OBJECT_CONSTRUCT('role', 'system', 'content', 'You are a procurement decision engine. Evaluate cost-benefit of options. Return ONLY raw JSON. No markdown.'),
                OBJECT_CONSTRUCT('role', 'user', 'content', :v_prompt)
            ),
            OBJECT_CONSTRUCT('temperature', 0.1, 'max_tokens', 500)
        )
    );

    v_decision := (SELECT SUPPLY_CHAIN_DB.SCM.PARSE_CORTEX_RESPONSE(:v_decision_raw));
    v_action := (SELECT COALESCE(:v_decision:recommended_action::VARCHAR, 'expedite_shipment'));
    v_confidence := (SELECT COALESCE(:v_decision:confidence::FLOAT, :v_confidence));
    v_action_cost := (SELECT COALESCE(:v_decision:cost_usd::FLOAT, 20000));
    v_action_benefit := (SELECT COALESCE(:v_decision:benefit_usd::FLOAT, :v_financial_impact));
    v_net_benefit := (SELECT COALESCE(:v_decision:net_benefit_usd::FLOAT, :v_action_benefit - :v_action_cost));
    v_rationale := (SELECT COALESCE(:v_decision:rationale::VARCHAR, 'Best cost-benefit ratio'));
    v_alternatives_str := (SELECT COALESCE(:v_decision:alternatives::VARCHAR, '[]'));
    v_decision_str := (SELECT :v_decision::VARCHAR);

    -- GOVERNANCE: Route by confidence threshold
    IF (v_confidence >= 0.95) THEN
        v_approval_tier := 'AUTO';
        v_approval_status := 'APPROVED';
    ELSEIF (v_confidence >= 0.80) THEN
        v_approval_tier := 'MANAGER';
        v_approval_status := 'PENDING';
    ELSE
        v_approval_tier := 'DIRECTOR';
        v_approval_status := 'PENDING';
    END IF;

    -- STORE DECISION
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AI_DECISIONS 
        (decision_id, po_id, supplier_id, risk_level, confidence, root_cause,
         alternatives_considered, action_chosen, action_rationale,
         financial_impact_usd, cost_of_action_usd, net_benefit_usd,
         approval_tier, approval_status, data_sources_used)
    VALUES (
        :v_decision_id, :v_po_id, :v_supplier_id, :v_risk_level, :v_confidence, :v_root_cause,
        :v_alternatives_str, :v_action, :v_rationale,
        :v_financial_impact, :v_action_cost, :v_net_benefit,
        :v_approval_tier, :v_approval_status,
        'Cortex Search, Cortex COMPLETE, Learning History, Supplier Metrics'
    );

    -- LOG
    v_log_msg := 'Decision: ' || :v_action || ' | Confidence: ' || :v_confidence::VARCHAR || ' | Tier: ' || :v_approval_tier;
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, output_payload, session_id)
    VALUES ('DECISION', :v_risk_level, :v_log_msg, :v_decision_str, :v_session_id);

    v_log_msg := 'Governance: ' || :v_approval_tier || ' approval required (confidence=' || :v_confidence::VARCHAR || ')';
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
    VALUES ('GOVERNANCE', 'INFO', :v_log_msg, :v_session_id);

    -- OUTPUT
    v_output := (SELECT OBJECT_CONSTRUCT(
        'status', IFF(:v_approval_tier = 'AUTO', 'AUTO_APPROVED', 'PENDING_APPROVAL'),
        'session_id', :v_session_id,
        'decision_id', :v_decision_id,
        'po_id', :v_po_id,
        'recommended_action', :v_action,
        'confidence', :v_confidence,
        'cost_usd', :v_action_cost,
        'benefit_usd', :v_action_benefit,
        'net_benefit_usd', :v_net_benefit,
        'rationale', :v_rationale,
        'approval_tier', :v_approval_tier,
        'approval_status', :v_approval_status,
        'risk_level', :v_risk_level
    ));

    RETURN :v_output;
END;
$$;
