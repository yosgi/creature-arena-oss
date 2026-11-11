# Reproducing the 48%–58% stage-one balance benchmark

This is a single-creature evolution-line benchmark, not a final-form duel. Both seats enable the existing tactics AI, start at stage1, use normal ball/evolution/card rules, and swap seats. Draws count half each. Mew/Mewtwo remain opponents; they are excluded only from the goal count. All ordinary139−2=137 lines must satisfy the goal. Three-creature teams remain a separate role-regression check.

The CLI saves config fingerprint, exact seed range, roster, starting stage and focused lines under `provenance`. It refuses duplicate/missing/unexpected matches, inconsistent shard config and unrecognized winners. A focus run is not a full-roster acceptance test.

```sh
python3 tools/balance/round_robin.py --jobs 6 --start-stage 1 --seeds 1 --seed-offset 0 --out build/balance-full-a.json
python3 tools/balance/round_robin.py --jobs 6 --start-stage 1 --seeds 1 --seed-offset 709 --out build/balance-full-e.json
python3 tests/test_round_robin_summary.py
```

With139 evolution lines each complete one-seed schedule has19,182 matches and276 results per line (138 opponents × both seats). The stored label `seed` maps to Godot RNG seed9000 +101×label +flip; flip0/1 follows lexical seat order. Use a fresh offset for independent validation, and record which schedules informed tuning.

The goal interval defaults to inclusive48%–58%. Override `--target-min`, `--target-max`, `--exclude` explicitly for a different experiment. The main goal is never replaced by a focus score, a pooled count, final-stage-only tests or a seeded team anecdote. Report individual full schedules alongside aggregate and role evidence.

As of the current checkpoint, confirmed game data remain at bce8750 with119/137 on fullA. Later broad numerical experiments are not adopted. Neither the benchmark tooling nor these experiments have been pushed or deployed. Final acceptance still requires actual complete-goal evidence.
