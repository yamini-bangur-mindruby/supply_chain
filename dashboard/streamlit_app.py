# Supply Chain Autonomous Agent - Streamlit Dashboard for Hackathon Demo
# Co-authored with CoCo

import os
import streamlit as st
import pandas as pd
import json
from datetime import datetime
from typing import Any

st.set_page_config(
    page_title="Supply Chain AI Agent",
    page_icon="🏭",
    layout="wide",
    initial_sidebar_state="expanded"
)

conn = st.connection("snowflake", ttl=os.getenv("SNOWFLAKE_CONNECTION_TTL"))


# --- HELPER FUNCTIONS (typed) ---
@st.cache_data(ttl=30)
def get_active_risks() -> pd.DataFrame:
    return conn.query("""
        SELECT * FROM SUPPLY_CHAIN_DB.SCM.V_ACTIVE_RISKS 
        ORDER BY days_overdue DESC
    """)


@st.cache_data(ttl=30)
def get_audit_logs() -> pd.DataFrame:
    return conn.query("""
        SELECT agent_step, severity, message, output_payload, 
               execution_time_ms, session_id, created_at
        FROM SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS 
        ORDER BY created_at DESC
        LIMIT 50
    """)


@st.cache_data(ttl=30)
def get_decisions() -> pd.DataFrame:
    return conn.query("""
        SELECT decision_id, po_id, supplier_id, risk_level, confidence,
               root_cause, action_chosen, action_rationale,
               financial_impact_usd, cost_of_action_usd, net_benefit_usd,
               approval_tier, approval_status, created_at
        FROM SUPPLY_CHAIN_DB.SCM.AI_DECISIONS
        ORDER BY created_at DESC
        LIMIT 20
    """)


@st.cache_data(ttl=30)
def get_workflow_actions() -> pd.DataFrame:
    return conn.query("""
        SELECT action_type, action_payload, target_system, 
               status, verification_result, executed_at
        FROM SUPPLY_CHAIN_DB.SCM.WORKFLOW_ACTIONS
        ORDER BY executed_at DESC
        LIMIT 20
    """)


@st.cache_data(ttl=30)
def get_suppliers() -> pd.DataFrame:
    return conn.query("""
        SELECT supplier_id, name, location, risk_score, 
               on_time_delivery_rate, avg_lead_time_days, status
        FROM SUPPLY_CHAIN_DB.SCM.SUPPLIERS
        ORDER BY risk_score ASC
    """)


@st.cache_data(ttl=30)
def get_inventory() -> pd.DataFrame:
    return conn.query("""
        SELECT sku_id, description, current_stock, reorder_point,
               days_of_stock, status, supplier_id
        FROM SUPPLY_CHAIN_DB.SCM.INVENTORY
        ORDER BY days_of_stock ASC
    """)


@st.cache_data(ttl=30)
def get_learning() -> pd.DataFrame:
    return conn.query("""
        SELECT supplier_id, action_taken, outcome, 
               resolution_time_hours, success_rate_for_action, 
               lessons_learned, created_at
        FROM SUPPLY_CHAIN_DB.SCM.LEARNING_HISTORY
        ORDER BY created_at DESC
        LIMIT 20
    """)


def run_workflow() -> None:
    session = conn.session()
    session.sql("UPDATE SUPPLY_CHAIN_DB.SCM.PURCHASE_ORDERS SET status='CRITICAL', delay_reason='DELAYED_SUPPLIER' WHERE po_id='PO-2025-0901'").collect()
    session.sql("TRUNCATE TABLE SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS").collect()
    session.sql("CALL SUPPLY_CHAIN_DB.SCM.SP_RUN_SUPPLY_CHAIN_WORKFLOW()").collect()


def reset_demo() -> None:
    session = conn.session()
    session.sql("UPDATE SUPPLY_CHAIN_DB.SCM.PURCHASE_ORDERS SET status='CRITICAL', delay_reason='DELAYED_SUPPLIER' WHERE po_id='PO-2025-0901'").collect()
    session.sql("UPDATE SUPPLY_CHAIN_DB.SCM.PURCHASE_ORDERS SET status='DELAYED', delay_reason='CUSTOMS_HOLD' WHERE po_id='PO-2025-0904'").collect()
    session.sql("UPDATE SUPPLY_CHAIN_DB.SCM.INVENTORY SET status='CRITICAL', days_of_stock=3.0, current_stock=120 WHERE sku_id='SKU-CHIP-01'").collect()
    session.sql("TRUNCATE TABLE SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS").collect()
    session.sql("TRUNCATE TABLE SUPPLY_CHAIN_DB.SCM.WORKFLOW_ACTIONS").collect()
    session.sql("DELETE FROM SUPPLY_CHAIN_DB.SCM.AI_DECISIONS").collect()


