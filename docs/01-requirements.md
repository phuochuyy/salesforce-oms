# OMS – Requirements, Business Process & Data Model

> Order Management System on Salesforce Developer Edition.
> Everything in this document is implemented in `force-app/` and covered by tests listed in [03-test-cases.csv](03-test-cases.csv).

## 1. Scope

The system manages the order lifecycle (create → confirm → (approve) → pay → complete, or cancel) together with stock and payments.

**Out of scope:** shipping, multi-currency, tax, the standard Price Book (unit price is entered on the order item).

**Custom UI:** the **New Order** tab (LWC `orderCreator`, Apex `OrderController`) creates, saves and confirms orders, and submits high-value orders for approval. The **Cancel Order** button on the order page (LWC `cancelOrder`, Apex `OrderCancelController`) refunds received payments and cancels the order in one transaction. Neither adds business rules of its own. The **OMS** Lightning app groups these screens with the order, payment, stock, product and account tabs, and adds list views for the daily work (pending approval, awaiting payment, drafts about to expire, low stock).

## 2. Business requirements

| ID | Requirement | Implemented by |
|---|---|---|
| REQ-OMS-01 | An Account can own many orders; the Contact (optional) must belong to that Account | Lookup `Account__c` (required, Restrict delete), `Contact__c`; OMS_VR07 |
| REQ-OMS-02 | An order holds many items; each item has a Product and Quantity > 0; an empty order cannot be confirmed; a Product in use cannot be deleted | Master-Detail `Order_Item__c.Order__c`; OMS_VR08, VR12, VR14; `ProductTrigger` |
| REQ-OMS-03 | Lifecycle: new orders start in Draft; Draft→Confirmed/Cancelled, Confirmed→Paid/Cancelled, Paid→Completed; Paid only when fully paid | Picklist `Status__c`; OMS_VR01, VR02, VR05 |
| REQ-OMS-04 | Order total = Σ Quantity × Unit Price × (1 − Discount); Discount between 0% and 50% | Formula `Line_Total__c`; roll-up `Total_Amount__c`; OMS_VR11, VR15 |
| REQ-OMS-05 | Stock is checked when an order is confirmed and deducted if sufficient; stock never goes negative | `OrderTrigger` → `InventoryService.reserve/apply`; OMS_VR21, VR22 |
| REQ-OMS-06 | Cancelling a Confirmed order restores stock; a reason is required and received money must be refunded first; orders holding stock or with payment history cannot be deleted | `InventoryService.apply`; OMS_VR06, VR09; `OrderTriggerHandler.beforeDelete` |
| REQ-OMS-07 | Orders above 50,000,000 need Manager approval before Confirm; a total change after approval requires a new approval | Formula `Requires_Approval__c`; Approval Process `High_Value_Order_Approval`; OMS_VR04; trigger reset |
| REQ-OMS-08 | Completed orders are locked; items can only be added, changed or deleted while the order is Draft | OMS_VR03, VR13; `OrderItemTrigger` |
| REQ-OMS-09 | Draft orders expire 7 days after the order date and are cancelled automatically | Flow `OMS_Order_Set_Draft_Expiry`; `ExpireDraftOrdersBatch` + `ExpireDraftOrdersScheduler` |
| REQ-OMS-10 | Payments only for Confirmed orders; Amount > 0; Paid Amount = Σ Success payments; a retried gateway transaction creates no duplicate; a Success payment can only be refunded, never edited or deleted | Master-Detail `Payment__c`; filtered roll-up `Paid_Amount__c`; unique External ID `Transaction_Id__c`; OMS_VR31 to VR35; `PaymentTrigger` |
| REQ-OMS-11 | Orders can be created and updated in bulk over the API (REST, Composite, Bulk API 2.0) | Bulkified triggers (fixed SOQL/DML per transaction) |
| REQ-OMS-12 | Re-processing the same transaction never deducts or restores stock twice | Idempotency flag `Inventory_Applied__c`, changed only by `InventoryService` |

## 3. Business process

