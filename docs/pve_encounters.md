# 随机 AI 挑战：对手模板与平衡

> 2026-10-23：现行版本由 `data/pve_encounters.json.procedural` 按对局种子生成敌队、战术画像和开局场地。下文的模板阵容与旧胜率表是此前固定模板的基线，不再代表玩家实际遇到的阵容。模板现在只提供 NPC 身份、抽取权重与席位加成。完整现行规则见 [随机遭遇生成](procedural_pve.md)。
>
> 2026-10-29：合作困难模板 `psychic_ward` 的 `coop_seat_bonus` 降为 HP×1.05 攻×1.05，`dojo_rush`、`toxic_alley` 与普通档 `mind_games` 的合作加成降为 1.0。合作另有专用的画像和稀有度权重（`procedural.mode_overrides.coop`），见 合作难度调整。下文第 2 节表格里的合作加成是调整前的值。

更新：2026-10-21。接口以 [v6 契约](v6_contract.md) 第 2、3 节为准，产品规则见 [随机 AI 挑战与孵蛋交接](egg_hatching_progression.md) 第 1、4 节。本文记录 `data/pve_encounters.json` 的模板、校验规则、平衡方法与实测结果。

## 1. 文件与脚本

| 文件 | 作用 |
| --- | --- |
| `data/pve_encounters.json` | 对手模板（schema 1）。在契约格式之外多一个可选键 `starter_families`（缺省即妙蛙种子 / 小火龙 / 杰尼龟），只供克制校验用。 |
| `scripts/progress/pve_rules.gd` | 纯静态逻辑（只 preload、无 `class_name`）：读取、校验、`run_seed`、`pick`、`quality_sum_weights`，以及辅助函数 `candidates` / `encounter_of` / `normalize_bonus` / `seat_fields` / `counters_all_starters`。 |
| `scripts/battle/battle_sim.gd`、`battle_unit.gd` | 席位加成 `match.seats[i].start_stage` / `stat_mult`（契约第 3 节）。 |
| `data/battle_config.json` → `tactics_profiles.tactician` | 新增的困难档画像（见第 4 节）。 |
| `data/i18n/content.json` | 新 NPC 名 `pve.npc.channeler`、`pve.npc.ace_trainer`（中英文，字都在 GB2312 一级字内）。其余 NPC 复用 `progress.npc.*`。 |
| `tests/progress/test_pve_rules.gd` | 规则单测（进总控由主 Agent 决定）。 |
| `tests/battle/test_pve_balance.gd` | 平衡统计工具，**不进 run_all**。 |
| `tests/battle/test_coop_balance.gd`、`tests/support/coop_duel_proxy.gd` | 双人冒险（双线 1v1）平衡回归：按服务端方式随机抽合作对手，代理玩家跑完第一轮与补赛，按难度统计冒险胜率（CI 4 个种子，`FULL_BALANCE=1` 12 个）。 |

### 1.1 PveRules 要点

- `run_seed(player_id, seq)`：`SHA-256("pve:<player_id>:<seq>")` 前 8 字节按**大端**拼成整数，清最高位，得 63 位非负整数。
- `pick(data, difficulty, mode, seed, avoid)`：候选 = 该难度中 `weight_solo > 0`（单人）或 `weight_coop > 0` 且 `coop` 恰为 2 项（合作）的模板，按文件顺序；候选多于 1 个时去掉 `avoid`。权重 × 1000 取整后，用自己的 `RandomNumberGenerator`（种子 = `SHA-256("creature-arena/pve-pick/v1|<难度>|<模式>|<seed>")` 前 8 字节）抽一个整数决定模板。不碰全局随机数；同一组输入结果恒定。
- 返回值在契约字段外多一个 `power`（来自 `difficulties.<id>.power`，仅展示用）。`solo.seat_bonus` 取模板 `seat_bonus`；合作两席的 `seat_bonus` 依次取 `coop[i].seat_bonus` → `coop_seat_bonus` → `seat_bonus` → 缺省。所有加成都已规范化（`start_stage` ≥ 1，倍率夹 [1.0, 1.25]）。
- `seat_fields(bonus)`：把规范化加成转成要合并进 `match.seats[i]` 的字段，缺省加成返回 `{}`（保持旧行为，不产生多余字段）。
- 开局地形 `terrain`（`""` / `grass` / `water`）由对手方展开：单人 `sim.set_terrain(terrain, "opponent")`，合作 `sim.set_terrain(terrain, "b1")`。
- 合作对手两席总是开启战术 AI（`set_tactics(bN, true, profile)`）；`tactics_enabled` 只影响单人。

