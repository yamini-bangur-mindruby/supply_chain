-- Supply Chain Agent - Seed Data (Demo Scenario: Critical Supplier Delay)
-- Co-authored with CoCo

USE DATABASE SUPPLY_CHAIN_DB;
USE SCHEMA SCM;

-- ============================================================
-- SUPPLIERS: 5 suppliers with varying reliability
-- ============================================================
INSERT INTO SUPPLIERS (supplier_id, name, location, category, status, risk_score, avg_lead_time_days, on_time_delivery_rate)
VALUES
    ('SUP-001', 'GlobalParts Ltd', 'Shanghai, China', 'Electronics', 'ACTIVE', 0.72, 14, 0.78),
    ('SUP-002', 'FastRoute Inc', 'Mumbai, India', 'Electronics', 'ACTIVE', 0.91, 10, 0.94),
    ('SUP-003', 'EuroComp GmbH', 'Hamburg, Germany', 'Semiconductors', 'ACTIVE', 0.88, 21, 0.89),
    ('SUP-004', 'PacificMfg Co', 'Shenzhen, China', 'Plastics', 'ACTIVE', 0.65, 18, 0.71),
    ('SUP-005', 'LocalSource Pvt', 'Pune, India', 'Packaging', 'ACTIVE', 0.95, 5, 0.97);

-- ============================================================
-- INVENTORY: SKU-CHIP-01 is CRITICAL (3 days stock left)
-- ============================================================
INSERT INTO INVENTORY (sku_id, description, supplier_id, current_stock, reorder_point, safety_stock, daily_consumption_rate, days_of_stock, unit_cost, status)
VALUES
    ('SKU-CHIP-01', 'Microcontroller ARM Cortex-M4', 'SUP-001', 120, 500, 200, 40, 3.0, 12.50, 'CRITICAL'),
    ('SKU-CHIP-02', 'Power Management IC', 'SUP-002', 2200, 800, 300, 50, 44.0, 3.75, 'HEALTHY'),
    ('SKU-SEMI-01', 'FPGA Module XC7K', 'SUP-003', 450, 400, 150, 15, 30.0, 85.00, 'HEALTHY'),
    ('SKU-PLAS-01', 'Injection Mold Housing', 'SUP-004', 380, 600, 200, 30, 12.7, 2.10, 'LOW'),
    ('SKU-PACK-01', 'Anti-static Packaging', 'SUP-005', 5000, 1000, 500, 100, 50.0, 0.45, 'HEALTHY');

-- ============================================================
-- PURCHASE ORDERS: PO-2025-0901 is the critical trigger
-- ============================================================
INSERT INTO PURCHASE_ORDERS (po_id, supplier_id, sku_id, quantity, unit_price, total_value, order_date, expected_date, actual_date, delay_days, status, delay_reason)
VALUES
    ('PO-2025-0901', 'SUP-001', 'SKU-CHIP-01', 5000, 12.50, 62500.00, 
     DATEADD(day, -32, CURRENT_DATE()), DATEADD(day, -18, CURRENT_DATE()), NULL, 18, 'CRITICAL', 'DELAYED_SUPPLIER'),
    ('PO-2025-0902', 'SUP-002', 'SKU-CHIP-02', 3000, 3.75, 11250.00,
     DATEADD(day, -15, CURRENT_DATE()), DATEADD(day, -3, CURRENT_DATE()), DATEADD(day, -4, CURRENT_DATE()), 0, 'DELIVERED', NULL),
    ('PO-2025-0903', 'SUP-003', 'SKU-SEMI-01', 200, 85.00, 17000.00,
     DATEADD(day, -25, CURRENT_DATE()), DATEADD(day, 5, CURRENT_DATE()), NULL, 0, 'OPEN', NULL),
    ('PO-2025-0904', 'SUP-004', 'SKU-PLAS-01', 2000, 2.10, 4200.00,
     DATEADD(day, -20, CURRENT_DATE()), DATEADD(day, -5, CURRENT_DATE()), NULL, 5, 'DELAYED', 'CUSTOMS_HOLD'),
    ('PO-2025-0905', 'SUP-005', 'SKU-PACK-01', 10000, 0.45, 4500.00,
     DATEADD(day, -7, CURRENT_DATE()), DATEADD(day, 1, CURRENT_DATE()), NULL, 0, 'OPEN', NULL);

