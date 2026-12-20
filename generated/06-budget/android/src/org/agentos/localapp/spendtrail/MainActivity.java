package org.agentos.localapp.spendtrail;

import android.app.Activity;
import android.app.AlertDialog;
import android.os.Bundle;
import android.database.Cursor;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ArrayAdapter;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Spinner;
import android.widget.TextView;
import android.widget.AdapterView;
import android.widget.Button;
import android.widget.EditText;
import android.widget.Toast;
import java.text.NumberFormat;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Currency;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;
import org.json.JSONArray;
import org.json.JSONObject;

public final class MainActivity extends Activity {
    private static final int INK = Color.rgb(25, 43, 41);
    private static final int MUTED = Color.rgb(93, 107, 101);
    private static final int CREAM = Color.rgb(246, 244, 235);
    private static final int WHITE = Color.rgb(255, 253, 248);
    private static final int ACCENT = Color.rgb(203, 81, 46);
    private static final int GREEN = Color.rgb(35, 112, 87);
    private TrailStore store;
    private LinearLayout content;
    private final ArrayList<String> months = new ArrayList<String>();
    private TimeZone zone;

    @Override public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().setStatusBarColor(CREAM);
        getWindow().setNavigationBarColor(CREAM);
        getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR |
            View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        store = new TrailStore(this);
        try {
            store.importOnce();
            zone = TimeZone.getDefault();
            months.addAll(store.months(zone));
            int initial = 0;
            if (savedInstanceState != null) {
                initial = Math.max(0, months.indexOf(savedInstanceState.getString("month", "")));
            }
            build(initial);
        } catch (Exception e) {
            TextView error = new TextView(this);
            error.setPadding(dp(24), dp(48), dp(24), dp(24));
            error.setTextColor(INK);
            error.setTextSize(18);
            error.setText("Spend Trail could not load this dashboard. " +
                "Your stored data was not changed. Please reopen the app.");
            setContentView(error);
            android.util.Log.e("SpendTrail", "Local import failed", e);
        }
    }

    @Override protected void onResume() {
        super.onResume();
        TimeZone current = TimeZone.getDefault();
        if (zone != null && !zone.getID().equals(current.getID())) {
            String selected = content != null && content.getTag() instanceof String ?
                (String) content.getTag() : "";
            zone = current;
            months.clear();
            months.addAll(store.months(zone));
            int index = months.indexOf(selected);
            try { build(index < 0 ? 0 : index); }
            catch (Exception e) { android.util.Log.e("SpendTrail", "Time zone refresh failed", e); }
        }
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        if (content != null && content.getTag() instanceof String) {
            state.putString("month", (String) content.getTag());
        }
        super.onSaveInstanceState(state);
    }

    private int dp(int value) {
        return (int) (value * getResources().getDisplayMetrics().density + 0.5f);
    }

    private GradientDrawable shape(int color, int radius) {
        GradientDrawable drawable = new GradientDrawable();
        drawable.setColor(color);
        drawable.setCornerRadius(dp(radius));
        return drawable;
    }

    private TextView text(String value, int size, int color, boolean bold) {
        TextView view = new TextView(this);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(color);
        if (bold) view.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        return view;
    }

    private LinearLayout column() {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        return layout;
    }

    private LinearLayout row() {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.HORIZONTAL);
        layout.setGravity(Gravity.CENTER_VERTICAL);
        return layout;
    }

    private LinearLayout.LayoutParams vertical(int bottom) {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(-1, -2);
        params.bottomMargin = dp(bottom);
        return params;
    }

    private void build(int initial) throws Exception {
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(CREAM);
        LinearLayout center = column();
        center.setGravity(Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        scroll.addView(center);
        content = column();
        int width = Math.min(getResources().getDisplayMetrics().widthPixels - dp(36), dp(610));
        LinearLayout.LayoutParams contentParams = new LinearLayout.LayoutParams(width, -2);
        content.setPadding(0, dp(30), 0, dp(38));
        center.addView(content, contentParams);
        setContentView(scroll);

        TextView eyebrow = text("PRIVATE SPENDING JOURNAL", 11, GREEN, true);
        eyebrow.setLetterSpacing(0.15f);
        content.addView(eyebrow, vertical(8));
        TextView heading = text("Spend Trail", 39, INK, false);
        heading.setTypeface(Typeface.create("serif", Typeface.BOLD));
        content.addView(heading, vertical(3));
        content.addView(text("A clear view of where your money went.", 14, MUTED, false), vertical(24));

        TextView selectorLabel = text("EXPLORE MONTH", 11, MUTED, true);
        selectorLabel.setLetterSpacing(0.12f);
        content.addView(selectorLabel, vertical(7));
        Spinner selector = new Spinner(this);
        ArrayList<String> labels = new ArrayList<String>();
        for (String month : months) {
            SimpleDateFormat input = new SimpleDateFormat("yyyy-MM", Locale.US);
            input.setTimeZone(zone);
            SimpleDateFormat output = new SimpleDateFormat("MMMM yyyy", Locale.US);
            output.setTimeZone(zone);
            labels.add(output.format(input.parse(month)));
        }
        ArrayAdapter<String> adapter = new ArrayAdapter<String>(this,
            android.R.layout.simple_spinner_item, labels);
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        selector.setAdapter(adapter);
        selector.setBackground(shape(WHITE, 12));
        selector.setPadding(dp(12), dp(4), dp(12), dp(4));
        selector.setContentDescription("Choose spending month");
        content.addView(selector, vertical(20));
        selector.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override public void onItemSelected(AdapterView<?> parent, View view, int position, long id) {
                if (position < months.size()) {
                    try { showMonth(months.get(position)); }
                    catch (Exception e) {
                        android.util.Log.e("SpendTrail", "Dashboard failed", e);
                        content.addView(text("Could not display this month.", 14, ACCENT, false));
                    }
                }
            }
            @Override public void onNothingSelected(AdapterView<?> parent) {}
        });
        if (!months.isEmpty()) selector.setSelection(initial);
        else content.addView(text("No transactions in the bundled import.", 16, MUTED, false));
    }

    private void showMonth(String month) throws Exception {
        content.setTag(month);
        while (content.getChildCount() > 5) content.removeViewAt(5);
        Cursor summary = store.summary(month, zone);
        long net;
        int entries;
        try {
            summary.moveToFirst();
            entries = summary.getInt(0);
            net = summary.getLong(1);
        } finally {
            summary.close();
        }
        LinearLayout hero = column();
        hero.setBackground(shape(INK, 24));
        hero.setPadding(dp(23), dp(23), dp(23), dp(24));
        TextView intro = text("NET SPENT IN SELECTED MONTH", 12, Color.rgb(197, 222, 205), true);
        intro.setLetterSpacing(0.12f);
        hero.addView(intro, vertical(11));
        TextView total = text(usd(net), 38, WHITE, false);
        total.setTypeface(Typeface.create("serif", Typeface.BOLD));
        hero.addView(total, vertical(7));
        hero.addView(text(entries + " transactions  ·  refunds deducted  ·  income excluded",
            12, Color.rgb(197, 222, 205), false));
        content.addView(hero, vertical(26));

        showBudget(month, net);
        section("Where it went", "Category breakdown");
        Cursor categories = store.breakdown(month, "category", 0, zone);
        try {
            ArrayList<String> names = new ArrayList<String>();
            ArrayList<Long> values = new ArrayList<Long>();
            while (categories.moveToNext()) {
                names.add(categories.getString(0));
                values.add(categories.getLong(1));
            }
            long max = 0;
            for (long value : values) max = Math.max(max, value);
            for (int i = 0; i < names.size(); i++) {
                categoryRow(names.get(i), values.get(i), max, i);
            }
        } finally {
            categories.close();
        }

        section("Frequent stops", "Top 5 merchants · net USD");
        listRows(store.breakdown(month, "merchant", 5, zone), false);
        section("On repeat", "Detected subscriptions · all available history");
        JSONArray subscriptions = store.analysis().getJSONArray("subscriptions");
        if (subscriptions.length() == 0) {
            content.addView(text("No regular charges detected.", 14, MUTED, false), vertical(12));
        }
        for (int i = 0; i < subscriptions.length(); i++) {
            JSONObject subscription = subscriptions.getJSONObject(i);
            LinearLayout item = column();
            item.setPadding(dp(17), dp(14), dp(17), dp(14));
            item.setBackground(shape(WHITE, 14));
            item.addView(text(subscription.getString("merchant"), 17, INK, true), vertical(3));
            long[] dates = store.subscriptionInstants(subscription.getString("merchant"),
                subscription.getString("cadence"), zone);
            SimpleDateFormat dateFormat = new SimpleDateFormat("MMM d, yyyy", Locale.US);
            dateFormat.setTimeZone(zone);
            item.addView(text(subscription.getString("cadence") + "  ·  next expected " +
                dateFormat.format(new Date(dates[1])), 12, MUTED, false), vertical(3));
            item.addView(text("Last observed " + dateFormat.format(new Date(dates[0])),
                12, MUTED, false));
            content.addView(item, vertical(8));
        }
        section("Original currencies", "Net spending · refunds deducted");
        listRows(store.breakdown(month, "currency", 0, zone), true);
        TextView foot = text("Stored only on this device. Months and dates follow your " +
            "device time zone. Subscription dates follow the last observed charge " +
            "and may already have passed.",
            12, MUTED, false);
        content.addView(foot, vertical(10));
    }

    private Button actionButton(String label, int background, int foreground) {
        Button button = new Button(this);
        button.setText(label);
        button.setAllCaps(false);
        button.setTextSize(13);
        button.setTextColor(foreground);
        button.setBackground(shape(background, 10));
        button.setPadding(dp(15), dp(8), dp(15), dp(8));
        return button;
    }

    private void showBudget(String month, long net) {
        section("Monthly budget", "One USD limit shared by every month");
        long budget = store.budgetCents();
        LinearLayout card = column();
        card.setPadding(dp(18), dp(17), dp(18), dp(18));
        long used = Math.max(0, net);
        boolean over = budget > 0 && used > budget;
        card.setBackground(shape(over ? Color.rgb(255, 233, 222) : WHITE, 16));
        if (budget == 0) {
            card.addView(text("No budget set yet.", 16, INK, true), vertical(5));
            card.addView(text("Set a limit to track each month's net spending.",
                13, MUTED, false), vertical(15));
        } else {
            card.addView(text("Used " + usd(used) + " of " + usd(budget),
                16, INK, true), vertical(6));
            long difference = over ? used - budget : budget - used;
            TextView status = text(over ? "OVER BY " + usd(difference) :
                usd(difference) + " LEFT", 19, over ? ACCENT : GREEN, true);
            card.addView(status, vertical(13));
            LinearLayout track = row();
            track.setBackground(shape(over ? Color.rgb(242, 188, 167) :
                Color.rgb(224, 234, 220), 6));
            card.addView(track, vertical(8));
            View fill = new View(this);
            fill.setBackground(shape(over ? ACCENT : GREEN, 6));
            float ratio = Math.min(1f, used / (float) budget);
            track.addView(fill, new LinearLayout.LayoutParams(0, dp(11), ratio));
            track.addView(new View(this), new LinearLayout.LayoutParams(0, dp(11), 1f - ratio));
            card.addView(text(over ? "100%+ of budget" :
                Math.round(100.0 * used / budget) + "% of budget", 12, MUTED, false),
                vertical(14));
        }
        LinearLayout actions = row();
        Button edit = actionButton(budget == 0 ? "Set budget" : "Change budget",
            INK, WHITE);
        edit.setOnClickListener(view -> editBudget(month, budget));
        actions.addView(edit);
        if (budget > 0) {
            Button clear = actionButton("Clear", Color.TRANSPARENT, ACCENT);
            LinearLayout.LayoutParams clearParams = new LinearLayout.LayoutParams(-2, -2);
            clearParams.leftMargin = dp(7);
            clear.setOnClickListener(view -> new AlertDialog.Builder(this)
                .setTitle("Clear monthly budget?")
                .setMessage("This removes the limit for every month. Transactions remain unchanged.")
                .setNegativeButton("Keep", null)
                .setPositiveButton("Clear", (dialog, which) -> {
                    try {
                        store.clearBudget();
                        showMonth(month);
                    } catch (Exception e) {
                        android.util.Log.e("SpendTrail", "Budget clear failed", e);
                        Toast.makeText(this, "Could not clear budget.", Toast.LENGTH_SHORT).show();
                    }
                }).show());
            actions.addView(clear, clearParams);
        }
        card.addView(actions);
        content.addView(card, vertical(24));
    }

    private void editBudget(String month, long existing) {
        EditText input = new EditText(this);
        input.setSingleLine(true);
        input.setInputType(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL);
        input.setHint("e.g. 750.00");
        input.setContentDescription("Monthly budget in USD");
        if (existing > 0) {
            input.setText(java.math.BigDecimal.valueOf(existing, 2).toPlainString());
            input.setSelection(input.length());
        }
        LinearLayout wrap = column();
        wrap.setPadding(dp(22), dp(8), dp(22), 0);
        wrap.addView(input);
        AlertDialog dialog = new AlertDialog.Builder(this)
            .setTitle(existing > 0 ? "Change monthly budget" : "Set monthly budget")
            .setMessage("Enter one USD amount to use for every month.")
            .setView(wrap)
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Save", null)
            .create();
        dialog.setOnShowListener(ignored -> dialog.getButton(AlertDialog.BUTTON_POSITIVE)
            .setOnClickListener(view -> {
                long cents;
                try {
                    cents = BudgetAmount.parseUsdCents(input.getText().toString());
                } catch (IllegalArgumentException e) {
                    input.setError(e.getMessage());
                    return;
                }
                try {
                    store.saveBudget(cents);
                    dialog.dismiss();
                    showMonth(month);
                } catch (Exception e) {
                    android.util.Log.e("SpendTrail", "Budget save failed", e);
                    Toast.makeText(this, "Could not save budget.", Toast.LENGTH_SHORT).show();
                }
            }));
        dialog.show();
    }

    private void section(String title, String subtitle) {
        TextView header = text(title, 26, INK, false);
        header.setTypeface(Typeface.create("serif", Typeface.BOLD));
        content.addView(header, vertical(2));
        content.addView(text(subtitle, 12, MUTED, false), vertical(13));
    }

    private void categoryRow(String name, long amount, long max, int index) {
        LinearLayout frame = column();
        frame.setPadding(dp(16), dp(13), dp(16), dp(15));
        frame.setBackground(shape(WHITE, 14));
        LinearLayout labels = row();
        labels.addView(text(name, 15, INK, true), new LinearLayout.LayoutParams(0, -2, 1f));
        labels.addView(text(usd(amount), 15, INK, true));
        frame.addView(labels, vertical(11));
        LinearLayout track = row();
        track.setBackground(shape(Color.rgb(234, 232, 221), 5));
        LinearLayout.LayoutParams trackParams = new LinearLayout.LayoutParams(-1, dp(7));
        frame.addView(track, trackParams);
        View fill = new View(this);
        fill.setBackground(shape(index % 2 == 0 ? ACCENT : GREEN, 5));
        float ratio = max > 0 ? Math.max(0, amount) / (float) max : 0f;
        track.addView(fill, new LinearLayout.LayoutParams(0, dp(7), ratio));
        track.addView(new View(this), new LinearLayout.LayoutParams(0, dp(7), 1f - ratio));
        content.addView(frame, vertical(8));
    }

    private void listRows(Cursor cursor, boolean currencies) {
        try {
            if (cursor.getCount() == 0) {
                content.addView(text("Nothing to show for this month.", 14, MUTED, false), vertical(12));
            }
            int index = 1;
            while (cursor.moveToNext()) {
                String name = cursor.getString(0);
                long amount = cursor.getLong(1);
                LinearLayout line = row();
                line.setPadding(dp(17), dp(12), dp(17), dp(12));
                line.setBackground(shape(WHITE, 12));
                String label = currencies ? name : index + "  " + name;
                line.addView(text(label, 15, INK, true), new LinearLayout.LayoutParams(0, -2, 1f));
                line.addView(text(currencies ? original(amount, name) : usd(amount), 15, INK, true));
                content.addView(line, vertical(7));
                index++;
            }
        } finally {
            cursor.close();
        }
        View gap = new View(this);
        content.addView(gap, new LinearLayout.LayoutParams(1, dp(20)));
    }

    private String usd(long minor) {
        NumberFormat format = NumberFormat.getCurrencyInstance(Locale.US);
        return format.format(java.math.BigDecimal.valueOf(minor, 2));
    }

    private String original(long minor, String currency) {
        int scale;
        try { scale = Math.max(0, Currency.getInstance(currency).getDefaultFractionDigits()); }
        catch (IllegalArgumentException e) { scale = 2; }
        return currency + " " + java.math.BigDecimal.valueOf(minor, scale).toPlainString();
    }
}
