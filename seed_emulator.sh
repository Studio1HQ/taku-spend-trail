#!/bin/bash
# Replay the synthetic alerts into a Taku OS emulator.
#   - bank SMS go into the SMS database with their original dates (needs root, via God Mode)
#   - card and wallet alerts go to /sdcard/Download/spend-trail/notifications.jsonl,
#     because Android can't backdate a notification; the latest few are also posted live
#   - rates.json goes next to them
# usage: seed_emulator.sh [serial]     (run generate_alerts.py first)
set -euo pipefail
cd "$(dirname "$0")"
S=${1:-emulator-5580}; T=/data/local/tmp/spend-trail; D=/sdcard/Download/spend-trail
LIVE=${LIVE:-6}
a() { adb -s "$S" "$@"; }
root() { a shell "taku-plugin godmode local '{\"target\":\"local\",\"action\":\"shell\",\"command\":\"$1\"}'"; }

[ -f data/sms.jsonl ] || { echo "run generate_alerts.py first" >&2; exit 1; }

echo "== timezone"
a shell cmd alarm set-timezone Africa/Lagos
a shell 'getprop persist.sys.timezone; date'

echo "== SMS"
python3 -I - data/sms.jsonl > /tmp/seed-sms.$$ <<'PY'
import json, shlex, sys
print("content delete --uri content://sms")
for line in open(sys.argv[1]):
    m = json.loads(line)
    print("content insert --uri content://sms/inbox"
          f" --bind address:s:{shlex.quote(m['address'])}"
          # the content tool splits bindings on ":", so escape colons in the text
          f" --bind body:s:{shlex.quote(m['body'].replace(':', chr(92) + ':'))}"
          f" --bind date:l:{m['date']} --bind date_sent:l:{m['date']}"
          " --bind read:i:1 --bind seen:i:1")
print("echo SMS_ROWS=$(content query --uri content://sms/inbox --projection _id | grep -c Row)")
print("echo SEED_DONE")
PY
a shell "rm -rf $T && mkdir -p $T"
a push /tmp/seed-sms.$$ $T/seed-sms.sh >/dev/null; rm -f /tmp/seed-sms.$$
# God Mode's local shell has a short timeout, so run the inserts in the background and wait
root "setsid nohup sh $T/seed-sms.sh > $T/seed-sms.log 2>&1 < /dev/null &" >/dev/null
for _ in $(seq 1 120); do
  out=$(root "tail -n 2 $T/seed-sms.log")
  case "$out" in *SEED_DONE*) break ;; esac; sleep 2
done
echo "$out" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["result"]["output"], end="")'


echo "== notification history and rates"
a shell "rm -rf $D && mkdir -p $D"
a push data/notifications.jsonl data/rates.json $D/ >/dev/null
a shell "ls -l $D"

echo "== posting the latest $LIVE card and wallet alerts as live notifications"
tail -n "$LIVE" data/notifications.jsonl | python3 -I -c '
import json, shlex, sys
for i, line in enumerate(sys.stdin):
    n = json.loads(line)
    print("cmd notification post -t", shlex.quote(n["title"]), "spend-trail-%d" % i, shlex.quote(n["text"]))
' | while read -r cmd; do a shell "$cmd" </dev/null >/dev/null; done
a shell 'cmd notification list' | grep -c spend-trail || true
