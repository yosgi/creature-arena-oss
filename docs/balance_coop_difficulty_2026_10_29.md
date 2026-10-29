# 合作难度调整（2026-10-29）

双人冒险（`coop_pve` 双线 1v1，见 [coop_duel_adventure.md](coop_duel_adventure.md)）三档都明显低于 [pve_encounters.md](pve_encounters.md) 第 3 节的合作目标。本次只改合作专用参数，单人的生成结果逐种子不变。

## 结果

代理：两名玩家都带初始三家（妙蛙种子 / 小火龙 / 杰尼龟），用 default 战术 AI 代打；对手通过服务端 `coop_catalog.pick_encounter` 随机生成。种子 7000–7319，每档 320 局冒险（640 条第一轮单线）。

| 难度 | 目标 | 调整前冒险胜率 | 调整后冒险胜率 | 调整前第一轮单线 | 调整后第一轮单线 |
| --- | --- | --- | --- | --- | --- |
| 简单 | 80–100% | 205/320 = 64.1% | 275/320 = 85.9% | 452/640 = 70.6% | 569/640 = 88.9% |
| 普通 | 50–70% | 55/320 = 17.2% | 190/320 = 59.4% | 208/640 = 32.5% | 425/640 = 66.4% |
| 困难 | 20–45% | 17/320 = 5.3% | 101/320 = 31.6% | 110/640 = 17.2% | 285/640 = 44.5% |

调整后三档的 95% 置信区间约为简单 81.7–89.3%、普通 53.9–64.6%、困难 26.7–36.8%（Wilson），都在目标区间内。

调参只看了部分种子：普通在 7000–7319 上比较了几个方案，困难在 7000–7079 上选定，简单在 7000–7159 上选定。困难和简单在没参与调参的种子 7160–7319 上分别为 53/160 = 33.1% 和 139/160 = 86.9%，与调参种子一致。

单人（`--mode=solo --generated`，7000–7159，每档 160 局）调整前后都是简单 113/160、普通 82/160、困难 51/160，逐局相同。CI 的单人逐模板统计（`--seeds=3 --mode=solo`）输出也逐行相同。注意单人简单（70.6%）和普通（51.2%）本来就低于单人目标（85–100%、55–70%），这次没有处理。

小样本波动很大。调整后固定种子 7000–7011（`test_coop_balance.gd` 默认 12 个种子）为简单 11/12、普通 7/12、困难 2/12，困难仍会打印 WARN；CI 的 7000–7003 为 4/4、3/4、1/4，普通会打印 WARN。这两个窗口太小，不能用来判断是否达标。

## 原因

1. **补赛对玩家不利。** 一胜一败时，胜者要补赛赢了队友的那名 AI。那名 AI 往往是两名中更强的，补赛胜率只有约 10–35%。所以冒险胜率大致只比“两条线都赢”高一点：简单要达到 80%，单线要接近 90%；普通要达到 60%，单线约 65–70%；困难要达到 30%，单线约 45%。
2. **合作原本比单人更难。** `bonus_floor.coop` 给普通、困难的 AI 至少 HP×1.12、攻×1.08、防×1.04，单人普通只有 ×1.03。几个合作模板还有额外加成，例如 `psychic_ward` HP×1.15 攻×1.10 防×1.10。去掉下限后，困难的 `rival_rematch` 单线胜率从 7/48 升到 21/48；`psychic_ward` 不变，仍是 3/32。
3. **画像的影响最大。** 调整前的 80 个种子里，简单档 AI 用 `defensive` 时玩家单线胜率 92%，用 `default` 时只有 50%；普通档 `aggressive` 57%、`defensive` 49%，`default` 12%、`evolver` 15%。`default` 和 `evolver` 进化更早，对代理玩家压制很强。

## 改动

都在 `data/pve_encounters.json`，`content_version` 改为 `2026-10-29-coop-difficulty`。

| 参数 | 调整前 | 调整后 |
| --- | --- | --- |
| `procedural.bonus_floor.coop` | 普通、困难 HP 1.12 / 攻 1.08 / 防 1.04 | 删除，合作不设下限 |
| 合作简单画像 | default、defensive | defensive |
| 合作简单稀有度权重 | 普通池 90、进阶池 10 | 普通池 100 |
| 合作普通画像 | default、defensive、aggressive、evolver | defensive、aggressive |
| 合作普通稀有度权重 | 普通池 45、进阶池 45、稀有池 10 | 普通池 45、进阶池 48、稀有池 7 |
| 合作困难稀有度权重 | 普通池 15、进阶池 45、稀有池 39、传说池 1 | 普通池 30、进阶池 50、稀有池 20 |
| `mind_games.coop_seat_bonus`（普通） | HP 1.10 / 攻 1.05 | 1.0 |
| `psychic_ward.coop_seat_bonus`（困难） | HP 1.15 / 攻 1.10 / 防 1.10 | HP 1.05 / 攻 1.05 / 防 1.0 |
| `dojo_rush.coop_seat_bonus`（困难） | HP 1.05 / 攻 1.05 | 1.0 |
| `toxic_alley.coop_seat_bonus`（困难） | HP 1.05 | 1.0 |

合作困难的画像不变，仍是 aggressive、tactician、evolver，保留困难档的特点。合作的场地列表也不变：场地对胜率影响很小。

