# Spend Trail native source

Run `sh spend-trail/build-app.sh` from the workspace with `TAKU_APP_DISPLAY`
set to an authorized development display ID. The script tests the parser and
subscription rules, rebuilds the 136-alert import, copies only normalized
records, exchange rates and summaries into `android/assets`, and invokes Taku's native builder.
It does not package `input/` SMS or notification bodies. The manifest requests
no Android permissions. A successful build/install requires the system compiler
preflight and a separate local-installer approval.

The SQLite database is created in app-private storage on first launch. The
import is atomic and checks the bundled manifest's SHA-256 hashes and counts.
Month buckets and date labels use the device's time zone. The dashboard
renders directly from the local database. It uses bundled all-history analysis
only to identify subscription merchants and their cadences; displayed
subscription dates come from the saved charge instants in local calendar time.
Version 2 keeps the installed package and SQLite schema version unchanged,
so installing the update preserves the existing database and its import marker.
There is no destructive migration or second import.
