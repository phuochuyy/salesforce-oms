# OMS – Test Plan

## 1. Objective

Verify the back-end behaviour of the Order Management System on the Salesforce platform: data model, declarative logic, Apex, automation and APIs. The focus is on Salesforce-specific risks (order of execution, governor limits, bulk processing, transactions, record locking, approval) rather than UI.

## 2. Scope

| # | Area | What is verified | Level |
|---|---|---|---|
| 1 | SOQL Testing | Data reconciliation after test runs: roll-ups vs child sums, flags vs status, orphans, expired drafts | SOQL checks |
| 2 | Object Relationship | Lookup (Restrict / SetNull), Master-Detail cascade, required parent | Apex, API |
| 3 | Formula & Roll-up Summary | Line total with discount, order total, item count, filtered paid amount, approval threshold boundary | Apex, API, SOQL |
| 4 | Validation Rules | All 16 rules, positive and negative, boundary values | Apex, API, Bulk |
| 5 | Apex Trigger & Class | Stock reservation/deduction/restock, idempotency flag, delete protection | Apex, API |
| 6 | Flow | Before-save Flow setting the Draft expiry date, incl. bulk inserts | Apex, Bulk |
| 7 | Order of Execution | Flow → before trigger → validation → after trigger → parent roll-up; failure after reservation | Apex, debug log |
| 8 | Governor Limits | SOQL/DML/CPU used when 200 orders are confirmed in one DML | Apex, anonymous Apex on the org |
| 9 | Bulkification | 200-record DML, partial success, 250 records across trigger chunks | Apex |
| 10 | Transaction & Rollback | Savepoint rollback, allOrNone true/false (Apex and Composite API) | Apex, API |
| 11 | Approval Process | Entry criteria, submit/approve/reject/recall, record lock, re-approval | Apex |
| 12 | Asynchronous Apex | Batch cancels expired drafts, scheduler registration, multi-scope run on the org | Apex, org run |
| 13 | API Testing | REST CRUD and error codes, Composite API, sObject upsert by External ID, Bulk API 2.0 insert/upsert/delete | Postman + newman |

**Out of scope:** UI/page layouts, email notifications, performance under concurrent users, security model (covered by the CSMS project).

## 3. Approach

- **Requirement-based:** every requirement in [01-requirements.md](01-requirements.md) has at least one test case; traceability is generated into [03-rtm.md](03-rtm.md).
- **Assert on error codes:** each validation rule and trigger error carries a code (`[OMS-VR04]`, `[OMS-TR01]`); tests check the code, not the wording.
- **Same rule, several entry points:** important rules are tested through Apex DML, REST, Composite and Bulk API, because partial success and error formats differ by API.
- **Boundary values:** discount 50% vs 50.01%, total 50,000,000 vs 50,000,000.01, expiry today vs yesterday, stock equal to demand.
- **Exploratory API session:** data integrity attacks not described by the requirements (delete a Confirmed order, delete a Product in use, change the idempotency flag directly).
- **Evidence:** every run is kept under `evidence/` (Apex JSON/JUnit, newman HTML/JSON, SOQL reports, debug log excerpts, governor numbers).

## 4. Environment and tools

| Item | Value |
|---|---|
| Org | Salesforce Developer Edition (API v64.0 metadata, v68.0 instance) |
| Deployment | Salesforce CLI (`sf project deploy start`) |
| Apex tests | `sf apex run test --test-level RunLocalTests --code-coverage` |
| API tests | Postman collection run with newman (`scripts/run-newman.sh`), token from `sf org auth show-access-token`, never committed |
| SOQL checks | `scripts/run_soql_checks.py` |
| Test data | `data/seed-plan.json` (2 accounts, 2 contacts, 4 products, 4 stock rows); Apex tests create their own data |

## 5. Entry and exit criteria

**Entry:** metadata deploys without errors; seed data imported; the admin user holds the `OMS Sales Manager` role (approval queue member) and the `OMS_Admin` permission set.

**Exit:**
- 100% of test cases executed, every requirement covered.
- No open defect of severity High or above.
- Apex code coverage ≥ 85% overall and ≥ 75% per class.
- SOQL reconciliation: all checks pass on the org after the API runs.

## 6. Defect management

Defects are recorded in [04-defects.md](04-defects.md) with steps, expected/actual result, root cause, fix and the regression tests added. A failure caused by the test itself (script, environment) is logged separately as a test issue and not counted as a product defect.

## 7. Risks

| Risk | Mitigation |
|---|---|
| Developer Edition limits (storage ~5 MB, 2 free licences) | Bulk tests clean up after themselves (Bulk API delete job); anonymous Apex measurements run inside a savepoint |
| Asynchronous work cannot be awaited in Apex tests beyond one `executeBatch` | Multi-scope batch verified with a real run on the org |
| Shared org data changes between runs | `SETUP-03` resets stock before each newman run; tests compare relative values |
