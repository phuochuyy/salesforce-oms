"""Generates postman/OMS.postman_collection.json.

The collection is generated from code so every request carries its test case ID (API-xxx / BULK-xxx)
and consistent test scripts. Run: python3 scripts/build_postman.py
"""
import json
import os
import urllib.parse

API = "v64.0"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "postman", "OMS.postman_collection.json")


def q(soql):
    # Keep {{var}} placeholders unencoded so Postman substitutes them (record Ids need no encoding).
    return "{{baseUrl}}/query?q=" + urllib.parse.quote(soql, safe="{}")


def req(name, method, url, body=None, tests="", pre="", content_type="application/json"):
    item = {"name": name, "request": {"method": method, "header": [], "url": url}, "event": []}
    if body is not None:
        raw = body if isinstance(body, str) else json.dumps(body, ensure_ascii=False, indent=2)
        item["request"]["body"] = {"mode": "raw", "raw": raw}
        item["request"]["header"].append({"key": "Content-Type", "value": content_type})
    if pre:
        item["event"].append({"listen": "prerequest", "script": {"type": "text/javascript", "exec": pre.strip().split("\n")}})
    if tests:
        item["event"].append({"listen": "test", "script": {"type": "text/javascript", "exec": tests.strip().split("\n")}})
    return item


def folder(name, items):
    return {"name": name, "item": items}


def sobj(name, rid="", ext=""):
    path = f"{{{{baseUrl}}}}/sobjects/{name}"
    if ext:
        return f"{path}/{ext}"
    return f"{path}/{rid}" if rid else path


EXPECT_VR = """
pm.test('{tc}: HTTP 400', () => pm.response.to.have.status(400));
pm.test('{tc}: error {code}', () => {{
    const err = pm.response.json()[0];
    pm.expect(err.message).to.include('{code}');
}});
"""


def expect_vr(tc, code):
    return EXPECT_VR.format(tc=tc, code=code)


def expect_status(tc, *codes):
    lst = ", ".join(str(c) for c in codes)
    return f"pm.test('{tc}: HTTP {lst}', () => pm.expect(pm.response.code).to.be.oneOf([{lst}]));\n"


V = "pm.collectionVariables"

# ---------------------------------------------------------------- 00 setup
setup = folder("00 Setup", [
    req("SETUP-01 Get seed Accounts/Contacts", "GET",
        q("SELECT Id, Name, (SELECT Id FROM Contacts) FROM Account WHERE Name LIKE 'OMS Test - %' ORDER BY Name"),
        tests=f"""
pm.test('SETUP-01: 2 seed accounts exist', () => pm.expect(pm.response.json().totalSize).to.eql(2));
const r = pm.response.json().records;
{V}.set('accAlpha', r[0].Id);
{V}.set('conAlpha', r[0].Contacts.records[0].Id);
{V}.set('accBeta', r[1].Id);
{V}.set('conBeta', r[1].Contacts.records[0].Id);
{V}.set('runId', Date.now().toString());
"""),
    req("SETUP-02 Get seed inventory", "GET",
        q("SELECT Id, SKU__c, Product__c FROM Inventory__c WHERE SKU__c LIKE 'OMS-%' ORDER BY SKU__c"),
        tests=f"""
const map = {{ 'OMS-LAP-14': 'Laptop', 'OMS-MOU-01': 'Mouse', 'OMS-SRV-01': 'Server', 'OMS-OOS-01': 'Oos' }};
pm.response.json().records.forEach(r => {{
    if (!map[r.SKU__c]) return;
    {V}.set('inv' + map[r.SKU__c], r.Id);
    {V}.set('prod' + map[r.SKU__c], r.Product__c);
}});
pm.test('SETUP-02: all 4 seed stock rows found', () => pm.expect({V}.get('invOos')).to.be.a('string'));
"""),
    req("SETUP-03 Reset stock (Laptop 50, Mouse 500, Server 3, OOS 0)", "PATCH",
        "{{baseUrl}}/composite/sobjects",
        body={"allOrNone": True, "records": [
            {"attributes": {"type": "Inventory__c"}, "id": "{{invLaptop}}", "Quantity_On_Hand__c": 50},
            {"attributes": {"type": "Inventory__c"}, "id": "{{invMouse}}", "Quantity_On_Hand__c": 500},
            {"attributes": {"type": "Inventory__c"}, "id": "{{invServer}}", "Quantity_On_Hand__c": 3},
            {"attributes": {"type": "Inventory__c"}, "id": "{{invOos}}", "Quantity_On_Hand__c": 0},
        ]},
        tests="pm.test('SETUP-03: 4 rows updated', () => pm.expect(pm.response.json().every(r => r.success)).to.be.true);"),
])