### 1.2 校验规则（`validate`）

- 结构：`schema_version == 1`；三档难度齐全且品质分为 0 / 1 / 2；`templates` 为数组。
- 每个模板：id 非空且唯一、难度合法、`npc_name_key` 非空、地形合法、`tactics_profile` 非空、权重为非负数；`seat_bonus` / `coop_seat_bonus` / `coop[i].seat_bonus` 的 `start_stage` 为 ≥ 1 的整数、`stat_mult` 只含 hp / attack / defense 且在 [1.0, 1.25]。
- 每支队伍（单人 `team` 与两支合作 `roster`）：恰 3 个已知家族、不重复、**至少 2 种属性**、**不对初始三家全员硬克制**。
- 有 `coop` 或 `weight_coop > 0` 时 `coop` 必须恰为 2 项且每项有 `profile`。
- 每档难度单人模板 ≥ 4、合作模板 ≥ 3。

“硬克制”定义：敌方属性打该初始的倍率 ≥ 2.0，且该初始打回去的倍率 ≤ 1.0（按战斗配置 `type_chart`）。若妙蛙种子、小火龙、杰尼龟**每一只**都至少被队中一只硬克制，该队判为非法。按当前属性表，火 + 水 + 草 / 电 的组合即会被拒。家族属性的来源优先级：`known_families[f]` 为带 `type` 的字典 → 可选第三参数 `type_info.types` → 默认战斗配置（首次使用时读取并缓存）。

## 2. 模板一览

权重列为 `weight_solo / weight_coop`。合作列为两支 AI 阵容（画像）与合作席位加成。

