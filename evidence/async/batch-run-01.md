# Batch run on org – ExpireDraftOrdersBatch

- Date: 2026-12-14T17:32Z
- Seeded 250 Draft orders with Draft_Expiry_Date__c = TODAY-23 (253 expired Drafts in total, incl. 3 from API tests)
- Database.executeBatch(new ExpireDraftOrdersBatch(), 200), job 707gL00001l0GQ2QAM
- AsyncApexJob (Status, JobItemsProcessed, TotalJobItems, NumberOfErrors): Completed 2 2 0
- Orders auto-cancelled by the batch: 253
