CREATE TEMP VIEW ordered_debits AS
SELECT merchant, id, usd_minor, timestamp_ms,
       first_value(usd_minor) OVER (
         PARTITION BY merchant ORDER BY timestamp_ms, id
       ) AS first_usd_minor,
       lag(usd_minor) OVER (
         PARTITION BY merchant ORDER BY timestamp_ms, id
       ) AS previous_usd_minor,
       lag(timestamp_ms) OVER (
         PARTITION BY merchant ORDER BY timestamp_ms, id
       ) AS previous_ms
FROM transactions
WHERE merchant IS NOT NULL AND direction = 'DEBIT';

CREATE TEMP VIEW subscription_pairs AS
WITH adjacent AS (
  SELECT merchant, id AS second_id, timestamp_ms AS second_ms,
         previous_ms AS first_ms, previous_usd_minor,
         usd_minor, first_usd_minor,
         (timestamp_ms - previous_ms) / 86400000.0 AS gap_days,
         CAST(strftime('%Y', previous_ms / 1000, 'unixepoch') AS INTEGER) * 12 +
           CAST(strftime('%m', previous_ms / 1000, 'unixepoch') AS INTEGER) AS first_month,
         CAST(strftime('%Y', timestamp_ms / 1000, 'unixepoch') AS INTEGER) * 12 +
           CAST(strftime('%m', timestamp_ms / 1000, 'unixepoch') AS INTEGER) AS second_month,
         CAST(strftime('%d', previous_ms / 1000, 'unixepoch') AS INTEGER) AS first_day,
         CAST(strftime('%d', timestamp_ms / 1000, 'unixepoch') AS INTEGER) AS second_day,
         strftime('%m', previous_ms / 1000, 'unixepoch') !=
           strftime('%m', previous_ms / 1000, 'unixepoch', '+1 day') AS first_month_end,
         strftime('%m', timestamp_ms / 1000, 'unixepoch') !=
           strftime('%m', timestamp_ms / 1000, 'unixepoch', '+1 day') AS second_month_end
  FROM ordered_debits WHERE previous_ms IS NOT NULL
)
SELECT merchant, second_id,
  CASE
    WHEN previous_usd_minor > 0 AND first_usd_minor > 0 AND usd_minor > 0
     AND abs(usd_minor - previous_usd_minor) * 10 <= previous_usd_minor
     AND abs(usd_minor - first_usd_minor) * 10 <= first_usd_minor
     AND second_ms > first_ms THEN
      CASE
        WHEN gap_days BETWEEN 6 AND 8 THEN 'weekly'
        WHEN second_month - first_month = 1 AND gap_days BETWEEN 26 AND 33
         AND (abs(second_day - first_day) <= 2 OR (first_month_end AND second_month_end))
          THEN 'monthly'
        WHEN gap_days BETWEEN 27 AND 29 THEN '4-weekly'
        WHEN second_month - first_month = 12 AND gap_days BETWEEN 362 AND 369
         AND (abs(second_day - first_day) <= 3 OR (first_month_end AND second_month_end))
          THEN 'yearly'
      END
  END AS cadence
FROM adjacent;

CREATE TEMP VIEW subscription_candidates AS
WITH sequence AS (
  SELECT d.merchant, count(*) AS supporting_charges,
         count(p.cadence) AS matched_pairs,
         min(p.cadence) AS cadence,
         max(d.timestamp_ms) AS last_ms,
         min(strftime('%m', d.timestamp_ms / 1000, 'unixepoch') !=
             strftime('%m', d.timestamp_ms / 1000, 'unixepoch', '+1 day'))
           AS all_month_end
  FROM ordered_debits d LEFT JOIN subscription_pairs p
    ON d.merchant = p.merchant AND d.id = p.second_id
  GROUP BY d.merchant
  HAVING count(*) >= 2 AND count(p.cadence) = count(*) - 1
     AND count(DISTINCT p.cadence) = 1
), dates AS (
  SELECT *, date(last_ms / 1000, 'unixepoch') AS last_charge_date
  FROM sequence
), targets AS (
  SELECT *,
    CASE cadence
      WHEN 'monthly' THEN date(last_charge_date, 'start of month', '+1 month')
      WHEN 'yearly' THEN date(last_charge_date, 'start of month', '+1 year')
    END AS target_month_start
  FROM dates
)
SELECT merchant, cadence, matched_pairs, supporting_charges,
       last_charge_date AS lastChargeDate,
       CASE cadence
         WHEN 'weekly' THEN date(last_charge_date, '+7 days')
         WHEN '4-weekly' THEN date(last_charge_date, '+28 days')
         WHEN 'monthly' THEN
           CASE WHEN all_month_end = 1
             THEN date(target_month_start, '+1 month', '-1 day')
             ELSE date(target_month_start,
               printf('+%d days', min(
                 CAST(strftime('%d', last_charge_date) AS INTEGER),
                 CAST(strftime('%d', date(target_month_start, '+1 month', '-1 day')) AS INTEGER)
               ) - 1))
           END
         ELSE date(target_month_start,
           printf('+%d days', min(
             CAST(strftime('%d', last_charge_date) AS INTEGER),
             CAST(strftime('%d', date(target_month_start, '+1 month', '-1 day')) AS INTEGER)
           ) - 1))
       END AS nextExpectedDate,
       'UTC' AS dateBasis
FROM targets;
