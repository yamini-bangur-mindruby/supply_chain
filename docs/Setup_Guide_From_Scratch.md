# Complete Setup Guide — Autonomous Supply Chain Operations Agent

## Execute Steps from Scratch (New Account Setup)

This guide walks through every step needed to set up the entire project from zero in a fresh Snowflake account.

---

## Prerequisites

- Snowflake account with **ACCOUNTADMIN** role (or equivalent privileges)
- Cortex AI features enabled (Cortex COMPLETE, Cortex Search)
- A verified email address on your Snowflake user (for email notifications)

---

## Step 1: Create Database, Schema, and Warehouse

```sql
CREATE DATABASE IF NOT EXISTS SUPPLY_CHAIN_DB;
CREATE SCHEMA IF NOT EXISTS SUPPLY_CHAIN_DB.SCM;

CREATE WAREHOUSE IF NOT EXISTS SUPPLY_CHAIN_WH
    WAREHOUSE_SIZE = 'XSMALL'
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE
    COMMENT = 'Warehouse for Supply Chain Autonomous Agent (Hackathon 2026)';
```

---

## Step 2: Create 8 Core Tables + View

Run the file: `setup/snowflake_schema.sql`

This creates:
- SUPPLIERS (5 columns: supplier_id, name, location, risk_score, etc.)
- INVENTORY (11 columns: sku_id, current_stock, days_of_stock, etc.)
- PURCHASE_ORDERS (13 columns: po_id, supplier_id, delay_days, status, etc.)
- SUPPLIER_EVENTS (9 columns: event_id, description, root_cause, etc.)
- AI_DECISIONS (17 columns: decision_id, confidence, action_chosen, approval_tier, etc.)
- WORKFLOW_ACTIONS (10 columns: action_id, action_type, target_system, etc.)
- LEARNING_HISTORY (11 columns: action_taken, outcome, success_rate, etc.)
- AUDIT_LOGS (9 columns: agent_step, severity, message, session_id, etc.)
- V_ACTIVE_RISKS (view joining POs + Suppliers + Inventory)

---

## Step 3: Seed Demo Data

Run the file: `setup/seed_data.sql`

This inserts:
- 5 suppliers (SUP-001 through SUP-005)
- 5 inventory items (1 CRITICAL, 1 LOW, 3 HEALTHY)
- 5 purchase orders (1 CRITICAL delay, 1 minor delay, 1 delivered, 2 open)
- 6 supplier events (historical incidents for Cortex Search)
- 4 learning history records (past resolutions with success rates)

---

## Step 4: Create Cortex Search Service + Helper UDF

Run the file: `setup/cortex_search_setup.sql`

This creates:
- `INCIDENT_SEARCH_SERVICE` — Cortex Search indexing supplier events + learning history
- `PARSE_CORTEX_RESPONSE(VARIANT)` — UDF to extract JSON from Cortex COMPLETE responses

**Wait 1-2 minutes** after creation for the search service to finish initial indexing.

---

## Step 5: Create the 3 Skills + Orchestrator

Run these files in order:

1. `skills/skill1_monitor.sql` — Creates `SP_SUPPLY_CHAIN_MONITOR()`
2. `skills/skill2_decide.sql` — Creates `SP_SUPPLY_CHAIN_DECIDE(VARIANT)`
3. `skills/skill3_execute.sql` — Creates `SP_SUPPLY_CHAIN_EXECUTE(VARIANT)`
4. `skills/orchestrator.sql` — Creates `SP_RUN_SUPPLY_CHAIN_WORKFLOW()`

---

## Step 6: Create Security, Testing, and Email Notifications

Run the file: `setup/security_testing_notifications.sql`

This creates:
- **3 RBAC roles**: SC_MONITOR_ROLE, SC_WRITER_ROLE, SC_EXECUTOR_ROLE
- **Role hierarchy** with least-privilege grants
- **AGENT_SCOPE_MAP** table (role-to-supplier mapping)
- **SUPPLIER_SCOPE_POLICY** row access policy on PURCHASE_ORDERS
- **VALIDATE_MONITOR_OUTPUT** function (input validation)
- **SP_CORTEX_COMPLETE_WITH_RETRY** procedure (retry with backoff)
- **SUPPLY_CHAIN_EMAIL_INT** notification integration
- **SP_SEND_WORKFLOW_NOTIFICATION** procedure (real email)
- **SP_TEST_SUITE** procedure (7 automated tests)

**Important:** Update the email address in this file to match YOUR account's verified email:
```sql
-- Find your email:
DESC USER <YOUR_USERNAME>;
-- Look for the EMAIL property

-- Then update ALLOWED_RECIPIENTS in the notification integration
-- and the recipient in SP_SEND_WORKFLOW_NOTIFICATION
```

---

## Step 7: Create Snowflake Task + Cortex Agent

Run the file: `setup/task_and_agent_setup.sql`

This creates:
- `SUPPLY_CHAIN_MONITOR_TASK` — Scheduled every 15 minutes (created SUSPENDED)
- `SUPPLY_CHAIN_AGENT` — Cortex Agent with Search + Analyst tools

---

## Step 8: Create Semantic View

