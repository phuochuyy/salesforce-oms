# OMS – Test Summary Report

**Result: exit criteria met.** 147 test cases cover all 12 requirements and pass on the final runs. Two High-severity defects were found and fixed, both by exploratory API testing; Apex code coverage is 95%.

## 1. Results

| Level | Test cases | Final run | Pass | Fail | Evidence |
|---|---|---|---|---|---|
| Apex tests | 75 | run-04 | 75 | 0 | `evidence/apex/run-04/` (JSON, JUnit, coverage) |
| API – Postman/newman (REST, Composite, Bulk API 2.0) | 63 (92 assertions) | run-03 | 63 | 0 | `evidence/newman/run-03/newman-report.html` |
| SOQL reconciliation | 9 | run-02 | 9 | 0 | `evidence/soql/run-02.md` |
| **Total** | **147** | | **147** | **0** | [03-test-cases.csv](03-test-cases.csv), [03-rtm.md](03-rtm.md) |

Additional evidence collected on the org:

| Check | Result | Evidence |
|---|---|---|
| Governor limits: confirm 200 orders in one DML | 4/100 SOQL, 2/150 DML statements, 201 DML rows, 376 ms CPU; stock 1,000 → 200 | `evidence/governor/confirm-200-orders.txt` |
| Order of execution | Flow → before trigger → validation → after trigger; a roll-up re-runs the parent's trigger and validation; VR04 failure after reservation leaves stock untouched | `evidence/order-of-execution/confirm-high-value.md` |
| Batch on the org | 253 expired Drafts cancelled in 2 scopes, 0 errors | `evidence/async/batch-run-01.md` |
| Bulk API 2.0 | 1,000-row insert: 980 created, 20 rejected with the expected VR01/VR07 codes, Flow ran for all 980; bulk delete of 980; upsert by `SKU__c` updated 1 row, rejected 2 | newman run-03 (BULK-001..017) |

## 2. Code coverage (run-04)

| Class / trigger | Coverage |
|---|---|
| OrderTriggerHandler, OrderTrigger, OrderItemTrigger, ProductTrigger, ExpireDraftOrdersScheduler | 100% |
| InventoryService | 93% |
| ExpireDraftOrdersBatch | 88% |
| **Org-wide** | **95%** |

## 3. Run history

| Run | Apex (methods) | newman (assertions) | Notes |
|---|---|---|---|
| 1 | 66/70 pass | 81/86 pass, 1 script error | Apex: 4 test issues (TI-01, TI-02). newman: 3 failures from a test script bug (TI-04), 2 real failures |
| 2 | 70/70 pass | 85/88 pass | Test issues fixed. The 3 remaining newman failures were **DEF-OMS-001** and **DEF-OMS-002** |
| 3 | 70/70 pass | – | Re-run after translating messages to English (no behaviour change) |
| 4 | 75/75 pass | 92/92 pass | Fixes for both defects + 5 Apex and 3 API regression tests |

## 4. Defects

| ID | Severity | Summary | Status |
|---|---|---|---|
| DEF-OMS-001 | High | Deleting a Confirmed order lost its stock (cascade delete, no restock) | Fixed: `[OMS-TR03]` blocks deleting orders that hold stock |
| DEF-OMS-002 | High | A Product in use could be deleted; order items lost their Product (2 corrupted rows found by SOQL check C04) | Fixed: `[OMS-TR04]` blocks deleting Products in use |

Details: [04-defects.md](04-defects.md).

## 5. Observations

- The Apex suite passed fully before the defects were found: both defects were outside the written requirements and were found only by exploratory API tests that attacked data integrity.
- Some Salesforce constraints shaped the design: lookups to Product2 cannot be Restrict, validation rules do not run on delete, cascade delete skips child triggers, and formula fields are stale in `Trigger.new`.
- The same rule behaves differently by entry point: Composite `allOrNone=true` rolls back the whole request (`PROCESSING_HALTED`), `allOrNone=false` keeps valid records, Bulk API 2.0 reports failures per row in `failedResults`, and Apex `Database.update(list, false)` re-runs the trigger for the successful subset (documented platform behaviour), which is why stock changes are driven by the idempotency flag.

## 6. Not tested / limitations

- Concurrency between separate users (record lock contention) was not reproduced; `FOR UPDATE` locking is in place but only exercised in single transactions.
- Security (profiles, sharing, FLS) is out of scope here and covered by the CSMS project.
- The approval queue has one member (the admin as Manager); multi-approver routing was not tested.