```mermaid
stateDiagram-v2
    [*] --> Draft: Create order (UI/API)
    Draft --> Draft: Add/edit items
    Draft --> PendingApproval: Total > 50M, submit for approval
    PendingApproval --> Draft: Rejected / Recalled
    PendingApproval --> Draft: Approved (Approval_Status = Approved)
    Draft --> Confirmed: Enough stock → deduct
    Draft --> Cancelled: Manual cancel / batch cancels expired Draft
    Confirmed --> Paid: Paid Amount ≥ Total Amount
    Confirmed --> Cancelled: Payments refunded → cancel → restock
    Paid --> Completed
    Completed --> [*]
    Cancelled --> [*]

    state "Pending Approval\n(Status stays Draft,\nApproval_Status = Pending)" as PendingApproval
```

Approval is not a value of `Status__c`: the order stays in Draft and only `Approval_Status__c` changes (Not Submitted → Pending → Approved/Rejected). This keeps the main status flow simple and separates approval from fulfilment.

## 4. Data model

```mermaid
erDiagram
    Account ||--o{ Order__c : "Account__c (Lookup, required, Restrict)"
    Contact |o--o{ Order__c : "Contact__c (Lookup, SetNull)"
    Order__c ||--|{ Order_Item__c : "Order__c (Master-Detail)"
    Order__c ||--o{ Payment__c : "Order__c (Master-Detail)"
    Product2 |o--o{ Order_Item__c : "Product__c (Lookup, SetNull)"
    Product2 |o--o{ Inventory__c : "Product__c (Lookup, SetNull)"
```

### 4.1 `Order__c` – Sales Order (OWD Public Read/Write, field history on)

| Field | Type | Notes |
|---|---|---|
| Name | Auto Number `ORD-{000000}` | |
| Account__c | Lookup(Account), required | Restrict delete |
| Contact__c | Lookup(Contact) | |
| Status__c | Picklist: Draft, Confirmed, Paid, Completed, Cancelled | Default Draft, history tracked |
| Approval_Status__c | Picklist: Not Submitted, Pending, Approved, Rejected | Set by the approval process |
| Order_Date__c | Date | Default TODAY() |
| Draft_Expiry_Date__c | Date | Set by the before-save Flow |
| Cancel_Reason__c | Text(255) | |
| Inventory_Applied__c | Checkbox | Idempotency flag; read-only in the permission set and reset by the trigger if changed from UI/API |
| Total_Amount__c | Roll-up SUM(Order_Item__c.Line_Total__c) | |
| Item_Count__c | Roll-up COUNT(Order_Item__c) | |
| Paid_Amount__c | Roll-up SUM(Payment__c.Amount__c) WHERE Status = Success | |
| Requires_Approval__c | Formula Checkbox: `Total_Amount__c > 50000000` | |

### 4.2 `Order_Item__c` – Sales Order Item (Controlled by Parent)

| Field | Type | Notes |
|---|---|---|
| Name | Auto Number `OI-{000000}` | |
| Order__c | Master-Detail(Order__c) | Not reparentable |
| Product__c | Lookup(Product2) | Mandatory through VR14 (lookups to Product2 only allow SetNull) |
| Quantity__c | Number(8,0), required | > 0 |
| Unit_Price__c | Currency(16,2), required | |
| Discount__c | Percent(5,2) | Default 0, 0–50% |
| Line_Total__c | Formula Currency | `Quantity × Unit_Price × (1 − Discount)` |

### 4.3 `Inventory__c` – Inventory (OWD Public Read/Write, field history on)

| Field | Type | Notes |
|---|---|---|
| Name | Text | |
| Product__c | Lookup(Product2) | Mandatory through VR22 |
| SKU__c | Text(80), External ID, unique (case-insensitive), required | Upsert key for the API |
| Quantity_On_Hand__c | Number(10,0), required | Default 0, ≥ 0, history tracked |

### 4.4 `Payment__c` – Order Payment (Controlled by Parent)

| Field | Type | Notes |
|---|---|---|
| Name | Auto Number `PAY-{000000}` | |
| Order__c | Master-Detail(Order__c) | |
| Amount__c | Currency(16,2), required | > 0 |
| Status__c | Picklist: Pending, Success, Failed, Refunded | Default Pending |
| Payment_Method__c | Picklist: Bank Transfer, Card, Cash | |
| Transaction_Id__c | Text(100), External ID, unique | Upsert on it to make gateway retries safe |

## 5. Validation rules and trigger errors

Every error message starts with a code such as `[OMS-VR04]`, so tests at every level (Apex, REST, Bulk API) assert on the code rather than on the wording.

