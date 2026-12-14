/**
 * REQ-OMS-09: cancels Draft orders past Draft_Expiry_Date__c.
 * Partial success: one failing order (e.g. locked while awaiting approval) does not fail the batch;
 * cancelled and failed counts are kept across execute calls (Database.Stateful).
 */
public with sharing class ExpireDraftOrdersBatch implements Database.Batchable<SObject>, Database.Stateful {

    public static final String AUTO_CANCEL_REASON = 'Auto-cancelled: Draft expired';

    public Integer cancelledCount = 0;
    public Integer failedCount = 0;
    public List<String> errors = new List<String>();

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Status__c, Cancel_Reason__c
            FROM Order__c
            WHERE Status__c = 'Draft' AND Draft_Expiry_Date__c < TODAY
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Order__c> scope) {
        for (Order__c o : scope) {
            o.Status__c = OrderTriggerHandler.STATUS_CANCELLED;
            o.Cancel_Reason__c = AUTO_CANCEL_REASON;
        }
        List<Database.SaveResult> results = Database.update(scope, false);
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                cancelledCount++;
            } else {
                failedCount++;
                errors.add(scope[i].Id + ': ' + results[i].getErrors()[0].getMessage());
            }
        }
    }

    public void finish(Database.BatchableContext bc) {
        System.debug(LoggingLevel.INFO, 'ExpireDraftOrdersBatch: cancelled=' + cancelledCount
            + ', failed=' + failedCount + ', errors=' + errors);
    }
}