# ---------------------------------------------------------------- 01 REST create & validation
rest = folder("01 REST - create & validation", [
    req("API-001 Create order without Status", "POST", sobj("Order__c"),
        body={"Account__c": "{{accAlpha}}", "Order_Date__c": "2026-01-28"},
        tests=expect_status("API-001", 201) + f"{V}.set('orderDefault', pm.response.json().id);"),
    req("API-002 New order defaults to Draft and Draft Expiry = Order Date + 7", "GET",
        sobj("Order__c", "{{orderDefault}}") + "?fields=Status__c,Order_Date__c,Draft_Expiry_Date__c,Inventory_Applied__c",
        tests="""
const o = pm.response.json();
pm.test('API-002: Status defaults to Draft', () => pm.expect(o.Status__c).to.eql('Draft'));
pm.test('API-002: Draft Expiry = 2026-02-04', () => pm.expect(o.Draft_Expiry_Date__c).to.eql('2026-02-04'));
"""),
    req("API-003 Create order with Status Confirmed", "POST", sobj("Order__c"),
        body={"Account__c": "{{accAlpha}}", "Status__c": "Confirmed"},
        tests=expect_vr("API-003", "[OMS-VR01]")),
    req("API-004 Contact of another Account", "POST", sobj("Order__c"),
        body={"Account__c": "{{accAlpha}}", "Contact__c": "{{conBeta}}"},
        tests=expect_vr("API-004", "[OMS-VR07]")),
    req("API-005 Invalid picklist value", "POST", sobj("Order__c"),
        body={"Account__c": "{{accAlpha}}", "Status__c": "Shipped"},
        tests="""
pm.test('API-005: HTTP 400', () => pm.response.to.have.status(400));
pm.test('API-005: INVALID_OR_NULL_FOR_RESTRICTED_PICKLIST', () =>
    pm.expect(pm.response.json()[0].errorCode).to.eql('INVALID_OR_NULL_FOR_RESTRICTED_PICKLIST'));
"""),
    req("API-006 Missing Account (required)", "POST", sobj("Order__c"),
        body={"Status__c": "Draft"},
        tests="""
pm.test('API-006: HTTP 400', () => pm.response.to.have.status(400));
pm.test('API-006: REQUIRED_FIELD_MISSING', () => pm.expect(pm.response.json()[0].errorCode).to.eql('REQUIRED_FIELD_MISSING'));
"""),
    req("API-007 Discount 60%", "POST", sobj("Order_Item__c"),
        body={"Order__c": "{{orderDefault}}", "Product__c": "{{prodMouse}}", "Quantity__c": 1, "Unit_Price__c": 100, "Discount__c": 60},
        tests=expect_vr("API-007", "[OMS-VR11]")),
    req("API-008 Try to set Inventory_Applied__c over the API", "PATCH", sobj("Order__c", "{{orderDefault}}"),
        body={"Inventory_Applied__c": True},
        tests=expect_status("API-008", 204)),
    req("API-009 Inventory_Applied__c change is ignored", "GET",
        sobj("Order__c", "{{orderDefault}}") + "?fields=Inventory_Applied__c",
        tests="pm.test('API-009: flag is still false', () => pm.expect(pm.response.json().Inventory_Applied__c).to.eql(false));"),
    req("API-010 Payment for a Draft order", "POST", sobj("Payment__c"),
        body={"Order__c": "{{orderDefault}}", "Amount__c": 100, "Status__c": "Success", "Transaction_Id__c": "DRAFT-{{runId}}"},
        tests=expect_vr("API-010", "[OMS-VR32]")),
])