| 难度 | id | NPC | 单人阵容 | 属性 | 画像 | 地形 | 单人加成 | 权重 | 合作 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| easy | `forest_swarm` | `progress.npc.bug_catcher` | caterpie、weedle、oddish | bug/grass | default | grass | — | 1/1 | ①caterpie、weedle、oddish（default）②pidgey、rattata、paras（default）；— |
| easy | `meadow_flock` | `progress.npc.youngster` | rattata、pidgey、weedle | bug/normal | default | — | — | 1/1 | ①rattata、pidgey、weedle（default）②spearow、meowth、caterpie（default）；— |
| easy | `park_stroll` | `progress.npc.lass` | jigglypuff、meowth、oddish | grass/normal | default | — | — | 1/0 | — |
| easy | `bug_net` | `progress.npc.bug_catcher` | caterpie、venonat、pidgey | bug/normal | default（单人战术关） | — | — | 1/1 | ①caterpie、venonat、pidgey（default）②weedle、paras、rattata（default）；— |
| easy | `lullaby_lane` | `progress.npc.lass` | jigglypuff、clefairy、pidgey | fairy/normal | defensive | — | — | 1/1 | ①jigglypuff、clefairy、pidgey（defensive）②meowth、oddish、rattata（default）；— |
| normal | `garden_ambush` | `progress.npc.picnicker` | bellsprout、oddish、venonat | bug/grass | defensive | grass | — | 1/1 | ①bellsprout、oddish、venonat（defensive）②paras、pidgey、jigglypuff（default）；— |
| normal | `rock_tunnel` | `progress.npc.hiker` | diglett、geodude、onix | ground/rock | defensive | — | — | 1/1 | ①diglett、geodude、onix（defensive）②sandshrew、machop、zubat（aggressive）；— |
| normal | `street_gang` | `progress.npc.biker` | grimer、ekans、mankey | fighting/poison | aggressive | — | — | 1/1 | ①grimer、ekans、mankey（aggressive）②zubat、machop、rattata（tactician）；— |
| normal | `ember_trail` | `progress.npc.fire_breather` | growlithe、ponyta、doduo | fire/normal | aggressive | — | — | 1/1 | ①growlithe、ponyta、doduo（aggressive）②vulpix、spearow、sandshrew（default）；— |
| normal | `mind_games` | `progress.npc.psychic` | abra、slowpoke、jigglypuff | normal/psychic/water | evolver | — | — | 1/1 | ①abra、slowpoke、jigglypuff（evolver）②drowzee、clefairy、psyduck（defensive）；HP×1.10 攻×1.05 |
| hard | `psychic_ward` | `progress.npc.psychic` | abra、drowzee、slowpoke | psychic/water | tactician | — | — | 1/1 | ①abra、drowzee、slowpoke（tactician）②jigglypuff、clefairy、psyduck（defensive）；HP×1.15 攻×1.10 防×1.10 |
| hard | `rival_rematch` | `progress.npc.rival` | charmander、gastly、farfetchd | fire/ghost/normal | aggressive | — | — | 1/1 | ①charmander、gastly、farfetchd（aggressive）②abra、pikachu、doduo（tactician）；— |
| hard | `dojo_rush` | `progress.npc.black_belt` | machop、mankey、onix | fighting/rock | aggressive | — | — | 1/1 | ①machop、mankey、onix（aggressive）②doduo、geodude、meowth（tactician）；HP×1.05 攻×1.05 |
| hard | `harbor_storm` | `progress.npc.sailor` | shellder、seel、machop | fighting/water | tactician | — | HP×1.10 | 1/0 | — |
| hard | `haunted_tower` | `pve.npc.channeler` | gastly、zubat、grimer | ghost/poison | tactician | — | HP×1.05 攻×1.05 | 1/0 | — |
| hard | `ace_patrol` | `pve.npc.ace_trainer` | pikachu、nidoran-m、doduo | electric/normal/poison | aggressive | — | HP×1.10 攻×1.05 | 1/0 | — |
| hard | `power_plant` | `progress.npc.engineer` | magnemite、pikachu、diglett | electric/ground | tactician | — | 阶段 2 | 1/0 | — |
| hard | `toxic_alley` | `progress.npc.biker` | nidoran-f、grimer、diglett | ground/poison | tactician | — | — | 0/1 | ①nidoran-f、grimer、diglett（tactician）②nidoran-m、zubat、sandshrew（aggressive）；HP×1.05 |

数量：单人 easy 5 / normal 5 / hard 7；合作 easy 4 / normal 5 / hard 4。素材来自 `data/npc_stages.json` 的关卡与每日模板，原来单属性的队伍（如全虫、全水、全毒、全电）都换入了第二属性。

设计取向：
- **简单**：一阶段弱队、default / defensive 画像，无加成；`bug_net` 单人关闭战术 AI（只有单位 AI）。
- **普通**：成型阵容配专门画像（defensive / aggressive / evolver），无加成；合作 `mind_games` 带小幅加成补足 2v2 下的强度。
- **困难**：主要靠画像（`tactician` / `aggressive`）与阵容配合（如格斗 + 岩石、幽灵 + 毒、电 + 地面），加成全部 ≤ 1.15、且只有 `power_plant` 用进化阶段 2；没有翻倍 HP。

## 3. 平衡方法

