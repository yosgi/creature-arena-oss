# AI 行为审计探针

只读工具，不改战斗逻辑。报告见 [docs/ai_behavior_audit_2026_10_29.md](../../docs/ai_behavior_audit_2026_10_29.md)。

| 文件 | 作用 |
|---|---|
| `ai_behavior_probe.gd` | 固定种子批量对局，逐 tick 采样，输出 JSON（参数见文件头） |
| `summarize.py` | 把探针 JSON 汇总成 Markdown 表 |
| `trace_unit.gd` | 单个单位的逐拍轨迹，复现具体案例 |
| `dump_kits.gd` | 导出合并后每个形态的招式组合 |

首次运行先 `godot --headless --path . --import`。Godot 一律带超时运行：

```bash
perl -e 'alarm 1500; exec @ARGV' godot --headless --path . -s res://tools/ai_audit/ai_behavior_probe.gd -- --matches=405 --seed-base=4100 --stage=1 --out=/tmp/ai_s1.json < /dev/null
```

```bash
python3 tools/ai_audit/summarize.py /tmp/ai_s1.json --top=15
```

405 局约 10 分钟（Apple Silicon 单核）。改完 AI 后用同样的种子复跑，对比报告里的表。