# ---------------------------------------------------------------- 02 composite
def composite(all_or_none, account, contact, items):
    reqs = [{"method": "POST", "url": f"/services/data/{API}/sobjects/Order__c", "referenceId": "refOrder",
             "body": {"Account__c": account, "Contact__c": contact, "Status__c": "Draft"}}]
    for i, it in enumerate(items, 1):
        body = {"Order__c": "@{refOrder.id}"}
        body.update(it)
        reqs.append({"method": "POST", "url": f"/services/data/{API}/sobjects/Order_Item__c",
                     "referenceId": f"refItem{i}", "body": body})
    return {"allOrNone": all_or_none, "compositeRequest": reqs}


GOOD_ITEMS = [
    {"Product__c": "{{prodLaptop}}", "Quantity__c": 2, "Unit_Price__c": 15000000, "Discount__c": 0},
    {"Product__c": "{{prodMouse}}", "Quantity__c": 5, "Unit_Price__c": 200000, "Discount__c": 10},
]
BAD_ITEMS = [
    {"Product__c": "{{prodMouse}}", "Quantity__c": 1, "Unit_Price__c": 200000},
    {"Product__c": "{{prodMouse}}", "Quantity__c": 0, "Unit_Price__c": 200000},
]
COUNT_BETA = q("SELECT COUNT() FROM Order__c WHERE Account__c = '{{accBeta}}'")

comp = folder("02 Composite API", [
    req("API-011 Composite allOrNone=true: order + 2 items", "POST", "{{baseUrl}}/composite",
        body=composite(True, "{{accAlpha}}", "{{conAlpha}}", GOOD_ITEMS),
        tests=f"""
const res = pm.response.json().compositeResponse;
pm.test('API-011: all 3 subrequests 201', () => pm.expect(res.map(r => r.httpStatusCode)).to.eql([201, 201, 201]));
{V}.set('orderMain', res[0].body.id);
{V}.set('itemMain1', res[1].body.id);
"""),
    req("API-012 Roll-up & formula of the new order", "GET",
        sobj("Order__c", "{{orderMain}}") + "?fields=Total_Amount__c,Item_Count__c,Requires_Approval__c",
        tests="""
const o = pm.response.json();
pm.test('API-012: Total = 2x15.000.000 + 5x200.000x90% = 30.900.000', () => pm.expect(o.Total_Amount__c).to.eql(30900000));
pm.test('API-012: Item Count = 2', () => pm.expect(o.Item_Count__c).to.eql(2));
pm.test('API-012: under threshold, no approval needed', () => pm.expect(o.Requires_Approval__c).to.eql(false));
"""),
    req("API-013 Count Beta orders (before)", "GET", COUNT_BETA,
        tests=f"{V}.set('betaCount', pm.response.json().totalSize);"),
    req("API-014 Composite allOrNone=true with one bad item", "POST", "{{baseUrl}}/composite",
        body=composite(True, "{{accBeta}}", "{{conBeta}}", BAD_ITEMS),
        tests="""
const res = pm.response.json().compositeResponse;
pm.test('API-014: no subrequest created (201)', () => pm.expect(res.filter(r => r.httpStatusCode === 201)).to.have.lengthOf(0));
pm.test('API-014: bad item reports [OMS-VR12]', () => pm.expect(JSON.stringify(res[2].body)).to.include('[OMS-VR12]'));
pm.test('API-014: other subrequests PROCESSING_HALTED', () => pm.expect(res[0].body[0].errorCode).to.eql('PROCESSING_HALTED'));
"""),
    req("API-015 Rollback: Beta order count unchanged", "GET", COUNT_BETA,
        tests=f"pm.test('API-015: no orphan order', () => pm.expect(pm.response.json().totalSize).to.eql({V}.get('betaCount')));"),
    req("API-016 Composite allOrNone=false with one bad item", "POST", "{{baseUrl}}/composite",
        body=composite(False, "{{accBeta}}", "{{conBeta}}", BAD_ITEMS),
        tests="""
const res = pm.response.json().compositeResponse;
pm.test('API-016: order and valid item created, bad item 400', () => pm.expect(res.map(r => r.httpStatusCode)).to.eql([201, 201, 400]));
"""),
    req("API-017 Partial success: Beta has exactly 1 more order", "GET", COUNT_BETA,
        tests=f"pm.test('API-017: betaCount + 1', () => pm.expect(pm.response.json().totalSize).to.eql({V}.get('betaCount') + 1));"),
])

