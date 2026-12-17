import { createElement } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import OrderCreator from 'c/orderCreator';
import getProducts from '@salesforce/apex/OrderController.getProducts';
import saveDraft from '@salesforce/apex/OrderController.saveDraft';
import confirmOrder from '@salesforce/apex/OrderController.confirmOrder';
import submitForApproval from '@salesforce/apex/OrderController.submitForApproval';
import getOrder from '@salesforce/apex/OrderController.getOrder';
import { lineTotal, orderTotal } from '../orderMath';

jest.mock(
    '@salesforce/apex/OrderController.getProducts',
    () => {
        const { createApexTestWireAdapter } = require('@salesforce/sfdx-lwc-jest');
        return { default: createApexTestWireAdapter(jest.fn()) };
    },
    { virtual: true }
);
jest.mock('@salesforce/apex/OrderController.saveDraft', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/OrderController.confirmOrder', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/OrderController.submitForApproval', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/OrderController.getOrder', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex', () => ({ refreshApex: jest.fn(() => Promise.resolve()) }), { virtual: true });

const PRODUCTS = [{ productId: 'p1', name: 'Server', productCode: 'SRV', available: 3 }];
const DRAFT = { orderId: 'o1', orderNumber: 'ORD-000001', status: 'Draft', totalAmount: 400, requiresApproval: false };

const flush = () => new Promise((resolve) => setTimeout(resolve, 0));
const find = (element, selector) => element.shadowRoot.querySelector(selector);
const byId = (element, id) => find(element, `[data-id="${id}"]`);
const orderLines = (element) => [...element.shadowRoot.querySelectorAll('c-order-line')];

function changeLine(element, index, values) {
    const line = orderLines(element)[index];
    Object.entries(values).forEach(([field, value]) =>
        line.dispatchEvent(new CustomEvent('linechange', { detail: { key: line.line.key, field, value } }))
    );
}

async function mountFilled(values = {}) {
    const element = createElement('c-order-creator', { is: OrderCreator });
    document.body.appendChild(element);
    getProducts.emit(PRODUCTS);
    find(element, 'lightning-record-picker').dispatchEvent(
        new CustomEvent('change', { detail: { recordId: 'a1' } })
    );
    changeLine(element, 0, { productId: 'p1', quantity: 4, unitPrice: 100, ...values });
    await flush();
    orderLines(element).forEach((line) => {
        line.reportValidity = () => true;
    });
    return element;
}

async function save(element) {
    byId(element, 'save').click();
    await flush();
}

describe('orderMath', () => {
    it('applies the discount and treats empty values as zero', () => {
        expect(lineTotal({ quantity: 2, unitPrice: 1000, discount: 10 })).toBe(1800);
        expect(lineTotal({ quantity: null, unitPrice: 1000, discount: null })).toBe(0);
        expect(orderTotal([{ quantity: 1, unitPrice: 0.1 }, { quantity: 1, unitPrice: 5 }])).toBeCloseTo(5.1);
    });
});

