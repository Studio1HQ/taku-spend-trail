.bail on
PRAGMA temp_store = MEMORY;
CREATE TEMP TABLE category_map (
  merchant TEXT PRIMARY KEY NOT NULL,
  category TEXT NOT NULL
);
.mode tabs
.import merchant-categories.tsv category_map
.mode list
CREATE TEMP TABLE transactions (
  id TEXT PRIMARY KEY NOT NULL,
  merchant TEXT,
  direction TEXT NOT NULL,
  usd_minor INTEGER NOT NULL,
  timestamp_ms INTEGER NOT NULL
);
INSERT INTO transactions
WITH doc(j) AS (
  SELECT '[' || replace(trim(CAST(readfile('assets/import/normalized.jsonl') AS TEXT),
    char(10) || char(13)), char(10), ',') || ']'
), observations AS (
  SELECT json_extract(value, '$.transactionId') AS id,
         json_extract(value, '$.merchant') AS merchant,
         json_extract(value, '$.direction') AS direction,
         json_extract(value, '$.usdMinor') AS usd_minor,
         json_extract(value, '$.timestampMs') AS timestamp_ms,
         row_number() OVER (PARTITION BY json_extract(value, '$.transactionId')
                           ORDER BY json_extract(value, '$.timestampMs')) AS position
  FROM doc, json_each(j)
)
SELECT id, merchant, direction, usd_minor, timestamp_ms
FROM observations WHERE position = 1;
CREATE TEMP TABLE fully_mapped (missing INTEGER CHECK (missing = 0));
INSERT INTO fully_mapped
SELECT count(*) FROM transactions t LEFT JOIN category_map c USING (merchant)
WHERE t.merchant IS NOT NULL AND c.category IS NULL;
CREATE TEMP VIEW grouped AS
SELECT t.*, coalesce(c.category, 'Uncategorized') AS category
FROM transactions t LEFT JOIN category_map c USING (merchant);
.read subscription-rules.sql
SELECT json_object(
  'version', 1,
  'transactionCount', (SELECT count(*) FROM transactions),
  'categories', json((
    SELECT json_group_array(json_object(
      'category', category, 'count', transaction_count,
      'debitUsdMinor', debit_usd_minor, 'creditUsdMinor', credit_usd_minor))
    FROM (
      SELECT category, count(*) AS transaction_count,
             sum(CASE WHEN direction = 'DEBIT' THEN usd_minor ELSE 0 END) AS debit_usd_minor,
             sum(CASE WHEN direction = 'CREDIT' THEN usd_minor ELSE 0 END) AS credit_usd_minor
      FROM grouped GROUP BY category ORDER BY category
    )
  )),
  'merchants', json((
    SELECT json_group_array(json_object(
      'merchant', merchant, 'category', category, 'count', transaction_count,
      'debitUsdMinor', debit_usd_minor, 'creditUsdMinor', credit_usd_minor,
      'subscriptionCandidate', cadence IS NOT NULL, 'cadence', cadence,
      'supportingCharges', supporting_charges,
      'lastChargeDate', lastChargeDate, 'nextExpectedDate', nextExpectedDate,
      'dateBasis', dateBasis))
    FROM (
      SELECT g.merchant, g.category, count(*) AS transaction_count,
             sum(CASE WHEN direction = 'DEBIT' THEN usd_minor ELSE 0 END) AS debit_usd_minor,
             sum(CASE WHEN direction = 'CREDIT' THEN usd_minor ELSE 0 END) AS credit_usd_minor,
             s.cadence, s.supporting_charges, s.lastChargeDate,
             s.nextExpectedDate, s.dateBasis
      FROM grouped g LEFT JOIN subscription_candidates s ON g.merchant = s.merchant
      GROUP BY g.merchant, g.category ORDER BY g.merchant
    )
  )),
  'subscriptions', json((
    SELECT json_group_array(json_object(
      'merchant', merchant, 'cadence', cadence, 'supportingCharges', supporting_charges,
      'matchedPairs', matched_pairs, 'lastChargeDate', lastChargeDate,
      'nextExpectedDate', nextExpectedDate, 'dateBasis', dateBasis))
    FROM (SELECT * FROM subscription_candidates ORDER BY merchant)
  ))
);
