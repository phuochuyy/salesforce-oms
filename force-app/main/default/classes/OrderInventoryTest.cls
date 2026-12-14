/**
 * Apex Trigger & Class, Transaction & Rollback, Order of Execution: stock logic.
 * REQ-OMS-05, 06, 08, 12. Method names start with the test case ID used in docs/03-test-cases.csv.
 */
@IsTest
private class OrderInventoryTest {

    @TestSetup
    static void setup() {
        OmsTestDataFactory.createAccount('Inventory Test Account');
        OmsTestDataFactory.createStocks(
            new List<String>{ 'Laptop', 'Mouse', 'Server', 'Out Of Stock' },
            new List<String>{ 'T-LAP', 'T-MOU', 'T-SRV', 'T-OOS' },
            new List<Decimal>{ 50, 500, 3, 0 }
        );
    }

    static Id accountId() {
        return [SELECT Id FROM Account LIMIT 1].Id;
    }

    static Inventory__c stock(String sku) {
        return [SELECT Id, Product__c, Quantity_On_Hand__c FROM Inventory__c WHERE SKU__c = :sku];
    }

    static Order__c confirm(Order__c o) {
        o.Status__c = 'Confirmed';
        return o;
    }

    @IsTest
    static void tc_OMS_TR_001_confirmDeductsStock() {
        Inventory__c lap = stock('T-LAP');
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 5, 1000);

        Test.startTest();
        update confirm(o);
        Test.stopTest();

