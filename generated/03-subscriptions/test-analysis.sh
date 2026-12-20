#!/system/bin/sh
set -eu
cd "$(dirname "$0")"
result=$(sqlite3 -batch -bail -noheader :memory: <<'SQL'
.bail on
CREATE TEMP TABLE transactions (
  id TEXT PRIMARY KEY, merchant TEXT, direction TEXT, usd_minor INTEGER, timestamp_ms INTEGER
);
INSERT INTO transactions
WITH samples(id, merchant, direction, cents, occurred) AS (VALUES
 ('w1','Weekly','DEBIT',1000,'2026-01-01'), ('w2','Weekly','DEBIT',1050,'2026-01-08'),
 ('f1','Four','DEBIT',1000,'2026-01-01'), ('f2','Four','DEBIT',1000,'2026-01-29'),
 ('m1','Monthly','DEBIT',1000,'2026-01-15'), ('m2','Monthly','DEBIT',1100,'2026-02-15'),
 ('e1','MonthEnd','DEBIT',1000,'2026-01-31'), ('e2','MonthEnd','DEBIT',1000,'2026-02-28'),
 ('y1','Yearly','DEBIT',1000,'2025-01-15'), ('y2','Yearly','DEBIT',1000,'2026-01-15'),
 ('h1','TooMuch','DEBIT',1000,'2026-01-15'), ('h2','TooMuch','DEBIT',1101,'2026-02-15'),
 ('c1','CreditOnly','CREDIT',1000,'2026-01-15'), ('c2','CreditOnly','CREDIT',1000,'2026-02-15'),
 ('s1','Sparse','DEBIT',1000,'2026-01-01'), ('s2','Sparse','DEBIT',1000,'2026-02-12')
)
SELECT id, merchant, direction, cents, unixepoch(occurred) * 1000 FROM samples;
.read subscription-rules.sql
SELECT merchant || '|' || cadence || '|' || supporting_charges
FROM subscription_candidates ORDER BY merchant;
SQL
)
expected='Four|4-weekly|2
MonthEnd|monthly|2
Monthly|monthly|2
Weekly|weekly|2
Yearly|yearly|2'
[ "$result" = "$expected" ] || { echo "Unexpected cadence results: $result" >&2; exit 1; }
echo "Subscription tests passed: four cadences, month-end, 10% boundary, credits and nonmatches"
