#!/usr/bin/env python3
"""Generate two months of synthetic payment alerts and the answer key for them.

Every bank, card, account number and message here is made up. Merchant names are
used only as they would appear on a statement line.

Outputs (in data/):
  sms.jsonl                bank SMS, replayed into the SMS database
  notifications.jsonl      card and wallet push alerts, as notification history
  rates.json               fixed exchange rates to USD
  alerts_labelled.jsonl    every alert with its ground truth (host only, never pushed)
  expected_totals.json     the answer key

usage: python3 generate_alerts.py [--seed 2026]
"""
import argparse, json, random
from datetime import datetime, timedelta
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path
from zoneinfo import ZoneInfo

HOME_TZ = ZoneInfo("Africa/Lagos")          # the device timezone; months are cut here
LONDON, TOKYO = ZoneInfo("Europe/London"), ZoneInfo("Asia/Tokyo")
START, END = datetime(2026, 10, 1, tzinfo=HOME_TZ), datetime(2026, 12, 1, tzinfo=HOME_TZ)

RATES = {"USD": "1", "EUR": "1.08", "GBP": "1.27", "NGN": "0.00065", "JPY": "0.0066"}
SYMBOL = {"USD": "$", "EUR": "€", "GBP": "£", "JPY": "¥"}
CENT = Decimal("0.01")

# canonical merchant -> category
CATEGORY = {
    "Shoprite": "Groceries", "Tesco": "Groceries", "FamilyMart": "Groceries",
    "Chicken Republic": "Dining", "Pret A Manger": "Dining", "Ichiran": "Dining",
    "Bolt": "Transport", "TfL": "Transport", "JR East": "Transport",
    "MTN": "Utilities", "Ikeja Electric": "Utilities",
    "Jumia": "Shopping", "Amazon": "Shopping",
    "Netflix": "Entertainment", "Spotify": "Entertainment",
    "Apple iCloud": "Subscriptions", "IronWorks Gym": "Health",
    "Pocket FX fee": "Fees",
}


def money(cur, amount):
    """Format an amount the way each sender does."""
    if cur == "JPY":
        return f"¥{int(amount):,}"
    if cur == "EUR":   # decimal comma, as the card app shows it
        return "€" + f"{amount:,.2f}".replace(",", " ").replace(".", ",").replace(" ", ".")
    return f"{SYMBOL[cur]}{amount:,.2f}"


