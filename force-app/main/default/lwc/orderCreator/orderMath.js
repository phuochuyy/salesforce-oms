/** Preview of Order_Item__c.Line_Total__c. The saved total always comes from the server. */
export function lineTotal({ quantity, unitPrice, discount }) {
    const total = (Number(quantity) || 0) * (Number(unitPrice) || 0) * (1 - (Number(discount) || 0) / 100);
    return Math.round(total * 100) / 100;
}

export function orderTotal(lines) {
    return lines.reduce((sum, line) => sum + lineTotal(line), 0);
}

/** Quantity ordered per product: the same product can appear on several lines. */
export function demandByProduct(lines) {
    const demand = new Map();
    lines.forEach(({ productId, quantity }) => {
        if (productId) {
            demand.set(productId, (demand.get(productId) ?? 0) + (Number(quantity) || 0));
        }
    });
    return demand;
}
