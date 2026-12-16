import { LightningElement, api } from 'lwc';

/**
 * Shows one order line. It never changes the line itself: every edit is sent to the parent.
 * @fires linechange detail: { key, field, value }
 * @fires lineremove detail: { key }
 */
export default class OrderLine extends LightningElement {
    @api line;
    @api productOptions = [];
    @api disabled = false;

    @api
    reportValidity() {
        return [...this.template.querySelectorAll('[data-field]')]
            .map((input) => input.reportValidity())
            .every(Boolean);
    }

    get hasStockInfo() {
        return this.line.available !== undefined;
    }

    get stockClass() {
        return this.line.hasShortage ? 'slds-text-color_error' : 'slds-text-color_weak';
    }

    get removeLabel() {
        return `Remove line ${this.line.number}`;
    }

    handleChange(event) {
        const { field } = event.target.dataset;
        const { value } = event.detail;
        const parsed = field === 'productId' ? value : this.toNumber(value);
        this.dispatchEvent(
            new CustomEvent('linechange', { detail: { key: this.line.key, field, value: parsed } })
        );
    }

    handleRemove() {
        this.dispatchEvent(new CustomEvent('lineremove', { detail: { key: this.line.key } }));
    }

    toNumber(value) {
        return value === '' || value === null || value === undefined ? null : Number(value);
    }
}
