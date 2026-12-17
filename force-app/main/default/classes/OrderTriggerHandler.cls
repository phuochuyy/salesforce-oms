/**
 * Trigger logic of Order__c.
 * Save order: before-save Flow → before trigger (this class) → validation rules
 * → save → after trigger (this class) → parent roll-up summaries (if any).
 */
public with sharing class OrderTriggerHandler {

    public static final String STATUS_DRAFT = 'Draft';
    public static final String STATUS_CONFIRMED = 'Confirmed';
    public static final String STATUS_CANCELLED = 'Cancelled';
    public static final String PAYMENT_SUCCESS = 'Success';
    public static final String PAYMENT_REFUNDED = 'Refunded';
    /** Payments that moved money; they must stay on record. */
    public static final Set<String> SETTLED_PAYMENT_STATUSES = new Set<String>{ PAYMENT_SUCCESS, PAYMENT_REFUNDED };
    /** Must match the Requires_Approval__c formula. Formula fields are not recalculated in Trigger.new. */
    public static final Decimal APPROVAL_THRESHOLD = 50000000;

    public static void beforeInsert(List<Order__c> newList) {
        for (Order__c o : newList) {
            // The idempotency flag is only set by InventoryService.
            o.Inventory_Applied__c = false;
        }
    }

    public static void beforeUpdate(List<Order__c> newList, Map<Id, Order__c> oldMap) {
        List<Order__c> toReserve = new List<Order__c>();
        for (Order__c o : newList) {
            Order__c old = oldMap.get(o.Id);
            // Ignore any change of the flag from UI/API: only the service may change it.
            o.Inventory_Applied__c = old.Inventory_Applied__c;

            if (o.Status__c != old.Status__c) {
                if (o.Status__c == STATUS_CONFIRMED && !old.Inventory_Applied__c) {
                    toReserve.add(o);
                } else if (o.Status__c == STATUS_CANCELLED && old.Status__c == STATUS_CONFIRMED && old.Inventory_Applied__c) {
                    o.Inventory_Applied__c = false; // restocked in after update
                }
            }

            // REQ-OMS-07: if the total changes after approval, the order must be approved again.
            if (o.Total_Amount__c != old.Total_Amount__c
                && o.Approval_Status__c == 'Approved'
                && o.Status__c == STATUS_DRAFT
                && o.Total_Amount__c > APPROVAL_THRESHOLD) {
                o.Approval_Status__c = 'Not Submitted';
            }
        }
        if (!toReserve.isEmpty()) {
            InventoryService.reserve(toReserve);
        }
    }

    /**
     * DEF-OMS-001: deleting a Confirmed order cascade-deleted its items without restocking,
     * so the deducted units were lost. Only Draft and Cancelled orders hold no stock and may be deleted.
     * Orders with settled payments stay as well: the cascade delete does not fire PaymentTrigger.
     */
    public static void beforeDelete(List<Order__c> oldList) {
        Set<Id> ordersWithMoney = new Set<Id>();
        for (Payment__c p : [
            SELECT Order__c FROM Payment__c
            WHERE Order__c IN :oldList AND Status__c IN :SETTLED_PAYMENT_STATUSES
        ]) {
            ordersWithMoney.add(p.Order__c);
        }
        for (Order__c o : oldList) {
            if (o.Status__c != STATUS_DRAFT && o.Status__c != STATUS_CANCELLED) {
                o.addError('[OMS-TR03] Only Draft or Cancelled orders can be deleted. Cancel the order first.');
            } else if (ordersWithMoney.contains(o.Id)) {
                o.addError('[OMS-TR06] Orders with Success or Refunded payments cannot be deleted.');
            }
        }
    }

    public static void afterUpdate(List<Order__c> newList, Map<Id, Order__c> oldMap) {
        Set<Id> deduct = new Set<Id>();
        Set<Id> restock = new Set<Id>();
        for (Order__c o : newList) {
            Order__c old = oldMap.get(o.Id);
            if (o.Inventory_Applied__c && !old.Inventory_Applied__c) {
                deduct.add(o.Id);
            } else if (!o.Inventory_Applied__c && old.Inventory_Applied__c) {
                restock.add(o.Id);
            }
        }
        InventoryService.apply(deduct, restock);
    }
}
