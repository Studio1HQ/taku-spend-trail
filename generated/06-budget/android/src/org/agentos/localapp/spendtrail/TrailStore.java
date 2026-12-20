package org.agentos.localapp.spendtrail;

import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import android.content.ContentValues;
import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Date;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.TimeZone;
import org.json.JSONObject;

final class TrailStore extends SQLiteOpenHelper {
    private final Context context;
    private JSONObject analysis;

    TrailStore(Context context) {
        super(context, "spend-trail.db", null, 2);
        this.context = context.getApplicationContext();
    }

    @Override public void onConfigure(SQLiteDatabase db) {
        db.setForeignKeyConstraintsEnabled(true);
    }

    @Override public void onCreate(SQLiteDatabase db) {
        try {
            String schema = readText("schema.sql");
            for (String statement : schema.split(";")) {
                String sql = statement.trim();
                if (sql.length() != 0 && !sql.startsWith("PRAGMA")) db.execSQL(sql);
            }
            db.execSQL("CREATE TABLE import_state (asset_hash TEXT NOT NULL, completed_at_ms INTEGER NOT NULL)");
            db.execSQL(readText("budget-schema.sql").trim());
        } catch (Exception e) {
            throw new IllegalStateException("Cannot initialize local database", e);
        }
    }

    @Override public void onUpgrade(SQLiteDatabase db, int oldVersion, int newVersion) {
        if (oldVersion != 1 || newVersion != 2) {
            throw new IllegalStateException("Unsupported database migration");
        }
        try {
            db.execSQL(readText("budget-schema.sql").trim());
        } catch (Exception e) {
            throw new IllegalStateException("Cannot add local budget", e);
        }
    }

    private byte[] readBytes(String name) throws Exception {
        InputStream in = context.getAssets().open(name);
        try {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[8192];
            int n;
            while ((n = in.read(buffer)) != -1) out.write(buffer, 0, n);
            return out.toByteArray();
        } finally {
            in.close();
        }
    }

    private String readText(String name) throws Exception {
        return new String(readBytes(name), StandardCharsets.UTF_8);
    }

    private String sha256(byte[] bytes) throws Exception {
        byte[] digest = MessageDigest.getInstance("SHA-256").digest(bytes);
        StringBuilder out = new StringBuilder();
        for (byte b : digest) out.append(String.format(java.util.Locale.ROOT, "%02x", b & 255));
        return out.toString();
    }

    private void verify(byte[] data, String expected) throws Exception {
        if (!sha256(data).equals(expected)) throw new IllegalStateException("Bundled import checksum mismatch");
    }

