#!/bin/bash
# Export the SMS inbox over adb and place it, with the card/wallet alerts and rates, in the
# Taku agent's workspace. The agent's own session cannot read the SMS provider or /sdcard.
# usage: stage_alerts.sh [serial]
set -euo pipefail
cd "$(dirname "$0")"
S=${1:-emulator-5582}; W=/data/local/agentos/work/spend-trail/input; T=/data/local/tmp/spend-trail-stage
X=$(mktemp -d); trap 'rm -rf "$X"' EXIT
a() { adb -s "$S" "$@"; }
a shell 'content query --uri content://sms/inbox --projection address:date:body --sort "date ASC"' > "$X/raw.txt" </dev/null
python3 -I - "$X/raw.txt" > "$X/sms.jsonl" <<'PY'
import json, re, sys
for m in re.finditer(r"^Row: \d+ address=(.*?), date=(\d+), body=(.*?)(?=\r?\nRow: |\r?\n?\Z)", open(sys.argv[1]).read(), re.S | re.M):
    print(json.dumps({"address": m[1], "date": int(m[2]), "body": m[3]}, ensure_ascii=False))
PY
wc -l < "$X/sms.jsonl"
a shell "rm -rf $T && mkdir -p $T"
a push "$X/sms.jsonl" data/notifications.jsonl data/rates.json $T/ >/dev/null
a shell "taku-plugin godmode local '{\"target\":\"local\",\"action\":\"shell\",\"command\":\"mkdir -p $W && cp $T/* $W/ && chown -R system:system $W && chmod 700 $W && chmod 600 $W/* && rm -rf $T && ls -laZ $W && wc -l $W/*.jsonl\"}'" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["result"]["output"])'
cp "$X/sms.jsonl" "${KEEP:-$X}/exported-sms.jsonl" 
