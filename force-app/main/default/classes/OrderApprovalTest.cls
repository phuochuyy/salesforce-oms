/**
 * Approval Process High_Value_Order_Approval (REQ-OMS-07).
 */
@IsTest
private class OrderApprovalTest {

    @TestSetup
    static void setup() {
        Account a = OmsTestDataFactory.createAccount('Approval Account');
        Inventory__c inv = OmsTestDataFactory.createStock('Server', 'A-SRV', 10);
        // 2 x 30,000,000 = 60,000,000 > threshold
        OmsTestDataFactory.createOrderWithItem(a.Id, inv.Product__c, 2, 30000000);
    }

    static Order__c order() {
        return [SELECT Id, Status__c FROM Order__c LIMIT 1];
    }

    static Approval.ProcessResult submit(Id orderId) {
        Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
        req.setObjectId(orderId);
        req.setComments('High value order');
        return Approval.process(req);
    }

    static Approval.ProcessResult decide(Id orderId, String action) {
        Id workItemId = [
            SELECT Id FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :orderId LIMIT 1
        ].Id;
        Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
        req.setWorkitemId(workItemId);
        req.setAction(action);
        req.setComments(action + ' by manager');
        return Approval.process(req);
    }

    @IsTest
    static void tc_OMS_APR_001_highValueOrderNeedsApprovalToConfirm() {
        Order__c o = order();
        o.Status__c = 'Confirmed';
        String err = OmsTestDataFactory.updateError(o);
        Assert.isTrue(err != null && err.contains('[OMS-VR04]'), err);
    }

    @IsTest
    static void tc_OMS_APR_002_submitSetsPendingAndLocks() {
        Id oid = order().Id;
        Approval.ProcessResult r = submit(oid);
        Assert.isTrue(r.isSuccess());
        Assert.areEqual('Pending', OmsTestDataFactory.reload(oid).Approval_Status__c);
        Assert.isTrue(Approval.isLocked(oid), 'The order is locked while awaiting approval');
    }

    @IsTest
    static void tc_OMS_APR_003_approveThenConfirmSucceeds() {
        Id oid = order().Id;
        submit(oid);
        Approval.ProcessResult r = decide(oid, 'Approve');
        Assert.isTrue(r.isSuccess());

        Order__c o = OmsTestDataFactory.reload(oid);
        Assert.areEqual('Approved', o.Approval_Status__c);
        Assert.isFalse(Approval.isLocked(oid), 'Unlocked after approval so it can be confirmed');

        o.Status__c = 'Confirmed';
        update o;
        Assert.areEqual('Confirmed', OmsTestDataFactory.reload(oid).Status__c);
    }

    @IsTest
    static void tc_OMS_APR_004_rejectedOrderCannotConfirm() {
        Id oid = order().Id;
        submit(oid);
        decide(oid, 'Reject');

        Order__c o = OmsTestDataFactory.reload(oid);
        Assert.areEqual('Rejected', o.Approval_Status__c);
        o.Status__c = 'Confirmed';
        String err = OmsTestDataFactory.updateError(o);
        Assert.isTrue(err != null && err.contains('[OMS-VR04]'), err);
    }

    @IsTest
    static void tc_OMS_APR_005_lowValueOrderIsNotEligible() {
        Account a = [SELECT Id FROM Account LIMIT 1];
        Id productId = [SELECT Product__c FROM Inventory__c LIMIT 1].Product__c;
        Order__c small = OmsTestDataFactory.createOrderWithItem(a.Id, productId, 1, 1000);
        Boolean rejected = false;
        try {
            submit(small.Id);
        } catch (Exception e) {
            rejected = e.getMessage().contains('NO_APPLICABLE_PROCESS');
        }
        Assert.isTrue(rejected, 'Orders under the threshold do not enter the approval process');
    }

    @IsTest
    static void tc_OMS_APR_006_totalChangeAfterApprovalResetsApproval() {
        Id oid = order().Id;
        submit(oid);
        decide(oid, 'Approve');

        Id productId = [SELECT Product__c FROM Inventory__c LIMIT 1].Product__c;
        OmsTestDataFactory.addItem(oid, productId, 1, 1000);

        Assert.areEqual('Not Submitted', OmsTestDataFactory.reload(oid).Approval_Status__c,
            'A total change after approval requires a new approval');
    }

    @IsTest
    static void tc_OMS_APR_007_recallResetsStatus() {
        Id oid = order().Id;
        submit(oid);
        decide(oid, 'Removed');
        Assert.areEqual('Not Submitted', OmsTestDataFactory.reload(oid).Approval_Status__c);
    }
}
