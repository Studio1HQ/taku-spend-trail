#!/system/bin/sh
set -eu
cd "$(dirname "$0")"
sh test-normalize.sh
sh test-analysis.sh
sh build-normalized.sh
sh test-dashboard.sh
sh test-budget.sh
mkdir -p android/assets
cp assets/import/normalized.jsonl assets/import/analysis.json assets/import/manifest.json \
  assets/import/rates.json android/assets/
cp merchant-categories.tsv schema.sql budget-schema.sql android/assets/
# Keep input/ alerts outside the APK; only parsed observations and aggregates are bundled.
test -n "${TAKU_APP_DISPLAY:-}" || {
  echo 'Set TAKU_APP_DISPLAY to an authorized development display ID' >&2
  exit 2
}
TAKU_APP_DISPLAY="$TAKU_APP_DISPLAY" sh /system_ext/etc/taku/app-kit/build-native.sh "$(pwd)/android"
