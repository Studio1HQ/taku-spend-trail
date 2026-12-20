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
 ('l1','LeapDay','DEBIT',1000,'2024-02-29'), ('l2','LeapDay','DEBIT',1000,'2025-02-28'),
 ('h1','TooMuch','DEBIT',1000,'2026-01-15'), ('h2','TooMuch','DEBIT',1101,'2026-02-15'),
 ('c1','CreditOnly','CREDIT',1000,'2026-01-15'), ('c2','CreditOnly','CREDIT',1000,'2026-02-15'),
 ('s1','Sparse','DEBIT',1000,'2026-01-01'), ('s2','Sparse','DEBIT',1000,'2026-02-12'),
 ('t1','FrequentShop','DEBIT',1000,'2026-01-01'),
 ('t2','FrequentShop','DEBIT',1000,'2026-01-08'),
 ('t3','FrequentShop','DEBIT',1000,'2026-01-10'),
 ('t4','FrequentShop','DEBIT',1000,'2026-01-15'),
 ('b1','MixedCadence','DEBIT',1000,'2026-01-01'),
 ('b2','MixedCadence','DEBIT',1000,'2026-01-08'),
 ('b3','MixedCadence','DEBIT',1000,'2026-02-05'),
 ('d1','AmountDrift','DEBIT',1000,'2026-01-01'),
 ('d2','AmountDrift','DEBIT',1090,'2026-01-08'),
 ('d3','AmountDrift','DEBIT',1180,'2026-01-15')
)
SELECT id, merchant, direction, cents, unixepoch(occurred) * 1000 FROM samples;
.read subscription-rules.sql
SELECT merchant || '|' || cadence || '|' || supporting_charges || '|' ||
       matched_pairs || '|' || lastChargeDate || '|' || nextExpectedDate || '|' || dateBasis
FROM subscription_candidates ORDER BY merchant;
SQL
)
expected='Four|4-weekly|2|1|2026-01-29|2026-02-26|UTC
LeapDay|yearly|2|1|2025-02-28|2026-02-28|UTC
MonthEnd|monthly|2|1|2026-02-28|2026-03-31|UTC
Monthly|monthly|2|1|2026-02-15|2026-03-15|UTC
Weekly|weekly|2|1|2026-01-08|2026-01-15|UTC
Yearly|yearly|2|1|2026-01-15|2027-01-15|UTC'
[ "$result" = "$expected" ] || { echo "Unexpected cadence results: $result" >&2; exit 1; }
echo "Subscription tests passed: whole sequences, frequent shop, all cadences, date projections, amount bounds and credits"
