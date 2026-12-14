trigger OrderTrigger on Order__c (before insert, before update, after update, before delete) {
    if (Trigger.isBefore && Trigger.isInsert) {
        OrderTriggerHandler.beforeInsert(Trigger.new);
    } else if (Trigger.isBefore && Trigger.isUpdate) {
        OrderTriggerHandler.beforeUpdate(Trigger.new, Trigger.oldMap);
    } else if (Trigger.isAfter && Trigger.isUpdate) {
        OrderTriggerHandler.afterUpdate(Trigger.new, Trigger.oldMap);
    } else if (Trigger.isBefore && Trigger.isDelete) {
        OrderTriggerHandler.beforeDelete(Trigger.old);
    }
}
