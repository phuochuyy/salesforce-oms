/**
 * Validation Rules, Formula & Roll-up Summary, Object Relationship, Flow.
 * REQ-OMS-01, 02, 03, 04, 05, 08, 09.
 */
@IsTest
private class OrderValidationTest {

    @TestSetup
    static void setup() {
        Account a = OmsTestDataFactory.createAccount('Validation Account');
        OmsTestDataFactory.createContact(a.Id, 'Buyer A');
        Account b = OmsTestDataFactory.createAccount('Other Account');
        OmsTestDataFactory.createContact(b.Id, 'Buyer B');
        OmsTestDataFactory.createStock('Laptop', 'V-LAP', 100);
    }

    static Account acc(String name) {
        return [SELECT Id FROM Account WHERE Name = :name];
    }

    static Id productId() {
        return [SELECT Product__c FROM Inventory__c WHERE SKU__c = 'V-LAP'].Product__c;
    }

    static void assertError(String err, String code) {
        Assert.isNotNull(err, 'Expected error ' + code + ' but the DML succeeded');
        Assert.isTrue(err.contains(code), 'Expected ' + code + ', actual: ' + err);
    }

    static Order__c confirmedOrder() {
        Order__c o = OmsTestDataFactory.createOrderWithItem(acc('Validation Account').Id, productId(), 1, 1000);
        o.Status__c = 'Confirmed';
        update o;
        return o;
    }

    // ---------------- Order__c status & lifecycle

    @IsTest
    static void tc_OMS_VR_001_newOrderMustBeDraft() {
        Order__c o = new Order__c(Account__c = acc('Validation Account').Id, Status__c = 'Confirmed');
        assertError(OmsTestDataFactory.insertError(o), '[OMS-VR01]');
    }

    @IsTest
    static void tc_OMS_VR_002_statusDefaultsToDraftWhenOmitted() {
        Order__c o = new Order__c(Account__c = acc('Validation Account').Id);
        String err = OmsTestDataFactory.insertError(o);
        Assert.isNull(err, 'An omitted Status must default to Draft: ' + err);
        Assert.areEqual('Draft', OmsTestDataFactory.reload(o.Id).Status__c);
    }

    @IsTest
    static void tc_OMS_VR_003_draftToPaidIsInvalidTransition() {
        Order__c o = OmsTestDataFactory.createOrderWithItem(acc('Validation Account').Id, productId(), 1, 1000);
        o.Status__c = 'Paid';
        assertError(OmsTestDataFactory.updateError(o), '[OMS-VR02]');
    }

    @IsTest
    static void tc_OMS_VR_004_confirmedBackToDraftIsInvalid() {
        Order__c o = confirmedOrder();
        o.Status__c = 'Draft';
        assertError(OmsTestDataFactory.updateError(o), '[OMS-VR02]');
    }

    @IsTest
    static void tc_OMS_VR_005_cancelledCannotBeReopened() {
        Order__c o = OmsTestDataFactory.createDraftOrder(acc('Validation Account').Id);
        o.Status__c = 'Cancelled';
        o.Cancel_Reason__c = 'Test';
        update o;
        o.Status__c = 'Draft';
        assertError(OmsTestDataFactory.updateError(o), '[OMS-VR02]');
    }

    @IsTest
    static void tc_OMS_VR_006_cancelRequiresReason() {
        Order__c o = OmsTestDataFactory.createDraftOrder(acc('Validation Account').Id);
        o.Status__c = 'Cancelled';
        assertError(OmsTestDataFactory.updateError(o), '[OMS-VR06]');
    }

    @IsTest
    static void tc_OMS_VR_007_contactMustBelongToAccount() {
        Contact other = [SELECT Id FROM Contact WHERE LastName = 'Buyer B'];
        Order__c o = new Order__c(Account__c = acc('Validation Account').Id, Contact__c = other.Id, Status__c = 'Draft');
        assertError(OmsTestDataFactory.insertError(o), '[OMS-VR07]');
    }

    @IsTest
    static void tc_OMS_VR_008_contactOfSameAccountIsAccepted() {
        Contact own = [SELECT Id FROM Contact WHERE LastName = 'Buyer A'];
        Order__c o = new Order__c(Account__c = acc('Validation Account').Id, Contact__c = own.Id, Status__c = 'Draft');
        Assert.isNull(OmsTestDataFactory.insertError(o));
    }

