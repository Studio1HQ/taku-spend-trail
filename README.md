# Spend Trail

Sample code for a tutorial about building a budget app with the [Taku OS](https://github.com/Taku-OS/taku-os) agent. The agent wrote a native Android app that turns two months of payment alerts into a spending dashboard, and we checked its numbers against an answer key prepared in advance.

![The Spend Trail dashboard](images/dashboard.png)

All of the payment data is synthetic. No real accounts, cards, or messages were used.

## Contents

| Path | What it holds |
| --- | --- |
| `generate_alerts.py` | Writes the 136 alerts and the answer key to `data/` |
| `data/` | The alerts, the exchange rates, and `expected_totals.json`, the answer key |
| `seed_emulator.sh` | Loads the alerts into a Taku OS emulator |
| `stage_alerts.sh` | Copies the alerts into the agent's workspace |
| `prompts/` | Every prompt, in the order we sent them. Files with "nudge" in the name are corrections |
| `generated/` | The agent's source after each step. `generated/06-budget` is the finished app |
| `check_transactions.py`, `check_subscriptions.py` | Compare the agent's output with the answer key |
| `logs/` | The agent's replies, the build output, and the results of our checks |

## Checking the results

Run the checks from the root of the repository. Months follow the time zone of the phone in the example, so set `TZ` as shown:

```bash
TZ=Africa/Lagos python3 check_transactions.py generated/06-budget/output/normalized.jsonl
python3 check_subscriptions.py generated/06-budget/output/analysis.json
```

Run the first command on `generated/02-parsing/output/normalized.jsonl` to see the euro amounts that the first version of the parser got wrong.

## Good to know

- The app works from a snapshot of the alerts and does not read new ones as they arrive.
- The scripts load data through God Mode, which has root access, so use an emulator or a dedicated test device. `seed_emulator.sh` deletes the SMS messages already on the device.
- We used the ARM64 nightly `TakuOS1.4.4-20261216180700` with GPT-6 Sol. On that build the agent could not run the compiler itself, so we ran `build-app.sh` as root. [Pull request 283](https://github.com/Taku-OS/taku-os/pull/283) corrects the problem.
- The code in `generated/` is the agent's work, unedited.

## License

[Apache License 2.0](LICENSE)
