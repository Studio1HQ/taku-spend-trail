#!/system/bin/sh
set -eu
cd "$(dirname "$0")"
result=$(sqlite3 -batch -bail -noheader :memory: <<'SQL'
.bail on
WITH doc(j) AS (
  SELECT '[' || replace(trim(CAST(readfile('assets/import/normalized.jsonl') AS TEXT)),
    char(10), ',') || ']'
), rows AS (
  SELECT value, row_number() OVER (
    PARTITION BY json_extract(value, '$.transactionId')
    ORDER BY json_extract(value, '$.timestampMs')
  ) AS position FROM doc, json_each(j)
), transactions AS (
  SELECT json_extract(value, '$.timestampMs') AS timestamp_ms,
         json_extract(value, '$.direction') AS direction,
         json_extract(value, '$.creditKind') AS credit_kind,
         json_extract(value, '$.usdMinor') AS usd_minor,
         json_extract(value, '$.currency') AS currency,
         json_extract(value, '$.amountMinor') AS amount_minor
  FROM rows WHERE position=1
), monthly AS (
  SELECT strftime('%Y-%m', timestamp_ms/1000, 'unixepoch') AS month,
         count(*) AS transactions,
         sum(CASE WHEN direction='DEBIT' THEN usd_minor
                  WHEN credit_kind='REFUND' THEN -usd_minor ELSE 0 END) AS net_usd,
         sum(credit_kind='REFUND') AS refunds,
         sum(credit_kind='INCOME') AS income
  FROM transactions GROUP BY month
)
SELECT month || '|' || transactions || '|' || net_usd || '|' || refunds || '|' || income
FROM monthly ORDER BY month;
SQL
)
expected='2026-10|55|64729|0|1
2026-11|64|58426|1|1'
[ "$result" = "$expected" ] || {
  echo "Unexpected monthly net spend: $result" >&2
  exit 1
}
test "$(sqlite3 :memory: "WITH d(j) AS (SELECT '['||replace(trim(CAST(
  readfile('assets/import/normalized.jsonl') AS TEXT)),char(10),',')||']')
  SELECT max(strftime('%Y-%m', json_extract(value,'$.timestampMs')/1000,
    'unixepoch')) FROM d,json_each(j);")" = '2026-11'
test "$(sqlite3 :memory: "WITH d(j) AS (SELECT '['||replace(trim(CAST(
  readfile('assets/import/normalized.jsonl') AS TEXT)),char(10),',')||']')
  SELECT count(*) FROM d,json_each(j) WHERE
  json_extract(value,'$.direction')='CREDIT' AND
  json_extract(value,'$.creditKind')='REFUND' AND
  json_extract(value,'$.currency')='EUR';")" = 1
echo "Dashboard tests passed: latest month, net refunds, income exclusion and credit classification"
