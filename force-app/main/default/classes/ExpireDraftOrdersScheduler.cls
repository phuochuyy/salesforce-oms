/**
 * Schedules ExpireDraftOrdersBatch daily, at 1 AM in the time zone of the user who schedules it.
 * scripts/setup-org.sh calls scheduleDaily(); calling it again keeps the existing job.
 */
public with sharing class ExpireDraftOrdersScheduler implements Schedulable {

    public static final String JOB_NAME = 'OMS - Expire Draft Orders';
    public static final String DAILY_1AM = '0 0 1 * * ?';

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new ExpireDraftOrdersBatch(), 200);
    }

    public static Id scheduleDaily() {
        return scheduleDaily(JOB_NAME);
    }

    /** Tests pass their own name, so they never depend on the job that is really scheduled on the org. */
    @TestVisible
    private static Id scheduleDaily(String jobName) {
        List<CronTrigger> existing = [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :jobName LIMIT 1];
        return existing.isEmpty()
            ? System.schedule(jobName, DAILY_1AM, new ExpireDraftOrdersScheduler())
            : existing[0].Id;
    }
}
