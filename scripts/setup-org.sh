#!/usr/bin/env bash
# Deploys OMS to an org and prepares it for testing.
# Usage: scripts/setup-org.sh [org-alias]
set -euo pipefail
ORG="${1:-oms-dev}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

sf project deploy start --source-dir force-app --target-org "$ORG" --wait 30
sf org assign permset --name OMS_Admin --target-org "$ORG"

# The approval queue's members are users in the OMS Sales Manager role: give it to the running user.
USERNAME="$(sf org display -o "$ORG" --json | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["result"]["username"])')"
ROLE_ID="$(sf data query -o "$ORG" -q "SELECT Id FROM UserRole WHERE DeveloperName = 'OMS_Sales_Manager'" --json \
  | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["result"]["records"][0]["Id"])')"
sf data update record -o "$ORG" -s User -w "Username='$USERNAME'" -v "UserRoleId=$ROLE_ID"

# Cancels expired Draft orders every day at 1 AM (time zone of the running user).
sf apex run --file scripts/schedule-jobs.apex --target-org "$ORG"

sf data import tree --plan data/seed-plan.json --target-org "$ORG"
