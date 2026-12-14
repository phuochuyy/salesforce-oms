/**
 * OMS stock logic (REQ-OMS-05, 06, 12).
 *
 * - reserve(): runs in BEFORE UPDATE when orders move to Confirmed. Checks stock for the
 *   whole batch (earlier orders reserve before later ones); on shortage it adds error
 *   [OMS-TR01], otherwise it sets Inventory_Applied__c.
 * - apply(): runs in AFTER UPDATE; deducts stock for orders whose flag was just set and
 *   restocks orders whose flag was just cleared. Because it only reacts to flag changes,
 *   saving a Confirmed order again never deducts twice.
 *
 * "without sharing": stock is shared data; updating it must not depend on whether the user
 * confirming the order can edit Inventory__c records.
 */
public without sharing class InventoryService {

    public class ItemLine {
        public Id productId;
        public String productName;
        public Decimal quantity;
    }

    /** Checks and reserves stock for orders moving to Confirmed (Trigger.new, before update). */
    public static void reserve(List<Order__c> orders) {
        Map<Id, List<ItemLine>> linesByOrder = loadLines(new Map<Id, Order__c>(orders).keySet());

        Set<Id> productIds = new Set<Id>();
        for (List<ItemLine> lines : linesByOrder.values()) {
            for (ItemLine l : lines) {
                if (l.productId != null) {
                    productIds.add(l.productId);
                }
            }
        }

        Map<Id, Decimal> remaining = new Map<Id, Decimal>();
        for (List<Inventory__c> rows : loadInventory(productIds).values()) {
            for (Inventory__c inv : rows) {
                Decimal current = remaining.containsKey(inv.Product__c) ? remaining.get(inv.Product__c) : 0;
                remaining.put(inv.Product__c, current + inv.Quantity_On_Hand__c);
            }
        }

        for (Order__c o : orders) {
            List<ItemLine> lines = linesByOrder.containsKey(o.Id) ? linesByOrder.get(o.Id) : new List<ItemLine>();
            Map<Id, Decimal> need = new Map<Id, Decimal>();
            List<String> shortages = new List<String>();
            for (ItemLine l : lines) {
                if (l.productId == null) {
                    shortages.add('item without Product');
                    continue;
                }
                Decimal q = need.containsKey(l.productId) ? need.get(l.productId) : 0;
                need.put(l.productId, q + l.quantity);
            }
            Map<Id, String> names = new Map<Id, String>();
            for (ItemLine l : lines) {
                names.put(l.productId, l.productName);
            }
            for (Id pid : need.keySet()) {
                Decimal available = remaining.containsKey(pid) ? remaining.get(pid) : 0;
                if (available < need.get(pid)) {
                    shortages.add(names.get(pid) + ' (need ' + need.get(pid) + ', available ' + available + ')');
                }
            }
            if (!shortages.isEmpty()) {
                o.addError('[OMS-TR01] Insufficient stock: ' + String.join(shortages, '; '));
                continue;
            }
            for (Id pid : need.keySet()) {
                remaining.put(pid, remaining.get(pid) - need.get(pid));
            }
            o.Inventory_Applied__c = true;
        }
    }

    /** Writes stock changes (after update): deducts for deductOrderIds, restocks for restockOrderIds. */
    public static void apply(Set<Id> deductOrderIds, Set<Id> restockOrderIds) {
        if (deductOrderIds.isEmpty() && restockOrderIds.isEmpty()) {
            return;
        }
        Set<Id> all = new Set<Id>(deductOrderIds);
        all.addAll(restockOrderIds);

        Map<Id, Decimal> delta = new Map<Id, Decimal>();
        Map<Id, List<ItemLine>> linesByOrder = loadLines(all);
        for (Id orderId : linesByOrder.keySet()) {
            Decimal sign = deductOrderIds.contains(orderId) ? -1 : 1;
            for (ItemLine l : linesByOrder.get(orderId)) {
                if (l.productId == null) {
                    continue;
                }
                Decimal d = delta.containsKey(l.productId) ? delta.get(l.productId) : 0;
                delta.put(l.productId, d + sign * l.quantity);
            }
        }

        Map<Id, List<Inventory__c>> invByProduct = loadInventory(delta.keySet());
        Map<Id, Inventory__c> changed = new Map<Id, Inventory__c>();
        for (Id pid : delta.keySet()) {
            List<Inventory__c> rows = invByProduct.get(pid);
            if (rows == null || rows.isEmpty()) {
                continue;
            }
            Decimal d = delta.get(pid);
            if (d >= 0) {
                rows[0].Quantity_On_Hand__c += d;
                changed.put(rows[0].Id, rows[0]);
                continue;
            }
            Decimal toTake = -d;
            for (Inventory__c inv : rows) {
                if (toTake <= 0) {
                    break;
                }
                Decimal take = Math.min(toTake, inv.Quantity_On_Hand__c);
                inv.Quantity_On_Hand__c -= take;
                toTake -= take;
                changed.put(inv.Id, inv);
            }
            if (toTake > 0) {
                // Cannot happen after reserve() checked the stock; VR21 blocks it if it ever does.
                rows[0].Quantity_On_Hand__c -= toTake;
                changed.put(rows[0].Id, rows[0]);
            }
        }
        update changed.values();
    }

    private static Map<Id, List<ItemLine>> loadLines(Set<Id> orderIds) {
        Map<Id, List<ItemLine>> result = new Map<Id, List<ItemLine>>();
        for (Order_Item__c item : [
            SELECT Order__c, Product__c, Product__r.Name, Quantity__c
            FROM Order_Item__c
            WHERE Order__c IN :orderIds
        ]) {
            ItemLine l = new ItemLine();
            l.productId = item.Product__c;
            l.productName = item.Product__r.Name;
            l.quantity = item.Quantity__c;
            if (!result.containsKey(item.Order__c)) {
                result.put(item.Order__c, new List<ItemLine>());
            }
            result.get(item.Order__c).add(l);
        }
        return result;
    }

    /** Locks (FOR UPDATE) stock rows so two concurrent transactions cannot consume the same units. */
    private static Map<Id, List<Inventory__c>> loadInventory(Set<Id> productIds) {
        Map<Id, List<Inventory__c>> result = new Map<Id, List<Inventory__c>>();
        if (productIds.isEmpty()) {
            return result;
        }
        for (Inventory__c inv : [
            SELECT Id, Product__c, Quantity_On_Hand__c
            FROM Inventory__c
            WHERE Product__c IN :productIds
            FOR UPDATE
        ]) {
            if (!result.containsKey(inv.Product__c)) {
                result.put(inv.Product__c, new List<Inventory__c>());
            }
            result.get(inv.Product__c).add(inv);
        }
        return result;
    }
}
