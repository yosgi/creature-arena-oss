#!/usr/bin/env python3
"""原作种族值 → 本作四维的换算与对比报告（只读，不改数据）。

用法：
  bash tools/moves/fetch.sh pokemon .asset-cache/pokeapi/pokemon $(cat tools/moves/forms.txt)
  python3 -I tools/balance/canon_stats.py .asset-cache/pokeapi/pokemon . [--out report.md] [--json out.json]
         [--attack physical|max|avg] [--defense physical|max|avg] [--apply]

换算：本作不区分物理 / 特殊，攻击取 max(攻击, 特攻)，防御取 max(防御, 特防)（可用参数改）。
每一维做线性映射 game = a + b × canon。缺省用固定系数 FROZEN_MAPS（按改动前的数值量级对齐）；
--refit 则按"阶段 1 形态的当前数值"的均值与标准差重新对齐。
进化形态用同一映射直接换算，再除以阶段 1 得到隐含的阶段倍率，与当前 evolution.stages 对比。
当前数值 = 基础值 × 阶段倍率（不含 identity stat_mult 与养成加成）。

--apply：把换算后的四维写回 roster_001_151.json 与 battle_config.json（基础值 + 各阶段 hp_mult / attack_mult /
defense_mult / speed_mult，倍率保留两位小数）；加 --roster-only 则不动 battle_config.json 的手调首批。报告仍按写回前的数值生成。
"""
import argparse
import json
import os
import statistics as st
import sys

STATS = ("max_hp", "attack", "defense", "speed")
MULT_KEY = {"max_hp": "hp_mult", "attack": "attack_mult", "defense": "defense_mult", "speed": "speed_mult"}
# 固定映射：按改动前（commit a837e52）阶段 1 数值对齐得到，攻击 / 防御为取最大值口径。
# --apply 用它保证重跑结果不变；--refit 改为按当前数据重新对齐。
FROZEN_MAPS = {
	"max_hp": {"a": 138.08, "b": 0.9016},
	"attack": {"a": 6.88, "b": 0.0797},
	"defense": {"a": 6.07, "b": 0.0751},
	"speed": {"a": 29.11, "b": 0.7992},
}
SHORT = {"max_hp": "HP", "attack": "攻", "defense": "防", "speed": "速"}


def canon_feature(stat, c, attack_mode, defense_mode):
	if stat == "max_hp":
		return c["hp"]
	if stat == "speed":
		return c["speed"]
	if stat == "attack":
		if attack_mode == "physical":
			return c["attack"]
		if attack_mode == "avg":
			return (c["attack"] + c["special-attack"]) / 2
		return max(c["attack"], c["special-attack"])
	if defense_mode == "physical":
		return c["defense"]
	if defense_mode == "avg":
		return (c["defense"] + c["special-defense"]) / 2
	return max(c["defense"], c["special-defense"])


def pearson(xs, ys):
	mx, my = st.mean(xs), st.mean(ys)
	sx = sum((x - mx) ** 2 for x in xs) ** 0.5
	sy = sum((y - my) ** 2 for y in ys) ** 0.5
	return sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / (sx * sy) if sx and sy else 0.0


def load(cache_dir, root):
	canon = {}
	for name in os.listdir(cache_dir):
		if name.endswith(".json"):
			with open(os.path.join(cache_dir, name)) as f:
				d = json.load(f)
			canon[d["name"]] = {s["stat"]["name"]: s["base_stat"] for s in d["stats"]}
	with open(os.path.join(root, "data/roster_001_151.json")) as f:
		roster = json.load(f)
	with open(os.path.join(root, "data/battle_config.json")) as f:
		cfg = json.load(f)
	creatures = dict(roster.get("creatures", {}))
	creatures.update(cfg.get("creatures", {}))  # battle_config 优先，与 merge_sources 一致
	families = {}
	for form in roster["forms"]:
		families.setdefault(form["family_id"], []).append(form)
	return canon, creatures, families


def current_rows(canon, creatures, families):
	rows = []
	for fid, forms in families.items():
		cr = creatures.get(fid)
		if cr is None:
			continue
		stages = cr.get("evolution", {}).get("stages", [{}])
		for form in sorted(forms, key=lambda f: f["stage"]):
			idx = form["stage"] - 1
			if idx >= len(stages) or form["id"] not in canon:
				continue
			entry = stages[idx]
			cur = {s: cr[s] * float(entry.get(MULT_KEY[s], 1.0)) for s in STATS}
			rows.append({"id": form["id"], "name_zh": form["name_zh"], "family": fid, "stage": form["stage"],
				"role": cr.get("role", ""), "canon": canon[form["id"]], "current": cur,
				"current_mult": {s: float(entry.get(MULT_KEY[s], 1.0)) for s in STATS}})
	return rows


