@IsTest
public class OmsTestDataFactory {

    public static Account createAccount(String name) {
        Account a = new Account(Name = name);
        insert a;
        return a;
    }

    public static Contact createContact(Id accountId, String lastName) {
        Contact c = new Contact(LastName = lastName, AccountId = accountId);
        insert c;
        return c;
    }

    /** Creates a Product2 and one Inventory__c row; returns the Inventory (Product__c holds the product Id). */
    public static Inventory__c createStock(String productName, String sku, Decimal qty) {
        return createStocks(new List<String>{ productName }, new List<String>{ sku }, new List<Decimal>{ qty })[0];
    }

    public static List<Inventory__c> createStocks(List<String> names, List<String> skus, List<Decimal> qtys) {
        List<Product2> products = new List<Product2>();
        for (Integer i = 0; i < names.size(); i++) {
            products.add(new Product2(Name = names[i], ProductCode = skus[i], IsActive = true));
        }
        insert products;
        List<Inventory__c> stocks = new List<Inventory__c>();
        for (Integer i = 0; i < names.size(); i++) {
            stocks.add(new Inventory__c(
                Name = names[i] + ' - Main WH',
                SKU__c = skus[i],
                Product__c = products[i].Id,
                Quantity_On_Hand__c = qtys[i]
            ));
        }
        insert stocks;
        return stocks;
    }

    public static Order__c newDraftOrder(Id accountId) {
        // Status is set explicitly; whether an omitted Status defaults to Draft is a separate test case.
        return new Order__c(Account__c = accountId, Status__c = 'Draft');
    }

    public static Order__c createDraftOrder(Id accountId) {
        Order__c o = newDraftOrder(accountId);
        insert o;
        return o;
    }

    public static Order_Item__c newItem(Id orderId, Id productId, Decimal qty, Decimal unitPrice, Decimal discountPct) {
        return new Order_Item__c(
            Order__c = orderId,
            Product__c = productId,
            Quantity__c = qty,
            Unit_Price__c = unitPrice,
            Discount__c = discountPct
        );
    }

    public static Order_Item__c addItem(Id orderId, Id productId, Decimal qty, Decimal unitPrice) {
        Order_Item__c item = newItem(orderId, productId, qty, unitPrice, 0);
        insert item;
        return item;
    }

    /** Draft order with one item. */
    public static Order__c createOrderWithItem(Id accountId, Id productId, Decimal qty, Decimal unitPrice) {
        Order__c o = createDraftOrder(accountId);
        addItem(o.Id, productId, qty, unitPrice);
        return o;
    }

    public static Order__c reload(Id orderId) {
        return [
            SELECT Id, Status__c, Approval_Status__c, Inventory_Applied__c, Total_Amount__c, Item_Count__c,
                Paid_Amount__c, Requires_Approval__c, Order_Date__c, Draft_Expiry_Date__c, Cancel_Reason__c
            FROM Order__c
            WHERE Id = :orderId
        ];
    }

    public static Decimal stockOf(Id inventoryId) {
        return [SELECT Quantity_On_Hand__c FROM Inventory__c WHERE Id = :inventoryId].Quantity_On_Hand__c;
    }

    /** Returns the error message of an update, or null when it succeeds. */
    public static String updateError(SObject record) {
        Database.SaveResult r = Database.update(record, false);
        return r.isSuccess() ? null : r.getErrors()[0].getMessage();
    }

    public static String insertError(SObject record) {
        Database.SaveResult r = Database.insert(record, false);
        return r.isSuccess() ? null : r.getErrors()[0].getMessage();
    }

    /** User with only the OMS_Sales permission set. */
    public static User createSalesUser() {
        User sales = createUser();
        insert new PermissionSetAssignment(
            AssigneeId = sales.Id,
            PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'OMS_Sales'].Id
        );
        return sales;
    }

    /** User without any access to the OMS objects. */
    public static User createUser() {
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
