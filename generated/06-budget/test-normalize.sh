#!/system/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p output
testfile=output/test-normalized.tmp
trap 'rm -f "$testfile"' EXIT HUP INT TERM
hex() { printf '%s' "$1" | od -An -tx1 | tr -d ' \n' | tr a-f A-F; }
{
  printf 'RATE|GBP|1.25\nRATE|JPY|0.007\nRATE|EUR|1.10\n'
  printf 'ALERT|sms|%s|%s|1700000000000|0\n' \
    "$(hex Bank)" "$(hex 'Acct 1234 debited GBP 10.00 at AMZN Mktp on Tuesday')"
  printf 'ALERT|notification|%s|%s|1700000040000|0\n' \
    "$(hex wallet)" "$(hex 'You spent £10.00 at Amazon.com')"
  printf 'ALERT|notification|%s|%s|1700000121000|1\n' \
    "$(hex wallet)" "$(hex 'You spent £10.00 at Amazon.com')"
  printf 'ALERT|notification|%s|%s|1700000200000|2\n' \
    "$(hex wallet)" "$(hex 'You spent ¥1000 at Market')"
  printf 'ALERT|notification|%s|%s|1700000300000|3\n' \
    "$(hex wallet)" "$(hex 'Northwind purchase €13,99 at NETFLIX.COM')"
  printf 'ALERT|notification|%s|%s|1700000500000|4\n' \
    "$(hex wallet)" "$(hex 'Northwind purchase €1,399 at NETFLIX.COM')"
  printf 'ALERT|notification|%s|%s|1700000600000|5\n' \
    "$(hex wallet)" "$(hex 'You spent £5.00 at BOLT RIDES LAGOS')"
  printf 'ALERT|sms|%s|%s|1700000640000|1\n' \
    "$(hex Bank)" "$(hex 'Acct debited GBP 5.00 at BOLT.EU/O/2610 on Tuesday')"
  printf 'ALERT|notification|%s|%s|1700000700000|6\n' \
    "$(hex wallet)" "$(hex 'Paid £7.00 to Tesco Express')"
  printf 'ALERT|notification|%s|%s|1700000740000|7\n' \
    "$(hex wallet)" "$(hex 'Paid £7.00 to Tesco Stores 2041')"
  i=0
  while [ "$i" -lt 126 ]; do
    printf 'ALERT|sms|%s|%s|%s|%s\n' \
      "$(hex Bank)" "$(hex 'Your OTP is 123456')" "$((1700000800000 + i))" "$((i + 2))"
    i=$((i + 1))
  done
} | awk -v aliases=merchant-aliases.tsv -f normalize.awk > "$testfile"
actual=$(sqlite3 :memory: "
  WITH doc(j) AS (SELECT '['||replace(trim(CAST(readfile('$testfile') AS TEXT),
    char(10)||char(13)),char(10),',')||']'),
  rows AS (SELECT value FROM doc,json_each(j))
  SELECT count(*) || '|' ||
    count(DISTINCT json_extract(value,'$.transactionId')) || '|' ||
    sum(json_extract(value,'$.merchant')='Amazon') || '|' ||
    sum(json_extract(value,'$.usdMinor')=1250) || '|' ||
    sum(json_extract(value,'$.usdMinor')=700) || '|' ||
    sum(json_extract(value,'$.merchant')='Bolt') || '|' ||
    sum(json_extract(value,'$.merchant')='Tesco') || '|' ||
    sum(json_extract(value,'$.currency')='EUR' AND
      json_extract(value,'$.amountMinor')=1399 AND
      json_extract(value,'$.usdMinor')=1539) || '|' ||
    sum(json_extract(value,'$.currency')='EUR' AND
      json_extract(value,'$.amountMinor')=139900 AND
      json_extract(value,'$.usdMinor')=153890)
  FROM rows;")
[ "$actual" = '10|7|3|3|1|2|2|1|1' ] ||
  { echo "Unexpected result: $actual" >&2; exit 1; }
echo "Parser tests passed: decimal comma, thousands comma, Bolt/Tesco/Amazon aliases, 2-minute boundary, FX and OTP"
