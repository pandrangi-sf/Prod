import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { getRecord } from 'lightning/uiRecordApi';
import { refreshApex } from '@salesforce/apex';
import getSimilarResolvedCases from '@salesforce/apex/SimilarResolvedCasesController.getSimilarResolvedCases';

// Fields the match depends on; when one is edited on the page the list is reloaded.
const MATCH_FIELDS = ['Case.Objection__c', 'Case.Region__c', 'Case.Facility__c', 'Case.SubMarket__c'];
const NOTES_PREVIEW = 160;

export default class SimilarResolvedCases extends NavigationMixin(LightningElement) {
    @api recordId;
    @api rowLimit = 5;

    result;
    error;
    expanded = new Set();
    wiredResult;
    matchKey;

    @wire(getRecord, { recordId: '$recordId', fields: MATCH_FIELDS })
    wiredCase({ data }) {
        if (!data) {
            return;
        }
        const key = MATCH_FIELDS.map((f) => data.fields[f.split('.')[1]]?.value).join('|');
        if (this.matchKey !== undefined && key !== this.matchKey && this.wiredResult) {
            refreshApex(this.wiredResult);
        }
        this.matchKey = key;
    }

    @wire(getSimilarResolvedCases, { caseId: '$recordId', rowLimit: '$rowLimit' })
    wiredSimilar(value) {
        this.wiredResult = value;
        const { data, error } = value;
        if (data) {
            this.result = data;
            this.error = undefined;
        } else if (error) {
            this.result = undefined;
            this.error = error.body?.message || 'Unable to load similar resolved cases.';
        }
    }

    get isLoading() {
        return !this.result && !this.error;
    }

    get title() {
        return 'Similar Resolved Cases';
    }

    get subtitle() {
        if (!this.result || !this.result.matchable) {
            return '';
        }
        return `${this.result.categoryName} · ${this.result.region} · last ${this.result.monthsBack} months`;
    }

    get notMatchable() {
        return this.result && !this.result.matchable;
    }

    get hasCases() {
        return this.result?.cases?.length > 0;
    }

    get noMatches() {
        return this.result?.matchable && !this.hasCases;
    }

    get countText() {
        if (!this.hasCases) {
            return '';
        }
        const shown = this.result.cases.length;
        const total = this.result.totalCount;
        return shown < total ? `Showing ${shown} of ${total}` : `${total} found`;
    }

    get rows() {
        return (this.result?.cases || []).map((c) => {
            const notes = c.resolutionNotes || '';
            const long = notes.length > NOTES_PREVIEW;
            const open = this.expanded.has(c.id);
            return {
                ...c,
                url: `/lightning/r/Case/${c.id}/view`,
                place: [c.facilityName, c.subMarket].filter(Boolean).join(' · '),
                notesText: long && !open ? notes.slice(0, NOTES_PREVIEW).trimEnd() + '…' : notes,
                hasNotes: notes.length > 0,
                canToggle: long,
                toggleLabel: open ? 'Show less' : 'Show more',
                badgeClass: c.matchReason === 'Same facility'
                    ? 'slds-badge slds-theme_success'
                    : c.matchReason === 'Same sub-market' ? 'slds-badge slds-badge_lightest' : 'slds-badge'
            };
        });
    }

    handleOpen(event) {
        event.preventDefault();
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: event.currentTarget.dataset.id, objectApiName: 'Case', actionName: 'view' }
        });
    }

    handleToggle(event) {
        const id = event.currentTarget.dataset.id;
        const next = new Set(this.expanded);
        if (next.has(id)) {
            next.delete(id);
        } else {
            next.add(id);
        }
        this.expanded = next;
    }
}