# ---------------------------------------------------------------- 03 lifecycle
STOCK = q("SELECT SKU__c, Quantity_On_Hand__c FROM Inventory__c WHERE SKU__c IN ('OMS-LAP-14','OMS-MOU-01','OMS-SRV-01') ORDER BY SKU__c")
STOCK_JS = "const s = {}; pm.response.json().records.forEach(r => s[r.SKU__c] = r.Quantity_On_Hand__c);"

life = folder("03 Order lifecycle", [
    req("API-018 Confirm order", "PATCH", sobj("Order__c", "{{orderMain}}"), body={"Status__c": "Confirmed"},
        tests=expect_status("API-018", 204)),
    req("API-019 Stock deducted correctly", "GET", STOCK,
        tests=STOCK_JS + """
pm.test('API-019: Laptop 50 → 48', () => pm.expect(s['OMS-LAP-14']).to.eql(48));
pm.test('API-019: Mouse 500 → 495', () => pm.expect(s['OMS-MOU-01']).to.eql(495));
"""),
    req("API-020 Send Confirm again (retry)", "PATCH", sobj("Order__c", "{{orderMain}}"), body={"Status__c": "Confirmed"},
        tests=expect_status("API-020", 204)),
    req("API-021 Retry does not deduct twice", "GET", STOCK,
        tests=STOCK_JS + """
pm.test('API-021: Laptop still 48', () => pm.expect(s['OMS-LAP-14']).to.eql(48));
pm.test('API-021: Mouse still 495', () => pm.expect(s['OMS-MOU-01']).to.eql(495));
"""),
    req("API-022 Add item to Confirmed order", "POST", sobj("Order_Item__c"),
        body={"Order__c": "{{orderMain}}", "Product__c": "{{prodMouse}}", "Quantity__c": 1, "Unit_Price__c": 1},
        tests=expect_vr("API-022", "[OMS-VR13]")),
    req("API-023 Delete item of Confirmed order", "DELETE", sobj("Order_Item__c", "{{itemMain1}}"),
        tests=expect_vr("API-023", "[OMS-TR02]")),
    req("API-024 Upsert Payment (Pending) by Transaction Id", "PATCH",
        sobj("Payment__c", ext="Transaction_Id__c/GW-{{runId}}"),
        body={"Order__c": "{{orderMain}}", "Amount__c": 30900000, "Status__c": "Pending", "Payment_Method__c": "Bank Transfer"},
        tests=expect_status("API-024", 201)),
    req("API-025 Gateway resends the same transaction (Success)", "PATCH",
        sobj("Payment__c", ext="Transaction_Id__c/GW-{{runId}}"),
        body={"Amount__c": 30900000, "Status__c": "Success"},
        tests=expect_status("API-025", 200, 204)),
    req("API-026 Exactly 1 Payment and correct Paid Amount", "GET",
        q("SELECT Paid_Amount__c, (SELECT Id FROM Payments__r) FROM Order__c WHERE Id = '{{orderMain}}'"),
        tests="""
const o = pm.response.json().records[0];
pm.test('API-026: exactly 1 payment', () => pm.expect(o.Payments__r.totalSize).to.eql(1));
pm.test('API-026: Paid Amount = 30.900.000', () => pm.expect(o.Paid_Amount__c).to.eql(30900000));
"""),
    req("API-027 Move to Paid", "PATCH", sobj("Order__c", "{{orderMain}}"), body={"Status__c": "Paid"},
        tests=expect_status("API-027", 204)),
    req("API-028 Move to Completed", "PATCH", sobj("Order__c", "{{orderMain}}"), body={"Status__c": "Completed"},
        tests=expect_status("API-028", 204)),
    req("API-029 Edit a Completed order", "PATCH", sobj("Order__c", "{{orderMain}}"), body={"Order_Date__c": "2026-01-01"},
        tests=expect_vr("API-029", "[OMS-VR03]")),
])

