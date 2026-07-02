-- Skill 1: Supply Chain Monitor - Detects anomalies, searches past incidents, analyzes root cause
-- Co-authored with CoCo

-- ============================================================
-- SP_SUPPLY_CHAIN_MONITOR
-- Responsibility: Monitoring + Risk Detection + Investigation + Root Cause Analysis
-- Uses: SQL queries, Cortex Search (similar incidents), Cortex COMPLETE (root cause reasoning)
-- Output: Structured risk assessment with confidence scoring
-- ============================================================

CREATE OR REPLACE PROCEDURE SUPPLY_CHAIN_DB.SCM.SP_SUPPLY_CHAIN_MONITOR()
RETURNS VARIANT
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
DECLARE
    v_session_id VARCHAR DEFAULT UUID_STRING();
    v_risk_count INT DEFAULT 0;
    v_po_id VARCHAR;
    v_supplier_name VARCHAR;
    v_supplier_location VARCHAR;
    v_item VARCHAR;
    v_quantity INT;
    v_days_overdue INT;
    v_stock INT;
    v_reorder INT;
    v_days_stock FLOAT;
    v_inv_status VARCHAR;
    v_risk_score FLOAT;
    v_delay_reason VARCHAR;
    v_search_query VARCHAR;
    v_search_results VARIANT;
    v_past_incidents VARCHAR;
    v_rca_raw VARIANT;
    v_parsed VARIANT;
    v_output VARIANT;
    v_prompt VARCHAR;
    v_log_msg VARCHAR;
    v_search_count INT DEFAULT 0;
    v_rca_summary VARCHAR;
    v_risk_level VARCHAR DEFAULT 'HIGH';
    v_parsed_str VARCHAR;
BEGIN
    -- STEP 1: COUNT ACTIVE RISKS
    SELECT COUNT(*) INTO :v_risk_count FROM SUPPLY_CHAIN_DB.SCM.V_ACTIVE_RISKS;
    
    IF (v_risk_count = 0) THEN
        INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
        VALUES ('MONITOR', 'INFO', 'No active risks detected.', :v_session_id);
        RETURN OBJECT_CONSTRUCT('status', 'NO_RISKS', 'message', 'All supply chain operations normal', 'session_id', :v_session_id);
    END IF;

    -- STEP 2: GET TOP RISK
    SELECT po_id, supplier_name, supplier_location, item_description,
           quantity, days_overdue, current_stock, reorder_point,
           days_of_stock, inventory_status, supplier_risk_score, delay_reason
    INTO :v_po_id, :v_supplier_name, :v_supplier_location, :v_item,
         :v_quantity, :v_days_overdue, :v_stock, :v_reorder,
         :v_days_stock, :v_inv_status, :v_risk_score, :v_delay_reason
    FROM SUPPLY_CHAIN_DB.SCM.V_ACTIVE_RISKS
    ORDER BY days_overdue DESC
    LIMIT 1;

    v_log_msg := 'Risk detected: ' || :v_po_id || ' - ' || :v_supplier_name || ' delayed ' || :v_days_overdue::VARCHAR || ' days';
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, session_id)
    VALUES ('MONITOR', 'HIGH', :v_log_msg, :v_session_id);

    -- STEP 3: CORTEX SEARCH - Find similar past incidents
    v_search_query := (SELECT OBJECT_CONSTRUCT(
        'query', :v_supplier_name || ' delivery delay ' || COALESCE(:v_delay_reason, ''),
        'columns', ARRAY_CONSTRUCT('supplier_id','event_type','severity','root_cause','resolution','outcome','incident_summary'),
        'limit', 3
    )::VARCHAR);

    v_search_results := (SELECT PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW('SUPPLY_CHAIN_DB.SCM.INCIDENT_SEARCH_SERVICE', :v_search_query)));
    v_past_incidents := (SELECT COALESCE(:v_search_results:results[0]:incident_summary::VARCHAR, 'No similar incidents found'));
    v_search_count := (SELECT ARRAY_SIZE(:v_search_results:results));

    v_log_msg := 'Cortex Search found ' || :v_search_count::VARCHAR || ' similar incidents';
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, output_payload, session_id)
    VALUES ('INVESTIGATE', 'INFO', :v_log_msg, :v_past_incidents, :v_session_id);

    -- STEP 4: CORTEX COMPLETE - Root Cause Analysis
    v_prompt := 'CURRENT SITUATION: Supplier: ' || :v_supplier_name || ' (' || :v_supplier_location || '). Item: ' || :v_item || ' (' || :v_quantity::VARCHAR || ' units). Delay: ' || :v_days_overdue::VARCHAR || ' days overdue. Inventory: ' || :v_inv_status || ' - ' || :v_stock::VARCHAR || ' units left (' || :v_days_stock::VARCHAR || ' days stock). Reorder point: ' || :v_reorder::VARCHAR || '. Supplier score: ' || :v_risk_score::VARCHAR || '/1.0. Reason: ' || COALESCE(:v_delay_reason, 'UNKNOWN') || '. PAST INCIDENTS: ' || :v_past_incidents || '. Return ONLY raw JSON (no markdown): {"risk_level":"LOW|MEDIUM|HIGH|CRITICAL","confidence":0.0-1.0,"root_cause":"cause","contributing_factors":["f1","f2"],"financial_impact_usd":number,"days_until_stockout":number,"recommended_actions":["a1","a2"],"data_sources_used":["s1","s2"]}';

    v_rca_raw := (
        SELECT SNOWFLAKE.CORTEX.COMPLETE(
            'mistral-large2',
            ARRAY_CONSTRUCT(
                OBJECT_CONSTRUCT('role', 'system', 'content', 'You are a supply chain risk analyst. Return ONLY raw JSON. No markdown. No code blocks.'),
                OBJECT_CONSTRUCT('role', 'user', 'content', :v_prompt)
            ),
            OBJECT_CONSTRUCT('temperature', 0.1, 'max_tokens', 500)
        )
    );

    v_parsed := (SELECT SUPPLY_CHAIN_DB.SCM.PARSE_CORTEX_RESPONSE(:v_rca_raw));
    v_risk_level := (SELECT COALESCE(:v_parsed:risk_level::VARCHAR, 'HIGH'));
    v_rca_summary := (SELECT COALESCE(:v_parsed:root_cause::VARCHAR, 'Analysis complete'));
    v_parsed_str := (SELECT :v_parsed::VARCHAR);
    
    v_log_msg := 'Root cause: ' || :v_rca_summary;
    INSERT INTO SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS (agent_step, severity, message, output_payload, session_id)
    VALUES ('RCA', :v_risk_level, :v_log_msg, :v_parsed_str, :v_session_id);

    -- STEP 5: RETURN OUTPUT
    v_output := (SELECT OBJECT_CONSTRUCT(
        'status', 'RISK_DETECTED',
        'session_id', :v_session_id,
        'po_id', :v_po_id,
        'supplier', :v_supplier_name,
        'location', :v_supplier_location,
        'item', :v_item,
        'quantity', :v_quantity,
        'days_overdue', :v_days_overdue,
        'days_of_stock', :v_days_stock,
        'inventory_status', :v_inv_status,
        'supplier_risk_score', :v_risk_score,
        'analysis', :v_parsed,
        'similar_incidents_found', :v_search_count,
        'total_active_risks', :v_risk_count
    ));

    RETURN :v_output;
END;
$$;
