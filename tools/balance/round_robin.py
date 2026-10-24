#!/usr/bin/env python3
"""并行跑 1v1 最终形态循环赛，汇总每条进化线的胜率。

用法：
  python3 -I tools/balance/round_robin.py [--jobs 6] [--seeds 1] [--out result.json] [--root .]

每个分片是一个 headless Godot 进程（tools/balance/round_robin.gd）。平局各记半场。
输出：按胜率排序的表格；--out 另存 {"winrate": {family: rate}, "games": {...}, "pairs": [...]}。
"""
import argparse
import json
import os
import statistics
import subprocess
import sys
import tempfile
import time


def run(root, jobs, seeds):
	tmp = tempfile.mkdtemp(prefix="rr_")
	procs = []
	t0 = time.time()
	for shard in range(jobs):
		env = dict(os.environ, RR_SHARD=str(shard), RR_SHARDS=str(jobs), RR_SEEDS=str(seeds),
			RR_OUT=os.path.join(tmp, "shard%d.json" % shard))
		procs.append(subprocess.Popen(["godot", "--headless", "--path", root, "-s", "res://tools/balance/round_robin.gd"],
			env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
	for p in procs:
		p.wait()
	pairs = []
	for shard in range(jobs):
		path = os.path.join(tmp, "shard%d.json" % shard)
		if not os.path.exists(path):
			sys.exit("shard %d produced no output" % shard)
		with open(path) as f:
			pairs.extend(json.load(f))
	return pairs, time.time() - t0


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
	p.add_argument("--out")
	p.add_argument("--quiet", action="store_true", help="只打印汇总行")
	args = p.parse_args()
	pairs, secs = run(os.path.abspath(args.root), args.jobs, args.seeds)
	rate, games = summarize(pairs)
	v = sorted(rate.values())
	print("round robin: %d battles, %d lines, %.0f s | stdev %.3f, min %.3f, max %.3f, in [0.45, 0.60]: %d" % (
		len(pairs), len(rate), secs, statistics.pstdev(v), v[0], v[-1], sum(0.45 <= x <= 0.60 for x in v)))
	if not args.quiet:
		for i, (k, r) in enumerate(sorted(rate.items(), key=lambda kv: -kv[1]), 1):
			print("%3d %-12s %.3f (%d)" % (i, k, r, games[k]))
	if args.out:
		with open(args.out, "w") as f:
			json.dump({"winrate": rate, "games": games, "pairs": pairs}, f)


if __name__ == "__main__":
	main()
