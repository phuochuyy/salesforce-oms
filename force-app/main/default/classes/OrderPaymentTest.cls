/**
 * Payments, filtered roll-up, Paid/Completed lifecycle and locking of Completed orders.
 * REQ-OMS-03, 08, 10.
 */
@IsTest
private class OrderPaymentTest {

    @TestSetup
    static void setup() {
        Account a = OmsTestDataFactory.createAccount('Payment Account');
        Inventory__c inv = OmsTestDataFactory.createStock('Laptop', 'P-LAP', 100);
        Order__c o = OmsTestDataFactory.createOrderWithItem(a.Id, inv.Product__c, 2, 1000); // total 2000
        o.Status__c = 'Confirmed';
        update o;
    }

    static Order__c order() {
        return [SELECT Id, Status__c FROM Order__c LIMIT 1];
    }

    static Payment__c pay(Id orderId, Decimal amount, String status, String txId) {
        return new Payment__c(Order__c = orderId, Amount__c = amount, Status__c = status,
            Payment_Method__c = 'Bank Transfer', Transaction_Id__c = txId);
    }

    @IsTest
    static void tc_OMS_PAY_001_paidAmountCountsOnlySuccess() {
        Id oid = order().Id;
        insert new List<Payment__c>{
            pay(oid, 500, 'Pending', 'TX-1'),
            pay(oid, 700, 'Success', 'TX-2'),
            pay(oid, 300, 'Failed', 'TX-3')
        };
        Assert.areEqual(700, OmsTestDataFactory.reload(oid).Paid_Amount__c);
    }

    @IsTest
    static void tc_OMS_PAY_002_paymentSuccessLaterIsRolledUp() {
        Id oid = order().Id;
        Payment__c p = pay(oid, 500, 'Pending', 'TX-1');
        insert p;
        p.Status__c = 'Success';
        update p;
        Assert.areEqual(500, OmsTestDataFactory.reload(oid).Paid_Amount__c);
    }

    @IsTest
    static void tc_OMS_PAY_003_amountMustBePositive() {
        String err = OmsTestDataFactory.insertError(pay(order().Id, 0, 'Pending', 'TX-0'));
        Assert.isTrue(err != null && err.contains('[OMS-VR31]'), err);
    }

    @IsTest
    static void tc_OMS_PAY_004_cannotPayDraftOrder() {
        Order__c draft = OmsTestDataFactory.createDraftOrder([SELECT Id FROM Account LIMIT 1].Id);
        String err = OmsTestDataFactory.insertError(pay(draft.Id, 100, 'Pending', 'TX-D'));
        Assert.isTrue(err != null && err.contains('[OMS-VR32]'), err);
    }

    @IsTest
    static void tc_OMS_PAY_005_partialPaymentCannotMarkPaid() {
        Order__c o = order();
        insert pay(o.Id, 1999.99, 'Success', 'TX-1');
        o.Status__c = 'Paid';
        String err = OmsTestDataFactory.updateError(o);
        Assert.isTrue(err != null && err.contains('[OMS-VR05]'), err);
    }

    @IsTest
    static void tc_OMS_PAY_006_fullPaymentAllowsPaidThenCompleted() {
        Order__c o = order();
        insert pay(o.Id, 2000, 'Success', 'TX-1');
        o.Status__c = 'Paid';
        update o;
        o.Status__c = 'Completed';
        update o;
        Assert.areEqual('Completed', OmsTestDataFactory.reload(o.Id).Status__c);
    }

    @IsTest
    static void tc_OMS_PAY_007_upsertByTransactionIdIsIdempotent() {
        Id oid = order().Id;
        upsert pay(oid, 800, 'Pending', 'GW-123') Payment__c.Transaction_Id__c;
        // The gateway resends the same transaction, now reporting Success.
        upsert new Payment__c(Transaction_Id__c = 'GW-123', Amount__c = 800, Status__c = 'Success') Payment__c.Transaction_Id__c;

        Assert.areEqual(1, [SELECT COUNT() FROM Payment__c WHERE Transaction_Id__c = 'GW-123']);
        Assert.areEqual(800, OmsTestDataFactory.reload(oid).Paid_Amount__c);
    }

    @IsTest
    static void tc_OMS_PAY_008_duplicateTransactionIdInsertFails() {
        Id oid = order().Id;
        insert pay(oid, 100, 'Success', 'GW-9');
        Database.SaveResult r = Database.insert(pay(oid, 100, 'Success', 'GW-9'), false);
        Assert.isFalse(r.isSuccess());
        Assert.areEqual(StatusCode.DUPLICATE_VALUE, r.getErrors()[0].getStatusCode());
    }

    @IsTest
    static void tc_OMS_PAY_009_completedOrderIsLocked() {
        Order__c o = order();
        insert pay(o.Id, 2000, 'Success', 'TX-1');
        o.Status__c = 'Paid';
        update o;
        o.Status__c = 'Completed';
        update o;

        o.Order_Date__c = Date.today().addDays(-10);
        String err = OmsTestDataFactory.updateError(o);
        Assert.isTrue(err != null && err.contains('[OMS-VR03]'), err);
    }

    @IsTest
    static void tc_OMS_PAY_010_paidCannotBeCancelled() {
        Order__c o = order();
        insert pay(o.Id, 2000, 'Success', 'TX-1');
        o.Status__c = 'Paid';
        update o;
        o.Status__c = 'Cancelled';
        o.Cancel_Reason__c = 'Too late';
        String err = OmsTestDataFactory.updateError(o);
        Assert.isTrue(err != null && err.contains('[OMS-VR02]'), err);
    }
}