def run_scenario_no_risks() -> None:
    session = conn.session()
    session.sql("UPDATE SUPPLY_CHAIN_DB.SCM.PURCHASE_ORDERS SET status='DELIVERED' WHERE status IN ('CRITICAL','DELAYED')").collect()
    session.sql("TRUNCATE TABLE SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS").collect()
    session.sql("CALL SUPPLY_CHAIN_DB.SCM.SP_RUN_SUPPLY_CHAIN_WORKFLOW()").collect()


def run_scenario_low_risk() -> None:
    session = conn.session()
    session.sql("UPDATE SUPPLY_CHAIN_DB.SCM.PURCHASE_ORDERS SET status='DELIVERED' WHERE po_id='PO-2025-0901'").collect()
    session.sql("UPDATE SUPPLY_CHAIN_DB.SCM.PURCHASE_ORDERS SET status='DELAYED', delay_days=2 WHERE po_id='PO-2025-0904'").collect()
    session.sql("UPDATE SUPPLY_CHAIN_DB.SCM.INVENTORY SET status='LOW', days_of_stock=12.7 WHERE sku_id='SKU-PLAS-01'").collect()
    session.sql("TRUNCATE TABLE SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS").collect()
    session.sql("CALL SUPPLY_CHAIN_DB.SCM.SP_RUN_SUPPLY_CHAIN_WORKFLOW()").collect()


def run_test_suite() -> list[Any]:
    session = conn.session()
    return session.sql("CALL SUPPLY_CHAIN_DB.SCM.SP_TEST_SUITE()").collect()


def clear_all_caches() -> None:
    get_active_risks.clear()
    get_audit_logs.clear()
    get_decisions.clear()
    get_workflow_actions.clear()
    get_suppliers.clear()
    get_inventory.clear()
    get_learning.clear()


# --- SIDEBAR ---
with st.sidebar:
    st.title("Supply Chain AI Agent")
    st.caption("Autonomous Operations Manager")
    st.divider()

    # --- SCENARIO SELECTOR ---
    st.subheader("Demo Scenarios")
    scenario = st.selectbox(
        "Choose a scenario to run:",
        [
            "Select a scenario...",
            "1. Critical Risk (Full Demo)",
            "2. No Risks (All Clear)",
            "3. Low Risk (Minor Delay)",
            "4. Run Test Suite (7 Tests)",
        ],
        key="scenario_select"
    )

    if st.button("Run Selected Scenario", type="primary", use_container_width=True):
        if scenario == "1. Critical Risk (Full Demo)":
            with st.spinner("Running critical risk scenario..."):
                run_workflow()
                clear_all_caches()
            st.success("Critical risk detected and resolved! Check your email.")
            st.rerun()
        elif scenario == "2. No Risks (All Clear)":
            with st.spinner("Running no-risks scenario..."):
                run_scenario_no_risks()
                clear_all_caches()
            st.success("No risks detected. Workflow exited early.")
            st.rerun()
        elif scenario == "3. Low Risk (Minor Delay)":
            with st.spinner("Running low-risk scenario..."):
                run_scenario_low_risk()
                clear_all_caches()
            st.success("Low/medium risk processed.")
            st.rerun()
        elif scenario == "4. Run Test Suite (7 Tests)":
            with st.spinner("Running automated tests..."):
                result = run_test_suite()
            st.success("Test suite complete! See results below.")
            st.json(json.loads(result[0][0]))
        else:
            st.warning("Please select a scenario first.")

    st.divider()

    # --- RESET & REFRESH ---
    st.subheader("Controls")

    col_a, col_b = st.columns(2)
    with col_a:
        if st.button("Reset Demo", use_container_width=True):
            with st.spinner("Resetting..."):
                reset_demo()
                clear_all_caches()
            st.success("Demo reset to initial state.")
            st.rerun()
    with col_b:
        if st.button("Refresh", use_container_width=True):
            clear_all_caches()
            st.rerun()

    st.divider()

    # --- SCENARIO DESCRIPTIONS ---
    with st.expander("Scenario Descriptions"):
        st.markdown("""
**1. Critical Risk (Full Demo)**  
SUP-001 delayed 19 days. Inventory CRITICAL (3 days stock). 
Triggers full workflow: detect → decide → execute → email.

**2. No Risks (All Clear)**  
All POs marked as delivered. Workflow detects no issues 
and exits early. Tests the NO_RISKS branch.

**3. Low Risk (Minor Delay)**  
Only a minor 2-day delay on SUP-004. Tests whether the 
AI classifies it as LOW risk and skips action.

**4. Run Test Suite**  
Runs 7 automated tests: validation, decision branches, 
row access policy, and error handling.
        """)

    st.divider()
    st.caption("Hackathon 2026")
    st.caption("Intelligent Workflow Automation")


