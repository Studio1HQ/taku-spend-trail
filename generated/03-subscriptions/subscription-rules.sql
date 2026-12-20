CREATE TEMP VIEW subscription_pairs AS
WITH eligible AS (
  SELECT a.merchant, a.id AS first_id, b.id AS second_id,
         a.timestamp_ms AS first_ms, b.timestamp_ms AS second_ms,
         (b.timestamp_ms - a.timestamp_ms) / 86400000.0 AS gap_days,
         CAST(strftime('%Y', a.timestamp_ms / 1000, 'unixepoch') AS INTEGER) * 12 +
           CAST(strftime('%m', a.timestamp_ms / 1000, 'unixepoch') AS INTEGER) AS first_month,
         CAST(strftime('%Y', b.timestamp_ms / 1000, 'unixepoch') AS INTEGER) * 12 +
           CAST(strftime('%m', b.timestamp_ms / 1000, 'unixepoch') AS INTEGER) AS second_month,
         CAST(strftime('%d', a.timestamp_ms / 1000, 'unixepoch') AS INTEGER) AS first_day,
         CAST(strftime('%d', b.timestamp_ms / 1000, 'unixepoch') AS INTEGER) AS second_day,
         strftime('%m', a.timestamp_ms / 1000, 'unixepoch') !=
           strftime('%m', a.timestamp_ms / 1000, 'unixepoch', '+1 day') AS first_month_end,
         strftime('%m', b.timestamp_ms / 1000, 'unixepoch') !=
           strftime('%m', b.timestamp_ms / 1000, 'unixepoch', '+1 day') AS second_month_end
  FROM transactions a JOIN transactions b ON a.merchant = b.merchant
   AND a.timestamp_ms < b.timestamp_ms
  WHERE a.merchant IS NOT NULL
    AND a.direction = 'DEBIT' AND b.direction = 'DEBIT'
    AND a.usd_minor > 0 AND b.usd_minor > 0
    AND abs(b.usd_minor - a.usd_minor) * 10 <= a.usd_minor
    AND b.timestamp_ms - a.timestamp_ms BETWEEN 6 * 86400000 AND 370 * 86400000
), classified AS (
  SELECT merchant, first_id, second_id, gap_days,
    CASE
      WHEN gap_days BETWEEN 6 AND 8 THEN 'weekly'
      WHEN second_month - first_month = 1 AND gap_days BETWEEN 26 AND 33
       AND (abs(second_day - first_day) <= 2 OR (first_month_end AND second_month_end))
        THEN 'monthly'
      WHEN gap_days BETWEEN 27 AND 29 THEN '4-weekly'
      WHEN second_month - first_month BETWEEN 12 AND 13
       AND gap_days BETWEEN 362 AND 369
       AND (abs(second_day - first_day) <= 3 OR (first_month_end AND second_month_end))
        THEN 'yearly'
    END AS cadence
  FROM eligible
)
SELECT * FROM classified WHERE cadence IS NOT NULL;

CREATE TEMP VIEW subscription_candidates AS
WITH members AS (
  SELECT merchant, cadence, first_id AS id FROM subscription_pairs
  UNION SELECT merchant, cadence, second_id FROM subscription_pairs
), support AS (
  SELECT merchant, cadence, count(DISTINCT id) AS supporting_charges
  FROM members GROUP BY merchant, cadence
), pairs AS (
  SELECT merchant, cadence, count(*) AS matched_pairs
  FROM subscription_pairs GROUP BY merchant, cadence
), ranked AS (
  SELECT p.merchant, p.cadence, p.matched_pairs, s.supporting_charges,
         row_number() OVER (PARTITION BY p.merchant ORDER BY
           s.supporting_charges DESC, p.matched_pairs DESC,
           CASE p.cadence WHEN 'monthly' THEN 1 WHEN '4-weekly' THEN 2
             WHEN 'weekly' THEN 3 ELSE 4 END) AS preference
  FROM pairs p JOIN support s USING (merchant, cadence)
)
SELECT merchant, cadence, matched_pairs, supporting_charges
FROM ranked WHERE preference = 1 AND supporting_charges >= 2;