    void importOnce() throws Exception {
        SQLiteDatabase db = getWritableDatabase();
        Cursor present = db.rawQuery("SELECT count(*) FROM import_state", null);
        try {
            if (present.moveToFirst() && present.getInt(0) > 0) return;
        } finally {
            present.close();
        }

        JSONObject manifest = new JSONObject(readText("manifest.json"));
        JSONObject bundled = manifest.getJSONObject("bundled");
        byte[] data = readBytes("normalized.jsonl");
        byte[] report = readBytes("analysis.json");
        verify(data, bundled.getString("normalized.jsonl"));
        verify(report, bundled.getString("analysis.json"));
        verify(readBytes("rates.json"), bundled.getString("rates.json"));
        analysis = new JSONObject(new String(report, StandardCharsets.UTF_8));
        if (analysis.getInt("transactionCount") != manifest.getInt("uniqueTransactions")) {
            throw new IllegalStateException("Analysis and import counts differ");
        }

        byte[] salt = new byte[32];
        new SecureRandom().nextBytes(salt);
        db.beginTransaction();
        try {
            int observations = 0;
            BufferedReader lines = new BufferedReader(new InputStreamReader(
                new java.io.ByteArrayInputStream(data), StandardCharsets.UTF_8));
            String line;
            while ((line = lines.readLine()) != null) {
                if (line.trim().length() == 0) continue;
                JSONObject item = new JSONObject(line);
                String txnId = item.getString("transactionId");
                ContentValues transaction = new ContentValues();
                transaction.put("id", txnId);
                transaction.put("amount_minor", item.getLong("amountMinor"));
                transaction.put("currency", item.getString("currency"));
                transaction.put("usd_minor", item.getLong("usdMinor"));
                transaction.put("usd_rate", item.getString("usdRate"));
                transaction.put("direction", item.getString("direction"));
                transaction.put("credit_kind", item.getString("creditKind"));
                if (!item.isNull("merchant")) transaction.put("merchant", item.getString("merchant"));
                transaction.put("occurred_at_ms", item.getLong("timestampMs"));
                transaction.put("time_basis", item.getString("timeBasis"));
                transaction.put("review_state", item.getString("reviewState"));
                transaction.put("created_at_ms", System.currentTimeMillis());
                db.insertWithOnConflict("transactions", null, transaction, SQLiteDatabase.CONFLICT_IGNORE);

                ContentValues observation = new ContentValues();
                String observationId = item.getString("id");
                observation.put("id", observationId);
                observation.put("transaction_id", txnId);
                observation.put("source_type", item.getString("sourceType"));
                observation.put("source_label", item.getString("sourceLabel"));
                observation.put("observed_at_ms", item.getLong("timestampMs"));
                MessageDigest digest = MessageDigest.getInstance("SHA-256");
                digest.update(salt);
                digest.update(observationId.getBytes(StandardCharsets.UTF_8));
                observation.put("fingerprint", digest.digest());
                observation.put("parse_confidence", "AUTO".equals(item.getString("reviewState")) ? 100 : 50);
                if (db.insertOrThrow("observations", null, observation) == -1) {
                    throw new IllegalStateException("Observation import failed");
                }
                observations++;
            }
            if (observations != manifest.getInt("paymentObservations") ||
                count(db, "transactions") != manifest.getInt("uniqueTransactions")) {
                throw new IllegalStateException("Incomplete bundled import");
            }

            BufferedReader categories = new BufferedReader(new InputStreamReader(
                new java.io.ByteArrayInputStream(readBytes("merchant-categories.tsv")),
                StandardCharsets.UTF_8));
            while ((line = categories.readLine()) != null) {
                String[] parts = line.split("\t", -1);
                if (parts.length != 2) throw new IllegalStateException("Invalid merchant category");
                ContentValues mapping = new ContentValues();
                mapping.put("merchant", parts[0]);
                mapping.put("category", parts[1]);
                db.insertOrThrow("merchant_categories", null, mapping);
            }
            Cursor missing = db.rawQuery("SELECT count(*) FROM transactions t LEFT JOIN merchant_categories c " +
                "ON t.merchant = c.merchant WHERE t.merchant IS NOT NULL AND c.merchant IS NULL", null);
            try {
                if (!missing.moveToFirst() || missing.getInt(0) != 0) {
                    throw new IllegalStateException("Unmapped merchant category");
                }
            } finally {
                missing.close();
            }
            ContentValues state = new ContentValues();
            state.put("asset_hash", sha256(data));
            state.put("completed_at_ms", System.currentTimeMillis());
            db.insertOrThrow("import_state", null, state);
            db.setTransactionSuccessful();
        } finally {
            db.endTransaction();
        }
    }

    private int count(SQLiteDatabase db, String table) {
        Cursor cursor = db.rawQuery("SELECT count(*) FROM " + table, null);
        try {
            cursor.moveToFirst();
            return cursor.getInt(0);
        } finally {
            cursor.close();
        }
    }

    JSONObject analysis() throws Exception {
        if (analysis == null) analysis = new JSONObject(readText("analysis.json"));
        return analysis;
    }

    ArrayList<String> months(TimeZone zone) {
        SimpleDateFormat format = new SimpleDateFormat("yyyy-MM", Locale.US);
        format.setTimeZone(zone);
        LinkedHashSet<String> found = new LinkedHashSet<String>();
        Cursor cursor = getReadableDatabase().rawQuery(
            "SELECT occurred_at_ms FROM transactions ORDER BY occurred_at_ms DESC", null);
        try {
            while (cursor.moveToNext()) found.add(format.format(new Date(cursor.getLong(0))));
        } finally {
            cursor.close();
        }
        return new ArrayList<String>(found);
    }

    private String[] monthBounds(String month, TimeZone zone) {
        if (!month.matches("[0-9]{4}-(0[1-9]|1[0-2])")) {
            throw new IllegalArgumentException("Invalid month");
        }
        Calendar start = Calendar.getInstance(zone, Locale.US);
        start.clear();
        start.set(Integer.parseInt(month.substring(0, 4)),
            Integer.parseInt(month.substring(5)) - 1, 1, 0, 0, 0);
        Calendar end = (Calendar) start.clone();
        end.add(Calendar.MONTH, 1);
        return new String[]{Long.toString(start.getTimeInMillis()),
            Long.toString(end.getTimeInMillis())};
    }