# --- MAIN CONTENT ---
st.title("Autonomous Supply Chain Operations Agent")
st.caption("Real-time monitoring, AI-powered decisions, and automated execution")

# --- KPI ROW ---
risks_df = get_active_risks()
decisions_df = get_decisions()
inventory_df = get_inventory()
suppliers_df = get_suppliers()

col1, col2, col3, col4, col5 = st.columns(5)

with col1:
    st.metric("Active Risks", len(risks_df), delta=None)
with col2:
    critical_count = len(inventory_df[inventory_df["STATUS"] == "CRITICAL"]) if not inventory_df.empty else 0
    st.metric("Critical Items", critical_count, delta=None, delta_color="inverse")
with col3:
    total_decisions = len(decisions_df)
    st.metric("AI Decisions", total_decisions)
with col4:
    if not decisions_df.empty:
        total_saved = decisions_df["NET_BENEFIT_USD"].sum()
        st.metric("Net Benefit", f"${total_saved:,.0f}")
    else:
        st.metric("Net Benefit", "$0")
with col5:
    avg_risk = suppliers_df["RISK_SCORE"].mean() if not suppliers_df.empty else 0
    st.metric("Avg Supplier Score", f"{avg_risk:.2f}/1.0")

st.divider()

# --- TABS ---
tab1, tab2, tab3, tab4, tab5 = st.tabs([
    "Risk Monitor", "AI Decisions", "Execution Log", "Suppliers & Inventory", "Learning History"
])

# --- TAB 1: RISK MONITOR ---
with tab1:
    st.subheader("Active Supply Chain Risks")

    if risks_df.empty:
        st.info("No active risks detected. All supply chain operations are normal.")
    else:
        for _, risk in risks_df.iterrows():
            severity_color = "red" if risk["INVENTORY_STATUS"] == "CRITICAL" else "orange"
            with st.container(border=True):
                rc1, rc2, rc3 = st.columns([2, 1, 1])
                with rc1:
                    st.markdown(f"**{risk['PO_ID']}** - {risk['SUPPLIER_NAME']}")
                    st.caption(f"{risk['ITEM_DESCRIPTION']} | {risk['SUPPLIER_LOCATION']}")
                with rc2:
                    st.metric("Days Overdue", risk["DAYS_OVERDUE"])
                with rc3:
                    st.metric("Stock Left", f"{risk['DAYS_OF_STOCK']:.0f} days",
                              delta=f"-{risk['DAYS_OVERDUE']} days", delta_color="inverse")

                st.progress(max(0, min(1.0, 1.0 - (risk["DAYS_OF_STOCK"] / 30.0))))
                st.caption(f"Status: **:{severity_color}[{risk['INVENTORY_STATUS']}]** | "
                          f"Supplier Risk: {risk['SUPPLIER_RISK_SCORE']:.2f}/1.0 | "
                          f"Reason: {risk['DELAY_REASON']}")