    @IsTest
    static void tc_OMS_VR_009_emptyOrderCannotBeConfirmed() {
        Order__c o = OmsTestDataFactory.createDraftOrder(acc('Validation Account').Id);
        o.Status__c = 'Confirmed';
        assertError(OmsTestDataFactory.updateError(o), '[OMS-VR08]');
    }

    @IsTest
    static void tc_OMS_VR_010_accountIsRequired() {
        Order__c o = new Order__c(Status__c = 'Draft');
        String err = OmsTestDataFactory.insertError(o);
        Assert.isNotNull(err, 'Account is a required field');
    }

    @IsTest
    static void tc_OMS_REL_001_accountWithOrdersCannotBeDeleted() {
        Account a = acc('Validation Account');
        OmsTestDataFactory.createDraftOrder(a.Id);
        Database.DeleteResult r = Database.delete(a, false);
        Assert.isFalse(r.isSuccess(), 'Restrict lookup must block deleting an Account with orders');
    }

    @IsTest
    static void tc_OMS_REL_002_deleteOrderCascadesItems() {
        Order__c o = OmsTestDataFactory.createOrderWithItem(acc('Validation Account').Id, productId(), 1, 1000);
        delete o;
        Assert.areEqual(0, [SELECT COUNT() FROM Order_Item__c WHERE Order__c = :o.Id]);
    }

    // ---------------- Order_Item__c

    @IsTest
    static void tc_OMS_VR_011_discountAbove50IsRejected() {
        Order__c o = OmsTestDataFactory.createDraftOrder(acc('Validation Account').Id);
        assertError(OmsTestDataFactory.insertError(OmsTestDataFactory.newItem(o.Id, productId(), 1, 100, 50.01)), '[OMS-VR11]');
    }

    @IsTest
    static void tc_OMS_VR_012_discountExactly50IsAccepted() {
        Order__c o = OmsTestDataFactory.createDraftOrder(acc('Validation Account').Id);
        Assert.isNull(OmsTestDataFactory.insertError(OmsTestDataFactory.newItem(o.Id, productId(), 1, 100, 50)));
    }

    @IsTest
    static void tc_OMS_VR_013_negativeDiscountIsRejected() {
        Order__c o = OmsTestDataFactory.createDraftOrder(acc('Validation Account').Id);
        assertError(OmsTestDataFactory.insertError(OmsTestDataFactory.newItem(o.Id, productId(), 1, 100, -1)), '[OMS-VR11]');
    }

    @IsTest
    static void tc_OMS_VR_014_quantityMustBePositive() {
        Order__c o = OmsTestDataFactory.createDraftOrder(acc('Validation Account').Id);
        assertError(OmsTestDataFactory.insertError(OmsTestDataFactory.newItem(o.Id, productId(), 0, 100, 0)), '[OMS-VR12]');
    }

    @IsTest
    static void tc_OMS_VR_015_itemRequiresProduct() {
        Order__c o = OmsTestDataFactory.createDraftOrder(acc('Validation Account').Id);
        assertError(OmsTestDataFactory.insertError(OmsTestDataFactory.newItem(o.Id, null, 1, 100, 0)), '[OMS-VR14]');
    }

    @IsTest
    static void tc_OMS_VR_016_cannotAddItemToConfirmedOrder() {
        Order__c o = confirmedOrder();
        assertError(OmsTestDataFactory.insertError(OmsTestDataFactory.newItem(o.Id, productId(), 1, 100, 0)), '[OMS-VR13]');
    }

    @IsTest
    static void tc_OMS_VR_017_cannotEditItemOfConfirmedOrder() {
        Order__c o = confirmedOrder();
        Order_Item__c item = [SELECT Id FROM Order_Item__c WHERE Order__c = :o.Id];
        item.Quantity__c = 99;
        assertError(OmsTestDataFactory.updateError(item), '[OMS-VR13]');
    }

    // ---------------- Inventory__c

    @IsTest
    static void tc_OMS_VR_018_stockCannotBeNegative() {
        Inventory__c inv = [SELECT Id FROM Inventory__c WHERE SKU__c = 'V-LAP'];
        inv.Quantity_On_Hand__c = -1;
        assertError(OmsTestDataFactory.updateError(inv), '[OMS-VR21]');
    }

    @IsTest
    static void tc_OMS_VR_019_inventoryRequiresProduct() {
        assertError(OmsTestDataFactory.insertError(new Inventory__c(Name = 'X', SKU__c = 'V-X', Quantity_On_Hand__c = 1)), '[OMS-VR22]');
    }