# ---------------------------------------------------------------- 04 stock & cancel
def one_line_order(ref_account, product, qty, price):
    return composite(True, ref_account, None, [{"Product__c": product, "Quantity__c": qty, "Unit_Price__c": price}])


def strip_contact(body):
    del body["compositeRequest"][0]["body"]["Contact__c"]
    return body


stock = folder("04 Stock & cancellation", [
    req("API-030 Create order Server x5 (3 in stock)", "POST", "{{baseUrl}}/composite",
        body=strip_contact(one_line_order("{{accBeta}}", "{{prodServer}}", 5, 1000000)),
        tests=f"{V}.set('orderServer', pm.response.json().compositeResponse[0].body.id);" + expect_status("API-030", 200)),
    req("API-031 Confirm without enough stock", "PATCH", sobj("Order__c", "{{orderServer}}"), body={"Status__c": "Confirmed"},
        tests=expect_vr("API-031", "[OMS-TR01]") + "pm.test('API-031: reports need 5, available 3', () => pm.expect(pm.response.json()[0].message).to.include('need 5, available 3'));"),
    req("API-032 Create order Laptop x3", "POST", "{{baseUrl}}/composite",
        body=strip_contact(one_line_order("{{accAlpha}}", "{{prodLaptop}}", 3, 15000000)),
        tests=f"{V}.set('orderCancel', pm.response.json().compositeResponse[0].body.id);" + expect_status("API-032", 200)),
    req("API-033 Confirm order Laptop x3", "PATCH", sobj("Order__c", "{{orderCancel}}"), body={"Status__c": "Confirmed"},
        tests=expect_status("API-033", 204)),
    req("API-034 Cancel without reason", "PATCH", sobj("Order__c", "{{orderCancel}}"), body={"Status__c": "Cancelled"},
        tests=expect_vr("API-034", "[OMS-VR06]")),
    req("API-035 Cancel with reason", "PATCH", sobj("Order__c", "{{orderCancel}}"),
        body={"Status__c": "Cancelled", "Cancel_Reason__c": "Customer cancelled (API test)"},
        tests=expect_status("API-035", 204)),
    req("API-036 Stock is restored", "GET", STOCK,
        tests=STOCK_JS + "pm.test('API-036: Laptop 48 → 45 → 48', () => pm.expect(s['OMS-LAP-14']).to.eql(48));"),
])