# --- TAB 2: AI DECISIONS ---
with tab2:
    st.subheader("AI Decision Log")

    if decisions_df.empty:
        st.info("No AI decisions yet. Run the workflow to generate decisions.")
    else:
        for _, dec in decisions_df.iterrows():
            tier_emoji = {"AUTO": "🟢", "MANAGER": "🟡", "DIRECTOR": "🔴"}.get(dec["APPROVAL_TIER"], "⚪")
            status_emoji = {"APPROVED": "✅", "PENDING": "⏳", "REJECTED": "❌"}.get(dec["APPROVAL_STATUS"], "⚪")

            with st.expander(
                f"{tier_emoji} {dec['PO_ID']} | {dec['ACTION_CHOSEN']} | "
                f"Confidence: {dec['CONFIDENCE']:.0%} | {status_emoji} {dec['APPROVAL_STATUS']}"
            ):
                dc1, dc2, dc3 = st.columns(3)
                with dc1:
                    st.metric("Financial Impact", f"${dec['FINANCIAL_IMPACT_USD']:,.0f}")
                with dc2:
                    st.metric("Action Cost", f"${dec['COST_OF_ACTION_USD']:,.0f}")
                with dc3:
                    st.metric("Net Benefit", f"${dec['NET_BENEFIT_USD']:,.0f}")

                st.markdown(f"**Root Cause:** {dec['ROOT_CAUSE']}")
                st.markdown(f"**Rationale:** {dec['ACTION_RATIONALE']}")
                st.markdown(f"**Approval Tier:** {dec['APPROVAL_TIER']} (confidence threshold)")
                st.caption(f"Decision ID: {dec['DECISION_ID']} | Created: {dec['CREATED_AT']}")

# --- TAB 3: EXECUTION LOG ---
with tab3:
    st.subheader("Workflow Execution Timeline")

    audit_df = get_audit_logs()
    actions_df = get_workflow_actions()

    if audit_df.empty:
        st.info("No audit logs yet. Run the workflow to see the execution timeline.")
    else:
        # Timeline view
        st.markdown("#### Agent Execution Steps")
        step_colors = {
            "ORCHESTRATOR": "blue", "MONITOR": "green", "INVESTIGATE": "violet",
            "RCA": "orange", "DECISION": "red", "GOVERNANCE": "gray",
            "EXECUTE": "green", "VERIFY": "blue", "LEARN": "violet", "REPORT": "gray"
        }

        for _, log in audit_df.iterrows():
            color = step_colors.get(log["AGENT_STEP"], "gray")
            st.markdown(
                f":{color}[**{log['AGENT_STEP']}**] &nbsp; {log['MESSAGE']}  \n"
                f"<sub>{log['CREATED_AT']}</sub>",
                unsafe_allow_html=True
            )

    if not actions_df.empty:
        st.markdown("#### Workflow Actions Executed")
        st.dataframe(actions_df, use_container_width=True, hide_index=True)

# --- TAB 4: SUPPLIERS & INVENTORY ---
with tab4:
    sc1, sc2 = st.columns(2)

    with sc1:
        st.subheader("Supplier Risk Scores")
        if not suppliers_df.empty:
            chart_data = suppliers_df[["NAME", "RISK_SCORE", "ON_TIME_DELIVERY_RATE"]].copy()
            chart_data = chart_data.rename(columns={
                "NAME": "Supplier", "RISK_SCORE": "Risk Score", "ON_TIME_DELIVERY_RATE": "On-Time Rate"
            })
            st.bar_chart(chart_data, x="Supplier", y=["Risk Score", "On-Time Rate"])
            st.dataframe(suppliers_df, use_container_width=True, hide_index=True)

    with sc2:
        st.subheader("Inventory Status")
        if not inventory_df.empty:
            status_counts = inventory_df["STATUS"].value_counts()
            st.bar_chart(status_counts)
            st.dataframe(inventory_df, use_container_width=True, hide_index=True)

# --- TAB 5: LEARNING HISTORY ---
with tab5:
    st.subheader("Continuous Learning - Outcome History")

    learning_df = get_learning()

    if learning_df.empty:
        st.info("No learning history yet.")
    else:
        lc1, lc2 = st.columns(2)
        with lc1:
            st.markdown("#### Action Success Rates")
            success_by_action = learning_df.groupby("ACTION_TAKEN")["SUCCESS_RATE_FOR_ACTION"].mean()
            st.bar_chart(success_by_action)

        with lc2:
            st.markdown("#### Resolution Times (hours)")
            time_by_action = learning_df.groupby("ACTION_TAKEN")["RESOLUTION_TIME_HOURS"].mean()
            st.bar_chart(time_by_action)

        st.markdown("#### Lessons Learned")
        for _, lesson in learning_df.iterrows():
            outcome_emoji = {"RESOLVED": "✅", "PARTIAL": "⚠️", "FAILED": "❌"}.get(lesson["OUTCOME"], "⚪")
            st.markdown(
                f"{outcome_emoji} **{lesson['ACTION_TAKEN']}** → {lesson['OUTCOME']} "
                f"({lesson['RESOLUTION_TIME_HOURS']:.0f}h) | {lesson['LESSONS_LEARNED']}"
            )
