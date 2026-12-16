import { createElement } from 'lwc';
import OrderLine from 'c/orderLine';

const LINE = { key: 7, number: 1, productId: 'p1', quantity: 2, unitPrice: 100, discount: 0, total: 200, available: 1, hasShortage: true };

function mount(line = LINE) {
    const element = createElement('c-order-line', { is: OrderLine });
    element.line = line;
    document.body.appendChild(element);
    return element;
}

describe('c-order-line', () => {
    afterEach(() => {
        document.body.innerHTML = '';
    });

    it('sends numbers, not strings, to the parent', () => {
        const element = mount();
        const onChange = jest.fn();
        element.addEventListener('linechange', onChange);

        const quantity = element.shadowRoot.querySelector('[data-field="quantity"]');
        quantity.dispatchEvent(new CustomEvent('change', { detail: { value: '3' } }));
        quantity.dispatchEvent(new CustomEvent('change', { detail: { value: '' } }));

        expect(onChange.mock.calls.map(([event]) => event.detail)).toEqual([
            { key: 7, field: 'quantity', value: 3 },
            { key: 7, field: 'quantity', value: null }
        ]);
    });

    it('warns about a shortage', () => {
        const stock = mount().shadowRoot.querySelector('[data-id="stock"]');
        expect(stock.textContent).toContain('not enough stock');
    });

    it('asks the parent to remove the line', () => {
        const element = mount();
        const onRemove = jest.fn();
        element.addEventListener('lineremove', onRemove);
        element.shadowRoot.querySelector('lightning-button-icon').click();
        expect(onRemove.mock.calls[0][0].detail).toEqual({ key: 7 });
    });
});
