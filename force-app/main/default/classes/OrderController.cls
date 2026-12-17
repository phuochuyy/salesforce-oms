/**
 * Apex API of the "New Order" screen (LWC orderCreator).
 *
 * Saving a draft and confirming it are two separate calls, i.e. two transactions: when confirming
 * fails (no stock, approval missing) the draft is kept and the user can correct it.
 * Business rules stay in validation rules, OrderTriggerHandler and InventoryService.
 * Queries and DML run in user mode, so object, field and record access of the user is enforced.
 */
public with sharing class OrderController {

    public class ProductOption {
        @AuraEnabled public Id productId;
        @AuraEnabled public String name;
        @AuraEnabled public String productCode;
        @AuraEnabled public Decimal available;
    }

    public class LineInput {
        @AuraEnabled public Id productId { get; set; }
        @AuraEnabled public Decimal quantity { get; set; }
        @AuraEnabled public Decimal unitPrice { get; set; }
        /** Percent value as typed by the user: 10 means 10%. */
        @AuraEnabled public Decimal discount { get; set; }
    }

    public class OrderSummary {
        @AuraEnabled public Id orderId;
        @AuraEnabled public String orderNumber;
        @AuraEnabled public String status;
        @AuraEnabled public Decimal totalAmount;
        @AuraEnabled public Boolean requiresApproval;
        @AuraEnabled public String approvalStatus;
    }

    /** Active products that have stock rows; a product stored in several rows is summed. */
    @AuraEnabled(cacheable=true)
    public static List<ProductOption> getProducts() {
        List<ProductOption> options = new List<ProductOption>();
        for (AggregateResult row : [
            SELECT Product__c productId, Product__r.Name productName, Product__r.ProductCode productCode,
                SUM(Quantity_On_Hand__c) available
            FROM Inventory__c
            WHERE Product__r.IsActive = TRUE
            WITH USER_MODE
            GROUP BY Product__c, Product__r.Name, Product__r.ProductCode
            ORDER BY Product__r.Name
            LIMIT 1000
        ]) {
            ProductOption option = new ProductOption();
            option.productId = (Id) row.get('productId');
            option.name = (String) row.get('productName');
            option.productCode = (String) row.get('productCode');
            option.available = (Decimal) row.get('available');
            options.add(option);
        }
        return options;
    }

    /**
     * Creates a draft order, or updates the draft when orderId is given (its items are replaced).
     * The order and its items are saved together or not at all.
     */
    @AuraEnabled
    public static OrderSummary saveDraft(Id orderId, Id accountId, Id contactId, List<LineInput> lines) {
        if (accountId == null) {
            throw userError('Select an account.');
        }
        if (lines == null || lines.isEmpty()) {
            throw userError('Add at least one order line.');
        }

        Savepoint sp = Database.setSavepoint();
        Boolean savingItems = false;
        try {
            Order__c order = new Order__c(Id = orderId, Account__c = accountId, Contact__c = contactId);
            if (orderId == null) {
                order.Status__c = OrderTriggerHandler.STATUS_DRAFT;
                insert as user order;
            } else {
                update as user order;
                delete as user [SELECT Id FROM Order_Item__c WHERE Order__c = :orderId WITH USER_MODE];
            }

            List<Order_Item__c> items = new List<Order_Item__c>();
            for (LineInput line : lines) {
                items.add(new Order_Item__c(
                    Order__c = order.Id,
                    Product__c = line.productId,
                    Quantity__c = line.quantity,
                    Unit_Price__c = line.unitPrice,
                    Discount__c = line.discount == null ? 0 : line.discount
                ));
            }
            savingItems = true;
            insert as user items;
            return summarize(order.Id);
        } catch (DmlException e) {
            Database.rollback(sp);
            throw userError(describe(e, savingItems));
        }
    }

    /** Moves a draft to Confirmed; the order trigger checks and deducts the stock. */
    @AuraEnabled
    public static OrderSummary confirmOrder(Id orderId) {
        try {
            update as user new Order__c(Id = orderId, Status__c = OrderTriggerHandler.STATUS_CONFIRMED);
            return summarize(orderId);
        } catch (DmlException e) {
            throw userError(describe(e, false));
        }
    }

    /** Sends a high-value draft to the approval process; the order is locked until a manager decides. */
    @AuraEnabled
    public static OrderSummary submitForApproval(Id orderId) {
        try {
            Approval.ProcessSubmitRequest request = new Approval.ProcessSubmitRequest();
            request.setObjectId(summarize(orderId).orderId); // fails when the user cannot see the order
            Approval.process(request);
            return summarize(orderId);
        } catch (DmlException e) {
            throw userError(describe(e, false));
        }
    }

    /** Current state of an order, e.g. to see whether a manager has decided. Not cached on purpose. */
    @AuraEnabled
    public static OrderSummary getOrder(Id orderId) {
        return summarize(orderId);
    }

    private static OrderSummary summarize(Id orderId) {
        Order__c order = [
            SELECT Id, Name, Status__c, Total_Amount__c, Requires_Approval__c, Approval_Status__c
            FROM Order__c
            WHERE Id = :orderId
            WITH USER_MODE
        ];
        OrderSummary summary = new OrderSummary();
        summary.orderId = order.Id;
        summary.orderNumber = order.Name;
        summary.status = order.Status__c;
        summary.totalAmount = order.Total_Amount__c;
        summary.requiresApproval = order.Requires_Approval__c;
        summary.approvalStatus = order.Approval_Status__c;
        return summary;
    }

    /** One message per failed row; item errors are prefixed with the line number shown on screen. */
    private static String describe(DmlException e, Boolean withLineNumber) {
        List<String> messages = new List<String>();
        for (Integer i = 0; i < e.getNumDml(); i++) {
            String prefix = withLineNumber ? 'Line ' + (e.getDmlIndex(i) + 1) + ': ' : '';
            messages.add(prefix + e.getDmlMessage(i));
        }
        return String.join(messages, '\n');
    }

    private static AuraHandledException userError(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message); // without this, getMessage() returns "Script-thrown exception" in Apex tests
        return e;
    }
}
