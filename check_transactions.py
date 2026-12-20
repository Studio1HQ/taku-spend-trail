#!/usr/bin/env python3
"""Compare the agent's normalized.jsonl with the labelled alerts, transaction by transaction.
usage: check_transactions.py normalized.jsonl"""
import json, sys
from collections import defaultdict
from datetime import datetime
from decimal import Decimal as D

got = {}
rows = [json.loads(l) for l in open(sys.argv[1])]
for r in rows:
    got[(r["sourceType"], r["timestampMs"] // 1000, )] = r
truth = [json.loads(l) for l in open("data/alerts_labelled.jsonl")]
exp = {}
for a in truth:
    exp[("SMS" if a["channel"] == "sms" else "NOTIFICATION", int(datetime.fromisoformat(a["when"]).timestamp()))] = a
bad_amt, wrong_kind, names = [], [], defaultdict(set)
for k, a in exp.items():
    t, g = a["truth"], got.get(k)
    counted = t["kind"] not in ("otp", "balance", "declined")
    if counted != (g is not None):
        wrong_kind.append((t["kind"], "kept" if g else "missing", a["text"])); continue
    if not g or "amount" not in t: continue
    exp10 = 0 if t["currency"] == "JPY" else 2
    if g["currency"] != t["currency"] or D(g["amountMinor"]).scaleb(-exp10) != abs(D(t["amount"])):
        bad_amt.append((a["text"], t["currency"], t["amount"], str(D(g["amountMinor"]).scaleb(-exp10)), g["usdMinor"] / 100))
    if t.get("merchant"): names[t["merchant"]].add(g["merchant"])
    if t["kind"] not in ("spend", "duplicate"): print("note", t["kind"], g["direction"], g["merchant"], g["usdMinor"] / 100, "|", a["text"])
print(f"\nalerts {len(exp)}, output rows {len(rows)}, transactions {len({r['transactionId'] for r in rows})}")
print("kept/missing errors:", len(wrong_kind), *wrong_kind, sep="\n  ")
print("wrong amounts:", len(bad_amt), *bad_amt, sep="\n  ")
split = {m: sorted(map(str, v)) for m, v in names.items() if len(v) > 1 or m not in v}
print("merchants not normalised to the expected name:", len(split), "of", len(names))
for m, v in split.items(): print("  ", m, "<-", v)
seen, tot = set(), defaultdict(D)
for r in rows:
    if r["transactionId"] in seen: continue
    seen.add(r["transactionId"])
    if r["direction"] == "DEBIT": tot[datetime.fromtimestamp(r["timestampMs"] / 1000).strftime("%Y-%m")] += D(r["usdMinor"]) / 100
    elif r["merchant"] == "Amazon" or "refund" in str(r).lower(): pass
want = json.load(open("data/expected_totals.json"))["months"]
for m in want: print(m, "debit total from agent", tot[m], "| expected net total", want[m]["total_usd"])
