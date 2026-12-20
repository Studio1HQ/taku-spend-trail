#!/system/bin/sh
set -eu
umask 077

cd "$(dirname "$0")"
for file in sms.jsonl notifications.jsonl rates.json; do
  [ -f "input/$file" ] || { echo "Missing input/$file" >&2; exit 1; }
done

# Build JSON arrays only in SQLite memory; do not echo or persist alert bodies.
check=$(sqlite3 :memory: "
WITH docs(name, body, expected) AS (
  SELECT 'sms', CAST(readfile('input/sms.jsonl') AS TEXT), 90
  UNION ALL SELECT 'notifications', CAST(readfile('input/notifications.jsonl') AS TEXT), 46
), parsed AS (
  SELECT name, expected,
    '[' || replace(trim(body, char(10) || char(13)), char(10), ',') || ']' AS doc
  FROM docs
)
SELECT CASE WHEN
  (SELECT count(*) FROM parsed WHERE json_valid(doc) AND json_array_length(doc)=expected)=2
  AND (SELECT count(*) FROM parsed, json_each(doc) AS entry
       WHERE json_type(entry.value)='object'
         AND CASE WHEN name='sms' THEN
           json_type(entry.value, '$.address')='text'
           AND json_type(entry.value, '$.date')='integer'
           AND json_type(entry.value, '$.body')='text'
         ELSE
           json_type(entry.value, '$.package')='text'
           AND json_type(entry.value, '$.postTime')='integer'
           AND json_type(entry.value, '$.title')='text'
           AND json_type(entry.value, '$.text')='text'
         END)=136
  AND json_valid(CAST(readfile('input/rates.json') AS TEXT))
  AND json_type(CAST(readfile('input/rates.json') AS TEXT), '$.rates')='object'
THEN 'OK' ELSE 'INVALID' END
FROM parsed LIMIT 1;")
[ "$check" = OK ] || { echo "Import validation failed" >&2; exit 1; }

echo "Inputs valid: 90 SMS + 46 notification alerts; rates JSON validated"
