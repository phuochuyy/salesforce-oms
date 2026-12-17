/** OrderController: product list, saving a draft, confirming it, and access of a sales user. */
@IsTest
private class OrderControllerTest {

    @TestSetup
    static void setup() {
        Account acc = OmsTestDataFactory.createAccount('Controller Test Account');
        OmsTestDataFactory.createContact(acc.Id, 'Buyer');
        OmsTestDataFactory.createStocks(
            new List<String>{ 'Laptop', 'Server' },
            new List<String>{ 'C-LAP', 'C-SRV' },
            new List<Decimal>{ 50, 3 }
        );
    }

    static Id accountId() {
        return [SELECT Id FROM Account WHERE Name = 'Controller Test Account'].Id;
    }

    static Inventory__c stock(String sku) {
        return [SELECT Id, Product__c, Quantity_On_Hand__c FROM Inventory__c WHERE SKU__c = :sku];
    }

    static OrderController.LineInput line(String sku, Decimal quantity, Decimal unitPrice, Decimal discount) {
        OrderController.LineInput l = new OrderController.LineInput();
        l.productId = stock(sku).Product__c;
        l.quantity = quantity;
        l.unitPrice = unitPrice;
        l.discount = discount;
        return l;
    }

    static String saveError(Id orderId, Id accId, List<OrderController.LineInput> lines) {
        try {
            OrderController.saveDraft(orderId, accId, null, lines);
            return null;
        } catch (AuraHandledException e) {
            return e.getMessage();
        }
    }

    static String confirmError(Id orderId) {
        try {
            OrderController.confirmOrder(orderId);
            return null;
        } catch (AuraHandledException e) {
            return e.getMessage();
        }
    }

    @IsTest
    static void getProductsSumsStockRowsAndSkipsInactive() {
        Inventory__c laptop = stock('C-LAP');
        insert new Inventory__c(Name = 'Laptop - 2nd WH', SKU__c = 'C-LAP-2', Product__c = laptop.Product__c,
            Quantity_On_Hand__c = 7);
        update new Product2(Id = stock('C-SRV').Product__c, IsActive = false);

        List<OrderController.ProductOption> options = OrderController.getProducts();

        Assert.areEqual(1, options.size());
        Assert.areEqual('Laptop', options[0].name);
        Assert.areEqual('C-LAP', options[0].productCode);
        Assert.areEqual(57, options[0].available);
    }

    @IsTest
    static void saveDraftCreatesOrderWithItems() {
        Id contactId = [SELECT Id FROM Contact WHERE LastName = 'Buyer'].Id;

        Test.startTest();
        OrderController.OrderSummary result = OrderController.saveDraft(null, accountId(), contactId,
            new List<OrderController.LineInput>{ line('C-LAP', 2, 1000, 10), line('C-SRV', 1, 500, null) });
        Test.stopTest();

        Assert.areEqual('Draft', result.status);
        Assert.areEqual(2300, result.totalAmount);
        Assert.isFalse(result.requiresApproval);
        Assert.isNotNull(result.orderNumber);
        Assert.areEqual(2, [SELECT COUNT() FROM Order_Item__c WHERE Order__c = :result.orderId]);
        Assert.areEqual(50, stock('C-LAP').Quantity_On_Hand__c, 'A draft must not move stock');
    }

    @IsTest
    static void invalidLineRollsBackTheWholeOrder() {
        String error = saveError(null, accountId(),
            new List<OrderController.LineInput>{ line('C-LAP', 1, 1000, 0), line('C-SRV', 1, 1000, 60) });

        Assert.isTrue(error != null && error.contains('Line 2: ') && error.contains('[OMS-VR11]'), error);
        Assert.areEqual(0, [SELECT COUNT() FROM Order__c], 'No order may be left behind');
    }

    @IsTest
    static void missingAccountOrLinesIsRejected() {
        Assert.areEqual('Select an account.',
            saveError(null, null, new List<OrderController.LineInput>{ line('C-LAP', 1, 1000, 0) }));
        Assert.areEqual('Add at least one order line.',
            saveError(null, accountId(), new List<OrderController.LineInput>()));
    }

    @IsTest
    static void confirmDeductsStock() {
        OrderController.OrderSummary draft = OrderController.saveDraft(null, accountId(), null,
            new List<OrderController.LineInput>{ line('C-LAP', 5, 1000, 0) });

        Test.startTest();
        OrderController.OrderSummary result = OrderController.confirmOrder(draft.orderId);
        Test.stopTest();

        Assert.areEqual('Confirmed', result.status);
        Assert.areEqual(45, stock('C-LAP').Quantity_On_Hand__c);
    }

    @IsTest
    static void shortageKeepsDraftAndCorrectedDraftCanBeConfirmed() {
        OrderController.OrderSummary draft = OrderController.saveDraft(null, accountId(), null,
            new List<OrderController.LineInput>{ line('C-SRV', 4, 1000, 0) });

        String error = confirmError(draft.orderId);
        Assert.isTrue(error != null && error.contains('[OMS-TR01]') && error.contains('need 4, available 3'), error);
        Assert.areEqual('Draft', OmsTestDataFactory.reload(draft.orderId).Status__c);

        OrderController.OrderSummary corrected = OrderController.saveDraft(draft.orderId, accountId(), null,
            new List<OrderController.LineInput>{ line('C-SRV', 3, 1000, 0) });
        Assert.areEqual(draft.orderId, corrected.orderId);
        Assert.areEqual(3000, corrected.totalAmount);
        Assert.areEqual('Confirmed', OrderController.confirmOrder(corrected.orderId).status);
        Assert.areEqual(1, [SELECT COUNT() FROM Order__c], 'Retrying must not create a second order');
        Assert.areEqual(0, stock('C-SRV').Quantity_On_Hand__c);
    }

