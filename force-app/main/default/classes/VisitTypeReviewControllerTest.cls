/**
 * Tests for VisitTypeReviewController.
 */
@IsTest
private class VisitTypeReviewControllerTest {

    private static final String MONTH_OLDER = '2026-08';
    private static final String MONTH_NEWER = '2026-09';

    @TestSetup
    static void makeData() {
        List<New_Patient_Visit_Type__c> records = new List<New_Patient_Visit_Type__c>();
        for (Integer i = 0; i < 3; i++) {
            records.add(new New_Patient_Visit_Type__c(
                EPIC_New_Pt_Visit_Type__c = 'ZZTEST AUG VISIT TYPE ' + i,
                PRM_Report__c = 'N',
                Upload_Month__c = MONTH_OLDER
            ));
        }
        for (Integer i = 0; i < 2; i++) {
            records.add(new New_Patient_Visit_Type__c(
                EPIC_New_Pt_Visit_Type__c = 'ZZTEST SEP VISIT TYPE ' + i,
                PRM_Report__c = 'N',
                Upload_Month__c = MONTH_NEWER
            ));
        }
        insert records;
    }

    private static List<Id> idsForMonth(String uploadMonth) {
        List<Id> ids = new List<Id>();
        for (New_Patient_Visit_Type__c r : [
            SELECT Id FROM New_Patient_Visit_Type__c WHERE Upload_Month__c = :uploadMonth
        ]) {
            ids.add(r.Id);
        }
        return ids;
    }

    @IsTest
    static void getUploadMonthsReturnsDistinctMonthsNewestFirst() {
        Test.startTest();
        List<String> months = VisitTypeReviewController.getUploadMonths();
        Test.stopTest();

        System.assertEquals(2, months.size(), 'Expected exactly the two seeded months');
        System.assertEquals(MONTH_NEWER, months[0], 'Newest month must come first');
        System.assertEquals(MONTH_OLDER, months[1], 'Older month must come second');
    }

    @IsTest
    static void getRecordsByMonthFiltersToThatMonth() {
        Test.startTest();
        List<New_Patient_Visit_Type__c> aug =
            VisitTypeReviewController.getRecordsByMonth(MONTH_OLDER);
        List<New_Patient_Visit_Type__c> sep =
            VisitTypeReviewController.getRecordsByMonth(MONTH_NEWER);
        Test.stopTest();

        System.assertEquals(3, aug.size(), 'August should return 3 records');
        System.assertEquals(2, sep.size(), 'September should return 2 records');
        for (New_Patient_Visit_Type__c r : aug) {
            System.assert(
                r.EPIC_New_Pt_Visit_Type__c.startsWith('ZZTEST AUG'),
                'Only August records should be returned'
            );
        }
        System.assert(
            aug[0].EPIC_New_Pt_Visit_Type__c <= aug[1].EPIC_New_Pt_Visit_Type__c,
            'Records should be ordered by visit type name'
        );
    }

    @IsTest
    static void getRecordsByMonthReturnsEmptyForBlankMonth() {
        System.assertEquals(
            0,
            VisitTypeReviewController.getRecordsByMonth(null).size(),
            'Null month should return an empty list'
        );
        System.assertEquals(
            0,
            VisitTypeReviewController.getRecordsByMonth('   ').size(),
            'Blank month should return an empty list'
        );
        System.assertEquals(
            0,
            VisitTypeReviewController.getRecordsByMonth('1999-01').size(),
            'Unknown month should return an empty list'
        );
    }

    @IsTest
    static void bulkUpdateSetsYAndReturnsCount() {
        List<Id> ids = idsForMonth(MONTH_OLDER);

        Test.startTest();
        Integer updated = VisitTypeReviewController.bulkUpdatePrmReport(ids, 'Y');
        Test.stopTest();

        System.assertEquals(3, updated, 'All three records should be updated');
        for (New_Patient_Visit_Type__c r : [
            SELECT PRM_Report__c FROM New_Patient_Visit_Type__c WHERE Id IN :ids
        ]) {
            System.assertEquals('Y', r.PRM_Report__c, 'PRM Report should be Y');
        }
    }

    @IsTest
    static void bulkUpdateSetsNBack() {
        List<Id> ids = idsForMonth(MONTH_NEWER);
        VisitTypeReviewController.bulkUpdatePrmReport(ids, 'Y');

        Test.startTest();
        Integer updated = VisitTypeReviewController.bulkUpdatePrmReport(ids, 'N');
        Test.stopTest();

        System.assertEquals(2, updated, 'Both records should be updated back to N');
        for (New_Patient_Visit_Type__c r : [
            SELECT PRM_Report__c FROM New_Patient_Visit_Type__c WHERE Id IN :ids
        ]) {
            System.assertEquals('N', r.PRM_Report__c, 'PRM Report should be N');
        }
    }

    @IsTest
    static void bulkUpdateDeduplicatesIds() {
        List<Id> ids = idsForMonth(MONTH_NEWER);
        List<Id> withDupes = new List<Id>(ids);
        withDupes.addAll(ids);

        Test.startTest();
        Integer updated = VisitTypeReviewController.bulkUpdatePrmReport(withDupes, 'Y');
        Test.stopTest();

        System.assertEquals(2, updated, 'Duplicate ids should collapse to one update each');
    }

    @IsTest
    static void bulkUpdateWithNoIdsReturnsZero() {
        System.assertEquals(
            0,
            VisitTypeReviewController.bulkUpdatePrmReport(new List<Id>(), 'Y'),
            'Empty id list should be a no-op'
        );
        System.assertEquals(
            0,
            VisitTypeReviewController.bulkUpdatePrmReport(null, 'Y'),
            'Null id list should be a no-op'
        );
    }

    @IsTest
    static void bulkUpdateIgnoresIdsFromOtherObjects() {
        List<Id> ids = new List<Id>{ UserInfo.getUserId() };

        Test.startTest();
        Integer updated = VisitTypeReviewController.bulkUpdatePrmReport(ids, 'Y');
        Test.stopTest();

        System.assertEquals(0, updated, 'Ids from another object should be ignored');
    }

    @IsTest
    static void bulkUpdateRejectsInvalidValue() {
        List<Id> ids = idsForMonth(MONTH_OLDER);
        Boolean threw = false;
        String message = '';

        Test.startTest();
        try {
            VisitTypeReviewController.bulkUpdatePrmReport(ids, 'MAYBE');
        } catch (AuraHandledException e) {
            threw = true;
            message = e.getMessage();
        }
        Test.stopTest();

        System.assert(threw, 'An invalid value must throw AuraHandledException');
        System.assert(
            message.contains('Y or N'),
            'The message should explain the allowed values, got: ' + message
        );
        for (New_Patient_Visit_Type__c r : [
            SELECT PRM_Report__c FROM New_Patient_Visit_Type__c WHERE Id IN :ids
        ]) {
            System.assertEquals('N', r.PRM_Report__c, 'Nothing should have changed');
        }
    }

    @IsTest
    static void bulkUpdateRejectsBlankValue() {
        List<Id> ids = idsForMonth(MONTH_OLDER);
        Boolean threw = false;
        try {
            VisitTypeReviewController.bulkUpdatePrmReport(ids, null);
        } catch (AuraHandledException e) {
            threw = true;
        }
        System.assert(threw, 'A blank value must throw AuraHandledException');
    }
}