#!/usr/bin/env bash
# Runs the Postman collection with newman, using a token from the sf CLI (the token is never committed).
# Usage: scripts/run-newman.sh [org-alias] [run-name]
set -euo pipefail
ORG="${1:-oms-dev}"
RUN="${2:-$(date +%Y%m%d-%H%M%S)}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$ROOT/postman/local.env.json"   # git-ignored (postman/*env*.json)
OUT="$ROOT/evidence/newman/$RUN"
NEWMAN="$ROOT/node_modules/.bin/newman"   # version locked in package-lock.json

if [[ ! -x "$NEWMAN" ]]; then
  echo "newman is not installed. Run 'npm ci' in $ROOT first." >&2
  exit 1
fi
mkdir -p "$OUT"

INSTANCE_URL="$(sf org display -o "$ORG" --json | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["result"]["instanceUrl"])')"
TOKEN="$(sf org auth show-access-token -o "$ORG" --json -p | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["result"]["accessToken"])')"
INSTANCE_URL="$INSTANCE_URL" TOKEN="$TOKEN" python3 -I -c '
import json, os
print(json.dumps({"name": "local", "values": [
    {"key": "instanceUrl", "value": os.environ["INSTANCE_URL"], "enabled": True},
    {"key": "accessToken", "value": os.environ["TOKEN"], "enabled": True}]}))' > "$ENV_FILE"

"$NEWMAN" run "$ROOT/postman/OMS.postman_collection.json" \
  -e "$ENV_FILE" \
  --reporters cli,json,htmlextra \
  --reporter-json-export "$OUT/newman-report.json" \
  --reporter-htmlextra-export "$OUT/newman-report.html" \
  --reporter-htmlextra-skipSensitiveData \
  | tee "$OUT/newman-cli.txt"

python3 -I "$ROOT/scripts/sanitize_evidence.py" "$ORG"