    Cursor summary(String month, TimeZone zone) {
        String[] bounds = monthBounds(month, zone);
        return getReadableDatabase().rawQuery(
            "SELECT count(*), coalesce(sum(CASE WHEN direction='DEBIT' THEN usd_minor " +
            "WHEN credit_kind='REFUND' THEN -usd_minor ELSE 0 END),0) " +
            "FROM transactions WHERE occurred_at_ms >= ? AND occurred_at_ms < ? " +
            "AND (direction='DEBIT' OR credit_kind='REFUND')", bounds);
    }

    long budgetCents() {
        Cursor cursor = getReadableDatabase().rawQuery(
            "SELECT usd_minor FROM monthly_budget WHERE singleton=1", null);
        try {
            return cursor.moveToFirst() ? cursor.getLong(0) : 0;
        } finally {
            cursor.close();
        }
    }

    void saveBudget(long cents) {
        if (cents <= 0) throw new IllegalArgumentException("Budget must be above zero");
        ContentValues values = new ContentValues();
        values.put("singleton", 1);
        values.put("usd_minor", cents);
        getWritableDatabase().insertWithOnConflict("monthly_budget", null, values,
            SQLiteDatabase.CONFLICT_REPLACE);
    }

    void clearBudget() {
        getWritableDatabase().delete("monthly_budget", "singleton=1", null);
    }

    Cursor breakdown(String month, String group, int limit, TimeZone zone) {
        String[] bounds = monthBounds(month, zone);
        String label;
        if ("category".equals(group)) label = "coalesce(c.category,'Uncategorized')";
        else if ("merchant".equals(group)) label = "coalesce(t.merchant,'Unknown merchant')";
        else if ("currency".equals(group)) label = "t.currency";
        else throw new IllegalArgumentException("Unknown breakdown");
        String amount = "currency".equals(group) ? "t.amount_minor" : "t.usd_minor";
        return getReadableDatabase().rawQuery(
            "SELECT " + label + " AS label, " +
            "sum(CASE WHEN t.direction='DEBIT' THEN " + amount +
            " WHEN t.credit_kind='REFUND' THEN -" + amount + " ELSE 0 END) AS net, " +
            "sum(CASE WHEN t.direction='DEBIT' THEN 1 ELSE 0 END) AS charges " +
            "FROM transactions t LEFT JOIN merchant_categories c ON c.merchant=t.merchant " +
            "WHERE t.occurred_at_ms >= ? AND t.occurred_at_ms < ? " +
            "AND (t.direction='DEBIT' OR t.credit_kind='REFUND') " +
            "GROUP BY label ORDER BY net DESC, label ASC" +
            (limit > 0 ? " LIMIT " + limit : ""), bounds);
    }

    long[] subscriptionInstants(String merchant, String cadence, TimeZone zone) {
        Cursor cursor = getReadableDatabase().rawQuery(
            "SELECT occurred_at_ms FROM transactions WHERE merchant=? AND direction='DEBIT' " +
            "ORDER BY occurred_at_ms DESC, id DESC", new String[]{merchant});
        long last = -1;
        boolean allMonthEnd = true;
        try {
            while (cursor.moveToNext()) {
                long timestamp = cursor.getLong(0);
                if (last < 0) last = timestamp;
                Calendar date = Calendar.getInstance(zone, Locale.US);
                date.setTimeInMillis(timestamp);
                if (date.get(Calendar.DAY_OF_MONTH) != date.getActualMaximum(Calendar.DAY_OF_MONTH)) {
                    allMonthEnd = false;
                }
            }
        } finally {
            cursor.close();
        }
        if (last < 0) throw new IllegalStateException("Subscription has no charges");
        Calendar next = Calendar.getInstance(zone, Locale.US);
        next.setTimeInMillis(last);
        if ("weekly".equals(cadence)) next.add(Calendar.DAY_OF_MONTH, 7);
        else if ("4-weekly".equals(cadence)) next.add(Calendar.DAY_OF_MONTH, 28);
        else if ("monthly".equals(cadence)) {
            next.add(Calendar.MONTH, 1);
            if (allMonthEnd) next.set(Calendar.DAY_OF_MONTH,
                next.getActualMaximum(Calendar.DAY_OF_MONTH));
        } else if ("yearly".equals(cadence)) next.add(Calendar.YEAR, 1);
        else throw new IllegalArgumentException("Unknown cadence");
        return new long[]{last, next.getTimeInMillis()};
    }
}
