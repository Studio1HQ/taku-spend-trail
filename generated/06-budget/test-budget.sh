#!/system/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p output
pattern=$(sed -n 's/.*static final String PATTERN = "\(.*\)";/\1/p' \
  android/src/org/agentos/localapp/spendtrail/BudgetAmount.java)
test -n "$pattern"
printf '%s\n' \
  '1|valid' '0.01|valid' '.5|valid' '10.99|valid' \
  '0|invalid' '0.00|invalid' '-1|invalid' '1.001|invalid' \
  '1,000|invalid' '1e2|invalid' '1.|invalid' '+2|invalid' 'text|invalid' |
  awk -F'|' -v p="$pattern" '
    { valid = $1 ~ ("^" p "$") && $1 + 0 > 0
      if ((valid ? "valid" : "invalid") != $2) exit 1
      checked++
    }
    END { if (checked != 13) exit 1 }
  '

dbfile=$(mktemp output/budget-test.XXXXXX)
trap 'rm -f "$dbfile"' EXIT HUP INT TERM
sqlite3 -batch -bail "$dbfile" <<'SQL'
.bail on
.read schema.sql
CREATE TABLE import_state (asset_hash TEXT NOT NULL, completed_at_ms INTEGER NOT NULL);
INSERT INTO transactions (id, amount_minor, currency, usd_minor, usd_rate,
    direction, credit_kind, merchant, occurred_at_ms, time_basis, review_state,
    created_at_ms)
VALUES ('retained',1845,'GBP',2343,'1.27','DEBIT','NONE','Tesco',1793490612000,
        'RECEIVED','AUTO',1793490612000);
INSERT INTO import_state VALUES ('existing-import',1793490612000);
PRAGMA user_version=1;
.read budget-schema.sql
PRAGMA user_version=2;
INSERT INTO monthly_budget (singleton,usd_minor) VALUES (1,75000);
SQL
result=$(sqlite3 "$dbfile" "SELECT
  (SELECT count(*) FROM transactions WHERE id='retained') || '|' ||
  (SELECT asset_hash FROM import_state) || '|' ||
  (SELECT usd_minor FROM monthly_budget WHERE singleton=1) || '|' ||
  (SELECT user_version FROM pragma_user_version);")
[ "$result" = '1|existing-import|75000|2' ] || {
  echo "Budget migration or restart persistence failed: $result" >&2
  exit 1
}
if sqlite3 -batch -bail "$dbfile" \
  "UPDATE monthly_budget SET usd_minor=0 WHERE singleton=1;" >/dev/null 2>&1; then
  echo "Zero budget was accepted" >&2
  exit 1
fi
sqlite3 -batch -bail "$dbfile" \
  "UPDATE monthly_budget SET usd_minor=125001 WHERE singleton=1;
   DELETE FROM monthly_budget WHERE singleton=1;" >/dev/null
result=$(sqlite3 "$dbfile" "SELECT
  (SELECT count(*) FROM monthly_budget) || '|' ||
  (SELECT count(*) FROM transactions WHERE id='retained') || '|' ||
  (SELECT count(*) FROM import_state);")
[ "$result" = '0|1|1' ] || {
  echo "Budget change/clear touched imported data: $result" >&2
  exit 1
}
echo "Budget tests passed: input format, positive-only storage, restart, change, clear and data-preserving migration"
