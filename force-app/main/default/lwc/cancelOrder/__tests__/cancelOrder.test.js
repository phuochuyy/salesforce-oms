import { createElement } from 'lwc';
import CancelOrder from 'c/cancelOrder';
import getCancelInfo from '@salesforce/apex/OrderCancelController.getCancelInfo';
import cancelOrder from '@salesforce/apex/OrderCancelController.cancelOrder';

const CLOSE_EVENT = 'close_action_screen';
// sfdx-lwc-jest has no stub for this module.
jest.mock(
    'lightning/actions',
    () => ({
        CloseActionScreenEvent: class extends CustomEvent {
            constructor() {
                super('close_action_screen');
            }
        }
    }),
    { virtual: true }
);
jest.mock('@salesforce/apex/OrderCancelController.getCancelInfo', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/OrderCancelController.cancelOrder', () => ({ default: jest.fn() }), { virtual: true });

const UNPAID = { orderNumber: 'ORD-1', status: 'Confirmed', canCancel: true, paidAmount: 0, canRefund: true, payments: [] };
const PAID = {
    ...UNPAID,
    paidAmount: 800,
    payments: [
        { paymentId: 'p1', name: 'PAY-1', method: 'Card', amount: 500 },
        { paymentId: 'p2', name: 'PAY-2', method: 'Cash', amount: 300 }
    ]
};

const flush = () => new Promise((resolve) => setTimeout(resolve, 0));
const byId = (element, id) => element.shadowRoot.querySelector(`[data-id="${id}"]`);

async function mount(info) {
    getCancelInfo.mockResolvedValue(info);
    const element = createElement('c-cancel-order', { is: CancelOrder });
    element.closed = jest.fn();
    element.addEventListener(CLOSE_EVENT, element.closed);
    document.body.appendChild(element);
    element.recordId = 'o1';
    await flush();
    return element;
}

async function submit(element, reason = 'Customer request') {
    byId(element, 'reason').dispatchEvent(new CustomEvent('change', { detail: { value: reason } }));
    await flush();
    byId(element, 'submit').click();
    byId(element, 'submit').click();
    await flush();
}

describe('c-cancel-order', () => {
    beforeEach(() => {
        cancelOrder.mockResolvedValue(undefined);
    });

    afterEach(() => {
        document.body.innerHTML = '';
        jest.clearAllMocks();
    });

    it('shows what will be refunded and sends the amount the user saw, once', async () => {
        const element = await mount(PAID);
        expect(byId(element, 'payments').querySelectorAll('li')).toHaveLength(2);
        expect(byId(element, 'refund-total').value).toBe(800);
        expect(byId(element, 'submit').label).toBe('Refund and Cancel Order');
        expect(byId(element, 'submit').disabled).toBe(true); // a reason is required

        await submit(element);
        expect(cancelOrder).toHaveBeenCalledTimes(1);
        expect(cancelOrder).toHaveBeenCalledWith({ orderId: 'o1', reason: 'Customer request', refundAmount: 800 });
        expect(element.closed).toHaveBeenCalledTimes(1);
    });

    it('does not mention refunds when no money was received', async () => {
        const element = await mount(UNPAID);
        expect(byId(element, 'payments')).toBeNull();
        expect(byId(element, 'submit').label).toBe('Cancel Order');
    });

    it('stays open and shows the error when cancelling fails', async () => {
        cancelOrder.mockRejectedValue({ body: { message: '[OMS-VR09] Refund first.' } });
        const element = await mount(UNPAID);
        await submit(element);
        expect(byId(element, 'error').textContent).toBe('Refund first.');
        expect(element.closed).not.toHaveBeenCalled();
    });

    it('explains why the order cannot be cancelled', async () => {
        const closedOrder = await mount({ ...PAID, status: 'Paid', canCancel: false });
        expect(byId(closedOrder, 'not-allowed').textContent).toContain('is Paid');
        expect(byId(closedOrder, 'submit')).toBeNull();

        const sales = await mount({ ...PAID, canRefund: false, payments: [] });
        expect(byId(sales, 'refund-blocked')).not.toBeNull();
        expect(byId(sales, 'submit')).toBeNull();
    });
});
