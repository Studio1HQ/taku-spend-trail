# Spend Trail: data model (review before UI)

`transactions` stores one parsed payment. `observations` records the SMS or notification
that produced it. A transaction can have multiple observations if the same payment is
reported twice. All records live in a private on-device SQLite database.

| Field | Meaning |
| --- | --- |
| `transactions.id` | Stable synthetic ID from the local import; never an account or message ID. |
| `amount_minor`, `currency` | Positive integer smallest currency unit and ISO 4217 code; e.g. USD 12.34 is 1234 + USD. Currency-specific precision is checked by the parser. |
| `usd_minor`, `usd_rate` | Rounded USD cents and the exact fixed USD-per-unit rate used, while retaining the original amount and currency. |
| `direction` | DEBIT, CREDIT, or UNKNOWN (requires review). |
| `credit_kind` | NONE for a debit, REFUND for an explicit refund, INCOME for other credits. Only refunds offset spending; income is excluded. |
| `merchant` | Parsed merchant name, nullable when the alert omits it. |
| `occurred_at_ms`, `time_basis` | Unix milliseconds UTC; ALERT when explicit in message, RECEIVED otherwise. Display in device local time. |
| `review_state` | AUTO or NEEDS_REVIEW for ambiguity; never silently invent missing data. |
| `reference_digest` | Optional keyed digest of an issuer-qualified payment reference; links duplicate SMS and notification alerts without storing the reference itself. |
| `created_at_ms` | Local insertion time in Unix milliseconds UTC. |
| `observations.source_type`, `source_label` | SMS sender or notification package/label, so the source is auditable. |
| `observations.observed_at_ms` | SMS receipt or notification posting time. |
| `observations.fingerprint` | 32-byte keyed digest of canonical alert identity for exact replay deduplication. Secret key stays in app-private storage; raw alert is not persisted. |
| `observations.parse_confidence` | Integer 0-100, used to require review below an agreed threshold. |

Ingestion accepts only an unambiguous amount and currency. A comma followed by
three digits separates thousands; a final comma followed by one or two digits is
a decimal separator (so EUR 13,99 is 1,399 euro cents). The observed merchant
aliases in `merchant-aliases.tsv` map branch and store-specific labels to short
brand names. Unmapped labels cause the bundled build to fail for review.

The parser strips notification/SMS
text from memory after parsing and stores neither message bodies nor account numbers.
Reject OTPs, balances without a payment, and ambiguous amounts; never guess a
merchant or timestamp. An alert without an explicit payment timestamp uses receipt
time and `time_basis=RECEIVED`. Matching charges with the same normalized merchant,
original amount, currency and direction within two minutes share a transaction;
ambiguous matches remain separate for review. The app imports bundled alerts on
first launch; it needs no SMS, notification or network permission.

`merchant-categories.tsv` assigns each known merchant a category; ambiguous
Acme Studios is `Other`, and a payment with no merchant is `Uncategorized`.
`analysis.json` groups the 119 unique transactions by both category and
merchant. Debit and credit USD cents are separate to avoid overstating spend.
The dashboard groups transactions by the device's current time zone. It computes
each local month's net spend from debits minus explicit refunds, excluding
income. The category and merchant breakdowns use USD cents; the per-currency
breakdown uses original minor units without mixing currencies. Local calendar
month boundaries are converted to Unix millisecond ranges before querying,
so a charge just after midnight locally is included in that local month.
The displayed transaction count includes debits and refunds but not income
(53 in October and 64 in November for the current Lagos data). Net USD
spending and all breakdown amounts are unchanged by this count correction.

Version 3 adds one app-private `monthly_budget` row, with an integer USD-cent
amount constrained to be positive. It applies to every selected local month,
using net USD spending (debits minus refunds, never income) for progress and
remaining/over calculations. The input parser accepts ordinary positive
decimal amounts with no more than two fractional digits; it rejects zero,
negative, nonnumeric and overflowing values. Changing the amount replaces
that one row; clearing it removes only the row, not transactions.
Its subscription flags are pattern-based candidates, not proof of a contract.
A merchant qualifies only if it has at least two debit charges and *every*
adjacent pair in its entire ordered debit history follows the same cadence,
without intervening extra charges. All amounts must stay within 10% of the
first charge (and of each adjacent charge). Cadences are weekly (7 +/- 1 day),
four-weekly (28 +/- 1 day), monthly (next calendar month, day-of-month +/- 2
or both month-end), or yearly (anniversary +/- 3 days). Monthly wins a 28-day
tie when the dates align by calendar month. Credits do not count as charges.

The bundled `analysis.json` retains its reproducible UTC date fields as
intermediate source data; the dashboard does not show those fields. It reads
the last charge instant from the preserved SQLite transactions, converts it
to the device time zone, and projects the next date from that local calendar
date. Both dates are displayed in device local time without a UTC label.
The next date is one cadence after the most recent observed charge, not
necessarily in the future today. Weekly and four-weekly advance by 7 and 28
local calendar days. Monthly projections retain month-end if every charge was
at local month-end; other monthly and yearly projections clamp to the target
month's last day (including leap-day anniversaries).

App version 3 retains the package name, private SQLite database name, and
import marker. Its additive database migration from schema version 1 to 2
creates only `monthly_budget`; it never drops or re-imports existing
transactions. `import_state` skips first-launch import when data is already
present. Timezone changes recalculate month ranges and displayed dates from
stored instants without deleting or duplicating transactions.