    @IsTest
    static void failedUpdateKeepsThePreviousItems() {
        OrderController.OrderSummary draft = OrderController.saveDraft(null, accountId(), null,
            new List<OrderController.LineInput>{ line('C-LAP', 2, 1000, 0) });

        String error = saveError(draft.orderId, accountId(),
            new List<OrderController.LineInput>{ line('C-LAP', 0, 1000, 0) });

        Assert.isTrue(error != null && error.contains('[OMS-VR12]'), error);
        Assert.areEqual(2000, OmsTestDataFactory.reload(draft.orderId).Total_Amount__c);
    }

    @IsTest
    static void highValueOrderNeedsApproval() {
        OrderController.OrderSummary draft = OrderController.saveDraft(null, accountId(), null,
            new List<OrderController.LineInput>{ line('C-LAP', 1, 50000000.01, 0) });

        Assert.isTrue(draft.requiresApproval);
        String error = confirmError(draft.orderId);
        Assert.isTrue(error != null && error.contains('[OMS-VR04]'), error);
    }

    @IsTest
    static void negativePriceIsRejected() {
        String error = saveError(null, accountId(),
            new List<OrderController.LineInput>{ line('C-LAP', 1, -0.01, 0) });
        Assert.isTrue(error != null && error.contains('[OMS-VR15]'), error);

        OrderController.OrderSummary free = OrderController.saveDraft(null, accountId(), null,
            new List<OrderController.LineInput>{ line('C-LAP', 1, 0, 0) });
        Assert.areEqual(0, free.totalAmount, 'A free item is allowed');
    }

    @IsTest
    static void salesUserSubmitsAndConfirmsAfterApproval() {
        User sales = createSalesUser();
        Id accId = accountId();
        List<OrderController.LineInput> lines = new List<OrderController.LineInput>{ line('C-LAP', 2, 30000000, 0) };
        OrderController.OrderSummary order;

        System.runAs(sales) {
            order = OrderController.saveDraft(null, accId, null, lines);
            Assert.areEqual('Not Submitted', order.approvalStatus);
            order = OrderController.submitForApproval(order.orderId);
            Assert.areEqual('Pending', order.approvalStatus);
            Assert.isNotNull(saveError(order.orderId, accId, lines), 'A pending order is locked for sales');
        }

        Approval.ProcessWorkitemRequest decision = new Approval.ProcessWorkitemRequest();
        decision.setWorkitemId([
            SELECT Id FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :order.orderId
        ].Id);
        decision.setAction('Approve');
        Approval.process(decision);

        System.runAs(sales) {
            Assert.areEqual('Approved', OrderController.getOrder(order.orderId).approvalStatus);
            Assert.areEqual('Confirmed', OrderController.confirmOrder(order.orderId).status);
        }
    }

    @IsTest
    static void lowValueOrderCannotBeSubmitted() {
        OrderController.OrderSummary draft = OrderController.saveDraft(null, accountId(), null,
            new List<OrderController.LineInput>{ line('C-LAP', 1, 1000, 0) });
        Boolean rejected = false;
        try {
            OrderController.submitForApproval(draft.orderId);
        } catch (AuraHandledException e) {
            rejected = true;
        }
        Assert.isTrue(rejected, 'Only orders above the threshold enter the approval process');
        Assert.areEqual('Not Submitted', OmsTestDataFactory.reload(draft.orderId).Approval_Status__c);
    }

    @IsTest
    static void salesUserConfirmsWithoutEditAccessToStock() {
        User sales = createSalesUser();
        Id accId = accountId();
        List<OrderController.LineInput> lines = new List<OrderController.LineInput>{ line('C-LAP', 5, 1000, 10) };

        System.runAs(sales) {
            Assert.isFalse(Schema.sObjectType.Inventory__c.isUpdateable(), 'Sales must not edit stock directly');
            Assert.areEqual(2, OrderController.getProducts().size());
            OrderController.OrderSummary draft = OrderController.saveDraft(null, accId, null, lines);
            draft = OrderController.saveDraft(draft.orderId, accId, null, lines);
            Assert.areEqual(4500, draft.totalAmount);
            Assert.areEqual('Confirmed', OrderController.confirmOrder(draft.orderId).status);
        }
        Assert.areEqual(45, stock('C-LAP').Quantity_On_Hand__c);
    }

    @IsTest
    static void userWithoutPermissionSetIsBlocked() {
        User other = createUser();
        Id accId = accountId();
        List<OrderController.LineInput> lines = new List<OrderController.LineInput>{ line('C-LAP', 1, 1000, 0) };

        Boolean blocked = false;
        System.runAs(other) {
            try {
                OrderController.saveDraft(null, accId, null, lines);
            } catch (Exception e) {
                blocked = true;
            }
        }
        Assert.isTrue(blocked, 'A user without access to Order__c must not create orders');
        Assert.areEqual(0, [SELECT COUNT() FROM Order__c]);
    }

    static User createSalesUser() {
        User sales = createUser();
        insert new PermissionSetAssignment(
            AssigneeId = sales.Id,
            PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'OMS_Sales'].Id
        );
        return sales;
    }

    static User createUser() {
        String unique = 'oms' + Crypto.getRandomLong() + '@example.invalid';
        User u = new User(
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Minimum Access - Salesforce'].Id,
            LastName = 'Sales', Alias = 'omssales', Email = unique, Username = unique,
            TimeZoneSidKey = 'GMT', LocaleSidKey = 'en_US', LanguageLocaleKey = 'en_US', EmailEncodingKey = 'UTF-8'
        );
        insert u;
        return u;
    }
}
