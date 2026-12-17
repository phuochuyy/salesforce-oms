/**
 * Asynchronous Apex: Batch + Schedulable that cancel expired Draft orders (REQ-OMS-09).
 */
@IsTest
private class ExpireDraftOrdersBatchTest {

    @TestSetup
    static void setup() {
        Account a = OmsTestDataFactory.createAccount('Batch Account');
        Inventory__c inv = OmsTestDataFactory.createStock('Laptop', 'E-LAP', 100);
        Date yesterday = Date.today().addDays(-1);

        List<Order__c> orders = new List<Order__c>{
            new Order__c(Account__c = a.Id, Status__c = 'Draft', Draft_Expiry_Date__c = yesterday),             // 0 expired
            new Order__c(Account__c = a.Id, Status__c = 'Draft', Draft_Expiry_Date__c = Date.today()),          // 1 expires today → not cancelled yet
            new Order__c(Account__c = a.Id, Status__c = 'Draft', Draft_Expiry_Date__c = Date.today().addDays(3)), // 2 not expired
            new Order__c(Account__c = a.Id, Status__c = 'Draft', Draft_Expiry_Date__c = yesterday)              // 3 will be confirmed
        };
        insert orders;
        OmsTestDataFactory.addItem(orders[3].Id, inv.Product__c, 1, 1000);
        orders[3].Status__c = 'Confirmed';
        update orders[3];
    }

    @IsTest
    static void tc_OMS_ASYNC_001_onlyExpiredDraftsAreCancelled() {
        Test.startTest();
        ExpireDraftOrdersBatch job = new ExpireDraftOrdersBatch();
        Database.executeBatch(job, 200);
        Test.stopTest();

        List<Order__c> cancelled = [SELECT Id, Cancel_Reason__c FROM Order__c WHERE Status__c = 'Cancelled'];
        Assert.areEqual(1, cancelled.size(), 'Only Draft orders that expired before today are cancelled');
        Assert.areEqual(ExpireDraftOrdersBatch.AUTO_CANCEL_REASON, cancelled[0].Cancel_Reason__c);
        Assert.areEqual(2, [SELECT COUNT() FROM Order__c WHERE Status__c = 'Draft']);
        Assert.areEqual(1, [SELECT COUNT() FROM Order__c WHERE Status__c = 'Confirmed']);
    }

    /**
     * A test method may call executeBatch only once, so 251 records are processed in one scope
     * (batch size 300); the DML inside still runs the trigger in 2 chunks (200 + 51).
     * A real multi-scope run is verified on the org (evidence/async).
     */
    @IsTest
    static void tc_OMS_ASYNC_002_batch251RecordsInOneScope() {
        Account a = [SELECT Id FROM Account LIMIT 1];
        List<Order__c> many = new List<Order__c>();
        for (Integer i = 0; i < 250; i++) {
            many.add(new Order__c(Account__c = a.Id, Status__c = 'Draft', Draft_Expiry_Date__c = Date.today().addDays(-2)));
        }
        insert many;

        Test.startTest();
        Database.executeBatch(new ExpireDraftOrdersBatch(), 300);
        Test.stopTest();

        Assert.areEqual(251, [SELECT COUNT() FROM Order__c WHERE Status__c = 'Cancelled']);
    }

    @IsTest
    static void tc_OMS_ASYNC_003_lockedOrderWaitingApproval() {
        // Expired Draft order that is awaiting approval (record locked).
        Account a = [SELECT Id FROM Account LIMIT 1];
        Id productId = [SELECT Product__c FROM Inventory__c LIMIT 1].Product__c;
        Order__c big = new Order__c(Account__c = a.Id, Status__c = 'Draft', Draft_Expiry_Date__c = Date.today().addDays(-1));
        insert big;
        OmsTestDataFactory.addItem(big.Id, productId, 2, 30000000);
        Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
        req.setObjectId(big.Id);
        Approval.process(req);
        Assert.isTrue(Approval.isLocked(big.Id));

        Test.startTest();
        ExpireDraftOrdersBatch job = new ExpireDraftOrdersBatch();
        Database.executeBatch(job, 200);
        Test.stopTest();

        // Observed: an admin (Modify All Data) can edit locked records, so the pending order is cancelled.
        Order__c after = OmsTestDataFactory.reload(big.Id);
        System.debug(LoggingLevel.INFO, 'ASYNC_003 status after batch = ' + after.Status__c);
        Assert.areEqual('Cancelled', after.Status__c);
    }

    @IsTest
    static void tc_OMS_ASYNC_004_schedulerRegistersDailyJob() {
        String jobName = 'Test - Expire Draft Orders';

        Test.startTest();
        Id jobId = ExpireDraftOrdersScheduler.scheduleDaily(jobName);
        Id secondId = ExpireDraftOrdersScheduler.scheduleDaily(jobName);
        Test.stopTest();

        Assert.areEqual(jobId, secondId, 'Scheduling again must keep the existing job');

        CronTrigger ct = [SELECT CronExpression, State FROM CronTrigger WHERE Id = :jobId];
        Assert.areEqual(ExpireDraftOrdersScheduler.DAILY_1AM, ct.CronExpression);
    }
}