为了让画像和稀有度权重只作用于合作，`scripts/progress/pve_rules.gd` 新增可选的 `procedural.mode_overrides.<solo|coop>.<tier_weights|terrains|profiles>.<难度>`：

- 写了的难度整行替换共用行，没写的难度沿用共用行；`pools` 和 `bonus_floor` 不受影响。
- 只有 `encounter_for_template` 读取这些覆盖。单人没有覆盖，所以走原来的数据，随机流也不变。
- `validate` 会检查覆盖的结构，包括模式、字段和难度名；覆盖后的行按共用行的规则检查权重、场地和画像。
- 服务端 `coop_catalog` 本来就通过 `PveRules` 抽对手，所以直接生效。客户端只为单人抽对手，不受影响。

被否决的方案：

- 把 `stat_mult` 降到 1.0 以下来削弱合作 AI。这要改契约和战斗核心的取值范围 [1.0, 1.25]，影响面太大。
- 困难只删加成下限，模板加成和画像不变。7000–7079 上为 18.8%，不达标。
- 在上一项的基础上，合作困难模板加成归 1。7000–7079 上为 22.5%，几乎贴着下限。
- 合作普通稀有池降到 5。7000–7319 上为 65.9–66.2%，贴近上限。
- 合作普通只把 `mind_games` 加成归 1。7000–7319 上为 56.9%，离下限较近。

## 测试

- `tests/test_pve_rules.gd` 新增 `procedural_mode_overrides`：
  - 三档单人逐种子生成结果在有无覆盖时完全相同。
  - 合作抽到的画像和阵容都来自覆盖后的行。
  - 有覆盖的难度，合作生成确实变了。
  - 8 种错误覆盖都会被 `validate` 拒绝。
  - 去掉 `_mode_procedural` 调用后，这个用例会失败。
- `tests/test_coop_balance.gd` 的“冒险和第一轮单线不能同时 0 胜”下限加入困难。按单线约 45% 估算，CI 的 8 条线全败的概率约 1%。
- `tests/test_coop_balance.gd`、`tests/test_pve_balance.gd` 新增 `--seed-base=N`（默认 7000），用于分段并行统计。

## 命令

先导入一次：`godot --headless --path . --import < /dev/null`。下面每条命令都用 `perl -e 'alarm 1500; exec @ARGV'` 包一层超时。分段并行时，在 8 核机器上每段 20 个种子、8 个进程同时跑；一次 320 种子 × 3 档的合作统计约 8 分钟。

```sh
# 合作：每档按 20 个种子一段，B = 7000, 7020, …, 7300
godot --headless --path . -s res://tests/test_coop_balance.gd -- --seeds=20 --seed-base=$B --difficulty=<easy|normal|hard>

# 调整前的合作基线：同上，加 --file=<origin/main 的 data/pve_encounters.json 副本>
#（git show 6035b07:data/pve_encounters.json > /path/base.json）

# 单人随机生成：B = 7000, 7020, …, 7140；调整前后各跑一遍对比
godot --headless --path . -s res://tests/test_pve_balance.gd -- --mode=solo --generated --seeds=20 --seed-base=$B --difficulty=<id> [--file=/path/base.json]

# 门禁
godot --headless --path . -s res://tests/test_coop_balance.gd                     # 12 种子
godot --headless --path . -s res://tests/test_pve_balance.gd -- --seeds=3 --mode=solo
godot --headless --path . -s res://tests/test_pve_rules.gd
tools/ci/run_tests.sh all
```

汇总方法：把各段输出的 `COOP AGG <难度> win … (w/n) … round-1 lanes won a/b` 或 `SOLO GENERATED <难度> win … (w/n)` 中的 w/n 相加。

## 未知项

- 代理玩家是 default 战术 AI。真人会选队伍、手动出牌，胜率可能明显不同，需要实机试玩确认。尤其要看简单档只用 defensive 画像后是否过于单调。
- 本次调整基于当前的战斗数值。以后改招式、AI 或支援数值后要重新测量。

## 评审后调整（2026-10-29）

独立评审没有发现 blocking 问题，以下 4 条 non-blocking 已处理：

- **困难合作的 `psychic_ward` 偏难**：这个模板在困难下的冒险胜率只有 15.2%（10/66），低于困难目标下限 20%，而其他困难模板在 34%–40%。真实房间里，赛后房主会从两个候选对手里选下一个，单个模板的难度玩家能直接感受到，所以把它的合作席位加成也调到 1.0。调整后困难合作重测（种子 7000–7319）为 **118/320 = 36.9%**，仍在 20%–45% 内；原来是 31.6%。简单和普通不受影响。
- **覆盖行里的非字符串条目**（如 `profiles.easy = [5]`）：以前会让校验中途脚本报错、却返回 0 条问题，服务端随后整体停用合作。现在报 "non-string entry"。
- **覆盖后抽不出对手**（如稀有度权重只剩传说池）：校验现在对每个模式 × 难度试抽 8 个种子，一个都抽不出就报 "cannot generate"，单人模式也一样检查。
- **`--seed-base` 写错**：以前会静默变成 0；现在直接失败。

`tests/test_pve_rules.gd` 增加了 3 个对应的负面用例。