# ---------------------------------------------------------------- 05 exploratory
explore = folder("05 Exploratory - data integrity", [
    req("API-037 Create order Laptop x1", "POST", "{{baseUrl}}/composite",
        body=strip_contact(one_line_order("{{accAlpha}}", "{{prodLaptop}}", 1, 15000000)),
        tests=f"{V}.set('orderDelete', pm.response.json().compositeResponse[0].body.id);" + expect_status("API-037", 200)),
    req("API-038 Confirm order Laptop x1 (stock 48 → 47)", "PATCH", sobj("Order__c", "{{orderDelete}}"), body={"Status__c": "Confirmed"},
        tests=expect_status("API-038", 204)),
    req("API-039 Delete a Confirmed order", "DELETE", sobj("Order__c", "{{orderDelete}}"),
        tests=f"""
{V}.set('deleteBlocked', pm.response.code === 400);
pm.test('API-039: API returns 204 (deleted) or 400 (blocked)', () => pm.expect(pm.response.code).to.be.oneOf([204, 400]));
"""),
    req("API-040 Deleting a Confirmed order must not lose stock", "GET", STOCK,
        tests=STOCK_JS + f"""
const blocked = {V}.get('deleteBlocked');
pm.test('API-040: deducted units stay with an existing order or return to stock when the order is deleted', () =>
    pm.expect(s['OMS-LAP-14']).to.eql(blocked ? 47 : 48));
"""),
    req("API-041 Create a temporary Product + Draft order using it", "POST", "{{baseUrl}}/composite",
        body={"allOrNone": True, "compositeRequest": [
            {"method": "POST", "url": f"/services/data/{API}/sobjects/Product2", "referenceId": "p",
             "body": {"Name": "OMS Temp Product {{runId}}", "IsActive": True}},
            {"method": "POST", "url": f"/services/data/{API}/sobjects/Order__c", "referenceId": "o",
             "body": {"Account__c": "{{accAlpha}}", "Status__c": "Draft"}},
            {"method": "POST", "url": f"/services/data/{API}/sobjects/Order_Item__c", "referenceId": "i",
             "body": {"Order__c": "@{o.id}", "Product__c": "@{p.id}", "Quantity__c": 1, "Unit_Price__c": 10}},
        ]},
        tests=f"""
const res = pm.response.json().compositeResponse;
{V}.set('tempProduct', res[0].body.id);
{V}.set('tempOrder', res[1].body.id);
{V}.set('tempItem', res[2].body.id);
pm.test('API-041: 3 records created', () => pm.expect(res.map(r => r.httpStatusCode)).to.eql([201, 201, 201]));
"""),
    req("API-042 Delete a Product used by an order", "DELETE", sobj("Product2", "{{tempProduct}}"),
        tests=f"""
{V}.set('productDeleteBlocked', pm.response.code === 400);
pm.test('API-042: a Product used by an order cannot be deleted', () => pm.response.to.have.status(400));
"""),
    req("API-043 Order item keeps its Product", "GET", sobj("Order_Item__c", "{{tempItem}}") + "?fields=Product__c",
        tests="pm.test('API-043: Product__c is not cleared', () => pm.expect(pm.response.json().Product__c).to.not.be.null);"),
    req("API-044 Clean up: delete the temporary Draft order", "DELETE", sobj("Order__c", "{{tempOrder}}"),
        tests=expect_status("API-044", 204)),
    req("API-045 Unused Product can be deleted", "DELETE", sobj("Product2", "{{tempProduct}}"),
        tests=expect_status("API-045", 204)),
    req("API-046 Delete a Confirmed order is blocked with [OMS-TR03]", "DELETE", sobj("Order__c", "{{orderDelete}}"),
        tests=expect_vr("API-046", "[OMS-TR03]")),
])

# ---------------------------------------------------------------- 06 bulk
POLL = """
const job = pm.response.json();
const tries = Number(pm.collectionVariables.get('pollTries') || 0);
if (!['JobComplete', 'Failed', 'Aborted'].includes(job.state) && tries < 60) {
    pm.collectionVariables.set('pollTries', tries + 1);
    setTimeout(() => {}, 3000);
    pm.execution.setNextRequest(pm.info.requestName);
} else {
    pm.collectionVariables.set('pollTries', 0);
    TESTS
}
"""


def poll(tests):
    return POLL.replace("TESTS", tests.strip().replace("\n", "\n    "))


