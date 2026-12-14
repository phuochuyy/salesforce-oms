# OMS – Defect Report

Two product defects were found, both by the exploratory API session. Both are fixed and covered by regression tests. Problems caused by the tests or the environment are listed separately and are not counted as defects.

| ID | Title | Severity | Found by | Status |
|---|---|---|---|---|
| DEF-OMS-001 | Deleting a Confirmed order loses the stock it holds | High | API-039/040 (newman run-02) | Fixed, verified |
| DEF-OMS-002 | A Product used by orders can be deleted; order items lose their Product | High | API-042/043 (newman run-02) | Fixed, verified |

---

## DEF-OMS-001 – Deleting a Confirmed order loses the stock it holds

| | |
|---|---|
| Severity | High (silent stock loss) |
| Requirement | REQ-OMS-05, REQ-OMS-06 |
| Found in | `evidence/newman/run-02` |

**Steps**
1. Stock of Laptop = 48.
2. Create an order with Laptop × 1 and confirm it → stock 47.
3. `DELETE /sobjects/Order__c/{id}`.

**Expected:** either the delete is refused while the order holds stock, or the unit is returned (stock 48).
**Actual:** HTTP 204, the order and its item are deleted, stock stays at 47. One unit is gone with no record of where it went.

**Root cause:** deleting the master record cascade-deletes `Order_Item__c` without firing child triggers, and `Order__c` had no delete handling. Restocking only happened on the Confirmed → Cancelled status change.

**Fix:** `OrderTriggerHandler.beforeDelete` allows deletion only for Draft and Cancelled orders and otherwise raises `[OMS-TR03] Only Draft or Cancelled orders can be deleted. Cancel the order first.` Cancelling restocks, so the stock is never lost.

**Regression tests:** TC-OMS-TR-014, TC-OMS-TR-015 (Apex), API-039, API-040, API-046 (newman run-03): all pass.

---

## DEF-OMS-002 – A Product used by orders can be deleted

| | |
|---|---|
| Severity | High (data corruption) |
| Requirement | REQ-OMS-02 |
| Found in | `evidence/newman/run-02`, `evidence/soql/run-01.md` (C04) |

**Steps**
1. Create a Product and a Draft order with one item of that Product.
2. `DELETE /sobjects/Product2/{id}`.

**Expected:** HTTP 400, the Product cannot be deleted while it is used.
**Actual:** HTTP 204; `Order_Item__c.Product__c` is cleared (API-043). From the code paths (not executed): the item would then fail VR14 on its next edit, and confirming the order would fail with `[OMS-TR01] … item without Product`. A stock row of that Product would lose its link the same way.

**Root cause:** Salesforce only allows SetNull lookups to Product2 (deploying `Restrict` fails with *"Cannot add a lookup relationship child with cascade or restrict options to Product2"*), so the platform gives no protection.

**Impact found by SOQL reconciliation:** after the two newman runs made before the fix, check C04 (`Order_Item__c WHERE Product__c = null`) returned 2 corrupted rows in the org. Both orders were Draft and were removed during clean-up; C04 passes in `evidence/soql/run-02.md`.

**Fix:** `ProductTrigger` (before delete) refuses to delete a Product referenced by `Order_Item__c` or `Inventory__c`: `[OMS-TR04] This product is used by order items or stock rows and cannot be deleted. Deactivate it instead.`

**Regression tests:** TC-OMS-REL-003, 004, 005 (Apex), API-042 to API-045 (newman run-03): all pass.

---

## Test issues (not product defects)

| ID | Run | Symptom | Cause | Resolution |
|---|---|---|---|---|
| TI-01 | Apex run-01 | 3 tests: `NoAccessException: Apex approval lock/unlock api preference not enabled` | `Approval.isLocked()` needs an org setting | Added `settings/Apex.settings-meta.xml` with `enableApexApprovalLockUnlock`, so every deployment enables it |
| TI-02 | Apex run-01 | `No more than one executeBatch can be called from within a test method` | The test ran 251 records with batch size 200 (2 scopes); Apex tests allow one `execute` | Test uses one scope of 300; a real 2-scope run is verified on the org (`evidence/async/batch-run-01.md`) |
| TI-03 | newman (first attempt, discarded) | Every request returned 401 | `sf org display` now redacts the access token | `scripts/run-newman.sh` reads it with `sf org auth show-access-token` |
| TI-04 | newman run-01 | API-015/017/026 failed | `{{var}}` placeholders inside the SOQL were URL-encoded, so Postman did not substitute them | `q()` in `build_postman.py` keeps `{}` unencoded |
