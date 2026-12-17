"""Runs the SOQL reconciliation checks in soql/ against an org and writes a report.

Usage: python3 scripts/run_soql_checks.py [org-alias] [run-name]
Each check prints PASS/FAIL; the report goes to evidence/soql/<run-name>.md.
"""
import datetime
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ORG = sys.argv[1] if len(sys.argv) > 1 else "oms-dev"
RUN = sys.argv[2] if len(sys.argv) > 2 else datetime.datetime.now().strftime("%Y%m%d-%H%M%S")


def load(name):
    with open(os.path.join(ROOT, "soql", name)) as f:
        text = f.read()
    comment = " ".join(l[2:].strip() for l in text.splitlines() if l.startswith("--"))
    soql = " ".join(l.strip() for l in text.splitlines() if l.strip() and not l.startswith("--"))
    return comment, soql


def query(soql):
    out = subprocess.run(["sf", "data", "query", "-o", ORG, "-q", soql, "--json"],
                         capture_output=True, text=True, check=True).stdout
    return json.loads(out)["result"]["records"]


def money(v):
    return round(float(v or 0), 2)


def expect_empty(name):
    comment, soql = load(name)
    rows = query(soql)
    return comment, len(rows) == 0, f"{len(rows)} row(s)", rows[:5]


def c01():
    comment, soql = load("C01-order-total-vs-items.soql")
    orders = query(soql)
    sums = {r["Order__c"]: r for r in query(load("C01b-item-totals.soql")[1])}
    bad = []
    for o in orders:
        s = sums.get(o["Id"], {"total": 0, "n": 0})
        if money(o["Total_Amount__c"]) != money(s["total"]) or int(o["Item_Count__c"] or 0) != int(s["n"]):
            bad.append({"order": o["Name"], "rollup": o["Total_Amount__c"], "sum": s["total"]})
    return comment, not bad, f"{len(orders)} orders compared, {len(bad)} mismatch(es)", bad[:5]


def c02():
    comment, soql = load("C02-paid-amount-vs-payments.soql")
    orders = query(soql)
    bad = []
    for o in orders:
        pays = (o.get("Payments__r") or {}).get("records", [])
        expected = sum(money(p["Amount__c"]) for p in pays if p["Status__c"] == "Success")
        if money(o["Paid_Amount__c"]) != round(expected, 2):
            bad.append({"order": o["Name"], "rollup": o["Paid_Amount__c"], "sum": expected})
    return comment, not bad, f"{len(orders)} orders compared, {len(bad)} mismatch(es)", bad[:5]


def c09():
    comment, soql = load("C09-paid-not-fully-paid.soql")
    orders = query(soql)
    bad = [o["Name"] for o in orders if money(o["Paid_Amount__c"]) < money(o["Total_Amount__c"])]
    return comment, not bad, f"{len(orders)} Paid/Completed orders, {len(bad)} not fully paid", bad[:5]


CHECKS = [
    ("C01", c01),
    ("C02", c02),
    ("C03", lambda: expect_empty("C03-inventory-flag-vs-status.soql")),
    ("C04", lambda: expect_empty("C04-items-without-product.soql")),
    ("C05", lambda: expect_empty("C05-invalid-stock-rows.soql")),
    ("C06", lambda: expect_empty("C06-unapproved-high-value.soql")),
    ("C07", lambda: expect_empty("C07-payments-on-wrong-status.soql")),
    ("C08", lambda: expect_empty("C08-expired-drafts.soql")),
    ("C09", c09),
    ("C10", lambda: expect_empty("C10-cancelled-with-money.soql")),
]

lines = [f"# SOQL reconciliation – {RUN}", "", f"Org alias: `{ORG}`", "",
         "| Check | Description | Result | Detail |", "|---|---|---|---|"]
failed = 0
for cid, fn in CHECKS:
    comment, ok, detail, sample = fn()
    failed += 0 if ok else 1
    desc = re.sub(r"^C\d+b?\s*", "", comment)
    print(f"{cid} {'PASS' if ok else 'FAIL'}  {detail}")
    extra = "" if ok else f" – sample: `{json.dumps(sample)[:200]}`"
    lines.append(f"| {cid} | {desc} | {'PASS' if ok else 'FAIL'} | {detail}{extra} |")

out_dir = os.path.join(ROOT, "evidence", "soql")
os.makedirs(out_dir, exist_ok=True)
with open(os.path.join(out_dir, f"{RUN}.md"), "w") as f:
    f.write("\n".join(lines) + "\n")
print(f"{len(CHECKS) - failed}/{len(CHECKS)} checks passed")
sys.exit(1 if failed else 0)
