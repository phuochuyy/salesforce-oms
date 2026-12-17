import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getProducts from '@salesforce/apex/OrderController.getProducts';
import saveDraft from '@salesforce/apex/OrderController.saveDraft';
import confirmOrder from '@salesforce/apex/OrderController.confirmOrder';
import submitForApproval from '@salesforce/apex/OrderController.submitForApproval';
import getOrder from '@salesforce/apex/OrderController.getOrder';
import { demandByProduct, lineTotal, orderTotal } from './orderMath';

const STATUS_DRAFT = 'Draft';
const APPROVAL_PENDING = 'Pending';
const APPROVAL_APPROVED = 'Approved';
const APPROVAL_REJECTED = 'Rejected';

export default class OrderCreator extends NavigationMixin(LightningElement) {
    accountId = null;
    contactId = null;
    contactFilter;
    lines = [];
    /** OrderSummary returned by the last save or confirm; null until the draft is saved. */
    order = null;
    hasUnsavedChanges = false;
    isBusy = false;
    errorMessage = '';

    products = [];
    wiredProducts;
    nextKey = 1;

    connectedCallback() {
        this.lines = [this.newLine()];
    }

    @wire(getProducts)
    handleProducts(result) {
        this.wiredProducts = result; // kept for refreshApex
        if (result.data) {
            this.products = result.data;
        } else if (result.error) {
            this.showError(result.error);
        }
    }

    // ---------- values for the template

    get productOptions() {
        return this.products.map(({ productId, name, productCode }) => ({
            value: productId,
            label: productCode ? `${name} (${productCode})` : name
        }));
    }

    get lineRows() {
        const demand = demandByProduct(this.lines);
        const stock = new Map(this.products.map((p) => [p.productId, p.available]));
        return this.lines.map((line, index) => {
            const available = stock.get(line.productId);
            return {
                ...line,
                number: index + 1,
                total: lineTotal(line),
                available,
                // Once confirmed, the stock shown no longer includes this order's units.
                hasShortage: !this.isClosed && available !== undefined && demand.get(line.productId) > available
            };
        });
    }

    get total() {
        return this.order && !this.hasUnsavedChanges ? this.order.totalAmount : orderTotal(this.lines);
    }

    get totalLabel() {
        return this.order && !this.hasUnsavedChanges ? 'Order total' : 'Estimated total';
    }

    /** The order left Draft (confirmed here, or changed elsewhere), so it can no longer be edited. */
    get isClosed() {
        return Boolean(this.order) && this.order.status !== STATUS_DRAFT;
    }

    get isPendingApproval() {
        return this.needsApproval && this.order.approvalStatus === APPROVAL_PENDING;
    }

    get isLocked() {
        return this.isBusy || this.isClosed || this.isPendingApproval;
    }

    get isContactDisabled() {
        return this.isLocked || !this.accountId;
    }

    get needsApproval() {
        return (
            Boolean(this.order?.requiresApproval) &&
            this.order.approvalStatus !== APPROVAL_APPROVED &&
            !this.hasUnsavedChanges &&
            !this.isClosed
        );
    }

    get approvalMessage() {
        if (this.isPendingApproval) {
            return 'Waiting for Manager approval. The order is locked until a decision is made.';
        }
        return this.order.approvalStatus === APPROVAL_REJECTED
            ? 'A Manager rejected this order. Change it, or submit it again.'
            : 'This order needs Manager approval before it can be confirmed.';
    }

    get isSaveDisabled() {
        return this.isLocked || !this.accountId || this.lines.length === 0;
    }

    get isConfirmDisabled() {
        return this.isLocked || !this.order || this.hasUnsavedChanges || this.needsApproval;
    }

    // ---------- editing

    handleAccountChange(event) {
        this.accountId = event.detail.recordId;
        this.contactId = null;
        this.refs.contactPicker.clearSelection();
        this.contactFilter = {
            criteria: [{ fieldPath: 'AccountId', operator: 'eq', value: this.accountId }]
        };
        this.hasUnsavedChanges = true;
    }

    handleContactChange(event) {
        this.contactId = event.detail.recordId;
        this.hasUnsavedChanges = true;
    }

    handleAddLine() {
        this.lines = [...this.lines, this.newLine()];
        this.hasUnsavedChanges = true;
    }

    handleLineChange(event) {
        const { key, field, value } = event.detail;
        this.lines = this.lines.map((line) => (line.key === key ? { ...line, [field]: value } : line));
        this.hasUnsavedChanges = true;
    }

    handleLineRemove(event) {
        this.lines = this.lines.filter((line) => line.key !== event.detail.key);
        this.hasUnsavedChanges = true;
    }

    handleNewOrder() {
        this.accountId = null;
        this.contactId = null;
        this.contactFilter = undefined;
        this.refs.accountPicker.clearSelection();
        this.refs.contactPicker.clearSelection();
        this.lines = [this.newLine()];
        this.order = null;
        this.hasUnsavedChanges = false;
        this.errorMessage = '';
    }

    newLine() {
        return { key: this.nextKey++, productId: null, quantity: 1, unitPrice: null, discount: 0 };
    }

    // ---------- server calls

    async handleSave() {
        if (this.isSaveDisabled || !this.validateLines()) {
            return;
        }
        await this.run(async () => {
            this.order = await saveDraft({
                orderId: this.order?.orderId ?? null,
                accountId: this.accountId,
                contactId: this.contactId,
                lines: this.lines.map(({ productId, quantity, unitPrice, discount }) => ({
                    productId,
                    quantity,
                    unitPrice,
                    discount
                }))
            });
            this.hasUnsavedChanges = false;
            this.showSuccess(`Draft ${this.order.orderNumber} saved`);
        });
    }

    async handleConfirm() {
        if (this.isConfirmDisabled) {
            return;
        }
        await this.run(async () => {
            this.order = await confirmOrder({ orderId: this.order.orderId });
            this.showSuccess(`Order ${this.order.orderNumber} confirmed`);
        });
        // Stock may have changed either way: deducted by this order, or taken by someone else.
        refreshApex(this.wiredProducts);
    }

    async handleSubmitForApproval() {
        if (this.isBusy) {
            return;
        }
        await this.run(async () => {
            this.order = await submitForApproval({ orderId: this.order.orderId });
            this.showSuccess(`Order ${this.order.orderNumber} submitted for approval`);
        });
    }

    async handleRefreshStatus() {
        if (this.isBusy) {
            return;
        }
        await this.run(async () => {
            this.order = await getOrder({ orderId: this.order.orderId });
        });
    }

    /** Runs one server call at a time, so a double click cannot create two orders. */
    async run(action) {
        this.isBusy = true;
        this.errorMessage = '';
        try {
            await action();
        } catch (error) {
            this.showError(error);
        } finally {
            this.isBusy = false;
        }
    }

    handleViewOrder() {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: this.order.orderId, objectApiName: 'Order__c', actionName: 'view' }
        });
    }

    validateLines() {
        // Call every line (no short-circuit) so all invalid fields are highlighted at once.
        return [...this.template.querySelectorAll('c-order-line')]
            .map((line) => line.reportValidity())
            .every(Boolean);
    }

    showError(error) {
        const message = error?.body?.message ?? error?.message ?? 'Unknown error';
        this.errorMessage = message.replace(/\[OMS-[A-Z]+\d+\]\s*/g, '');
    }

    showSuccess(title) {
        this.dispatchEvent(new ShowToastEvent({ title, variant: 'success' }));
    }
}
