#!/system/bin/sh
set -eu
umask 077
cd "$(dirname "$0")"
sh prepare-import.sh >/dev/null
mkdir -p output
tmp=output/normalized.tmp
trap 'rm -f "$tmp"' EXIT HUP INT TERM
{
  sqlite3 -noheader :memory: "
    SELECT 'RATE|' || key || '|' || value
    FROM json_each(CAST(readfile('input/rates.json') AS TEXT), '$.rates');"
  sqlite3 -noheader :memory: "
    WITH docs(source,doc) AS (
      SELECT 'sms','['||replace(trim(CAST(readfile('input/sms.jsonl') AS TEXT),
        char(10)||char(13)),char(10),',')||']'
      UNION ALL SELECT 'notification','['||replace(trim(CAST(
        readfile('input/notifications.jsonl') AS TEXT),char(10)||char(13)),char(10),',')||']'
    ), alerts AS (
      SELECT source, CAST(entry.key AS INTEGER) AS position,
        hex(CASE WHEN source='sms' THEN json_extract(entry.value,'$.address')
          ELSE json_extract(entry.value,'$.package') END) AS source_label,
        hex(CASE WHEN source='sms' THEN json_extract(entry.value,'$.body')
          ELSE json_extract(entry.value,'$.title')||' '||
            json_extract(entry.value,'$.text') END) AS body,
        CASE WHEN source='sms' THEN json_extract(entry.value,'$.date')
          ELSE json_extract(entry.value,'$.postTime') END AS occurred_at
      FROM docs, json_each(docs.doc) AS entry
    )
    SELECT 'ALERT|' || source || '|' || source_label || '|' || body || '|' ||
      occurred_at || '|' || position
    FROM alerts ORDER BY occurred_at,source,position;"
} | awk -v aliases=merchant-aliases.tsv -v strictAliases=1 \
  -v mapfile=output/merchant-map.tmp \
  -f normalize.awk > "$tmp"
sqlite3 :memory: "SELECT json_valid('['||replace(trim(CAST(
  readfile('$tmp') AS TEXT),char(10)||char(13)),char(10),',')||']');" |
  grep -qx 1
counts=$(sqlite3 :memory: "
  WITH doc(j) AS (SELECT '['||replace(trim(CAST(readfile('$tmp') AS TEXT),
    char(10)||char(13)),char(10),',')||']')
  SELECT count(*) || '|' || count(DISTINCT json_extract(value,'$.transactionId'))
  FROM doc,json_each(j);")
[ "$counts" = '120|119' ] || { echo "Unexpected normalized counts: $counts" >&2; exit 1; }
mv "$tmp" output/normalized.jsonl
chmod 600 output/normalized.jsonl
LC_ALL=C sort -o output/merchant-map.tsv output/merchant-map.tmp
chmod 600 output/merchant-map.tsv
rm -f output/merchant-map.tmp
mkdir -p assets/import
chmod 700 assets/import
cp output/normalized.jsonl assets/import/normalized.jsonl
cp input/rates.json assets/import/rates.json
chmod 600 assets/import/normalized.jsonl assets/import/rates.json
cmp output/normalized.jsonl assets/import/normalized.jsonl >/dev/null
normalized_hash=$(sha256sum assets/import/normalized.jsonl | awk '{print $1}')
rates_hash=$(sha256sum assets/import/rates.json | awk '{print $1}')
sms_hash=$(sha256sum input/sms.jsonl | awk '{print $1}')
notifications_hash=$(sha256sum input/notifications.jsonl | awk '{print $1}')
cat > assets/import/manifest.json <<EOF
{"version":2,"inputAlerts":136,"smsCount":90,"notificationCount":46,"paymentObservations":120,"uniqueTransactions":119,"ignored":{"otp":6,"balanceOnly":9,"declined":1},"bundled":{"normalized.jsonl":"$normalized_hash","rates.json":"$rates_hash"},"sourceChecksums":{"sms.jsonl":"$sms_hash","notifications.jsonl":"$notifications_hash"}}
EOF
chmod 600 assets/import/manifest.json
# The source alerts stay in input/, but are not embedded verbatim in the future APK.
rm -f assets/import/sms.jsonl assets/import/notifications.jsonl
rm -f assets/import/analysis.json output/analysis.json
sh build-analysis.sh
echo "Normalized bundle ready: 120 payment observations, 119 transactions"
