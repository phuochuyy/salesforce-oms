/**
 * Schedules ExpireDraftOrdersBatch daily.
 * Anonymous Apex: ExpireDraftOrdersScheduler.scheduleDaily();
 */
public with sharing class ExpireDraftOrdersScheduler implements Schedulable {

    public static final String JOB_NAME = 'OMS - Expire Draft Orders';
    public static final String DAILY_1AM = '0 0 1 * * ?';

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new ExpireDraftOrdersBatch(), 200);
    }

    public static Id scheduleDaily() {
        return System.schedule(JOB_NAME, DAILY_1AM, new ExpireDraftOrdersScheduler());
    }
}