- 工具：`godot --headless --path . -s res://tests/battle/test_pve_balance.gd`（可选 `-- --seeds=N --file=<json> --mode=solo|coop|both --difficulty=<id> --only=<id,…>`）。工具先跑 `PveRules.validate`，再逐模板对局；数值不达标只打印 `WARN`，不判失败。
- 玩家代理：初始队伍 bulbasaur、charmander、squirtle（均为阶段 1、无加成）坐 `player` 席，战术 AI `default` 画像出牌（代替真人）。对手按模板的阵容 / 画像 / `tactics_enabled` / 席位加成 / 开局地形。
- 合作：按双人冒险的双线 1v1（[coop_duel_adventure.md](coop_duel_adventure.md)）。两名代理玩家各带一支初始队伍（default 画像），第一轮分别对 `b1`、`b2`（各自画像、合作席位加成，地形由该线的 AI 展开）；一胜一败时胜者用满状态的队伍补赛另一名 AI。对手先经服务端 `coop_catalog` 的二次校验，逻辑在 `tests/support/coop_duel_proxy.gd`。本节和第 5 节的合作数据是旧同屏 2v2 模型（`a1`、`a2` 对 `b1`、`b2`）测得，与现模型不可直接比较；现模型的随机对手胜率见 [procedural_pve.md](procedural_pve.md)。
- 种子：每个模板 20 个固定种子 7000–7019（构造 `BattleSim.new(cfg, seed, {}, match)`）。判负与平局都算玩家未胜。对局上限为战斗配置 `match_time_limit`（当前 480 秒）+ 5 秒。
- 指标：胜率（主要）、平均时长、超时数、A 队剩余 HP 比之和。目标：单人 easy ≥ 85%（且每个 easy 模板 ≥ 70%）、normal 55–70%、hard 25–45%；合作 easy ≥ 80%、normal 50–70%、hard 20–45%。
- “调整前”基线：把 `npc_stages.json` 的 14 关按 power 分档（1–2 简单、3–5 普通、6–9 困难）、12 个每日模板按 `band` 分档，原画像、无加成、关卡合作阵容原样，同样方法测得。基线有 22 处“单属性队伍”校验不通过。
- 测量环境：提交 9a89580（共享出手节拍 1.65 秒、比赛上限 480 秒）之上的工作区。战斗节奏或数值再改后需要重跑本工具复核。

## 4. 新画像 `tactician`

| 参数 | 值 | default 对照 |
| --- | --- | --- |
| decision_interval | 0.35 | 0.5（config.tactics） |
| swap_hp_threshold | 0.35 | 0.35 |
| shield_hp_threshold | 0.55 | 0.5 |
| evolve_min_hp | 0.2 | 0.35 |
| engaged_range | 340 | 320 |
| partner_defensive_hp | 0.55 | 0.5 |
| manual_multi_hits | 1 | 2 |
| matchup_swap | true | true |
| evolve_swap_cards / evolve_swap_min_hp | 1 / 0.5 | 2 / 0.6 |
| priority | evolve → partner → signature | 同 |
| swap_gain_threshold / swap_min_interval | 0.15 / 5.0 | 0.2 / 6.0 |

更快决策、早进化、更积极地用进化牌换人、绝招只要能打中 1 个就手动放。对 `dojo_rush` 阵容，tactician 胜率（玩家视角）10%，比 aggressive 的 25% 更难；对心理系阵容则 tactician 40% 反而比 evolver 25% 容易——画像强弱依阵容而定，所以每个模板单独测了画像。

## 5. 结果

### 5.1 汇总（玩家代理胜率，20 种子 / 模板）

| 模式 | 难度 | 调整前 | 调整后 | 目标 |
| --- | --- | ---: | ---: | --- |
| 单人 | easy | 92.1%（129/140，7 模板） | **92.0%**（92/100，5 模板） | ≥ 85%，单模板 ≥ 70% |
| 单人 | normal | 72.0%（144/200，10 模板） | **66.0%**（66/100，5 模板） | 55–70% |
| 单人 | hard | 52.8%（95/180，9 模板） | **31.4%**（44/140，7 模板） | 25–45% |
| 合作 | easy | 80.0%（48/60，3 关） | **87.5%**（70/80，4 模板） | ≥ 80% |
| 合作 | normal | 80.0%（96/120，6 关） | **65.0%**（65/100，5 模板） | 50–70% |
| 合作 | hard | 76.0%（76/100，5 关） | **28.8%**（23/80，4 模板） | 20–45% |

调整前的问题：简单档 `meadow_flock` 只有 65%；困难档两极分化（`stage_10` 5%、`ember_trail` 90%、`stage_14` 90%），整体偏易；合作三档几乎没有区分（80% / 80% / 76%）。

