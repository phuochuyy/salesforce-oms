"""Builds docs/03-test-cases.csv (test cases + requirement traceability) from real run results.

Sources: Apex run (evidence/apex/<run>/stdout.json), newman run (evidence/newman/<run>/newman-report.json)
and SOQL run (evidence/soql/<run>.md). Usage:
    python3 scripts/build_test_cases.py <apex-run> <newman-run> <soql-run>
"""
import csv
import json
import os
import re
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APEX_RUN, NEWMAN_RUN, SOQL_RUN = sys.argv[1:4]

REQS = {
    "REQ-OMS-01": "Accounts own many orders; Contact belongs to the Account",
    "REQ-OMS-02": "An order holds many items, each with a Product and Quantity > 0",
    "REQ-OMS-03": "Order lifecycle and status transitions",
    "REQ-OMS-04": "Totals calculated from quantity, price and discount",
    "REQ-OMS-05": "Stock check on confirm and stock deduction",
    "REQ-OMS-06": "Restock when a confirmed order is cancelled",
    "REQ-OMS-07": "Manager approval above 50,000,000",
    "REQ-OMS-08": "Completed orders and non-Draft items are locked",
    "REQ-OMS-09": "Expired Draft orders are cancelled automatically",
    "REQ-OMS-10": "Payments, paid amount and idempotent payment retries",
    "REQ-OMS-11": "Bulk create/update over the API",
    "REQ-OMS-12": "Re-processing never moves stock twice",
}

APEX_SCOPE = {
    "TR": "Apex Trigger & Class", "OE": "Order of Execution", "TX": "Transaction & Rollback",
    "VR": "Validation Rules", "REL": "Object Relationship", "CALC": "Formula & Roll-up Summary",
    "FLOW": "Flow", "PAY": "Payment, Roll-up & External ID", "APR": "Approval Process",
    "BULK": "Bulkification & Governor Limits", "ASYNC": "Asynchronous Apex",
}

# Requirement per test case; ranges are inclusive.
APEX_REQ = {
    "TR": [(1, 5, "05"), (6, 7, "06"), (8, 9, "12"), (10, 10, "05"), (11, 12, "08"), (13, 13, "05"), (14, 15, "06")],
    "OE": [(1, 1, "07")], "TX": [(1, 2, "05")],
    "VR": [(1, 5, "03"), (6, 6, "06"), (7, 8, "01"), (9, 9, "02"), (10, 10, "01"), (11, 13, "04"),
           (14, 15, "02"), (16, 17, "08"), (18, 20, "05")],
    "REL": [(1, 1, "01"), (2, 5, "02")], "CALC": [(1, 3, "04"), (4, 4, "07")], "FLOW": [(1, 3, "09")],
    "PAY": [(1, 4, "10"), (5, 6, "03"), (7, 8, "10"), (9, 9, "08"), (10, 10, "03")],
    "APR": [(1, 7, "07")], "BULK": [(1, 4, "11")], "ASYNC": [(1, 4, "09")],
}
API_REQ = [(1, 2, "03"), (3, 3, "03"), (4, 4, "01"), (5, 5, "03"), (6, 6, "01"), (7, 7, "04"), (8, 9, "12"),
           (10, 10, "10"), (11, 17, "11"), (18, 19, "05"), (20, 21, "12"), (22, 23, "08"), (24, 26, "10"),
           (27, 28, "03"), (29, 29, "08"), (30, 31, "05"), (32, 36, "06"), (37, 40, "06"), (41, 45, "02"),
           (46, 46, "06")]
BULKAPI_REQ = [(1, 15, "11"), (16, 17, "05")]
SOQL_REQ = {"C01": "04", "C02": "10", "C03": "12", "C04": "02", "C05": "05", "C06": "07", "C07": "10",
            "C08": "09", "C09": "03", "C10": "06"}
DEFECTS = {"TC-OMS-TR-014": "DEF-OMS-001", "TC-OMS-TR-015": "DEF-OMS-001", "TC-OMS-REL-003": "DEF-OMS-002",
           "TC-OMS-REL-004": "DEF-OMS-002", "TC-OMS-REL-005": "DEF-OMS-002",
           "TC-OMS-API-039": "DEF-OMS-001", "TC-OMS-API-040": "DEF-OMS-001", "TC-OMS-API-046": "DEF-OMS-001",
           "TC-OMS-API-042": "DEF-OMS-002", "TC-OMS-API-043": "DEF-OMS-002", "TC-OMS-SOQL-C04": "DEF-OMS-002"}


def lookup(ranges, n):
    for lo, hi, req in ranges:
        if lo <= n <= hi:
            return "REQ-OMS-" + req
    raise KeyError(n)


