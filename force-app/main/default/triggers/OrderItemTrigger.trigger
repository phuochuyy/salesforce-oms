/**
 * Validation rules do not run on delete, so blocking the deletion of items of an order
 * that is no longer Draft has to happen in a trigger (REQ-OMS-08).
 */
trigger OrderItemTrigger on Order_Item__c (before delete) {
    Set<Id> orderIds = new Set<Id>();
    for (Order_Item__c item : Trigger.old) {
        orderIds.add(item.Order__c);
    }
    Map<Id, Order__c> orders = new Map<Id, Order__c>([
        SELECT Id, Status__c FROM Order__c WHERE Id IN :orderIds
    ]);
    for (Order_Item__c item : Trigger.old) {
        Order__c parent = orders.get(item.Order__c);
        if (parent != null && parent.Status__c != OrderTriggerHandler.STATUS_DRAFT) {
            item.addError('[OMS-TR02] Items can only be deleted while the order is in Draft.');
        }
    }
}
