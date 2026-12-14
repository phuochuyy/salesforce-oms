/**
 * Bulkification & Governor Limits (REQ-OMS-11): the trigger must handle 200 records in one DML
 * with a fixed number of SOQL/DML statements that does not grow with the record count.
 */
@IsTest
private class OrderBulkTest {

    static final Integer N = 200;

    @TestSetup
    static void setup() {
        Account a = OmsTestDataFactory.createAccount('Bulk Account');
        Inventory__c inv = OmsTestDataFactory.createStock('Mouse', 'B-MOU', 1000);
        List<Order__c> orders = new List<Order__c>();
        for (Integer i = 0; i < N; i++) {
            orders.add(OmsTestDataFactory.newDraftOrder(a.Id));
        }
        insert orders;
        List<Order_Item__c> items = new List<Order_Item__c>();
        for (Order__c o : orders) {
            items.add(OmsTestDataFactory.newItem(o.Id, inv.Product__c, 4, 50, 0));
        }
        insert items;
    }

    static List<Order__c> orders() {
        return [SELECT Id, Status__c FROM Order__c ORDER BY Name];
    }

    static Decimal stock() {
        return [SELECT Quantity_On_Hand__c FROM Inventory__c WHERE SKU__c = 'B-MOU'].Quantity_On_Hand__c;
    }

    @IsTest
    static void tc_OMS_BULK_001_confirm200OrdersInOneDml() {
        List<Order__c> os = orders();
        for (Order__c o : os) {
            o.Status__c = 'Confirmed';
        }

        Test.startTest();
        Integer q0 = Limits.getQueries();
        Integer d0 = Limits.getDmlStatements();
        update os;
        Integer queries = Limits.getQueries() - q0;
        Integer dml = Limits.getDmlStatements() - d0;
        Test.stopTest();

        System.debug(LoggingLevel.INFO, 'BULK_001 SOQL=' + queries + ' DML=' + dml + ' CPU=' + Limits.getCpuTime());
        Assert.areEqual(N, [SELECT COUNT() FROM Order__c WHERE Status__c = 'Confirmed']);
        Assert.areEqual(1000 - N * 4, stock());
        Assert.isTrue(queries <= 5, 'SOQL must not grow with record count, actual: ' + queries);
        Assert.isTrue(dml <= 3, 'DML must not grow with record count, actual: ' + dml);
    }

    @IsTest
    static void tc_OMS_BULK_002_partialSuccessWhenStockRunsOut() {
        Inventory__c inv = [SELECT Id FROM Inventory__c WHERE SKU__c = 'B-MOU'];
        inv.Quantity_On_Hand__c = 600; // enough for 150 orders x 4
        update inv;
        List<Order__c> os = orders();
        for (Order__c o : os) {
            o.Status__c = 'Confirmed';
        }

        Test.startTest();
        List<Database.SaveResult> results = Database.update(os, false);
        Test.stopTest();

        Integer ok = 0;
        Integer failed = 0;
        for (Database.SaveResult r : results) {
            if (r.isSuccess()) {
                ok++;
            } else {
                failed++;
                Assert.isTrue(r.getErrors()[0].getMessage().contains('[OMS-TR01]'));
            }
        }
        Assert.areEqual(150, ok);
        Assert.areEqual(50, failed);
        Assert.areEqual(0, stock(), 'Must never deduct more than the stock on hand');
        Assert.areEqual(150, [SELECT COUNT() FROM Order__c WHERE Inventory_Applied__c = true]);
    }

    @IsTest
    static void tc_OMS_BULK_003_cancel200ConfirmedOrdersRestocksAll() {
        List<Order__c> os = orders();
        for (Order__c o : os) {
            o.Status__c = 'Confirmed';
        }
        update os;
        for (Order__c o : os) {
            o.Status__c = 'Cancelled';
            o.Cancel_Reason__c = 'Bulk cancel';
        }

        Test.startTest();
        update os;
        Test.stopTest();

        Assert.areEqual(1000, stock());
    }

    @IsTest
    static void tc_OMS_BULK_004_insert200ItemsUpdatesRollUps() {
        Account a = [SELECT Id FROM Account LIMIT 1];
        Id productId = [SELECT Product__c FROM Inventory__c LIMIT 1].Product__c;
        Order__c o = OmsTestDataFactory.createDraftOrder(a.Id);
        List<Order_Item__c> items = new List<Order_Item__c>();
        for (Integer i = 0; i < N; i++) {
            items.add(OmsTestDataFactory.newItem(o.Id, productId, 1, 10, 0));
        }

        Test.startTest();
        insert items;
        Test.stopTest();

        Order__c after = OmsTestDataFactory.reload(o.Id);
        Assert.areEqual(N, after.Item_Count__c);
        Assert.areEqual(N * 10, after.Total_Amount__c);
    }
}