The semantic view is deployed via the workspace cortex-project tooling:

```sql
-- If deploying manually, the semantic view YAML is at:
-- semantic/supply_chain_semantic_view.sv.yaml
-- Deploy using:
-- semantic_studio → semantic_view_deploy → FQN: SUPPLY_CHAIN_DB.SCM.SUPPLY_CHAIN_SEMANTIC_VIEW
```

Or run this SQL to create it directly (simplified version):
```sql
CREATE OR REPLACE SEMANTIC VIEW SUPPLY_CHAIN_DB.SCM.SUPPLY_CHAIN_SEMANTIC_VIEW
    FROM YAML $$
    -- (paste contents of semantic/supply_chain_semantic_view.sv.yaml)
    $$;
```

---

## Step 9: Deploy Streamlit Dashboard

The dashboard files are in the `dashboard/` folder:
- `dashboard/snowflake.yml` — App configuration
- `dashboard/pyproject.toml` — Dependencies
- `dashboard/.streamlit/config.toml` — Theme
- `dashboard/streamlit_app.py` — Main app (404 lines)

**To deploy:** Open the `dashboard/` folder in your Snowsight Workspace and click **Run**.

**Update warehouse** in `dashboard/snowflake.yml` if using a different warehouse name:
```yaml
query_warehouse: "YOUR_WAREHOUSE_NAME"
```

---

## Step 10: Verify Everything Works

```sql
-- 1. Run the full workflow (sends real email)
CALL SUPPLY_CHAIN_DB.SCM.SP_RUN_SUPPLY_CHAIN_WORKFLOW();

-- 2. Check audit trail
SELECT agent_step, severity, message, created_at
FROM SUPPLY_CHAIN_DB.SCM.AUDIT_LOGS ORDER BY created_at;

-- 3. Run test suite
CALL SUPPLY_CHAIN_DB.SCM.SP_TEST_SUITE();
-- Expected: 7/7 passed (100%)

-- 4. Test Cortex Agent
-- Ask: "What are the current supply chain risks?"

-- 5. Enable scheduled automation (optional)
ALTER TASK SUPPLY_CHAIN_DB.SCM.SUPPLY_CHAIN_MONITOR_TASK RESUME;
```

---

## Complete File Execution Order (Copy-Paste Checklist)

```
[ ] 1. setup/snowflake_schema.sql
[ ] 2. setup/seed_data.sql
[ ] 3. setup/cortex_search_setup.sql        (wait 1-2 min after)
[ ] 4. skills/skill1_monitor.sql
[ ] 5. skills/skill2_decide.sql
[ ] 6. skills/skill3_execute.sql
[ ] 7. skills/orchestrator.sql
[ ] 8. setup/security_testing_notifications.sql  (update email first!)
[ ] 9. setup/task_and_agent_setup.sql
[ ] 10. Deploy semantic view (via workspace or SQL)
[ ] 11. Open dashboard/ folder → click Run
[ ] 12. CALL SP_RUN_SUPPLY_CHAIN_WORKFLOW()  (verify end-to-end)
[ ] 13. CALL SP_TEST_SUITE()                 (verify 7/7 pass)
```

---

## Things to Customize for a New Account

| Item | Where to Change | What to Set |
|------|----------------|-------------|
| Email address | `setup/security_testing_notifications.sql` | Your verified Snowflake user email |
| Warehouse name | `setup/cortex_search_setup.sql`, `dashboard/snowflake.yml`, `setup/task_and_agent_setup.sql` | Your warehouse name |
| Cortex model | `skills/skill1_monitor.sql`, `skills/skill2_decide.sql`, `skills/skill3_execute.sql` | Change `mistral-large2` if needed |

---

## Troubleshooting

| Issue | Solution |
|-------|----------|
| `SEARCH_PREVIEW` returns empty | Wait 2-3 minutes after creating the Cortex Search service |
| Email notification fails | Verify email with `DESC USER <username>` — must be verified |
| Streamlit `NotSupportedError` | Use `conn.session().sql(...).collect()` for DML, not `conn.query()` |
| Row access policy blocks queries | Ensure you're using ACCOUNTADMIN or SC_EXECUTOR_ROLE |
| Cortex COMPLETE returns markdown | The `PARSE_CORTEX_RESPONSE` UDF strips code blocks automatically |
| Task not running | Run `ALTER TASK ... RESUME` — tasks are created SUSPENDED |

---

## Architecture Summary

```
Snowflake Account
├── SUPPLY_CHAIN_DB.SCM (schema)
│   ├── 8 Tables + 1 View + 2 UDFs
│   ├── 4 Stored Procedures (3 skills + orchestrator)
│   ├── 3 Support Procedures (email, retry, test suite)
│   ├── 1 Cortex Search Service
│   ├── 1 Semantic View
│   ├── 1 Cortex Agent
│   ├── 1 Snowflake Task
│   ├── 1 Row Access Policy + Scope Map
│   ├── 1 Notification Integration
│   └── 3 RBAC Roles
└── SUPPLY_CHAIN_WH (XS warehouse)
```

**Total objects:** ~30 Snowflake objects working together as one autonomous system.
