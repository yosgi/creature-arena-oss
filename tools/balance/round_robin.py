#!/usr/bin/env python3
"""Plays a 1v1 round robin between families in parallel and reports win rates.

Usage:
  python3 -I tools/balance/round_robin.py [--adventure] [--jobs 6] [--seeds 1] [--start-stage 1|max] [--out result.json] [--root .]

Final forms of the public adventure families:
  python3 -I tools/balance/round_robin.py --adventure --start-stage max --rng-base 49873 --out result.json

Each shard is a headless Godot process (round_robin.gd) with the tactics AI on both sides. A draw
counts as half a win. The default target is 48% to 58%; Mew and Mewtwo still play but are exempt.
This is a baseline for single creatures, not for teams of three, human play or story difficulty.
--out saves win rates, start stage, stages reached and every match.
"""
import argparse
import json
import os
import statistics
import subprocess
import sys
import tempfile
import time


def run(root, jobs, seeds, start_stage, focus="", seed_offset=0, adventure=False, rng_base=9000):
	tmp = tempfile.mkdtemp(prefix="rr_")
	procs = []
	t0 = time.time()
	for shard in range(jobs):
		env = dict(os.environ, RR_SHARD=str(shard), RR_SHARDS=str(jobs), RR_SEEDS=str(seeds), RR_START_STAGE=start_stage, RR_FAMS=focus, RR_SEED_OFFSET=str(seed_offset),
			RR_ADVENTURE="1" if adventure else "0", RR_RNG_BASE=str(rng_base),
			RR_OUT=os.path.join(tmp, "shard%d.json" % shard))
		procs.append(subprocess.Popen(["godot", "--headless", "--path", root, "-s", "res://tools/balance/round_robin.gd"],
			env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
	for shard, proc in enumerate(procs):
		if proc.wait() != 0:
			sys.exit("Godot shard %d failed; partial results are not scored (%s)" % (shard, tmp))
	pairs = []
	metas = []
	for shard in range(jobs):
		path = os.path.join(tmp, "shard%d.json" % shard)
		if not os.path.exists(path):
			sys.exit("shard %d produced no output" % shard)
		with open(path) as f:
			pairs.extend(json.load(f))
		with open(path + ".meta.json") as f:
			metas.append(json.load(f))
	if any(meta != metas[0] for meta in metas):
		sys.exit("shards have inconsistent configs or schedules")
	meta = metas[0]
	if meta["start_stage"] != start_stage or meta["seeds"] != seeds or meta["seed_offset"] != seed_offset:
		sys.exit("Godot used different stage or seed settings than requested")
	if meta["adventure"] != adventure or meta["rng_base"] != rng_base:
		sys.exit("Godot used a different battle pool or RNG seed than requested")
	meta["focus"] = sorted(x.strip() for x in focus.split(",") if x.strip())
	validate_pairs(pairs, meta["families"], seeds, seed_offset, focus)
	return pairs, time.time() - t0, meta



def validate_pairs(pairs, families, seeds, seed_offset=0, focus=""):
	focus = {x.strip() for x in focus.split(",") if x.strip()}
	if not focus <= set(families):
		raise ValueError("unknown focused families: %s" % sorted(focus - set(families)))
	expected = {(a, b, seed) for a in families for b in families if a != b
		and (not focus or a in focus or b in focus) for seed in range(seed_offset, seed_offset + seeds)}
	seen = set()
	for row in pairs:
		key = row["a"], row["b"], row["seed"]
		if key in seen:
			raise ValueError("duplicate battle: %s" % (key,))
		seen.add(key)
		if row["winner"] not in ("a", "b", "draw"):
			raise ValueError("invalid winner: %s" % row["winner"])
	if seen != expected:
		raise ValueError("incomplete schedule: %d missing / %d unexpected" % (len(expected - seen), len(seen - expected)))


def target_summary(rate, low=.48, high=.58, excluded=("mew", "mewtwo")):
	values = [v for k, v in rate.items() if k not in excluded]
	if not values:
		raise ValueError("no ordinary evolution lines to score")
	return dict(lines=len(values), in_band=sum(low <= v <= high for v in values),
		low=sum(v < low for v in values), high=sum(v > high for v in values),
		mean_gap_pp=100 * statistics.mean(max(low - v, 0, v - high) for v in values))


def summarize(pairs):
	wins, games = {}, {}
	for r in pairs:
		for k in (r["a"], r["b"]):
			games[k] = games.get(k, 0) + 1
			wins.setdefault(k, 0.0)
		if r["winner"] == "a":
			wins[r["a"]] += 1.0
		elif r["winner"] == "b":
			wins[r["b"]] += 1.0
		else:
			wins[r["a"]] += 0.5
			wins[r["b"]] += 0.5
	return {k: wins[k] / games[k] for k in games}, games


def main():
	p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
	p.add_argument("--root", default=".")
	p.add_argument("--jobs", type=int, default=6)
	p.add_argument("--seeds", type=int, default=1)
	p.add_argument("--start-stage", choices=("1", "max"), default="1", help="starting stage; max compares final forms")
	p.add_argument("--out")
	p.add_argument("--adventure", action="store_true", help="only public adventure families, with adventure moves and numbers")
	p.add_argument("--seed-offset", type=int, default=0, help="start at another seed, for an independent sample")
	p.add_argument("--rng-base", type=int, default=9000, help="RNG value of seed 0 in the first seat, to reproduce a recorded match")
	p.add_argument("--target-min", type=float, default=.48)
	p.add_argument("--target-max", type=float, default=.58)
	p.add_argument("--exclude", default="mew,mewtwo", help="exempt from the target, but still opponents")
	p.add_argument("--focus", default="", help="comma-separated families; play only their matches")
	p.add_argument("--quiet", action="store_true", help="print only the summary")
	args = p.parse_args()
	if args.jobs < 1 or args.seeds < 1 or args.seed_offset < 0 or args.rng_base < 0 or not 0 <= args.target_min <= args.target_max <= 1:
		p.error("jobs/seeds must be positive, RNG base and seed offset nonnegative and target within [0,1]")
	pairs, secs, meta = run(os.path.abspath(args.root), args.jobs, args.seeds, args.start_stage, args.focus, args.seed_offset, args.adventure, args.rng_base)
	rate, games = summarize(pairs)
	focus = [s.strip() for s in args.focus.split(",") if s.strip()]
	reported = {k: rate[k] for k in focus if k in rate} if focus else rate
	if not reported:
		sys.exit("no battles matched --focus")
	excluded = {x.strip() for x in args.exclude.split(",") if x.strip()}
	if not excluded <= set(meta["families"]):
		p.error("unknown excluded families: %s" % sorted(excluded - set(meta["families"])))
	goal = None
	if set(reported).difference(excluded):
		goal = target_summary(reported, args.target_min, args.target_max, excluded)
		print("Goal [%.2f, %.2f], exemptions %s: %s" % (args.target_min, args.target_max, ",".join(sorted(excluded)), goal))
	v = sorted(reported.values())
	print("round robin (start stage %s): %d battles, %d lines%s, %.0f s | stdev %.3f, min %.3f, max %.3f, in target interval: %d" % (
		args.start_stage, len(pairs), len(reported), " (focus)" if focus else "", secs, statistics.pstdev(v), v[0], v[-1], sum(args.target_min <= x <= args.target_max for x in v)))
	print("pace: avg %.1fs, >200s %d | evolutions %d (%.2f per battle)" % (
		statistics.mean(r["seconds"] for r in pairs), sum(r["seconds"] > 200 for r in pairs),
		sum(r["a_evolutions"] + r["b_evolutions"] for r in pairs),
		statistics.mean(r["a_evolutions"] + r["b_evolutions"] for r in pairs)))
	if not args.quiet:
		for i, (k, r) in enumerate(sorted(reported.items(), key=lambda kv: -kv[1]), 1):
			print("%3d %-12s %.3f (%d)" % (i, k, r, games[k]))
	if args.out:
		with open(args.out, "w") as f:
			json.dump({"start_stage": args.start_stage, "winrate": rate, "games": games, "pairs": pairs, "target": goal, "excluded_from_target": sorted(excluded), "target_interval": [args.target_min, args.target_max], "provenance": meta}, f)


if __name__ == "__main__":
	main()
