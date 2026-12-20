#!/system/bin/sh
set -eu
umask 077
cd "$(dirname "$0")"
test -r assets/import/normalized.jsonl || {
  echo "Run build-normalized.sh first" >&2
  exit 1
}
tmp=output/analysis.tmp
manifest_tmp=assets/import/manifest.tmp
trap 'rm -f "$tmp" "$manifest_tmp"' EXIT HUP INT TERM
sqlite3 -batch -bail -noheader :memory: < analysis.sql > "$tmp"
sqlite3 :memory: "SELECT json_valid(CAST(readfile('$tmp') AS TEXT));" | grep -qx 1
sqlite3 :memory: "SELECT json_extract(CAST(readfile('$tmp') AS TEXT),
  '$.transactionCount');" | grep -qx 119
sqlite3 :memory: "
  WITH report(j) AS (SELECT CAST(readfile('$tmp') AS TEXT))
  SELECT (SELECT sum(json_extract(value, '$.count'))
            FROM json_each(j, '$.categories')) = 119
     AND (SELECT sum(json_extract(value, '$.count'))
            FROM json_each(j, '$.merchants')) = 119
  FROM report;" | grep -qx 1
mv "$tmp" output/analysis.json
chmod 600 output/analysis.json
cp output/analysis.json assets/import/analysis.json
chmod 600 assets/import/analysis.json
analysis_hash=$(sha256sum assets/import/analysis.json | awk '{print $1}')
sqlite3 -noheader :memory: "SELECT json_set(CAST(readfile(
  'assets/import/manifest.json') AS TEXT), '$.bundled.\"analysis.json\"',
  '$analysis_hash');" > "$manifest_tmp"
mv "$manifest_tmp" assets/import/manifest.json
chmod 600 assets/import/manifest.json
echo "Category and merchant summaries ready"
