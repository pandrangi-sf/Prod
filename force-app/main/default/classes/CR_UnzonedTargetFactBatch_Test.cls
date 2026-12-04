/**
 * Coverage for the same-Territory rule in CR_UnzonedTargetFactBatch: a Target is
 * zoned only when its provider practices at a Location zoned in the Target's own
 * Territory. A zone owned by another PRM's Territory does not cover it.
 */
@IsTest
private class CR_UnzonedTargetFactBatch_Test {

    private static final Date TODAY = Date.today();

    @TestSetup
    static void seed() {
        Account acct = new Account(Name = 'PRM Practice');
        insert acct;
        // Contact validation rules fire on insert (Affiliation, Affiliation_Group,
        // Provider_Type, Credentials, Gender); satisfy each with a valid value.
        Contact provider = new Contact(
            FirstName = 'Pat', LastName = 'Provider',
            npi__c = '1234567890',
            Affiliation__c = 'Unaffiliated',
            Affiliation_Group__c = 'Independent',
            Provider_Type__c = 'Hospital Based',
            Credentials__c = 'ARNP',
            Gender__c = 'Male'
        );
        insert provider;

        Location__c loc = new Location__c(
            Practice__c = acct.Id,
            Address__Street__s = '1 Main St',
            Address__City__s = 'Orlando',
            Address__StateCode__s = 'FL',
            Address__PostalCode__s = '32801',
            Address__CountryCode__s = 'US'
        );
        insert loc;
        insert new ProviderLocation__c(Provider__c = provider.Id, Location__c = loc.Id);

        insert new List<Territory__c>{ new Territory__c(), new Territory__c() };
    }

    private static List<Territory__c> territories() {
        return [SELECT Id FROM Territory__c ORDER BY Id];
    }

    private static Target__c makeTarget(Id territoryId) {
        Contact provider = [SELECT Id FROM Contact WHERE LastName = 'Provider' LIMIT 1];
        Target__c t = new Target__c(Target_Provider__c = provider.Id, Territory__c = territoryId, Rank__c = 'A');
        insert t;
        return t;
    }

    private static void zone(Id territoryId) {
        Location__c loc = [SELECT Id FROM Location__c LIMIT 1];
        insert new ZonedLocation__c(Location__c = loc.Id, Territory__c = territoryId);
    }

    private static Integer factsFor(Target__c t) {
        return [SELECT COUNT() FROM Fact_UnzonedTarget__c WHERE Source_Key__c = :String.valueOf(t.Id)];
    }

    @IsTest
    static void targetWithNoZoneIsUnzoned() {
        Target__c t = makeTarget(territories()[0].Id);

        Test.startTest();
        Database.executeBatch(new CR_UnzonedTargetFactBatch(TODAY), 200);
        Test.stopTest();

        System.assertEquals(1, factsFor(t), 'A Target whose provider location is not zoned should be reported.');
    }

    @IsTest
    static void zoneInOwnTerritoryCoversTarget() {
        Id terr = territories()[0].Id;
        Target__c t = makeTarget(terr);
        zone(terr);

        Test.startTest();
        Database.executeBatch(new CR_UnzonedTargetFactBatch(TODAY), 200);
        Test.stopTest();

        System.assertEquals(0, factsFor(t), 'A zone in the Target\'s own Territory should cover it.');
    }

    @IsTest
    static void zoneInAnotherTerritoryDoesNotCoverTarget() {
        List<Territory__c> terrs = territories();
        Target__c t = makeTarget(terrs[0].Id);
        zone(terrs[1].Id);

        Test.startTest();
        Database.executeBatch(new CR_UnzonedTargetFactBatch(TODAY), 200);
        Test.stopTest();

        System.assertEquals(1, factsFor(t), 'A zone owned by another Territory should not cover the Target.');
    }

    @IsTest
    static void dnuLocationDoesNotCoverTarget() {
        Id terr = territories()[0].Id;
        Target__c t = makeTarget(terr);
        zone(terr);
        Location__c loc = [SELECT Id FROM Location__c LIMIT 1];
        loc.DNU__c = true;
        update loc;

        Test.startTest();
        Database.executeBatch(new CR_UnzonedTargetFactBatch(TODAY), 200);
        Test.stopTest();

        System.assertEquals(1, factsFor(t), 'A zone on a DNU Location should not cover the Target.');
    }

    @IsTest
    static void incrementalRunDropsNewlyZonedTarget() {
        Id terr = territories()[0].Id;
        Target__c t = makeTarget(terr);
        insert new Fact_UnzonedTarget__c(
            Name = 'Stale', Source_Key__c = String.valueOf(t.Id), Snapshot_Date__c = TODAY.addDays(-1)
        );
        zone(terr);

        Test.startTest();
        Database.executeBatch(new CR_UnzonedTargetFactBatch(TODAY, Datetime.now().addMinutes(-90)), 200);
        Test.stopTest();

        System.assertEquals(0, factsFor(t), 'An incremental run should remove the fact for a Target that was just zoned.');
    }
}