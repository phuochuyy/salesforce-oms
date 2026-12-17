/**
 * Validation rules do not run on delete, so keeping the record of received and refunded money
 * has to happen in a trigger (REQ-OMS-10).
 */
trigger PaymentTrigger on Payment__c (before delete) {
    for (Payment__c p : Trigger.old) {
        if (OrderTriggerHandler.SETTLED_PAYMENT_STATUSES.contains(p.Status__c)) {
            p.addError('[OMS-TR05] Success and Refunded payments cannot be deleted. Refund a Success payment instead.');
        }
    }
}