def fit(rows, attack_mode, defense_mode):
	maps = {}
	base = [r for r in rows if r["stage"] == 1]
	for s in STATS:
		xs = [canon_feature(s, r["canon"], attack_mode, defense_mode) for r in base]
		ys = [r["current"][s] for r in base]
		b = st.pstdev(ys) / st.pstdev(xs)
		a = st.mean(ys) - b * st.mean(xs)
		all_x = [canon_feature(s, r["canon"], attack_mode, defense_mode) for r in rows]
		all_y = [r["current"][s] for r in rows]
		maps[s] = {"a": a, "b": b, "r_stage1": pearson(xs, ys), "r_all": pearson(all_x, all_y)}
	return maps


def propose(rows, maps, attack_mode, defense_mode):
	stage1 = {}
	for r in rows:
		r["proposed"] = {s: max(1.0, maps[s]["a"] + maps[s]["b"] * canon_feature(s, r["canon"], attack_mode, defense_mode)) for s in STATS}
		if r["stage"] == 1:
			stage1[r["family"]] = r["proposed"]
	for r in rows:
		p1 = stage1[r["family"]]
		r["proposed_mult"] = {s: r["proposed"][s] / p1[s] for s in STATS}
		r["delta_pct"] = {s: (r["proposed"][s] / r["current"][s] - 1.0) * 100.0 for s in STATS}


