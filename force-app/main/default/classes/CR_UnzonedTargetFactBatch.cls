public with sharing class CR_UnzonedTargetFactBatch implements Database.Batchable<SObject>, Database.Stateful {
    private final Date snapshotDate;
    private Datetime sinceDate;

    // Pre-computed once in start(): every Territory|Location pair that is zoned,
    // skipping DNU Locations. A Target is zoned only when its provider has an
    // active, non-DNU ProviderLocation at a Location zoned in the Target's OWN
    // Territory -- a zone owned by another PRM does not cover it.
    private Set<String> zonedTerritoryLocations = new Set<String>();

    public CR_UnzonedTargetFactBatch() {
        this(Date.today());
    }

    public CR_UnzonedTargetFactBatch(Date snapshotDate) {
        this(snapshotDate, null);
    }

    public CR_UnzonedTargetFactBatch(Date snapshotDate, Datetime sinceDate) {
        this.snapshotDate = snapshotDate == null ? Date.today() : snapshotDate;
        this.sinceDate = sinceDate;
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        for (ZonedLocation__c zl : [
            SELECT Territory__c, Location__c FROM ZonedLocation__c
            WHERE Location__c != null AND Location__r.DNU__c = false
        ]) {
            zonedTerritoryLocations.add(pairKey(zl.Territory__c, zl.Location__c));
        }

        Datetime cutoff = sinceDate;
        if (cutoff != null) {
            // Zoning a location or changing a provider's locations does not touch
            // the Target itself, so also reprocess Targets in Territories whose
            // Zoned Locations changed and Targets whose provider's PLOs changed.
            Set<Id> changedTerritoryIds = new Set<Id>();
            for (ZonedLocation__c zl : [SELECT Territory__c FROM ZonedLocation__c WHERE LastModifiedDate >= :cutoff]) {
                changedTerritoryIds.add(zl.Territory__c);
            }
            Set<Id> changedProviderIds = new Set<Id>();
            for (ProviderLocation__c pl : [SELECT Provider__c FROM ProviderLocation__c WHERE LastModifiedDate >= :cutoff]) {
                changedProviderIds.add(pl.Provider__c);
            }
            return Database.getQueryLocator([
                SELECT Id, Name, Region__c, Territory__c, Territory_Name__c, Owner_Name__c,
                    Target_Provider__c, Target_Provider__r.Name, Sub_Region__c, Rank__c,
                    Target_Last_Visit__c, Last_Visit_Group__c, Days_Since_Last_Visit__c,
                    Visits_Last_90_Days__c, Target_Specialty__c, Target_Affiliation__c,
                    Target_Practice__c, Target_NPI__c, CreatedBy.Name, CreatedDate
                FROM Target__c
                WHERE Target_Provider__c != null
                  AND (LastModifiedDate >= :cutoff
                       OR Territory__c IN :changedTerritoryIds
                       OR Target_Provider__c IN :changedProviderIds)
            ]);
        }
        return Database.getQueryLocator([
            SELECT Id, Name, Region__c, Territory__c, Territory_Name__c, Owner_Name__c,
                Target_Provider__c, Target_Provider__r.Name, Sub_Region__c, Rank__c,
                Target_Last_Visit__c, Last_Visit_Group__c, Days_Since_Last_Visit__c,
                Visits_Last_90_Days__c, Target_Specialty__c, Target_Affiliation__c,
                Target_Practice__c, Target_NPI__c, CreatedBy.Name, CreatedDate
            FROM Target__c
            WHERE Target_Provider__c != null
        ]);
    }

    public void execute(Database.BatchableContext context, List<SObject> scope) {
        Set<Id> providerIds = new Set<Id>();
        for (SObject row : scope) {
            providerIds.add(((Target__c) row).Target_Provider__c);
        }
        Map<Id, Set<Id>> locationsByProvider = new Map<Id, Set<Id>>();
        for (ProviderLocation__c pl : [
            SELECT Provider__c, Location__c FROM ProviderLocation__c
            WHERE Provider__c IN :providerIds
              AND Active__c = true
              AND DNU__c = false
              AND Location__r.DNU__c = false
        ]) {
            if (!locationsByProvider.containsKey(pl.Provider__c)) {
                locationsByProvider.put(pl.Provider__c, new Set<Id>());
            }
            locationsByProvider.get(pl.Provider__c).add(pl.Location__c);
        }

        List<Fact_UnzonedTarget__c> facts = new List<Fact_UnzonedTarget__c>();
        Set<String> zonedTargetKeys = new Set<String>();
        for (SObject row : scope) {
            Target__c t = (Target__c) row;
            // Anti-join: skip Targets zoned in their own Territory.
            if (isZoned(t, locationsByProvider.get(t.Target_Provider__c))) {
                zonedTargetKeys.add(String.valueOf(t.Id));
                continue;
            }

            Fact_UnzonedTarget__c f = new Fact_UnzonedTarget__c();
            f.Source_Key__c = String.valueOf(t.Id);
            f.Name = (t.Name == null ? String.valueOf(t.Id) : t.Name).left(80);
            f.Target_Id__c = t.Id;
            f.Target_Name__c = t.Name;
            f.Region__c = t.Region__c;
            f.Territory_Name__c = t.Territory_Name__c;
            f.Owner_Name__c = t.Owner_Name__c;
            f.Target_Provider_Id__c = t.Target_Provider__c;
            f.Target_Provider_Name__c = t.Target_Provider__r == null ? null : t.Target_Provider__r.Name;
            f.Sub_Region__c = t.Sub_Region__c;
            f.Rank__c = t.Rank__c;
            f.Last_Visit_Date__c = t.Target_Last_Visit__c;
            f.Last_Visit_Group__c = t.Last_Visit_Group__c;
            f.Days_Since_Last_Visit__c = t.Days_Since_Last_Visit__c;
            f.Visits_Last_90_Days__c = t.Visits_Last_90_Days__c;
            f.Target_Specialty__c = t.Target_Specialty__c;
            f.Target_Affiliation__c = t.Target_Affiliation__c;
            f.Target_Practice__c = t.Target_Practice__c;
            f.Target_NPI__c = t.Target_NPI__c;
            f.Created_By__c = t.CreatedBy == null ? null : t.CreatedBy.Name;
            f.Created_Date__c = t.CreatedDate;
            f.Snapshot_Date__c = snapshotDate;
            facts.add(f);
        }
        if (!facts.isEmpty()) {
            Database.upsert(facts, Fact_UnzonedTarget__c.Fields.Source_Key__c, false);
        }
        // A Target that became zoned since the last run drops out of the report now,
        // rather than lingering until the nightly stale-row cleanup.
        if (!zonedTargetKeys.isEmpty()) {
            List<Fact_UnzonedTarget__c> nowZoned = [
                SELECT Id FROM Fact_UnzonedTarget__c WHERE Source_Key__c IN :zonedTargetKeys
            ];
            if (!nowZoned.isEmpty()) {
                Database.delete(nowZoned, false);
            }
        }
    }

    private Boolean isZoned(Target__c t, Set<Id> providerLocationIds) {
        if (providerLocationIds == null) return false;
        for (Id locationId : providerLocationIds) {
            if (zonedTerritoryLocations.contains(pairKey(t.Territory__c, locationId))) return true;
        }
        return false;
    }

    private static String pairKey(Id territoryId, Id locationId) {
        return String.valueOf(territoryId) + '|' + String.valueOf(locationId);
    }

    public void finish(Database.BatchableContext context) {
        // Incremental runs (sinceDate set) only add/update recently-changed records;
        // skip the full-refresh stale-row cleanup so it can't delete facts outside
        // this narrow incremental window.
        if (sinceDate != null) return;
        Date runDate = snapshotDate;
        List<Fact_UnzonedTarget__c> stale = [
            SELECT Id FROM Fact_UnzonedTarget__c
            WHERE Snapshot_Date__c < :runDate OR Snapshot_Date__c = null
            LIMIT 10000
        ];
        if (!stale.isEmpty()) {
            Database.delete(stale, false);
            if (stale.size() >= 10000) {
                System.debug(LoggingLevel.WARN, 'CR_UnzonedTargetFactBatch: stale-row cleanup hit the 10000 LIMIT — additional stale rows likely remain. Chain a follow-up cleanup batch.');
            }
        }
    }
}
