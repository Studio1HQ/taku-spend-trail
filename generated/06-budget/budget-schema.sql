CREATE TABLE IF NOT EXISTS monthly_budget (
    singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
    usd_minor INTEGER NOT NULL CHECK (usd_minor > 0)
);
