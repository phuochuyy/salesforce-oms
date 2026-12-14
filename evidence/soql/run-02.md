# SOQL reconciliation – run-02

Org alias: `oms-dev`

| Check | Description | Result | Detail |
|---|---|---|---|
| C01 | Roll-up check: Order__c.Total_Amount__c must equal SUM(Order_Item__c.Line_Total__c) per order. Compared by scripts/run_soql_checks.py with C01b. | PASS | 16 orders compared, 0 mismatch(es) |
| C02 | Filtered roll-up check: Paid_Amount__c must equal SUM of Success payments. | PASS | 16 orders compared, 0 mismatch(es) |
| C03 | Idempotency flag must match status: true only for Confirmed/Paid/Completed. Expected: 0 rows. | PASS | 0 row(s) |
| C04 | Orphan check: every order item has a Product. Expected: 0 rows. | PASS | 0 row(s) |
| C05 | Stock rows must have a Product and non-negative quantity. Expected: 0 rows. | PASS | 0 row(s) |
| C06 | High-value orders past Draft must have been approved. Expected: 0 rows. | PASS | 0 row(s) |
| C07 | Payments only exist on orders that were confirmed. Expected: 0 rows. | PASS | 0 row(s) |
| C08 | Draft orders past their expiry date. Expected: 0 rows after ExpireDraftOrdersBatch has run. | PASS | 0 row(s) |
| C09 | Paid/Completed orders must be fully paid. Compared in the runner (formula across roll-ups). | PASS | 3 Paid/Completed orders, 0 not fully paid |