    @IsTest
    static void tc_OMS_VR_020_skuMustBeUnique() {
        Inventory__c dup = new Inventory__c(Name = 'Dup', SKU__c = 'v-lap', Product__c = productId(), Quantity_On_Hand__c = 1);
        Database.SaveResult r = Database.insert(dup, false);
        Assert.isFalse(r.isSuccess(), 'SKU is unique, case-insensitive');
        Assert.areEqual(StatusCode.DUPLICATE_VALUE, r.getErrors()[0].getStatusCode());
    }

    // ---------------- Formula & Roll-up

    @IsTest
    static void tc_OMS_CALC_001_lineTotalAppliesDiscount() {
        Order__c o = OmsTestDataFactory.createDraftOrder(acc('Validation Account').Id);
        Order_Item__c item = OmsTestDataFactory.newItem(o.Id, productId(), 3, 100, 10);
        insert item;
        Assert.areEqual(270, [SELECT Line_Total__c FROM Order_Item__c WHERE Id = :item.Id].Line_Total__c);
    }

    @IsTest
    static void tc_OMS_CALC_002_totalAndCountRollUp() {
        Order__c o = OmsTestDataFactory.createDraftOrder(acc('Validation Account').Id);
        insert new List<Order_Item__c>{
            OmsTestDataFactory.newItem(o.Id, productId(), 3, 100, 10),  // 270
            OmsTestDataFactory.newItem(o.Id, productId(), 2, 1000.50, 0) // 2001
        };
        Order__c after = OmsTestDataFactory.reload(o.Id);
        Assert.areEqual(2271, after.Total_Amount__c);
        Assert.areEqual(2, after.Item_Count__c);
    }

    @IsTest
    static void tc_OMS_CALC_003_rollUpUpdatesWhenItemChanges() {
        Order__c o = OmsTestDataFactory.createOrderWithItem(acc('Validation Account').Id, productId(), 1, 1000);
        Order_Item__c item = [SELECT Id FROM Order_Item__c WHERE Order__c = :o.Id];
        item.Quantity__c = 4;
        update item;
        Assert.areEqual(4000, OmsTestDataFactory.reload(o.Id).Total_Amount__c);
    }

    @IsTest
    static void tc_OMS_CALC_004_approvalThresholdBoundary() {
        Id accId = acc('Validation Account').Id;
        Order__c atLimit = OmsTestDataFactory.createOrderWithItem(accId, productId(), 1, 50000000);
        Order__c overLimit = OmsTestDataFactory.createOrderWithItem(accId, productId(), 1, 50000000.01);
        Assert.isFalse(OmsTestDataFactory.reload(atLimit.Id).Requires_Approval__c, 'Exactly 50,000,000 needs no approval');
        Assert.isTrue(OmsTestDataFactory.reload(overLimit.Id).Requires_Approval__c);
    }

    // ---------------- Flow (before-save)

    @IsTest
    static void tc_OMS_FLOW_001_draftExpiryIsOrderDatePlus7() {
        Order__c o = new Order__c(Account__c = acc('Validation Account').Id, Status__c = 'Draft',
            Order_Date__c = Date.newInstance(2026, 1, 28));
        insert o;
        Assert.areEqual(Date.newInstance(2026, 2, 4), OmsTestDataFactory.reload(o.Id).Draft_Expiry_Date__c);
    }

    @IsTest
    static void tc_OMS_FLOW_002_explicitExpiryIsKept() {
        Order__c o = new Order__c(Account__c = acc('Validation Account').Id, Status__c = 'Draft',
            Order_Date__c = Date.today(), Draft_Expiry_Date__c = Date.today().addDays(30));
        insert o;
        Assert.areEqual(Date.today().addDays(30), OmsTestDataFactory.reload(o.Id).Draft_Expiry_Date__c);
    }

    @IsTest
    static void tc_OMS_FLOW_003_missingOrderDateUsesToday() {
        Order__c o = new Order__c(Account__c = acc('Validation Account').Id, Status__c = 'Draft');
        insert o;
        Order__c after = OmsTestDataFactory.reload(o.Id);
        Date base = after.Order_Date__c != null ? after.Order_Date__c : Date.today();
        Assert.areEqual(base.addDays(7), after.Draft_Expiry_Date__c);
    }
}