class Month:
    def __init__(self, seed):
        self.r = random.Random(seed)
        self.alerts = []
        self.bal = Decimal("420000.00")

    def at(self, day, hour=None, minute=None, tz=HOME_TZ):
        h = self.r.randint(8, 21) if hour is None else hour
        m = self.r.randint(0, 59) if minute is None else minute
        return datetime(day.year, day.month, day.day, h, m, self.r.randint(0, 59), tzinfo=tz)

    def add(self, when, channel, sender, text, truth, title=None):
        self.alerts.append({"when": when, "channel": channel, "sender": sender,
                            "title": title, "text": text, "truth": truth})

    # --- senders --------------------------------------------------------------
    def kestrel_debit(self, when, raw, merchant, amount):
        amount = Decimal(amount).quantize(CENT)
        self.bal -= amount
        local = when.astimezone(HOME_TZ)
        text = (f"Acct XX4821 debited NGN {amount:,.2f} at {raw} on "
                f"{local:%d-%m} {local:%H:%M}. Bal: NGN {self.bal:,.2f}")
        self.add(when, "sms", "KESTREL", text,
                 {"kind": "spend", "merchant": merchant, "currency": "NGN", "amount": str(amount)})

    def kestrel_credit(self, when, amount, who):
        amount = Decimal(amount).quantize(CENT)
        self.bal += amount
        text = (f"Acct XX4821 credited NGN {amount:,.2f} from {who} on "
                f"{when.astimezone(HOME_TZ):%d-%m}. Bal: NGN {self.bal:,.2f}")
        self.add(when, "sms", "KESTREL", text, {"kind": "income"})

    def kestrel_declined(self, when, raw, amount):
        text = (f"Txn of NGN {Decimal(amount):,.2f} at {raw} on "
                f"{when.astimezone(HOME_TZ):%d-%m} DECLINED: insufficient funds.")
        self.add(when, "sms", "KESTREL", text, {"kind": "declined"})

    def kestrel_balance(self, when):
        text = (f"Kestrel: Avail bal on XX4821 as at {when.astimezone(HOME_TZ):%d-%m} "
                f"is NGN {self.bal:,.2f}. Dial *737# to check anytime.")
        self.add(when, "sms", "KESTREL", text, {"kind": "balance"})

    def kestrel_otp(self, when):
        code = self.r.randint(100000, 999999)
        text = f"Your Kestrel OTP is {code}. It expires in 5 minutes. Never share it with anyone."
        self.add(when, "sms", "KESTREL", text, {"kind": "otp"})

    def northwind(self, when, raw, merchant, amount, refund=False):
        amount = Decimal(amount).quantize(CENT)
        text = (f"Refund: {money('EUR', amount)} from {raw}" if refund
                else f"You spent {money('EUR', amount)} at {raw}")
        self.add(when, "push", "com.example.northwind", text,
                 {"kind": "refund" if refund else "spend", "merchant": merchant,
                  "currency": "EUR", "amount": str(-amount if refund else amount)},
                 title="Northwind")

    def harbor(self, when, raw, merchant, amount, also_sms=False):
        amount = Decimal(amount).quantize(CENT)
        truth = {"kind": "spend", "merchant": merchant, "currency": "GBP", "amount": str(amount)}
        self.add(when, "push", "com.example.harbor", f"{money('GBP', amount)} at {raw}",
                 truth, title="Harbor")
        if also_sms:   # the same charge again, 40 seconds later, by SMS
            local = (when + timedelta(seconds=40)).astimezone(LONDON)
            self.add(when + timedelta(seconds=40), "sms", "HARBOR",
                     f"HARBOR: Card ending 7710 used for GBP {amount:.2f} at {raw.upper()} "
                     f"on {local:%d/%m/%y}.", {"kind": "duplicate", "of": "harbor push"})

    def pocket(self, when, raw, merchant, cur, amount):
        amount = Decimal(amount).quantize(Decimal(1) if cur == "JPY" else CENT)
        self.add(when, "push", "com.example.pocket", f"Paid {money(cur, amount)} to {raw}",
                 {"kind": "spend", "merchant": merchant, "currency": cur, "amount": str(amount)},
                 title="Pocket")

    def pocket_fee(self, when, amount, note):
        amount = Decimal(amount).quantize(CENT)
        self.add(when, "push", "com.example.pocket",
                 f"Foreign transaction fee {money('USD', amount)} ({note})",
                 {"kind": "spend", "merchant": "Pocket FX fee", "currency": "USD", "amount": str(amount)},
                 title="Pocket")


