#!/system/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p output
testfile=output/test-normalized.tmp
trap 'rm -f "$testfile"' EXIT HUP INT TERM
hex() { printf '%s' "$1" | od -An -tx1 | tr -d ' \n' | tr a-f A-F; }
{
  printf 'RATE|GBP|1.25\nRATE|JPY|0.007\n'
  printf 'ALERT|sms|%s|%s|1700000000000|0\n' \
    "$(hex Bank)" "$(hex 'Acct 1234 debited GBP 10.00 at AMZN Mktp on Tuesday')"
  printf 'ALERT|notification|%s|%s|1700000040000|0\n' \
    "$(hex wallet)" "$(hex 'You spent £10.00 at Amazon.com')"
  printf 'ALERT|notification|%s|%s|1700000121000|1\n' \
    "$(hex wallet)" "$(hex 'You spent £10.00 at Amazon.com')"
  printf 'ALERT|notification|%s|%s|1700000200000|2\n' \
    "$(hex wallet)" "$(hex 'You spent ¥1000 at Market')"
  i=0
  while [ "$i" -lt 132 ]; do
    printf 'ALERT|sms|%s|%s|%s|%s\n' \
      "$(hex Bank)" "$(hex 'Your OTP is 123456')" "$((1700000300000 + i))" "$((i + 1))"
    i=$((i + 1))
  done
} | awk -f normalize.awk > "$testfile"
actual=$(sqlite3 :memory: "
  WITH doc(j) AS (SELECT '['||replace(trim(CAST(readfile('$testfile') AS TEXT),
    char(10)||char(13)),char(10),',')||']'),
  rows AS (SELECT value FROM doc,json_each(j))
  SELECT count(*) || '|' ||
    count(DISTINCT json_extract(value,'$.transactionId')) || '|' ||
    sum(json_extract(value,'$.merchant')='Amazon') || '|' ||
    sum(json_extract(value,'$.usdMinor')=1250) || '|' ||
    sum(json_extract(value,'$.usdMinor')=700)
  FROM rows;")
[ "$actual" = '4|3|3|3|1' ] || { echo "Unexpected result: $actual" >&2; exit 1; }
echo "Parser tests passed: aliases, 2-minute boundary, JPY conversion, OTP exclusion"