describe('c-order-creator', () => {
    beforeEach(() => {
        saveDraft.mockResolvedValue(DRAFT);
        confirmOrder.mockResolvedValue({ ...DRAFT, status: 'Confirmed' });
    });

    afterEach(() => {
        document.body.innerHTML = '';
        jest.clearAllMocks();
    });

    it('adds up the same product over several lines when checking stock', async () => {
        const element = await mountFilled({ quantity: 2 });
        expect(orderLines(element)[0].line.hasShortage).toBe(false);

        byId(element, 'add-line').click();
        await flush();
        changeLine(element, 1, { productId: 'p1', quantity: 2, unitPrice: 50 });
        await flush();

        expect(orderLines(element).map((l) => l.line.hasShortage)).toEqual([true, true]);
        expect(byId(element, 'total').value).toBe(300);
    });

    it('filters contacts by the selected account', async () => {
        const element = await mountFilled();
        const contactPicker = element.shadowRoot.querySelectorAll('lightning-record-picker')[1];
        expect(contactPicker.filter.criteria).toEqual([{ fieldPath: 'AccountId', operator: 'eq', value: 'a1' }]);
        expect(contactPicker.disabled).toBe(false);
    });

    it('creates one draft on a double click and shows the server total', async () => {
        saveDraft.mockResolvedValue({ ...DRAFT, totalAmount: 399.99 });
        const element = await mountFilled();

        byId(element, 'save').click();
        byId(element, 'save').click();
        await flush();

        expect(saveDraft).toHaveBeenCalledTimes(1);
        expect(saveDraft.mock.calls[0][0]).toEqual({
            orderId: null,
            accountId: 'a1',
            contactId: null,
            lines: [{ productId: 'p1', quantity: 4, unitPrice: 100, discount: 0 }]
        });
        expect(byId(element, 'total').value).toBe(399.99);
    });

    it('does not call the server when a line is invalid', async () => {
        const element = await mountFilled();
        orderLines(element)[0].reportValidity = () => false;
        await save(element);
        expect(saveDraft).not.toHaveBeenCalled();
    });

    it('keeps the draft after a shortage and saves the correction to the same order', async () => {
        confirmOrder.mockRejectedValue({
            body: { message: '[OMS-TR01] Insufficient stock: Server (need 4, available 3)' }
        });
        const element = await mountFilled();
        await save(element);
        byId(element, 'confirm').click();
        await flush();

        expect(byId(element, 'error').textContent).toBe('Insufficient stock: Server (need 4, available 3)');
        changeLine(element, 0, { quantity: 3 });
        await flush();
        expect(byId(element, 'confirm').disabled).toBe(true); // must be saved first

        await save(element);
        expect(saveDraft.mock.calls[1][0].orderId).toBe('o1');
        expect(byId(element, 'confirm').disabled).toBe(false);
    });

    it('submits a high-value order, locks it while pending, and allows confirming once approved', async () => {
        const highValue = { ...DRAFT, requiresApproval: true, approvalStatus: 'Not Submitted' };
        saveDraft.mockResolvedValue(highValue);
        submitForApproval.mockResolvedValue({ ...highValue, approvalStatus: 'Pending' });
        getOrder.mockResolvedValue({ ...highValue, approvalStatus: 'Approved' });
        const element = await mountFilled();
        await save(element);
        expect(byId(element, 'confirm').disabled).toBe(true);

        byId(element, 'submit-approval').click();
        await flush();
        expect(submitForApproval).toHaveBeenCalledWith({ orderId: 'o1' });
        expect(byId(element, 'submit-approval')).toBeNull();
        expect(byId(element, 'save').disabled).toBe(true);
        expect(orderLines(element)[0].disabled).toBe(true);

        byId(element, 'refresh-status').click();
        await flush();
        expect(byId(element, 'approval')).toBeNull();
        expect(byId(element, 'confirm').disabled).toBe(false);
    });

    it('lets the user change and resubmit a rejected order', async () => {
        saveDraft.mockResolvedValue({ ...DRAFT, requiresApproval: true, approvalStatus: 'Rejected' });
        const element = await mountFilled();
        await save(element);
        expect(byId(element, 'approval').textContent).toContain('rejected');
        expect(byId(element, 'submit-approval')).not.toBeNull();
        expect(orderLines(element)[0].disabled).toBe(false);
    });

    it('locks the form and refreshes stock after confirming', async () => {
        const element = await mountFilled();
        await save(element);
        byId(element, 'confirm').click();
        await flush();

        expect(confirmOrder).toHaveBeenCalledWith({ orderId: 'o1' });
        expect(refreshApex).toHaveBeenCalledTimes(1);
        expect(byId(element, 'save').disabled).toBe(true);
        expect(orderLines(element)[0].disabled).toBe(true);
    });
});