### 5.2 单人逐模板（调整后）

| 难度 | 模板 | 胜率 | 平均时长（秒） | 剩余 HP 比之和 |
| --- | --- | ---: | ---: | ---: |
| easy | forest_swarm | 100% | 100.7 | 1.07 |
| easy | meadow_flock | 85% | 86.3 | 0.62 |
| easy | park_stroll | 80% | 113.1 | 0.48 |
| easy | bug_net | 100% | 74.4 | 1.45 |
| easy | lullaby_lane | 95% | 119.9 | 0.74 |
| normal | garden_ambush | 70% | 113.4 | 0.73 |
| normal | rock_tunnel | 70% | 109.5 | 0.28 |
| normal | street_gang | 50% | 82.9 | 0.15 |
| normal | ember_trail | 75% | 66.3 | 0.84 |
| normal | mind_games | 65% | 125.6 | 0.40 |
| hard | psychic_ward | 40% | 140.7 | 0.12 |
| hard | rival_rematch | 30% | 86.8 | 0.07 |
| hard | dojo_rush | 25% | 88.8 | 0.06 |
| hard | harbor_storm | 25% | 96.1 | 0.07 |
| hard | haunted_tower | 50% | 109.6 | 0.25 |
| hard | ace_patrol | 30% | 92.0 | 0.08 |
| hard | power_plant | 20% | 108.9 | 0.05 |

### 5.3 合作逐模板（调整后）

| 难度 | 模板 | 胜率 | 平均时长（秒） |
| --- | --- | ---: | ---: |
| easy | forest_swarm | 85% | 109.4 |
| easy | meadow_flock | 100% | 75.1 |
| easy | bug_net | 90% | 99.2 |
| easy | lullaby_lane | 75% | 114.5 |
| normal | garden_ambush | 55% | 135.5 |
| normal | rock_tunnel | 65% | 91.2 |
| normal | street_gang | 80% | 85.0 |
| normal | ember_trail | 45% | 82.6 |
| normal | mind_games | 80% | 117.9 |
| hard | psychic_ward | 30% | 135.0 |
| hard | rival_rematch | 35% | 99.8 |
| hard | dojo_rush | 25% | 86.9 |
| hard | toxic_alley | 25% | 83.6 |

所有对局都以击倒结束（无超时）。

### 5.4 调参中观察到的敏感性

- 席位加成的效果是“断崖式”的：`stat_mult` 约 1.15–1.20 / 1.10–1.15 / 1.10 就能把 50% 左右的阵容压到 0–5%（单人毒系 tactician 55% → HP×1.20 攻×1.15 防×1.10 后 0%；合作 `dojo_rush` 50% → HP×1.15 攻×1.10 防×1.10 后 0%）；`start_stage` 2 对多数中等阵容也接近 0–20%。困难档因此只用 ≤ 1.10（单人）/ ≤ 1.15（合作）的小幅加成，`start_stage` 只给 `power_plant` 这种单体较弱的阵容。
- 20 个种子的单模板胜率误差约 ±10%，结论以每档汇总为准；单模板数字只用于排除极端模板。
- 合作比单人对玩家更有利（两支初始队伍互相掩护），同一阵容在合作里需要更强的画像或小幅加成才能落到同一区间。

## 6. 已知限制

- 玩家代理是战术 AI `default`，不是真人；真人出牌更好或更差都会整体平移各档胜率，三档之间的相对差距才是主要依据。
- `scripts/battle/tactics_ai.gd` 估算“进化后最大 HP”时用 `base_max_hp × hp_mult`，没有乘席位 HP 加成（只影响带 HP 加成的 AI 席位的低血进化判断，低估幅度等于 HP 加成比例，当前模板最多 15%）。该文件不归本实现方所有，如需修正由主 Agent 协调（改为读取 `u.bonus_hp_mult`）。
- 以 `start_stage` 登场的单位不会产生 `evolved` 事件；“已遇见”若只按事件记录高阶形态，需要从快照的 `evolution_stage` 补记（由进度 / 界面方确认）。
