/** OrderCancelController: what the Cancel Order action shows, and refund + cancel in one transaction. */
@IsTest
private class OrderCancelControllerTest {

    @TestSetup
    static void setup() {
        Account a = OmsTestDataFactory.createAccount('Cancel Account');
        Inventory__c inv = OmsTestDataFactory.createStock('Laptop', 'X-LAP', 10);
        Order__c o = OmsTestDataFactory.createOrderWithItem(a.Id, inv.Product__c, 2, 1000);
        o.Status__c = 'Confirmed';
        update o;
    }

    static Id orderId() {
        return [SELECT Id FROM Order__c LIMIT 1].Id;
    }

    static Decimal stock() {
        return [SELECT Quantity_On_Hand__c FROM Inventory__c LIMIT 1].Quantity_On_Hand__c;
    }

    static Payment__c pay(Decimal amount, String status) {
        Payment__c p = new Payment__c(Order__c = orderId(), Amount__c = amount, Status__c = status,
            Payment_Method__c = 'Card');
        insert p;
        return p;
    }

    static String cancelError(String reason, Decimal refundAmount) {
        try {
            OrderCancelController.cancelOrder(orderId(), reason, refundAmount);
            return null;
        } catch (AuraHandledException e) {
            return e.getMessage();
        }
    }

    static void assertStillConfirmed(Decimal paidAmount) {
        Order__c o = OmsTestDataFactory.reload(orderId());
        Assert.areEqual('Confirmed', o.Status__c);
        Assert.areEqual(paidAmount, o.Paid_Amount__c, 'No payment may be refunded when the cancel fails');
        Assert.areEqual(8, stock());
    }

    @IsTest
    static void infoListsOnlyReceivedPayments() {
        pay(500, 'Success');
        pay(100, 'Failed');

        OrderCancelController.CancelInfo info = OrderCancelController.getCancelInfo(orderId());

        Assert.isTrue(info.canCancel);
        Assert.isTrue(info.canRefund);
        Assert.areEqual('Confirmed', info.status);
        Assert.areEqual(500, info.paidAmount);
        Assert.areEqual(1, info.payments.size());
        Assert.areEqual(500, info.payments[0].amount);
        Assert.areEqual('Card', info.payments[0].method);
    }

    @IsTest
    static void refundsCancelsAndRestocks() {
        Payment__c first = pay(500, 'Success');
        Payment__c second = pay(300, 'Success');
        Payment__c failed = pay(100, 'Failed');

        Test.startTest();
        OrderCancelController.cancelOrder(orderId(), ' Customer request ', 800);
        Test.stopTest();

        Order__c o = OmsTestDataFactory.reload(orderId());
        Assert.areEqual('Cancelled', o.Status__c);
        Assert.areEqual('Customer request', o.Cancel_Reason__c);
        Assert.areEqual(0, o.Paid_Amount__c);
        Assert.areEqual(10, stock());
        Map<Id, Payment__c> after = new Map<Id, Payment__c>([SELECT Status__c FROM Payment__c]);
        Assert.areEqual('Refunded', after.get(first.Id).Status__c);
        Assert.areEqual('Refunded', after.get(second.Id).Status__c);
        Assert.areEqual('Failed', after.get(failed.Id).Status__c);
        Assert.isFalse(OrderCancelController.getCancelInfo(orderId()).canCancel);
    }

    @IsTest
    static void paymentArrivingMeanwhileMustBeReviewed() {
        pay(500, 'Success');
        Assert.isTrue(cancelError('Customer request', 0).contains('have changed'));
        assertStillConfirmed(500);
    }

    @IsTest
    static void reasonIsRequired() {
        Assert.areEqual('Enter a cancel reason.', cancelError('  ', 0));
    }

    @IsTest
    static void failedCancelRollsBackTheRefund() {
        pay(500, 'Success');
        // Cancel_Reason__c holds 255 characters: the order update fails after the refund was saved.
        Assert.isNotNull(cancelError('x'.repeat(256), 500));
        assertStillConfirmed(500);
    }

    @IsTest
    static void paidOrderCannotBeCancelled() {
        pay(2000, 'Success');
        update new Order__c(Id = orderId(), Status__c = 'Paid');

        Assert.isFalse(OrderCancelController.getCancelInfo(orderId()).canCancel);
        Assert.isTrue(cancelError('Too late', 2000).contains('[OMS-VR35]'));
        Assert.areEqual(2000, OmsTestDataFactory.reload(orderId()).Paid_Amount__c);
    }

    @IsTest
    static void salesUserCancelsUnpaidOrderButCannotRefund() {
        User sales = OmsTestDataFactory.createSalesUser();
        Id oid = orderId();
        Payment__c p = pay(500, 'Success');

        System.runAs(sales) {
            OrderCancelController.CancelInfo info = OrderCancelController.getCancelInfo(oid);
            Assert.areEqual(500, info.paidAmount, 'Sales sees that money was received');
            Assert.isFalse(info.canRefund);
            Assert.areEqual(0, info.payments.size());
            Assert.areEqual('You do not have permission to refund payments.', cancelError('Customer request', 500));
        }
        assertStillConfirmed(500);

        update new Payment__c(Id = p.Id, Status__c = 'Refunded');
        System.runAs(sales) {
            OrderCancelController.cancelOrder(oid, 'Customer request', 0);
        }
        Assert.areEqual('Cancelled', OmsTestDataFactory.reload(oid).Status__c);
        Assert.areEqual(10, stock());
    }
}