        Order__c after = OmsTestDataFactory.reload(o.Id);
        Assert.areEqual('Confirmed', after.Status__c);
        Assert.isTrue(after.Inventory_Applied__c, 'Inventory_Applied__c must be set once stock is deducted');
        Assert.areEqual(45, OmsTestDataFactory.stockOf(lap.Id));
    }

    @IsTest
    static void tc_OMS_TR_002_insufficientStockBlocksConfirm() {
        Inventory__c srv = stock('T-SRV');
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), srv.Product__c, 5, 1000);

        String err = OmsTestDataFactory.updateError(confirm(o));

        Assert.isNotNull(err, 'Confirming without enough stock must be blocked');
        Assert.isTrue(err.contains('[OMS-TR01]'), err);
        Assert.isTrue(err.contains('need 5, available 3'), err);
        Assert.areEqual('Draft', OmsTestDataFactory.reload(o.Id).Status__c);
        Assert.areEqual(3, OmsTestDataFactory.stockOf(srv.Id));
    }

    @IsTest
    static void tc_OMS_TR_003_zeroStockBlocksConfirm() {
        Inventory__c oos = stock('T-OOS');
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), oos.Product__c, 1, 1000);

        String err = OmsTestDataFactory.updateError(confirm(o));

        Assert.isTrue(err != null && err.contains('[OMS-TR01]'), err);
        Assert.areEqual(0, OmsTestDataFactory.stockOf(oos.Id));
    }

    @IsTest
    static void tc_OMS_TR_004_productWithoutInventoryBlocksConfirm() {
        Product2 p = new Product2(Name = 'No Stock Row', IsActive = true);
        insert p;
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), p.Id, 1, 1000);

        String err = OmsTestDataFactory.updateError(confirm(o));

        Assert.isTrue(err != null && err.contains('[OMS-TR01]'), err);
    }

    @IsTest
    static void tc_OMS_TR_005_sameProductOnTwoLinesIsAggregated() {
        Inventory__c lap = stock('T-LAP');
        Order__c o = OmsTestDataFactory.createDraftOrder(accountId());
        insert new List<Order_Item__c>{
            OmsTestDataFactory.newItem(o.Id, lap.Product__c, 30, 1000, 0),
            OmsTestDataFactory.newItem(o.Id, lap.Product__c, 30, 1000, 0)
        };

        String err = OmsTestDataFactory.updateError(confirm(o));

        Assert.isTrue(err != null && err.contains('need 60, available 50'), 'Two lines of the same product must be summed: ' + err);
        Assert.areEqual(50, OmsTestDataFactory.stockOf(lap.Id));
    }

    @IsTest
    static void tc_OMS_TR_006_cancelConfirmedRestoresStock() {
        Inventory__c lap = stock('T-LAP');
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 10, 1000);
        update confirm(o);
        Assert.areEqual(40, OmsTestDataFactory.stockOf(lap.Id));

        Test.startTest();
        o.Status__c = 'Cancelled';
        o.Cancel_Reason__c = 'Customer changed mind';
        update o;
        Test.stopTest();

        Order__c after = OmsTestDataFactory.reload(o.Id);
        Assert.isFalse(after.Inventory_Applied__c);
        Assert.areEqual(50, OmsTestDataFactory.stockOf(lap.Id));
    }

    @IsTest
    static void tc_OMS_TR_007_cancelDraftDoesNotTouchStock() {
        Inventory__c lap = stock('T-LAP');
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 10, 1000);

        o.Status__c = 'Cancelled';
        o.Cancel_Reason__c = 'Duplicate order';
        update o;

        Assert.areEqual(50, OmsTestDataFactory.stockOf(lap.Id));
    }

    @IsTest
    static void tc_OMS_TR_008_resaveConfirmedOrderDoesNotDeductTwice() {
        Inventory__c lap = stock('T-LAP');
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 10, 1000);
        update confirm(o);

        // Retry the same Confirm, then edit another field.
        update confirm(o);
        o.Order_Date__c = Date.today().addDays(-1);
        update o;

        Assert.areEqual(40, OmsTestDataFactory.stockOf(lap.Id), 'Stock must be deducted only once');
    }

    @IsTest
    static void tc_OMS_TR_009_manualFlagChangeIsIgnored() {
        Inventory__c lap = stock('T-LAP');
        Order__c draft = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 10, 1000);
        Order__c confirmed = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 10, 1000);
        update confirm(confirmed);

        draft.Inventory_Applied__c = true;      // would make a later Confirm skip the deduction
        confirmed.Inventory_Applied__c = false; // would make a later Cancel skip the restock
        update new List<Order__c>{ draft, confirmed };

        Assert.isFalse(OmsTestDataFactory.reload(draft.Id).Inventory_Applied__c);
        Assert.isTrue(OmsTestDataFactory.reload(confirmed.Id).Inventory_Applied__c);
        Assert.areEqual(40, OmsTestDataFactory.stockOf(lap.Id));
    }

    @IsTest
    static void tc_OMS_TR_010_twoOrdersCompeteForSameStockInOneDml() {
        Inventory__c srv = stock('T-SRV'); // 3
        Order__c a = OmsTestDataFactory.createOrderWithItem(accountId(), srv.Product__c, 2, 1000);
        Order__c b = OmsTestDataFactory.createOrderWithItem(accountId(), srv.Product__c, 2, 1000);

        List<Database.SaveResult> results = Database.update(new List<Order__c>{ confirm(a), confirm(b) }, false);

        Assert.isTrue(results[0].isSuccess(), 'The first order in the batch reserves stock first');
        Assert.isFalse(results[1].isSuccess());
        Assert.isTrue(results[1].getErrors()[0].getMessage().contains('[OMS-TR01]'));
        Assert.areEqual(1, OmsTestDataFactory.stockOf(srv.Id));
    }

    @IsTest
    static void tc_OMS_TR_011_deleteItemOfConfirmedOrderIsBlocked() {
        Inventory__c lap = stock('T-LAP');
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 10, 1000);
        update confirm(o);
        Order_Item__c item = [SELECT Id FROM Order_Item__c WHERE Order__c = :o.Id];

        Database.DeleteResult r = Database.delete(item, false);

        Assert.isFalse(r.isSuccess());
        Assert.isTrue(r.getErrors()[0].getMessage().contains('[OMS-TR02]'));
    }

    @IsTest
    static void tc_OMS_TR_012_deleteItemOfDraftOrderIsAllowed() {
        Inventory__c lap = stock('T-LAP');
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 10, 1000);
        Order_Item__c item = [SELECT Id FROM Order_Item__c WHERE Order__c = :o.Id];

        delete item;

        Order__c after = OmsTestDataFactory.reload(o.Id);
        Assert.areEqual(0, after.Item_Count__c);
        Assert.areEqual(0, after.Total_Amount__c);
    }

    @IsTest
    static void tc_OMS_TR_013_stockSpreadOverTwoInventoryRows() {
        Inventory__c srv = stock('T-SRV'); // 3
        insert new Inventory__c(Name = 'Server - WH2', SKU__c = 'T-SRV-2', Product__c = srv.Product__c, Quantity_On_Hand__c = 2);
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), srv.Product__c, 4, 1000);

        update confirm(o);

        AggregateResult total = [SELECT SUM(Quantity_On_Hand__c) q FROM Inventory__c WHERE Product__c = :srv.Product__c];
        Assert.areEqual(1, (Decimal) total.get('q'));
    }

    @IsTest
    static void tc_OMS_OE_001_validationFailureAfterReserveLeavesStockUnchanged() {
        // High-value order, not approved: the before trigger reserves stock, then VR04 blocks the save.
        Inventory__c lap = stock('T-LAP');
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 2, 30000000);

        String err = OmsTestDataFactory.updateError(confirm(o));

        Assert.isTrue(err != null && err.contains('[OMS-VR04]'), err);
        Assert.areEqual(50, OmsTestDataFactory.stockOf(lap.Id), 'The after trigger never ran, so stock is unchanged');
        Assert.isFalse(OmsTestDataFactory.reload(o.Id).Inventory_Applied__c);
    }

    @IsTest
    static void tc_OMS_TX_001_savepointRollbackRestoresStock() {
        Inventory__c lap = stock('T-LAP');
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 10, 1000);

        Savepoint sp = Database.setSavepoint();
        update confirm(o);
        Assert.areEqual(40, OmsTestDataFactory.stockOf(lap.Id));
        Database.rollback(sp);

        Assert.areEqual(50, OmsTestDataFactory.stockOf(lap.Id));
        Assert.areEqual('Draft', OmsTestDataFactory.reload(o.Id).Status__c);
    }

    @IsTest
    static void tc_OMS_TX_002_allOrNoneFailsWholeBatch() {
        Inventory__c lap = stock('T-LAP');
        Inventory__c srv = stock('T-SRV');
        Order__c ok = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 1, 1000);
        Order__c bad = OmsTestDataFactory.createOrderWithItem(accountId(), srv.Product__c, 99, 1000);

        Boolean threw = false;
        try {
            update new List<Order__c>{ confirm(ok), confirm(bad) };
        } catch (DmlException e) {
            threw = true;
        }

        Assert.isTrue(threw);
        Assert.areEqual('Draft', OmsTestDataFactory.reload(ok.Id).Status__c, 'allOrNone: the valid order is rolled back too');
        Assert.areEqual(50, OmsTestDataFactory.stockOf(lap.Id));
    }
}
