# AI behaviour audit

Read-only tools; they never change battle logic.

| File | Purpose |
|---|---|
| `ai_behavior_probe.gd` | Plays seeded matches, samples every tick and writes JSON (options in its header) |
| `summarize.py` | Turns that JSON into Markdown tables |
| `trace_unit.gd` | Traces one unit tick by tick, to reproduce a case |
| `dump_kits.gd` | Exports the merged moves of every form |

Run `godot --headless --path . --import` once first, and always give Godot a time limit:

```bash
perl -e 'alarm 1500; exec @ARGV' godot --headless --path . -s res://tools/ai_audit/ai_behavior_probe.gd -- --matches=405 --seed-base=4100 --stage=1 --out=/tmp/ai_s1.json < /dev/null
```

```bash
python3 tools/ai_audit/summarize.py /tmp/ai_s1.json --top=15
```

405 matches take about 10 minutes on one Apple Silicon core. After changing the AI, run the same
seeds again and compare the tables.
