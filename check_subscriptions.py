#!/usr/bin/env python3
"""Compare subscription flags in analysis.json with the answer key. usage: check_subscriptions.py analysis.json"""
import json, sys
got = [m for m in json.load(open(sys.argv[1]))["merchants"] if m["subscriptionCandidate"]]
want = json.load(open("data/expected_totals.json"))["subscriptions"]
names = {"Apple iCloud": "Apple", "IronWorks Gym": "Ironworks Gym"}
for w in want:
    g = next((g for g in got if g["merchant"] in (w["merchant"], names.get(w["merchant"]))), None)
    print("found  " if g else "MISSING", w["merchant"], w["interval"], w["last_charge"], w["next_expected"], "|", g)
ok = {w["merchant"] for w in want} | set(names.values())
print("false positives:", [g["merchant"] for g in got if g["merchant"] not in ok])
