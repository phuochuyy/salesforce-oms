/**
 * Apex API of the "Cancel Order" action on the order page (LWC cancelOrder).
 *
 * Refunding and cancelling happen in one transaction: either the money is marked as refunded, the
 * stock is returned and the order is cancelled, or nothing changes. The rules themselves are in
 * validation rules and OrderTriggerHandler. Refunding needs edit access to Payment__c.
 */
public with sharing class OrderCancelController {

    public class ReceivedPayment {
        @AuraEnabled public Id paymentId;
        @AuraEnabled public String name;
        @AuraEnabled public String method;
        @AuraEnabled public Decimal amount;
    }

    public class CancelInfo {
        @AuraEnabled public String orderNumber;
        @AuraEnabled public String status;
        @AuraEnabled public Boolean canCancel;
        @AuraEnabled public Decimal paidAmount;
        @AuraEnabled public Boolean canRefund;
        /** Success payments; empty when the user has no access to payments. */
        @AuraEnabled public List<ReceivedPayment> payments = new List<ReceivedPayment>();
    }

    @AuraEnabled
    public static CancelInfo getCancelInfo(Id orderId) {
        Order__c order = [
            SELECT Name, Status__c, Paid_Amount__c FROM Order__c WHERE Id = :orderId WITH USER_MODE
        ];
        CancelInfo info = new CancelInfo();
        info.orderNumber = order.Name;
        info.status = order.Status__c;
        info.canCancel = order.Status__c == OrderTriggerHandler.STATUS_DRAFT
            || order.Status__c == OrderTriggerHandler.STATUS_CONFIRMED;
        info.paidAmount = order.Paid_Amount__c == null ? 0 : order.Paid_Amount__c;
        info.canRefund = Schema.sObjectType.Payment__c.isUpdateable();
        if (info.canRefund) {
            for (Payment__c p : [
                SELECT Id, Name, Payment_Method__c, Amount__c
                FROM Payment__c
                WHERE Order__c = :orderId AND Status__c = :OrderTriggerHandler.PAYMENT_SUCCESS
                WITH USER_MODE
                ORDER BY Name
            ]) {
                ReceivedPayment row = new ReceivedPayment();
                row.paymentId = p.Id;
                row.name = p.Name;
                row.method = p.Payment_Method__c;
                row.amount = p.Amount__c;
                info.payments.add(row);
            }
        }
        return info;
    }

    /**
     * Marks the received payments as refunded, then cancels the order.
     * refundAmount is the amount the user saw and agreed to refund (0 when nothing was received). If a
     * payment arrived in the meantime the amounts differ, and the user has to review the order again.
     */
    @AuraEnabled
    public static void cancelOrder(Id orderId, String reason, Decimal refundAmount) {
        if (String.isBlank(reason)) {
            throw userError('Enter a cancel reason.');
        }
        Savepoint sp = Database.setSavepoint();
        try {
            // Locks the order, so no payment can change its Paid Amount until this transaction ends.
            Order__c order = [SELECT Id, Paid_Amount__c FROM Order__c WHERE Id = :orderId WITH USER_MODE FOR UPDATE];
            Decimal received = order.Paid_Amount__c == null ? 0 : order.Paid_Amount__c;
            if (received != (refundAmount == null ? 0 : refundAmount)) {
                throw userError('The payments of this order have changed. Close this window and review them again.');
            }
            if (received > 0) {
                refund(orderId);
            }
            update as user new Order__c(
                Id = orderId,
                Status__c = OrderTriggerHandler.STATUS_CANCELLED,
                Cancel_Reason__c = reason.trim()
            );
        } catch (DmlException e) {
            Database.rollback(sp);
            throw userError(e.getDmlMessage(0));
        }
    }

    private static void refund(Id orderId) {
        if (!Schema.sObjectType.Payment__c.isUpdateable()) {
            throw userError('You do not have permission to refund payments.');
        }
        List<Payment__c> payments = [
            SELECT Id FROM Payment__c
            WHERE Order__c = :orderId AND Status__c = :OrderTriggerHandler.PAYMENT_SUCCESS
            WITH USER_MODE
        ];
        for (Payment__c p : payments) {
            p.Status__c = OrderTriggerHandler.PAYMENT_REFUNDED;
        }
        update as user payments;
    }

    private static AuraHandledException userError(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message); // without this, getMessage() returns "Script-thrown exception" in Apex tests
        return e;
    }
}