def apply(rows, root, files):
	"""写回四维：阶段 1 换算值取整为基础值，进化阶段倍率 = 换算值 / 阶段 1 换算值。"""
	by_family = {}
	for r in rows:
		by_family.setdefault(r["family"], {})[r["stage"]] = r
	log = []
	for rel in files:
		path = os.path.join(root, rel)
		with open(path) as f:
			data = json.load(f)
		changed = 0
		for fid, cr in data.get("creatures", {}).items():
			forms = by_family.get(fid)
			if not forms or 1 not in forms:
				continue
			for s in STATS:
				cr[s] = max(1, int(round(forms[1]["proposed"][s])))
			for entry in cr.get("evolution", {}).get("stages", []):
				r = forms.get(int(entry.get("stage", 0)))
				if r is None or r["stage"] == 1:
					continue
				for s in STATS:
					entry[MULT_KEY[s]] = round(r["proposed_mult"][s], 2)
			changed += 1
		with open(path, "w") as f:
			f.write(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
		log.append("applied stats to %d creatures in %s" % (changed, rel))
	return log


def fmt_pct(v):
	return ("+" if v >= 0 else "") + "%.0f%%" % v


def report(rows, maps, args):
	out = []
	w = out.append
	w("# 原作种族值换算对比\n")
	w("换算方式：攻击 = `%s`，防御 = `%s`；映射系数%s。" % (
		{"physical": "攻击", "max": "max(攻击, 特攻)", "avg": "(攻击 + 特攻) / 2"}[args.attack],
		{"physical": "防御", "max": "max(防御, 特防)", "avg": "(防御 + 特防) / 2"}[args.defense],
		"按当前数据重新对齐" if args.refit else "固定（FROZEN_MAPS）"))
	w("当前数值 = 基础值 × 阶段倍率，不含 identity `stat_mult` 与养成加成。\n")
	w("## 映射系数\n")
	w("| 属性 | 本作 = a + b × 原作 | 与当前相关 r（阶段1 / 全部） | 平均偏差 | 偏差 >25% 的形态数 |")
	w("|---|---|---|---|---|")
	for s in STATS:
		m = maps[s]
		devs = [abs(r["delta_pct"][s]) for r in rows]
		w("| %s | %.1f + %.3f × x | %.2f / %.2f | %.0f%% | %d |" % (SHORT[s], m["a"], m["b"], m["r_stage1"], m["r_all"],
			st.mean(devs), sum(1 for d in devs if d > 25)))
	w("")
	w("## 偏差最大的形态（按四维偏差绝对值之和）\n")
	w("| 形态 | 阶段 | 定位 | 原作 HP/攻/防/特攻/特防/速 | 当前 HP/攻/防/速 | 换算 HP/攻/防/速 | 差异 |")
	w("|---|---|---|---|---|---|---|")
	ranked = sorted(rows, key=lambda r: -sum(abs(v) for v in r["delta_pct"].values()))
	for r in ranked[: args.top]:
		c = r["canon"]
		w("| %s %s | %d | %s | %d/%d/%d/%d/%d/%d | %s | %s | %s |" % (
			r["name_zh"], r["id"], r["stage"], r["role"],
			c["hp"], c["attack"], c["defense"], c["special-attack"], c["special-defense"], c["speed"],
			"/".join("%.0f" % r["current"][s] for s in STATS),
			"/".join("%.0f" % r["proposed"][s] for s in STATS),
			" ".join("%s%s" % (SHORT[s], fmt_pct(r["delta_pct"][s])) for s in STATS if abs(r["delta_pct"][s]) >= 10) or "—"))
	w("")
	w("## 阶段倍率：当前 vs 原作隐含\n")
	w("原作隐含倍率 = 换算后进化形态 ÷ 换算后阶段 1。只列与当前差 ≥ 0.10 的项。\n")
	w("| 形态 | 阶段 | 当前倍率 HP/攻/防/速 | 原作隐含 HP/攻/防/速 | 差异项 |")
	w("|---|---|---|---|---|")
	for r in rows:
		if r["stage"] == 1:
			continue
		diffs = [s for s in STATS if abs(r["proposed_mult"][s] - r["current_mult"][s]) >= 0.10]
		if not diffs:
			continue
		w("| %s %s | %d | %s | %s | %s |" % (r["name_zh"], r["id"], r["stage"],
			"/".join("%.2f" % r["current_mult"][s] for s in STATS),
			"/".join("%.2f" % r["proposed_mult"][s] for s in STATS),
			" ".join("%s %.2f→%.2f" % (SHORT[s], r["current_mult"][s], r["proposed_mult"][s]) for s in diffs)))
	w("")
	w("## 全部形态\n")
	w("| # | 形态 | 阶段 | 当前 HP/攻/防/速 | 换算 HP/攻/防/速 | HP | 攻 | 防 | 速 |")
	w("|---|---|---|---|---|---|---|---|---|")
	for i, r in enumerate(rows, 1):
		w("| %d | %s %s | %d | %s | %s | %s |" % (i, r["name_zh"], r["id"], r["stage"],
			"/".join("%.0f" % r["current"][s] for s in STATS),
			"/".join("%.0f" % r["proposed"][s] for s in STATS),
			" | ".join(fmt_pct(r["delta_pct"][s]) for s in STATS)))
	return "\n".join(out) + "\n"


def main():
	p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
	p.add_argument("cache_dir", help="PokéAPI /pokemon 响应缓存目录")
	p.add_argument("root", help="项目根目录")
	p.add_argument("--attack", choices=("physical", "max", "avg"), default="max")
	p.add_argument("--defense", choices=("physical", "max", "avg"), default="max")
	p.add_argument("--top", type=int, default=20)
	p.add_argument("--out", help="Markdown 报告路径（缺省输出到 stdout）")
	p.add_argument("--json", help="另存逐形态换算结果 JSON")
	p.add_argument("--apply", action="store_true", help="把换算后的四维写回数据文件")
	p.add_argument("--refit", action="store_true", help="按当前数据重新对齐映射系数（缺省用 FROZEN_MAPS）")
	p.add_argument("--roster-only", action="store_true", help="--apply 只写 roster，保留 battle_config.json 里手调的首批宝可梦")
	args = p.parse_args()
	canon, creatures, families = load(args.cache_dir, args.root)
	rows = current_rows(canon, creatures, families)
	if not rows:
		sys.exit("no forms matched; check cache_dir")
	maps = fit(rows, args.attack, args.defense)
	if not args.refit:
		if args.attack != "max" or args.defense != "max":
			sys.exit("frozen maps assume --attack max --defense max; pass --refit for other modes")
		for s in STATS:
			maps[s].update(FROZEN_MAPS[s])
	propose(rows, maps, args.attack, args.defense)
	text = report(rows, maps, args)
	if args.out:
		with open(args.out, "w") as f:
			f.write(text)
	else:
		sys.stdout.write(text)
	if args.json:
		with open(args.json, "w") as f:
			json.dump({"maps": maps, "forms": rows}, f, ensure_ascii=False, indent=1)
	if args.apply:
		files = ["data/roster_001_151.json"] if args.roster_only else ["data/roster_001_151.json", "data/battle_config.json"]
		for line in apply(rows, args.root, files):
			print(line, file=sys.stderr)


if __name__ == "__main__":
	main()
