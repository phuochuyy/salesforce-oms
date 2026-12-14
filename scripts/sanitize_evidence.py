"""Removes org secrets and identifiers from evidence/ before it is committed.

Replaces the current access token, username, org Id, user Id and instance host of the given org.
Usage: python3 scripts/sanitize_evidence.py [org-alias]
"""
import json
import os
import subprocess
import sys
from urllib.parse import urlparse

ORG = sys.argv[1] if len(sys.argv) > 1 else "oms-dev"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def sf(*args):
    out = subprocess.run(["sf", *args, "--json"], capture_output=True, text=True, check=True).stdout
    return json.loads(out)["result"]


info = sf("org", "display", "-o", ORG)
token = sf("org", "auth", "show-access-token", "-o", ORG, "-p")["accessToken"]
host = urlparse(info["instanceUrl"]).netloc
replacements = [
    (token, "<access-token>"),
    (info["username"], "<username>"),
    (host, "<instance>"),
    (host.split(".")[0], "<instance>"),  # newman stores url.host as an array of labels
    (info["id"], "<org-id>"),
    (info["id"][:15], "<org-id>"),
]
user = sf("data", "query", "-o", ORG, "-q", f"SELECT Id FROM User WHERE Username = '{info['username']}'")["records"]
if user:
    replacements += [(user[0]["Id"], "<user-id>"), (user[0]["Id"][:15], "<user-id>")]

changed = 0
for base, _, files in os.walk(os.path.join(ROOT, "evidence")):
    for name in files:
        path = os.path.join(base, name)
        try:
            text = open(path, encoding="utf-8").read()
        except UnicodeDecodeError:
            continue
        new = text
        for old, rep in replacements:
            new = new.replace(old, rep)
        if new != text:
            open(path, "w", encoding="utf-8").write(new)
            changed += 1
print(f"sanitized {changed} file(s)")
