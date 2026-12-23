#!/usr/bin/env python3
"""Turns the JSON of ai_behavior_probe.gd into Markdown tables (in Chinese).

Usage: python3 tools/ai_audit/summarize.py <probe.json> [--top=15] [--min-active=60]
"""
import json
import statistics
import sys


def pct(a, b):
    return 100.0 * a / b if b else 0.0


def main():
    path = sys.argv[1]
    top = 15
    min_active = 60.0
    for a in sys.argv[2:]:
        if a.startswith("--top="):
            top = int(a.split("=", 1)[1])
        elif a.startswith("--min-active="):
            min_active = float(a.split("=", 1)[1])
    d = json.load(open(path))
    g = d["global"]
    forms = d["forms"]
    moves = d["moves"]
    print(f"# {path}\n")
    print(f"opts: {d['opts']}  matches={g['matches']}  avg_len={g['seconds']/g['matches']:.1f}s  draws={g.get('draws',0):.0f}\n")

    # --- Overall
    act = sum(f["active_s"] for f in forms.values())
    ready = sum(f["ready_s"] for f in forms.values())
    rir = sum(f["ready_in_range_idle_s"] for f in forms.values())
    ror = sum(f["ready_out_range_s"] for f in forms.values())
    atk = sum(f["attacks"] for f in forms.values())
    print("## 全局")
    print(f"- 可行动时间 {act/60:.1f} 分钟，伤害出手 {atk} 次 = {atk/(act/60):.2f} 次/分钟")
    print(f"- 就绪未出手 {pct(ready, act):.1f}% 可行动时间；其中射程内 {pct(rir, act):.1f}%，射程外 {pct(ror, act):.1f}%")
    stuck = sum(f["stuck_s"] for f in forms.values())
    print(f"- 卡住（射程外、不动、≥2s 后）{pct(stuck, act):.2f}% 可行动时间，{sum(f['stuck_runs'] for f in forms.values())} 段")
    rev = sum(f["reversals"] for f in forms.values())
    print(f"- 方向反转 {rev/(act/60):.2f} 次/分钟；1 秒内接近↔后撤翻转 {sum(f['approach_retreat_flips'] for f in forms.values())/(act/60):.2f} 次/分钟")
    ha = sum(f["hasted_active_s"] for f in forms.values())
    hat = sum(f["hasted_attacks"] for f in forms.values())
    ba = sum(f["buffed_active_s"] for f in forms.values())
    bat = sum(f["buffed_attacks"] for f in forms.values())
    print(f"- 加速中出手 {hat/(ha/60) if ha else 0:.2f} 次/分钟（{ha/60:.1f} 分钟），能力上升中 {bat/(ba/60) if ba else 0:.2f} 次/分钟（{ba/60:.1f} 分钟）")
    fr = d["faint_rescue"]
    print(f"- 在场主战倒地 {fr['faints']} 次，倒地前 {8}s 内有可打换人/护盾 ≥2s 未用：任一 {fr['with_any']}（{pct(fr['with_any'], fr['faints']):.1f}%），换人 {fr['with_swap']}，护盾 {fr['with_shield']}")
    pr = d.get("pressure")
    if pr:
        print(f"- 低血（< 护盾阈值）且 1 秒内真的挨打的采样 {pr['low_hit']} 个：其中战术 AI 判定为「不受压」 {pr['low_hit_no_pressure']}（{pct(pr['low_hit_no_pressure'], pr['low_hit']):.1f}%），"
              f"这些里手上有可打护盾 {pr['low_hit_no_pressure_shield_ok']}")
    crowd = sum(f["crowd_s"] for f in forms.values())
    pact = sum(f["partner_active_s"] for f in forms.values())
    print(f"- 主战/伙伴贴身互挡 {crowd:.1f}s（伙伴在场 {pact/60:.1f} 分钟），绕行 {sum(f['detours'] for f in forms.values())} 次\n")

    # --- By role
    print("## 按五定位")
    print("| 定位 | 可行动 分钟 | 出手/分 | 射程内就绪未出手% | 射程外就绪% | 姿态禁攻% |")
    print("|---|---|---|---|---|---|")
    roles = {}
    for f in forms.values():
        r = roles.setdefault(f["role"] + "/" + f["move_style"], {"a": 0.0, "n": 0, "rir": 0.0, "ror": 0.0, "st": 0.0})
        r["a"] += f["active_s"]; r["n"] += f["attacks"]; r["rir"] += f["ready_in_range_idle_s"]; r["ror"] += f["ready_out_range_s"]; r["st"] += f.get("stance_s", 0.0)
    for k, r in sorted(roles.items(), key=lambda x: x[1]["n"] / max(1, x[1]["a"])):
        if r["a"] < 120:
            continue
        print(f"| {k} | {r['a']/60:.1f} | {r['n']/(r['a']/60):.2f} | {pct(r['rir'], r['a']):.1f} | {pct(r['ror'], r['a']):.1f} | {pct(r['st'], r['a']):.1f} |")
    print()
    print("## 定位模式：时间占比与该模式下出手/分（全部形态合计）")
    print("| 模式 | 可行动 分钟 | 出手/分 |")
    print("|---|---|---|")
    ms, ma = {}, {}
    for f in forms.values():
        for k, v in f.get("mode_s", {}).items():
            ms[f["role"] + ":" + (k or "-")] = ms.get(f["role"] + ":" + (k or "-"), 0.0) + v
        for k, v in f.get("mode_attacks", {}).items():
            ma[f["role"] + ":" + (k or "-")] = ma.get(f["role"] + ":" + (k or "-"), 0) + v
    for k, v in sorted(ms.items()):
        if v >= 60:
            print(f"| {k} | {v/60:.1f} | {ma.get(k, 0)/(v/60):.2f} |")
    print()

    # --- Reasons for not attacking in range
    print("## 射程内就绪却不出手：起作用的门槛（互斥，秒）")
    rs = sorted(d["reasons"].items(), key=lambda x: -x[1])
    for k, v in rs[:top]:
        print(f"- {k}: {v:.1f}s ({pct(v, rir):.1f}%)")
    print()

    # --- By form: attacks per minute and idle share in range
    rows = [(k, f) for k, f in forms.items() if f["active_s"] >= min_active]
    print(f"## 形态：每可行动分钟伤害出手最少（可行动 ≥ {min_active:.0f}s）")
    print("| 形态 | 风格/定位 | 招式 | 可行动 s | 出手/分 | 射程内就绪未出手% | 射程外就绪% | 卡住% | 反转/分 |")
    print("|---|---|---|---|---|---|---|---|---|")
    for k, f in sorted(rows, key=lambda x: x[1]["attacks"] / (x[1]["active_s"] / 60))[:top]:
        print(f"| {k} | {f['move_style']}/{f['role']} | {','.join(f['moves'])} | {f['active_s']:.0f} | {f['attacks']/(f['active_s']/60):.2f} | "
              f"{pct(f['ready_in_range_idle_s'], f['active_s']):.1f} | {pct(f['ready_out_range_s'], f['active_s']):.1f} | {pct(f['stuck_s'], f['active_s']):.1f} | {f['reversals']/(f['active_s']/60):.1f} |")
    print()
    print("## 形态：射程内就绪却不出手比例最高")
    print("| 形态 | 风格/定位 | 招式 | 可行动 s | 射程内就绪未出手% | 出手/分 |")
    print("|---|---|---|---|---|---|")
    for k, f in sorted(rows, key=lambda x: -x[1]["ready_in_range_idle_s"] / x[1]["active_s"])[:top]:
        print(f"| {k} | {f['move_style']}/{f['role']} | {','.join(f['moves'])} | {f['active_s']:.0f} | {pct(f['ready_in_range_idle_s'], f['active_s']):.1f} | {f['attacks']/(f['active_s']/60):.2f} |")
    print()
    print("## 形态：射程外就绪（追不上 / 站位不对）比例最高")
    print("| 形态 | 风格/定位 | 招式 | 射程外就绪% | 卡住% | 出手/分 |")
    print("|---|---|---|---|---|---|")
    for k, f in sorted(rows, key=lambda x: -x[1]["ready_out_range_s"] / x[1]["active_s"])[:top]:
        print(f"| {k} | {f['move_style']}/{f['role']} | {','.join(f['moves'])} | {pct(f['ready_out_range_s'], f['active_s']):.1f} | {pct(f['stuck_s'], f['active_s']):.1f} | {f['attacks']/(f['active_s']/60):.2f} |")
    print()
    print("## 形态：方向反转（抖动）最多")
    print("| 形态 | 风格/定位 | 反转/分 | 接近↔后撤 1s 内翻转/分 | 绕行/分 |")
    print("|---|---|---|---|---|")
    for k, f in sorted(rows, key=lambda x: -x[1]["reversals"] / x[1]["active_s"])[:top]:
        m = f["active_s"] / 60
        print(f"| {k} | {f['move_style']}/{f['role']} | {f['reversals']/m:.1f} | {f['approach_retreat_flips']/m:.1f} | {f['detours']/m:.1f} |")
    print()
    print("## 形态：能力上升 / 加速期间出手率 vs 平时（能力上升可行动 ≥ 20s）")
    print("| 形态 | 招式 | 平时 出手/分 | 能力上升中 出手/分 | 加速中 出手/分 | 加速 s |")
    print("|---|---|---|---|---|---|")
    brows = []
    for k, f in forms.items():
        if f["buffed_active_s"] < 20 or f["active_s"] - f["buffed_active_s"] < 20:
            continue
        base = (f["attacks"] - f["buffed_attacks"]) / ((f["active_s"] - f["buffed_active_s"]) / 60)
        buf = f["buffed_attacks"] / (f["buffed_active_s"] / 60)
        has = f["hasted_attacks"] / (f["hasted_active_s"] / 60) if f["hasted_active_s"] >= 10 else float("nan")
        brows.append((buf / base if base else 0, k, f, base, buf, has))
    for r, k, f, base, buf, has in sorted(brows)[:top]:
        print(f"| {k} | {','.join(f['moves'])} | {base:.2f} | {buf:.2f} | {has:.2f} | {f['hasted_active_s']:.0f} |")
    print()

    # --- Role mode segments without attacks (ai_decision fires only on mode changes, so segments are coarse outside speedsters)
    print("## 定位模式分段：零出手段占比（段数 ≥ 20）")
    print("| 定位:模式 | 段数 | 零出手段% | 平均时长 s | 每段出手 |")
    print("|---|---|---|---|---|")
    agg = {}
    for f in forms.values():
        for m, e in f.get("episodes", {}).items():
            a2 = agg.setdefault(f["role"] + ":" + m, {"n": 0, "zero": 0, "secs": 0.0, "attacks": 0})
            for k in a2:
                a2[k] += e[k]
    for k, e in sorted(agg.items(), key=lambda x: -x[1]["zero"] / max(1, x[1]["n"])):
        if e["n"] >= 20:
            print(f"| {k} | {e['n']} | {pct(e['zero'], e['n']):.0f} | {e['secs']/e['n']:.2f} | {e['attacks']/e['n']:.2f} |")
    print()
    print("## 形态：flank_commit 零出手段占比最高（段数 ≥ 15）")
    print("| 形态 | 招式 | commit 段数 | 零出手% | 平均时长 s | 出手/分 |")
    print("|---|---|---|---|---|---|")
    fr2 = []
    for k, f in forms.items():
        e = f.get("episodes", {}).get("flank_commit")
        if e and e["n"] >= 15:
            fr2.append((e["zero"] / e["n"], k, f, e))
    for z, k, f, e in sorted(fr2, reverse=True)[:top]:
        print(f"| {k} | {','.join(f['moves'])} | {e['n']} | {100*z:.0f} | {e['secs']/e['n']:.2f} | {f['attacks']/(f['active_s']/60):.2f} |")
    print()
    fz = [(k, f) for k, f in forms.items() if f.get("hold_freeze_s", 0) > 0]
    tot_fz = sum(f.get("hold_freeze_s", 0) for f in forms.values())
    tot_melee = sum(f["active_s"] for f in forms.values() if f["move_style"] in ("melee", "tank"))
    print(f"## 站桩冻结（holding 却在近战射程外、近战就绪、不动）：合计 {tot_fz:.0f}s = 近战/肉盾可行动时间的 {pct(tot_fz, tot_melee):.2f}%，≥1s 段 {sum(f.get('hold_freeze_runs', 0) for f in forms.values())}")
    print("| 形态 | 招式 | 冻结 s | 占可行动% | ≥1s 段 |")
    print("|---|---|---|---|---|")
    for k, f in sorted(fz, key=lambda x: -x[1]["hold_freeze_s"])[:top]:
        print(f"| {k} | {','.join(f['moves'])} | {f['hold_freeze_s']:.1f} | {pct(f['hold_freeze_s'], f['active_s']):.1f} | {f['hold_freeze_runs']} |")
    print()

    # --- Moves: wait after skills and no effect
    print("## 非伤害招式：用后到下一次伤害出手的可行动秒数")
    print("| 招式 | kind/目标 | 状态 | 使用 | 伙伴使用 | 无效% | 间隔中位 | p90 | ≥4s% | ≥6s% | ≥10s% | 删失 | 其中未攻击又放同一招 |")
    print("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    mrows = [(k, m) for k, m in moves.items() if m["power"] <= 0 or m["kind"] not in ("melee", "projectile", "volley", "dash")]
    mrows = [(k, m) for k, m in mrows if m["uses"] >= 5 and m["kind"] != "signature"]
    def p(m, q):
        gs = sorted(m["gaps"])
        return gs[min(len(gs) - 1, int(q * len(gs)))] if gs else float("nan")
    for k, m in sorted(mrows, key=lambda x: -(x[1]["gap_over"][1] / max(1, x[1]["uses"]))):
        tot = m["effective"] + m["wasted"]
        n = m["uses"]
        print(f"| {k} | {m['kind']}/{m['status_target']} | {m['status']} | {n} | {m['partner_uses']} | {pct(m['wasted'], tot):.0f} | "
              f"{statistics.median(m['gaps']) if m['gaps'] else float('nan'):.2f} | {p(m, 0.9):.2f} | {pct(m['gap_over'][0], n):.0f} | {pct(m['gap_over'][1], n):.0f} | {pct(m['gap_over'][2], n):.0f} | {m['gap_censored']} | {m.get('censor', {}).get('same_skill_again', 0)} |")
    print()
    noeff = [(k, m) for k, m in moves.items() if m["no_effect_events"] > 0]
    if noeff:
        print("## status_no_effect（对免疫目标放状态招式）")
        for k, m in sorted(noeff, key=lambda x: -x[1]["no_effect_events"]):
            print(f"- {k}: {m['no_effect_events']}")
        print()
    print("## 样本")
    for k in ("post_skill_gaps", "stuck"):
        print(f"### {k}")
        for s in d["samples"][k][:12]:
            print(f"- {json.dumps(s, ensure_ascii=False)}")
    print("### faint_rescue")
    for s in fr["examples"][:10]:
        print(f"- {json.dumps(s, ensure_ascii=False)}")


if __name__ == "__main__":
    main()