def ingest_job(name, obj, op, var, ext=None):
    body = {"object": obj, "operation": op, "contentType": "CSV", "lineEnding": "LF"}
    if ext:
        body["externalIdFieldName"] = ext
    return req(name, "POST", "{{baseUrl}}/jobs/ingest", body=body,
               tests=f"{V}.set('{var}', pm.response.json().id);\npm.test('{name[:8]}: job Open', () => pm.expect(pm.response.json().state).to.eql('Open'));")


def upload(name, var, csv_var):
    return req(name, "PUT", "{{baseUrl}}/jobs/ingest/{{" + var + "}}/batches", body="{{" + csv_var + "}}",
               content_type="text/csv", tests=expect_status(name[:8], 201))


def close(name, var):
    return req(name, "PATCH", "{{baseUrl}}/jobs/ingest/{{" + var + "}}", body={"state": "UploadComplete"},
               tests=expect_status(name[:8], 200))


ORDERS_CSV_PRE = f"""
// 1,000 orders: 10 rows Status=Confirmed (VR01), 10 rows with Beta's Contact (VR07), the rest valid.
const rows = ['Account__c,Contact__c,Status__c,Order_Date__c'];
for (let i = 0; i < 1000; i++) {{
    let contact = '', status = 'Draft';
    if (i % 100 === 0) status = 'Confirmed';
    if (i % 100 === 50) contact = {V}.get('conBeta');
    rows.push([{V}.get('accAlpha'), contact, status, '2026-03-01'].join(','));
}}
{V}.set('ordersCsv', rows.join('\\n'));
"""

