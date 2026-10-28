@IsTest
private class SimilarResolvedCasesControllerTest {

    private static final String SUBMARKET = 'Downtown Orlando';

    @TestSetup
    static void setup() {
        Account facility = new Account(Name = 'TEST SRC Facility');
        Account otherFacility = new Account(Name = 'TEST SRC Other Facility');
        insert new List<Account>{ facility, otherFacility };

        List<Objection__c> catalog = new List<Objection__c>{
            new Objection__c(Name = 'Insurance'),
            new Objection__c(Name = 'Records')
        };
        insert catalog;
        Id insurance = catalog[0].Id;
        Id records = catalog[1].Id;

        Id rt = Schema.SObjectType.Case.getRecordTypeInfosByDeveloperName().get('Provider_Objection').getRecordTypeId();
        insert new List<Case>{
            // The Case being viewed.
            newCase(rt, 'Current', 'New', insurance, 'Florida', facility.Id, SUBMARKET),
            // Matches, one per rank.
            newCase(rt, 'Same facility', 'Resolved', insurance, 'Florida', facility.Id, 'Elsewhere'),
            newCase(rt, 'Same submarket', 'Resolved', insurance, 'Florida', otherFacility.Id, SUBMARKET),
            newCase(rt, 'Same region', 'Resolved', insurance, 'Florida', otherFacility.Id, 'Elsewhere'),
            // Not matches.
            newCase(rt, 'Other category', 'Resolved', records, 'Florida', facility.Id, SUBMARKET),
            newCase(rt, 'Other region', 'Resolved', insurance, 'Alabama', facility.Id, SUBMARKET),
            newCase(rt, 'No action', 'Closed - No Action', insurance, 'Florida', facility.Id, SUBMARKET),
            newCase(rt, 'Still open', 'In Progress', insurance, 'Florida', facility.Id, SUBMARKET),
            // No category, so it can't be matched.
            newCase(rt, 'Uncategorised', 'New', null, 'Florida', facility.Id, SUBMARKET)
        };
    }

    private static Case newCase(Id rt, String subject, String status, Id objection, String region, Id facility, String subMarket) {
        Boolean closed = status == 'Resolved' || status == 'Closed - No Action';
        return new Case(RecordTypeId = rt, Subject = subject, Status = status, Objection__c = objection,
                        Region__c = region, Facility__c = facility, SubMarket__c = subMarket,
                        Resolution__c = closed ? 'Resolved - Fixed' : null,
                        Resolution_Notes__c = closed ? 'Notes for ' + subject : null);
    }

    private static Id caseId(String subject) {
        return [SELECT Id FROM Case WHERE Subject = :subject].Id;
    }

    @IsTest
    static void ranksClosestMatchesFirst() {
        Test.startTest();
        SimilarResolvedCasesController.SimilarCasesResult r =
            SimilarResolvedCasesController.getSimilarResolvedCases(caseId('Current'), null);
        Test.stopTest();

        Assert.isTrue(r.matchable, 'A categorised objection Case can be matched');
        Assert.areEqual('Insurance', r.categoryName);
        Assert.areEqual('Florida', r.region);
        Assert.areEqual(3, r.totalCount, 'Only resolved Cases with the same category and region: ' + r.cases);
        Assert.areEqual(3, r.cases.size());
        Assert.areEqual(SimilarResolvedCasesController.MATCH_FACILITY, r.cases[0].matchReason);
        Assert.areEqual('TEST SRC Facility', r.cases[0].facilityName);
        Assert.areEqual(SimilarResolvedCasesController.MATCH_SUBMARKET, r.cases[1].matchReason);
        Assert.areEqual(SUBMARKET, r.cases[1].subMarket);
        Assert.areEqual(SimilarResolvedCasesController.MATCH_REGION, r.cases[2].matchReason);
        Assert.areEqual('Resolved - Fixed', r.cases[0].resolution);
        Assert.areEqual('Notes for Same facility', r.cases[0].resolutionNotes);
        Assert.isNotNull(r.cases[0].closedDate, 'Resolved Cases have a closed date');
        Assert.isNotNull(r.cases[0].caseNumber);
    }

    @IsTest
    static void honoursRowLimitButCountsAllMatches() {
        SimilarResolvedCasesController.SimilarCasesResult r =
            SimilarResolvedCasesController.getSimilarResolvedCases(caseId('Current'), 2);
        Assert.areEqual(2, r.cases.size());
        Assert.areEqual(3, r.totalCount);
        Assert.areEqual(SimilarResolvedCasesController.MATCH_FACILITY, r.cases[0].matchReason);
    }

    @IsTest
    static void ignoresCasesClosedMoreThanSixMonthsAgo() {
        SimilarResolvedCasesController.nowOverride = Datetime.now().addMonths(7);
        SimilarResolvedCasesController.SimilarCasesResult r =
            SimilarResolvedCasesController.getSimilarResolvedCases(caseId('Current'), null);
        Assert.isTrue(r.matchable);
        Assert.areEqual(0, r.totalCount);
        Assert.areEqual(0, r.cases.size());
    }

    @IsTest
    static void uncategorisedCaseIsNotMatchable() {
        SimilarResolvedCasesController.SimilarCasesResult r =
            SimilarResolvedCasesController.getSimilarResolvedCases(caseId('Uncategorised'), null);
        Assert.isFalse(r.matchable);
        Assert.areEqual(0, r.cases.size());
    }

    @IsTest
    static void rejectsANonCaseId() {
        Id accountId = [SELECT Id FROM Account LIMIT 1].Id;
        try {
            SimilarResolvedCasesController.getSimilarResolvedCases(accountId, null);
            Assert.fail('Expected an AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.areEqual('A valid Case record id is required.', e.getMessage());
        }
    }
}