-- ============================================================
-- SUPPLIER EVENTS: Historical incidents (feeds Cortex Search)
-- ============================================================
INSERT INTO SUPPLIER_EVENTS (event_id, supplier_id, event_type, severity, description, root_cause, resolution, financial_impact, created_at)
VALUES
    ('EVT-001', 'SUP-001', 'DELIVERY_DELAY', 'HIGH', 
     'Shanghai port congestion caused 18-day delay on microcontroller shipment. Typhoon Haikui disrupted port operations. Container vessels rerouted to Ningbo. Affected 3 purchase orders totaling $180K.',
     'Port congestion due to typhoon', 'Expedited air freight', 45000.00, DATEADD(month, -6, CURRENT_TIMESTAMP())),
    ('EVT-002', 'SUP-001', 'DELIVERY_DELAY', 'MEDIUM',
     'Supplier capacity constraint during Chinese New Year. Lead time extended by 12 days. Partial shipment received. Production line running at 60% capacity during holiday period.',
     'Holiday capacity reduction', 'Split order with alternate supplier', 28000.00, DATEADD(month, -4, CURRENT_TIMESTAMP())),
    ('EVT-003', 'SUP-001', 'QUALITY_ISSUE', 'HIGH',
     'Batch defect rate spiked to 8% on ARM Cortex-M4 chips. Root cause traced to upstream wafer supplier contamination. 2000 units rejected. Emergency replacement order placed with FastRoute Inc.',
     'Upstream wafer contamination', 'Replacement from alternate supplier', 35000.00, DATEADD(month, -9, CURRENT_TIMESTAMP())),
    ('EVT-004', 'SUP-004', 'DELIVERY_DELAY', 'MEDIUM',
     'Customs clearance delay at Mumbai port. Documentation mismatch on HS codes. Resolved after 7 days with broker intervention.',
     'Customs documentation error', 'Corrected HS codes with broker', 8000.00, DATEADD(month, -3, CURRENT_TIMESTAMP())),
    ('EVT-005', 'SUP-001', 'DELIVERY_DELAY', 'HIGH',
     'Global semiconductor shortage impacted production. Supplier allocated only 60% of order quantity. Lead time increased from 14 to 28 days. Commodity prices up 35%.',
     'Global semiconductor shortage', 'Expedited shipment + price renegotiation', 92000.00, DATEADD(month, -12, CURRENT_TIMESTAMP())),
    ('EVT-006', 'SUP-002', 'DELIVERY_DELAY', 'LOW',
     'Minor 2-day delay due to monsoon flooding near Mumbai warehouse. No financial impact as safety stock covered the gap.',
     'Monsoon flooding', 'No action needed - safety stock sufficient', 0.00, DATEADD(month, -2, CURRENT_TIMESTAMP()));

-- ============================================================
-- LEARNING HISTORY: Past resolution outcomes
-- ============================================================
INSERT INTO LEARNING_HISTORY (event_id, supplier_id, action_taken, outcome, resolution_time_hours, confidence_delta, lessons_learned, similar_event_count, success_rate_for_action, created_at)
VALUES
    ('EVT-001', 'SUP-001', 'expedite_shipment', 'RESOLVED', 72.0, 0.05,
     'Air freight expedite resolved the port congestion delay within 3 days. Cost $20K but prevented $150K production stoppage.',
     3, 0.75, DATEADD(month, -6, CURRENT_TIMESTAMP())),
    ('EVT-002', 'SUP-001', 'split_order_alternate', 'RESOLVED', 120.0, 0.03,
     'Splitting order with FastRoute Inc covered 40% of demand. Full resolution took 5 days. Holiday delays are predictable - pre-order recommended.',
     2, 0.80, DATEADD(month, -4, CURRENT_TIMESTAMP())),
    ('EVT-003', 'SUP-001', 'emergency_replacement', 'RESOLVED', 48.0, -0.08,
     'Emergency replacement from FastRoute resolved quality issue. Supplier risk score reduced. Quality audit scheduled.',
     1, 0.90, DATEADD(month, -9, CURRENT_TIMESTAMP())),
    ('EVT-005', 'SUP-001', 'expedite_shipment', 'PARTIAL', 168.0, -0.05,
     'Expedite only partially resolved during global shortage. Still received 60% allocation. Consider dual-sourcing strategy for critical components.',
     4, 0.60, DATEADD(month, -12, CURRENT_TIMESTAMP()));