bulk = folder("06 Bulk API 2.0", [
    ingest_job("BULK-001 Create ingest job: insert Order__c", "Order__c", "insert", "jobOrders"),
    req("BULK-002 Upload CSV with 1,000 orders", "PUT", "{{baseUrl}}/jobs/ingest/{{jobOrders}}/batches", body="{{ordersCsv}}",
        content_type="text/csv", pre=ORDERS_CSV_PRE, tests=expect_status("BULK-002", 201)),
    close("BULK-003 UploadComplete", "jobOrders"),
    req("BULK-004 Wait for the job and check counts", "GET", "{{baseUrl}}/jobs/ingest/{{jobOrders}}",
        tests=poll("""
pm.test('BULK-004: JobComplete', () => pm.expect(job.state).to.eql('JobComplete'));
pm.test('BULK-004: 1,000 rows processed', () => pm.expect(job.numberRecordsProcessed).to.eql(1000));
pm.test('BULK-004: 20 rows failed', () => pm.expect(job.numberRecordsFailed).to.eql(20));
""")),
    req("BULK-005 failedResults: VR01/VR07 errors", "GET", "{{baseUrl}}/jobs/ingest/{{jobOrders}}/failedResults",
        tests="""
const lines = pm.response.text().trim().split('\\n').slice(1);
pm.test('BULK-005: 20 failed rows', () => pm.expect(lines).to.have.lengthOf(20));
pm.test('BULK-005: 10 rows [OMS-VR01]', () => pm.expect(lines.filter(l => l.includes('[OMS-VR01]'))).to.have.lengthOf(10));
pm.test('BULK-005: 10 rows [OMS-VR07]', () => pm.expect(lines.filter(l => l.includes('[OMS-VR07]'))).to.have.lengthOf(10));
"""),
    req("BULK-006 successfulResults: collect Ids for cleanup", "GET", "{{baseUrl}}/jobs/ingest/{{jobOrders}}/successfulResults",
        tests=f"""
const lines = pm.response.text().trim().split('\\n');
const header = lines[0].split(',').map(h => h.replace(/"/g, ''));
const idx = header.indexOf('sf__Id');
const ids = lines.slice(1).map(l => l.split(',')[idx].replace(/"/g, ''));
pm.test('BULK-006: 980 successful rows', () => pm.expect(ids).to.have.lengthOf(980));
{V}.set('deleteCsv', ['Id'].concat(ids).join('\\n'));
"""),
    req("BULK-007 Before-save Flow ran for all 980 bulk orders", "GET",
        q("SELECT COUNT() FROM Order__c WHERE Order_Date__c = 2026-03-01 AND Draft_Expiry_Date__c = 2026-03-08"),
        tests="pm.test('BULK-007: 980 orders have Draft Expiry = 2026-03-08', () => pm.expect(pm.response.json().totalSize).to.eql(980));"),
    ingest_job("BULK-008 Create delete job (clean up 980 orders)", "Order__c", "delete", "jobDelete"),
    upload("BULK-009 Upload Ids to delete", "jobDelete", "deleteCsv"),
    close("BULK-010 UploadComplete", "jobDelete"),
    req("BULK-011 Wait for the delete job", "GET", "{{baseUrl}}/jobs/ingest/{{jobDelete}}",
        tests=poll("""
pm.test('BULK-011: JobComplete', () => pm.expect(job.state).to.eql('JobComplete'));
pm.test('BULK-011: 980 deleted, 0 failed', () => pm.expect([job.numberRecordsProcessed, job.numberRecordsFailed]).to.eql([980, 0]));
""")),
    ingest_job("BULK-012 Create upsert job: Inventory by SKU__c", "Inventory__c", "upsert", "jobInv", ext="SKU__c"),
    req("BULK-013 Upload 3 stock rows", "PUT", "{{baseUrl}}/jobs/ingest/{{jobInv}}/batches",
        body="SKU__c,Name,Quantity_On_Hand__c\nOMS-MOU-01,Wireless Mouse - Main WH,600\nOMS-NEW-{{runId}},New item without product,10\nOMS-OOS-01,Out Of Stock - Main WH,-5",
        content_type="text/csv", tests=expect_status("BULK-013", 201)),
    close("BULK-014 UploadComplete", "jobInv"),
    req("BULK-015 Wait for the upsert job", "GET", "{{baseUrl}}/jobs/ingest/{{jobInv}}",
        tests=poll("""
pm.test('BULK-015: 3 rows, 2 failed', () => pm.expect([job.numberRecordsProcessed, job.numberRecordsFailed]).to.eql([3, 2]));
""")),
    req("BULK-016 Failed upsert rows report VR21/VR22", "GET",
        "{{baseUrl}}/jobs/ingest/{{jobInv}}/failedResults",
        tests="""
const t = pm.response.text();
pm.test('BULK-016: row without Product reports [OMS-VR22]', () => pm.expect(t).to.include('[OMS-VR22]'));
pm.test('BULK-016: negative stock row reports [OMS-VR21]', () => pm.expect(t).to.include('[OMS-VR21]'));
"""),
    req("BULK-017 Mouse updated to 600, no new row created", "GET",
        q("SELECT COUNT(Id) n, MAX(Quantity_On_Hand__c) q FROM Inventory__c WHERE SKU__c = 'OMS-MOU-01'"),
        tests="""
const r = pm.response.json().records[0];
pm.test('BULK-017: 1 row, qty 600', () => pm.expect([r.n, r.q]).to.eql([1, 600]));
"""),
])

collection = {
    "info": {
        "name": "OMS - Salesforce Backend API Tests",
        "description": "REST, Composite and Bulk API 2.0 tests for the Order Management System. "
                       "Environment variables: instanceUrl, accessToken (see scripts/run-newman.sh).",
        "schema": "https://schema.getpostman.com/json/collection/v2.1.0/collection.json",
    },
    "auth": {"type": "bearer", "bearer": [{"key": "token", "value": "{{accessToken}}", "type": "string"}]},
    "variable": [{"key": "baseUrl", "value": "{{instanceUrl}}/services/data/" + API}],
    "item": [setup, rest, comp, life, stock, explore, bulk],
}

os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, "w") as f:
    json.dump(collection, f, ensure_ascii=False, indent=2)
n = sum(len(fd["item"]) for fd in collection["item"])
print(f"wrote {OUT}: {n} requests")