def build(seed):
    m = Month(seed)
    r = m.r
    day = START
    while day < END:
        d = day.date()
        # everyday NGN spending at home (not during the two trips)
        away = (datetime(2026, 10, 19).date() <= d <= datetime(2026, 10, 24).date() or
                datetime(2026, 11, 12).date() <= d <= datetime(2026, 11, 16).date())
        if not away:
            if r.random() < 0.55:
                m.kestrel_debit(m.at(d), r.choice(["BOLT RIDES LAGOS", "BOLT.EU/O/2610"]),
                                "Bolt", r.randrange(2000, 7600, 50))
            if d.weekday() in (2, 5):
                m.kestrel_debit(m.at(d, r.randint(10, 19)),
                                r.choice(["SHOPRITE LEKKI", "SHOPRITE IKEJA CITY MALL"]),
                                "Shoprite", r.randrange(8000, 45001, 10))
            if r.random() < 0.3:
                m.kestrel_debit(m.at(d, r.randint(12, 21)), "CHICKEN REPUBLIC VI",
                                "Chicken Republic", r.randrange(3500, 9001, 100))
            if r.random() < 0.18:
                m.kestrel_debit(m.at(d), "MTN NG VTU", "MTN", r.choice([1000, 2000, 3500, 5000, 10000]))
        if d.day in (4, 19):
            m.kestrel_debit(m.at(d, 9), "IKEJA ELECTRIC PREPAID", "Ikeja Electric",
                            r.randrange(15000, 30001, 500))
        if d.weekday() == 0:
            m.kestrel_balance(m.at(d, 7, 30))
        if d.day == 25:
            m.kestrel_credit(m.at(d, 6, 5), 850000, "ACME STUDIOS LTD")
        day += timedelta(days=1)

    for month in (10, 11):
        first = datetime(2026, month, 1).date()
        # subscriptions
        m.northwind(m.at(first.replace(day=7), 3, 12), "NETFLIX.COM", "Netflix", "13.99")
        m.northwind(m.at(first.replace(day=14), 4, 2), "Spotify", "Spotify",
                    "10.99" if month == 10 else "11.99")        # price rise, within 10%
        m.harbor(m.at(first.replace(day=22), 5, 41), "APPLE.COM/BILL", "Apple iCloud", "2.99")
        # Jumia and Amazon shopping
        m.kestrel_debit(m.at(first.replace(day=9)), "JUMIA NG", "Jumia", r.randrange(12000, 60001, 100))
        m.northwind(m.at(first.replace(day=r.randint(2, 27))), "AMAZON EU SARL", "Amazon",
                    f"{r.randint(15, 60)}.{r.randint(0, 99):02d}")
        m.pocket(m.at(first.replace(day=r.randint(2, 27))), "AMZN Mktp US", "Amazon", "USD",
                 f"{r.randint(8, 40)}.{r.randint(0, 99):02d}")
        m.pocket(m.at(first.replace(day=r.randint(2, 27))), "Amazon.com", "Amazon", "USD",
                 f"{r.randint(8, 40)}.{r.randint(0, 99):02d}")
        for _ in range(3):
            m.kestrel_otp(m.at(first.replace(day=r.randint(1, 28))))

    # gym every 4 weeks (last charged 8 Sep, outside the window)
    for d in ("2026-10-06", "2026-11-03"):
        m.harbor(m.at(datetime.fromisoformat(d).date(), 6, 15), "IRONWORKS GYM", "IronWorks Gym", "24.99")

    # London, 19-24 October, on the GBP card
    for d in range(19, 25):
        day = datetime(2026, 10, d).date()
        m.harbor(m.at(day, 8, r.randint(0, 59), LONDON), "TfL Travel Charge", "TfL", f"{r.randint(3, 9)}.{r.choice(['10','40','80','90'])}")
        m.harbor(m.at(day, 13, r.randint(0, 59), LONDON), "Pret A Manger", "Pret A Manger", f"{r.randint(6, 12)}.{r.randint(0, 99):02d}")
    m.harbor(m.at(datetime(2026, 10, 21).date(), 18, 4, LONDON), "Tesco Stores 2041", "Tesco", "64.20", also_sms=True)
    # a late-night charge that is still 31 October in London but 1 November in Lagos
    m.harbor(datetime(2026, 10, 31, 23, 50, 12, tzinfo=LONDON), "Tesco Express", "Tesco", "18.45")

    # Tokyo, 12-16 November, on the USD wallet card
    yen = []
    for d in range(12, 17):
        day = datetime(2026, 11, d).date()
        for raw, merchant, lo, hi, h in (("FamilyMart Shibuya", "FamilyMart", 400, 1800, 9),
                                         ("Ichiran Shinjuku", "Ichiran", 1200, 2400, 13),
                                         ("JR East", "JR East", 200, 1500, 17)):
            amt = r.randrange(lo, hi, 10)
            yen.append(amt)
            m.pocket(m.at(day, h, r.randint(0, 59), TOKYO), raw, merchant, "JPY", amt)
    m.pocket(m.at(datetime(2026, 11, 16).date(), 22, 0, TOKYO), "JR East Shinkansen", "JR East", "JPY", 14500)
    yen.append(14500)
    fee = (Decimal(sum(yen)) * Decimal(RATES["JPY"]) * Decimal("0.03")).quantize(CENT, ROUND_HALF_UP)
    m.pocket_fee(datetime(2026, 11, 17, 9, 0, tzinfo=HOME_TZ), fee, "3% on 12-16 Nov purchases")

    # refund and a declined charge
    m.northwind(datetime(2026, 11, 20, 11, 3, tzinfo=HOME_TZ), "AMAZON EU SARL", "Amazon", "24.99", refund=True)
    m.kestrel_declined(datetime(2026, 11, 27, 15, 40, tzinfo=HOME_TZ), "JUMIA NG", "52000")

    m.alerts.sort(key=lambda a: a["when"])
    return m.alerts


def to_usd(cur, amount):
    return (Decimal(amount) * Decimal(RATES[cur])).quantize(CENT, ROUND_HALF_UP)


