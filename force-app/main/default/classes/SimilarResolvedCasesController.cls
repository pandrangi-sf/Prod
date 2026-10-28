/**
 * Resolved Provider Objection Cases like the one being viewed, for the side panel on the
 * objection Case page. A Case is similar when it has the same Objection Category and Region,
 * is Resolved, and was closed in the last six months. Closer matches come first (same
 * facility, then same sub-market), newest first within each.
 *
 * Runs in user mode, so a user only sees Cases and fields they already have access to.
 */
public with sharing class SimilarResolvedCasesController {

    private static final String OBJECTION_CASE_RECORD_TYPE = 'Provider_Objection';
    private static final String RESOLVED = 'Resolved';
    private static final Integer MONTHS_BACK = 6;
    private static final Integer DEFAULT_ROW_LIMIT = 5;
    private static final Integer MAX_ROW_LIMIT = 50;
    // Enough candidates to rank; the panel shows a handful.
    private static final Integer CANDIDATE_LIMIT = 200;

    // ClosedDate can't be backdated in a test, so tests move "now" forward instead.
    @TestVisible private static Datetime nowOverride;

    @TestVisible private static final String MATCH_FACILITY = 'Same facility';
    @TestVisible private static final String MATCH_SUBMARKET = 'Same sub-market';
    @TestVisible private static final String MATCH_REGION = 'Same region';

    /**
     * @param caseId    The objection Case being viewed.
     * @param rowLimit  Cases to return. Null defaults to 5, capped at 50.
     */
    @AuraEnabled(cacheable=true)
    public static SimilarCasesResult getSimilarResolvedCases(Id caseId, Integer rowLimit) {
        if (caseId == null || caseId.getSObjectType() != Case.SObjectType) {
            throw buildException('A valid Case record id is required.');
        }
        try {
            return build(caseId, resolveLimit(rowLimit));
        } catch (Exception e) {
            throw buildException('Unable to load similar resolved cases: ' + e.getMessage());
        }
    }

    private static SimilarCasesResult build(Id caseId, Integer rowLimit) {
        SimilarCasesResult result = new SimilarCasesResult();
        List<Case> current = [
            SELECT Id, RecordType.DeveloperName, Objection__c, Objection__r.Name, Region__c, Facility__c, SubMarket__c
            FROM Case
            WHERE Id = :caseId
            WITH USER_MODE
        ];
        if (current.isEmpty()) {
            return result;
        }
        Case c = current[0];
        result.categoryName = c.Objection__r?.Name;
        result.region = c.Region__c;
        // Only objection Cases with a category and region can be matched.
        if (c.RecordType.DeveloperName != OBJECTION_CASE_RECORD_TYPE || c.Objection__c == null || c.Region__c == null) {
            return result;
        }
        result.matchable = true;

        Datetime since = (nowOverride != null ? nowOverride : Datetime.now()).addMonths(-MONTHS_BACK);
        List<Candidate> candidates = new List<Candidate>();
        for (Case s : [
            SELECT Id, CaseNumber, ClosedDate, Owner.Name, Facility__c, Facility__r.Name, SubMarket__c,
                   Resolution__c, toLabel(Resolution__c) resolutionLabel, Resolution_Notes__c
            FROM Case
            WHERE RecordType.DeveloperName = :OBJECTION_CASE_RECORD_TYPE
              AND Objection__c = :c.Objection__c
              AND Region__c = :c.Region__c
              AND Status = :RESOLVED
              AND ClosedDate >= :since
              AND Id != :c.Id
            WITH USER_MODE
            ORDER BY ClosedDate DESC
            LIMIT :CANDIDATE_LIMIT
        ]) {
            candidates.add(new Candidate(s, c, candidates.size()));
        }
        candidates.sort();

        result.totalCount = candidates.size();
        for (Integer i = 0; i < candidates.size() && i < rowLimit; i++) {
            result.cases.add(candidates[i].row);
        }
        return result;
    }

    private static Integer resolveLimit(Integer rowLimit) {
        if (rowLimit == null || rowLimit <= 0) {
            return DEFAULT_ROW_LIMIT;
        }
        return Math.min(rowLimit, MAX_ROW_LIMIT);
    }

    private static AuraHandledException buildException(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }

    /** Ranks a candidate: same facility, then same sub-market, then the rest; query order (newest) within each. */
    private class Candidate implements Comparable {
        final Integer rank;
        final Integer position;
        final SimilarCase row;

        Candidate(Case s, Case current, Integer position) {
            this.position = position;
            Boolean sameFacility = current.Facility__c != null && s.Facility__c == current.Facility__c;
            Boolean sameSubMarket = String.isNotBlank(current.SubMarket__c) && s.SubMarket__c == current.SubMarket__c;
            this.rank = sameFacility ? 0 : (sameSubMarket ? 1 : 2);

            row = new SimilarCase();
            row.id = s.Id;
            row.caseNumber = s.CaseNumber;
            row.closedDate = s.ClosedDate;
            row.ownerName = s.Owner?.Name;
            row.facilityName = s.Facility__r?.Name;
            row.subMarket = s.SubMarket__c;
            row.resolution = (String) s.get('resolutionLabel');
            row.resolutionNotes = s.Resolution_Notes__c;
            row.matchReason = sameFacility ? MATCH_FACILITY : (sameSubMarket ? MATCH_SUBMARKET : MATCH_REGION);
        }

        public Integer compareTo(Object other) {
            Candidate o = (Candidate) other;
            if (rank != o.rank) {
                return rank - o.rank;
            }
            return position - o.position;
        }
    }

    public class SimilarCasesResult {
        @AuraEnabled public Boolean matchable = false;
        @AuraEnabled public String categoryName;
        @AuraEnabled public String region;
        @AuraEnabled public Integer totalCount = 0;
        @AuraEnabled public Integer monthsBack = MONTHS_BACK;
        @AuraEnabled public List<SimilarCase> cases = new List<SimilarCase>();
    }

    public class SimilarCase {
        @AuraEnabled public Id id;
        @AuraEnabled public String caseNumber;
        @AuraEnabled public Datetime closedDate;
        @AuraEnabled public String ownerName;
        @AuraEnabled public String facilityName;
        @AuraEnabled public String subMarket;
        @AuraEnabled public String resolution;
        @AuraEnabled public String resolutionNotes;
        @AuraEnabled public String matchReason;
    }
}
