#!/usr/bin/env python3
"""Generates build/identity_audit.md, an audit table (in Chinese) of data/identity/*.json.

Usage: python3 tools/identity_audit.py [--check]
--check compares the file with the data and exits with 1 when they differ.
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ID_DIR = os.path.join(ROOT, "data", "identity")
OUT = os.path.join(ROOT, "build", "identity_audit.md")

ROLE_ZH = {"attacker": "攻击型", "speedster": "敏捷型", "all_rounder": "平衡型", "defender": "防御型", "supporter": "辅助型"}
SRC_ZH = {"unite": "官方", "unite_extended": "官方起点·项目延伸", "project": "项目"}


def mark(v):
    return "✅" if v else "—"


def rule_summary(ident):
    parts = []
    for r in ident.get("rules", []):
        trig = r.get("trigger", {})
        req = sorted((trig.get("require") or {}).keys())
        effs = [e.get("do", "?") for e in r.get("effects", [])]
        s = trig.get("on", "?")
        if req:
            s += "[" + ",".join(req) + "]"
        parts.append(s + "→" + "+".join(effs))
    return "<br>".join(parts) if parts else "—"


def build():
    idx = json.load(open(os.path.join(ID_DIR, "index.json"), encoding="utf-8"))
    lines = [
        "# UNITE 战斗个性审计表",
        "",
        "由 `tools/identity_audit.py` 从 `data/identity/*.json` 生成，请勿手改。官方定位核对日期：%s。" % idx.get("verified_utc", ""),
        "列含义：设计 → 实现 → 自动验证（测试文件）→ 手机实机验证（只能由人工确认后改数据）。",
        "",
        "| # | 进化线 | 形态 | 定位 | 来源 | 姿态 | identity_key | 规则（触发[条件]→效果） | 设计 | 实现 | 自动验证 | 手机实机 |",
        "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |",
    ]
    totals = {"forms": 0, "design": 0, "implemented": 0, "auto": 0, "phone": 0}
    for n, fid in enumerate(idx.get("families", []), 1):
        fam = json.load(open(os.path.join(ID_DIR, fid + ".json"), encoding="utf-8"))
        ids = fam.get("identities", {})
        for form, e in sorted(fam.get("forms", {}).items(), key=lambda kv: kv[1].get("stage", 0)):
            a = e.get("audit", {})
            key = e.get("identity_key", "")
            totals["forms"] += 1
            totals["design"] += bool(a.get("design"))
            totals["implemented"] += bool(a.get("implemented"))
            totals["auto"] += bool(a.get("auto_verified"))
            totals["phone"] += bool(a.get("phone_verified"))
            lines.append("| %d | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
                n, fid, form, ROLE_ZH.get(fam.get("role", ""), fam.get("role", "")), SRC_ZH.get(e.get("role_source", ""), e.get("role_source", "")),
                e.get("stance", ""), key or "—", rule_summary(ids.get(key, {})) if key else "—",
                mark(a.get("design")), mark(a.get("implemented")), ("`%s`" % a["auto_verified"]) if a.get("auto_verified") else "—", mark(a.get("phone_verified"))))
    lines += ["", "合计：%(forms)d 个形态；设计 %(design)d，实现 %(implemented)d，自动验证 %(auto)d，手机实机 %(phone)d。" % totals, ""]
    return "\n".join(lines)


if __name__ == "__main__":
    text = build()
    if "--check" in sys.argv:
        cur = open(OUT, encoding="utf-8").read() if os.path.exists(OUT) else ""
        sys.exit(0 if cur == text else 1)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    open(OUT, "w", encoding="utf-8").write(text)
    print("wrote", OUT)