def answer_key(alerts):
    from collections import defaultdict
    months = defaultdict(lambda: {"total_usd": Decimal(0), "by_category": defaultdict(Decimal),
                                  "by_merchant": defaultdict(Decimal),
                                  "by_currency": defaultdict(lambda: [Decimal(0), Decimal(0)]),
                                  "transactions": 0})
    excluded = defaultdict(int)
    charges = defaultdict(list)
    for a in alerts:
        t = a["truth"]
        if t["kind"] not in ("spend", "refund"):
            excluded[t["kind"]] += 1
            continue
        key = a["when"].astimezone(HOME_TZ).strftime("%Y-%m")
        usd = to_usd(t["currency"], t["amount"])
        mo = months[key]
        mo["total_usd"] += usd
        mo["by_category"][CATEGORY[t["merchant"]]] += usd
        mo["by_merchant"][t["merchant"]] += usd
        mo["by_currency"][t["currency"]][0] += Decimal(t["amount"])
        mo["by_currency"][t["currency"]][1] += usd
        mo["transactions"] += 1
        if t["kind"] == "spend":
            charges[t["merchant"]].append((a["when"], Decimal(t["amount"]), t["currency"]))

    # subscription rule from prompt 3: similar amount (+-10%), regular interval, at least twice
    intervals = {"weekly": 7, "4-weekly": 28, "monthly": None, "yearly": 365}
    subs = []
    for merchant, cs in charges.items():
        if len(cs) < 2:
            continue
        cs.sort()
        amounts = [c[1] for c in cs]
        if max(amounts) > min(amounts) * Decimal("1.10"):
            continue
        gaps = [(b[0] - a[0]).days for a, b in zip(cs, cs[1:])]
        name = None
        if all(abs(g - 7) <= 1 for g in gaps): name = "weekly"
        elif all(abs(g - 28) <= 1 for g in gaps): name = "4-weekly"
        elif all(28 <= g <= 31 for g in gaps) and len({c[0].day for c in cs}) <= 2: name = "monthly"
        elif all(abs(g - 365) <= 3 for g in gaps): name = "yearly"
        if not name:
            continue
        last = cs[-1][0].astimezone(HOME_TZ)
        if name == "monthly":
            nxt = last.replace(month=last.month % 12 + 1, year=last.year + (last.month == 12))
        else:
            nxt = last + timedelta(days=intervals[name])
        subs.append({"merchant": merchant, "interval": name, "currency": cs[-1][2],
                     "last_amount": str(cs[-1][1]), "charges": len(cs),
                     "last_charge": last.date().isoformat(), "next_expected": nxt.date().isoformat()})

    def fmt(d):
        return {k: str(v) for k, v in sorted(d.items(), key=lambda kv: -kv[1])}

    out = {"timezone": "Africa/Lagos", "rates_usd_per_unit": RATES,
           "rounding": "each transaction converted to USD and rounded half-up to cents, then summed",
           "alerts": len(alerts), "excluded": dict(excluded), "months": {},
           "subscriptions": sorted(subs, key=lambda s: s["merchant"])}
    for key, mo in sorted(months.items()):
        out["months"][key] = {
            "transactions": mo["transactions"], "total_usd": str(mo["total_usd"]),
            "by_category": fmt(mo["by_category"]),
            "top_merchants": dict(list(fmt(mo["by_merchant"]).items())[:5]),
            "by_merchant": fmt(mo["by_merchant"]),
            "by_currency": {c: {"original": str(v[0]), "usd": str(v[1])}
                            for c, v in sorted(mo["by_currency"].items())},
        }
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=2026)
    ap.add_argument("--out", default=str(Path(__file__).parent / "data"))
    args = ap.parse_args()
    out = Path(args.out); out.mkdir(parents=True, exist_ok=True)
    alerts = build(args.seed)

    ms = lambda a: int(a["when"].timestamp() * 1000)
    with open(out / "sms.jsonl", "w") as f:
        for a in alerts:
            if a["channel"] == "sms":
                f.write(json.dumps({"address": a["sender"], "date": ms(a), "body": a["text"]}, ensure_ascii=False) + "\n")
    with open(out / "notifications.jsonl", "w") as f:
        for a in alerts:
            if a["channel"] == "push":
                f.write(json.dumps({"postTime": ms(a), "package": a["sender"], "title": a["title"],
                                    "text": a["text"]}, ensure_ascii=False) + "\n")
    with open(out / "alerts_labelled.jsonl", "w") as f:
        for a in alerts:
            f.write(json.dumps({**a, "when": a["when"].isoformat()}, ensure_ascii=False) + "\n")
    (out / "rates.json").write_text(json.dumps(
        {"base": "USD", "note": "Fixed rates for the Spend Trail tutorial. USD per one unit.",
         "rates": RATES}, indent=2) + "\n")
    key = answer_key(alerts)
    (out / "expected_totals.json").write_text(json.dumps(key, indent=2, ensure_ascii=False) + "\n")

    sms = sum(a["channel"] == "sms" for a in alerts)
    print(f"{len(alerts)} alerts: {sms} SMS, {len(alerts) - sms} notifications -> {out}")
    for k, v in key["months"].items():
        print(f"  {k}: {v['transactions']} transactions, ${v['total_usd']}")
    print(f"  excluded: {key['excluded']}")
    print(f"  subscriptions: {[(s['merchant'], s['interval']) for s in key['subscriptions']]}")


if __name__ == "__main__":
    main()
