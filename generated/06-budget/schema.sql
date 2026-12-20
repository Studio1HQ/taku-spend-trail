PRAGMA foreign_keys = ON;

CREATE TABLE transactions (
    id TEXT PRIMARY KEY NOT NULL,
    amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
    currency TEXT NOT NULL CHECK (length(currency) = 3 AND currency GLOB '[A-Z][A-Z][A-Z]'),
    usd_minor INTEGER NOT NULL CHECK (usd_minor >= 0),
    usd_rate TEXT NOT NULL,
    direction TEXT NOT NULL CHECK (direction IN ('DEBIT', 'CREDIT', 'UNKNOWN')),
    credit_kind TEXT NOT NULL CHECK (credit_kind IN ('NONE', 'REFUND', 'INCOME')),
    merchant TEXT,
    occurred_at_ms INTEGER NOT NULL CHECK (occurred_at_ms > 0),
    time_basis TEXT NOT NULL CHECK (time_basis IN ('ALERT', 'RECEIVED')),
    review_state TEXT NOT NULL CHECK (review_state IN ('AUTO', 'NEEDS_REVIEW')),
    reference_digest BLOB UNIQUE CHECK (reference_digest IS NULL OR length(reference_digest) = 32),
    created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0)
);

CREATE TABLE observations (
    id TEXT PRIMARY KEY NOT NULL,
    transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
    source_type TEXT NOT NULL CHECK (source_type IN ('SMS', 'NOTIFICATION')),
    source_label TEXT NOT NULL,
    observed_at_ms INTEGER NOT NULL CHECK (observed_at_ms > 0),
    fingerprint BLOB NOT NULL UNIQUE CHECK (length(fingerprint) = 32),
    parse_confidence INTEGER NOT NULL CHECK (parse_confidence BETWEEN 0 AND 100)
);

CREATE INDEX transactions_by_time ON transactions(occurred_at_ms DESC);
CREATE INDEX observations_by_transaction ON observations(transaction_id);

CREATE TABLE merchant_categories (
    merchant TEXT PRIMARY KEY NOT NULL,
    category TEXT NOT NULL
);
