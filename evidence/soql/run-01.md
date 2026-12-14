# SOQL reconciliation – run-01

Org alias: `oms-dev`

| Check | Description | Result | Detail |
|---|---|---|---|
| C01 | Roll-up check: Order__c.Total_Amount__c must equal SUM(Order_Item__c.Line_Total__c) per order. Compared by scripts/run_soql_checks.py with C01b. | PASS | 18 orders compared, 0 mismatch(es) |
| C02 | Filtered roll-up check: Paid_Amount__c must equal SUM of Success payments. | PASS | 18 orders compared, 0 mismatch(es) |
| C03 | Idempotency flag must match status: true only for Confirmed/Paid/Completed. Expected: 0 rows. | PASS | 0 row(s) |
| C04 | Orphan check: every order item has a Product. Expected: 0 rows. | FAIL | 2 row(s) – sample: `[{"attributes": {"type": "Order_Item__c", "url": "/services/data/v68.0/sobjects/Order_Item__c/a01gL00002K7sC2QAJ"}, "Id": "a01gL00002K7sC2QAJ", "Name": "OI-000015", "Order__r": {"attributes": {"type":` |
| C05 | Stock rows must have a Product and non-negative quantity. Expected: 0 rows. | PASS | 0 row(s) |
| C06 | High-value orders past Draft must have been approved. Expected: 0 rows. | PASS | 0 row(s) |
| C07 | Payments only exist on orders that were confirmed. Expected: 0 rows. | PASS | 0 row(s) |
| C08 | Draft orders past their expiry date. Expected: 0 rows after ExpireDraftOrdersBatch has run. | FAIL | 3 row(s) – sample: `[{"attributes": {"type": "Order__c", "url": "/services/data/v68.0/sobjects/Order__c/a02gL00000eBzynQAC"}, "Id": "a02gL00000eBzynQAC", "Name": "ORD-000000", "Draft_Expiry_Date__c": "2026-02-04"}, {"att` |
| C09 | Paid/Completed orders must be fully paid. Compared in the runner (formula across roll-ups). | PASS | 3 Paid/Completed orders, 0 not fully paid |