| Code | Object | Blocks | Req |
|---|---|---|---|
| VR01 | Order__c | Creating an order with Status ≠ Draft | 03 |
| VR02 | Order__c | Status changes outside the allowed transitions | 03 |
| VR03 | Order__c | Editing Account/Contact/Order Date/Status/Cancel Reason of a Completed order | 08 |
| VR04 | Order__c | Confirming an order that needs approval but is not Approved | 07 |
| VR05 | Order__c | Moving to Paid while Paid Amount < Total Amount | 03 |
| VR06 | Order__c | Cancelling without a Cancel Reason | 06 |
| VR07 | Order__c | A Contact of another Account | 01 |
| VR08 | Order__c | Confirming an order without items | 02 |
| VR09 | Order__c | Cancelling while Paid Amount > 0 | 06 |
| VR11 | Order_Item__c | Discount < 0% or > 50% | 04 |
| VR12 | Order_Item__c | Quantity ≤ 0 | 02 |
| VR13 | Order_Item__c | Adding/editing items when the order is not Draft | 08 |
| VR14 | Order_Item__c | Missing Product | 02 |
| VR15 | Order_Item__c | Unit Price < 0 (0 is allowed for free items) | 04 |
| VR21 | Inventory__c | Quantity On Hand < 0 | 05 |
| VR22 | Inventory__c | Missing Product | 05 |
| VR31 | Payment__c | Amount ≤ 0 | 10 |
| VR32 | Payment__c | A payment for an order that is not Confirmed | 10 |
| VR33 | Payment__c | Changing the amount or status of a Success/Refunded payment, except Success → Refunded | 10 |
| VR34 | Payment__c | Refunding a payment that is not Success | 10 |
| VR35 | Payment__c | Refunding a payment of a Paid or Completed order | 10 |
| TR01 | Order__c (trigger) | Confirming without enough stock (message lists `need X, available Y` per product) | 05 |
| TR02 | Order_Item__c (trigger) | Deleting items of an order that is not Draft | 08 |
| TR03 | Order__c (trigger) | Deleting an order that is not Draft or Cancelled (fix for DEF-OMS-001) | 06 |
| TR04 | Product2 (trigger) | Deleting a Product used by order items or stock rows (fix for DEF-OMS-002) | 02 |
| TR05 | Payment__c (trigger) | Deleting a Success or Refunded payment | 10 |
| TR06 | Order__c (trigger) | Deleting an order that has Success or Refunded payments | 06 |

**Refunds:** setting a payment to Refunded records that the money was returned; it does not call a payment gateway. Only full refunds of a payment are supported, and returns of Paid or Completed orders are out of scope. A payment that succeeds after its order was cancelled is still recorded; SOQL check C10 lists such orders so they can be refunded.

## 6. Platform behaviours checked during testing

These Salesforce behaviours were written down as risks before testing; the result of each is recorded.

| # | Behaviour | Result |
|---|---|---|
| 1 | Validation rules do not run on delete, so VR13 cannot stop item deletion | Confirmed; covered by `OrderItemTrigger` (TC-OMS-TR-011, API-023) |
| 2 | A roll-up recalculation saves the parent, so Order__c triggers and validation rules run again | Confirmed in the debug log: inserting an item runs `OrderTrigger BeforeUpdate → Validation:Order → AfterUpdate` ([evidence](../evidence/order-of-execution/confirm-high-value.md)) |
| 3 | Lookups to Product2 only allow SetNull; deleting a Product clears the lookup | Confirmed and raised as **DEF-OMS-002**; fixed by `ProductTrigger` |
| 4 | The before trigger reserves stock before validation rules run; a later VR failure must leave stock untouched | Confirmed (TC-OMS-OE-001): the after trigger never runs, stock unchanged |
| 5 | A total change after approval leaves the order Approved | Handled: the trigger resets Approval Status (TC-OMS-APR-006) |
| 6 | Unique External ID: upsert twice → 1 record, insert twice → `DUPLICATE_VALUE` | Confirmed (TC-OMS-PAY-007/008, API-024..026) |
| 7 | Formula fields are not recalculated in `Trigger.new` | Design: the trigger compares `Total_Amount__c` with the threshold instead of reading `Requires_Approval__c` |
