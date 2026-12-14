/**
 * Regression tests for defects found by exploratory API testing (docs/04-defects.md).
 */
@IsTest
private class DataIntegrityTest {

    @TestSetup
    static void setup() {
        OmsTestDataFactory.createAccount('Integrity Account');
        OmsTestDataFactory.createStock('Laptop', 'I-LAP', 50);
    }

    static Id accountId() {
        return [SELECT Id FROM Account LIMIT 1].Id;
    }

    static Inventory__c stock() {
        return [SELECT Id, Product__c FROM Inventory__c WHERE SKU__c = 'I-LAP'];
    }

    // DEF-OMS-001
    @IsTest
    static void tc_OMS_TR_014_confirmedOrderCannotBeDeleted() {
        Inventory__c lap = stock();
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 1, 1000);
        o.Status__c = 'Confirmed';
        update o;

        Database.DeleteResult r = Database.delete(o, false);

        Assert.isFalse(r.isSuccess());
        Assert.isTrue(r.getErrors()[0].getMessage().contains('[OMS-TR03]'));
        Assert.areEqual(49, OmsTestDataFactory.stockOf(lap.Id), 'The deducted unit stays with the order');
    }

    @IsTest
    static void tc_OMS_TR_015_draftAndCancelledOrdersCanBeDeleted() {
        Inventory__c lap = stock();
        Order__c draft = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 1, 1000);
        Order__c cancelled = OmsTestDataFactory.createOrderWithItem(accountId(), lap.Product__c, 1, 1000);
        cancelled.Status__c = 'Confirmed';
        update cancelled;
        cancelled.Status__c = 'Cancelled';
        cancelled.Cancel_Reason__c = 'Test';
        update cancelled;

        delete new List<Order__c>{ draft, cancelled };

        Assert.areEqual(0, [SELECT COUNT() FROM Order__c]);
        Assert.areEqual(50, OmsTestDataFactory.stockOf(lap.Id));
    }

    // DEF-OMS-002
    @IsTest
    static void tc_OMS_REL_003_productUsedByOrderItemCannotBeDeleted() {
        Product2 p = new Product2(Name = 'Used by item', IsActive = true);
        insert p;
        Order__c o = OmsTestDataFactory.createOrderWithItem(accountId(), p.Id, 1, 1000);

        Database.DeleteResult r = Database.delete(p, false);

        Assert.isFalse(r.isSuccess());
        Assert.isTrue(r.getErrors()[0].getMessage().contains('[OMS-TR04]'));
        Assert.isNotNull([SELECT Product__c FROM Order_Item__c WHERE Order__c = :o.Id].Product__c);
    }

    @IsTest
    static void tc_OMS_REL_004_productWithStockRowCannotBeDeleted() {
        Database.DeleteResult r = Database.delete(new Product2(Id = stock().Product__c), false);
        Assert.isFalse(r.isSuccess());
        Assert.isTrue(r.getErrors()[0].getMessage().contains('[OMS-TR04]'));
    }

    @IsTest
    static void tc_OMS_REL_005_unusedProductCanBeDeleted() {
        Product2 p = new Product2(Name = 'Unused', IsActive = true);
        insert p;
        delete p;
        Assert.areEqual(0, [SELECT COUNT() FROM Product2 WHERE Id = :p.Id]);
    }
}
