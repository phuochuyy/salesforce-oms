/**
 * DEF-OMS-002: Product2 lookups can only be SetNull, so deleting a product silently cleared
 * Order_Item__c.Product__c and Inventory__c.Product__c. Products in use must be deactivated instead.
 */
trigger ProductTrigger on Product2 (before delete) {
    Set<Id> used = new Set<Id>();
    for (Order_Item__c item : [SELECT Product__c FROM Order_Item__c WHERE Product__c IN :Trigger.oldMap.keySet()]) {
        used.add(item.Product__c);
    }
    for (Inventory__c inv : [SELECT Product__c FROM Inventory__c WHERE Product__c IN :Trigger.oldMap.keySet()]) {
        used.add(inv.Product__c);
    }
    for (Product2 p : Trigger.old) {
        if (used.contains(p.Id)) {
            p.addError('[OMS-TR04] This product is used by order items or stock rows and cannot be deleted. Deactivate it instead.');
        }
    }
}