def words(camel):
    s = re.sub(r"(?<=[a-z0-9])(?=[A-Z])", " ", camel)
    return s[0].upper() + s[1:]


rows = []

# ---------------- Apex
apex = json.load(open(os.path.join(ROOT, "evidence/apex", APEX_RUN, "stdout.json")))["result"]["tests"]
for t in apex:
    m = re.match(r"tc_OMS_([A-Z]+)_(\d+)_(\w+)", t["MethodName"])
    if not m:
        continue
    area, num, title = m.group(1), int(m.group(2)), m.group(3)
    tc = f"TC-OMS-{area}-{num:03d}"
    rows.append({
        "TC ID": tc, "Level": "Apex test", "Scope": APEX_SCOPE[area], "Requirement": lookup(APEX_REQ[area], num),
        "Test case / expected result": words(title),
        "Automated by": f"{t['ApexClass']['Name']}.{t['MethodName']}",
        "Result": "Pass" if t["Outcome"] == "Pass" else "Fail",
        "Evidence": f"evidence/apex/{APEX_RUN}/", "Defect": DEFECTS.get(tc, ""),
    })

# ---------------- Postman / newman
run = json.load(open(os.path.join(ROOT, "evidence/newman", NEWMAN_RUN, "newman-report.json")))["run"]
seen = {}
for ex in run["executions"]:
    name = ex["item"]["name"]
    m = re.match(r"(API|BULK)-(\d+) (.*)", name)
    if not m:
        continue
    kind, num, title = m.group(1), int(m.group(2)), m.group(3)
    tc = f"TC-OMS-{'API' if kind == 'API' else 'BULKAPI'}-{num:03d}"
    asserts = ex.get("assertions", [])
    failed = any(a.get("error") for a in asserts)
    # polling requests execute several times: keep the last execution
    seen[tc] = {
        "TC ID": tc, "Level": "API (Postman/newman)",
        "Scope": "API Testing - " + ("Bulk API 2.0" if kind == "BULK" else
                                     "Composite API" if 11 <= num <= 17 else "REST API"),
        "Requirement": lookup(API_REQ if kind == "API" else BULKAPI_REQ, num),
        "Test case / expected result": title + (" — " + "; ".join(a["assertion"].split(": ", 1)[-1] for a in asserts) if asserts else ""),
        "Automated by": f"postman/OMS.postman_collection.json › {name}",
        "Result": "Fail" if failed else "Pass",
        "Evidence": f"evidence/newman/{NEWMAN_RUN}/newman-report.html", "Defect": DEFECTS.get(tc, ""),
    }
rows.extend(seen.values())

# ---------------- SOQL
for line in open(os.path.join(ROOT, "evidence/soql", f"{SOQL_RUN}.md")):
    m = re.match(r"\| (C\d+) \| (.*?) \| (PASS|FAIL) \| (.*?) \|", line)
    if not m:
        continue
    tc = f"TC-OMS-SOQL-{m.group(1)}"
    rows.append({
        "TC ID": tc, "Level": "SOQL check", "Scope": "SOQL Testing", "Requirement": "REQ-OMS-" + SOQL_REQ[m.group(1)],
        "Test case / expected result": m.group(2), "Automated by": f"soql/{m.group(1)}-*.soql via scripts/run_soql_checks.py",
        "Result": m.group(3).title(), "Evidence": f"evidence/soql/{SOQL_RUN}.md", "Defect": DEFECTS.get(tc, ""),
    })

out = os.path.join(ROOT, "docs", "03-test-cases.csv")
with open(out, "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
    w.writeheader()
    w.writerows(rows)

# ---------------- RTM summary
cover = {r: Counter() for r in REQS}
for r in rows:
    cover[r["Requirement"]][r["Result"]] += 1
lines = ["| Requirement | Description | Test cases | Pass | Fail |", "|---|---|---|---|---|"]
for req, desc in REQS.items():
    c = cover[req]
    lines.append(f"| {req} | {desc} | {sum(c.values())} | {c['Pass']} | {c['Fail']} |")
with open(os.path.join(ROOT, "docs", "03-rtm.md"), "w") as f:
    f.write("# Requirement Traceability Matrix\n\n"
            f"Generated by `scripts/build_test_cases.py` from runs: Apex `{APEX_RUN}`, newman `{NEWMAN_RUN}`, "
            f"SOQL `{SOQL_RUN}`. Full list: [03-test-cases.csv](03-test-cases.csv).\n\n" + "\n".join(lines) + "\n")

by_level = Counter(r["Level"] for r in rows)
results = Counter(r["Result"] for r in rows)
uncovered = [r for r, c in cover.items() if not sum(c.values())]
print(f"{len(rows)} test cases: {dict(by_level)} results: {dict(results)} uncovered requirements: {uncovered}")
