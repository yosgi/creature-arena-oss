# v7 战斗个性合同（UNITE 五定位）

状态：实现合同，主 Agent 持有。目标见 [UNITE 提案](unite_combat_identity_proposal.md)。所有实现 Agent 只能按本合同改自己负责的文件；合同需要变更时先回报主 Agent。

## 0. 官方定位核对（2026-10-21）

逐页核对 unite.pokemon.com：Pikachu Attacker（页面无进化阶段）、Venusaur Attacker（妙蛙种子 → 妙蛙草 → 妙蛙花）、Charizard All-Rounder、Blastoise Defender、Clefable Supporter（皮皮 → 皮可西）、Wigglytuff Supporter、Machamp All-Rounder、Slowbro Defender（呆呆兽 → 呆壳兽）、Dodrio Speedster、Gengar Speedster、Psyduck Supporter（仅列可达鸭）。

与提案的差异：UNITE 收录的是皮卡丘与**阿罗拉雷丘**，没有关都雷丘。因此雷丘标为 `unite_extended`（项目延伸），不是官方。完整官方的进化线是 9 条，另有两条只有官方起点（皮卡丘、可达鸭）。

## 1. 数据文件

| 文件 | 所有者 | 内容 |
| --- | --- | --- |
| `data/identity/index.json` | 主 Agent | 44 条进化线顺序、核对日期、来源 |
| `data/identity/roles.json` | 引擎 Agent | `role_profiles`（五定位 AI 基线）、`stances`（姿态 → `move_style`）、`limits`（原语上限） |
| `data/identity/<family>.json` | 该进化线所在批次的内容 Agent | 见下 |
| `scripts/battle/identity_data.gd` | 主 Agent（只读加载器） | 静态缓存。`form_at(family, stage)` / `form_entry` / `identity_of` / `stance` / `role_profile` |

`role` 由主 Agent 按提案定好，内容 Agent **不得改动**。`role_source` 的取值为 `unite`、`unite_extended` 或 `project`。`stance` 可以由内容 Agent 在 `roles.json` 已有的姿态中调整。

### 1.1 进化线文件

```json
{
  "family_id": "pikachu", "role": "attacker", "batch": "a",
  "forms": {
    "pikachu": {
      "stage": 1, "role_source": "unite", "source_url": "...", "source_note": "...",
      "stance": "mobile_poke",
      "identity_key": "electric_strafe_pressure",
      "preferred_range": 150,
      "action_interval_multiplier": 0.78,
      "move_speed_multiplier": 1.12,
      "stat_mult": {"hp": 1.0, "attack": 1.0, "defense": 1.0, "speed": 1.0},
      "ai_profile": {"aggression": 0.55, "flank_bias": 0.2, "strafe_bias": 0.8, "retreat_hp_ratio": 0.32, "chase_seconds": 1.4},
      "moves": ["canon_thunder_shock", "canon_quick_attack"],
      "signature": "canon_thunderbolt", "partner_skill": "canon_spark",
      "move_tuning": {"canon_thunder_shock": {"power": 6, "cooldown": 0.9, "windup": 0.25}},
      "vfx": "identity_pikachu", "sfx": "identity_pikachu",
      "audit": {"design": true, "implemented": true, "auto_verified": "tests/creatures/test_identity_a.gd", "phone_verified": false}
    }
  },
  "identities": {"electric_strafe_pressure": {"counters": {}, "rules": []}},
  "vfx_profiles": {"identity_pikachu": {"...": "与 data/vfx_profiles.json profiles 同结构"}},
  "sfx_sounds": {"identity_pikachu": {"path": "res://assets/audio/identity/pikachu.ogg", "volume_db": -8.0, "pitch_jitter": 0.04, "min_interval": 0.12, "max_concurrent": 2, "priority": 1}}
}
```

- `moves`、`signature`、`partner_skill` 都是可选项，用来覆盖本阶段的配招。必须是已经存在的招式 id。若为 canon 招式，该形态必须出现在 `learners` 中，或者能通过 pre-evolution 沿用（校验器会查）。两小技能中至少一招 `power > 0`，并且不能同时带两招 melee 或两招 projectile。
- `move_tuning` 为本形态派生招式变体，id 是 `<move_id>@<form_id>`：在基础招式上覆盖给出的字段，并加 `"base_id"`。显示名、图标和 vfx 回退一律按 `base_id` 处理，Loc 与视图在 `@` 处截断。`move_cooldowns` 的键使用派生 id。可覆盖的字段：`power`、`windup`、`cooldown`、`range`、`projectile_speed`、`spread_deg`、`count`、`radius`、`width`、`status`、`duration`、`status_chance`、`heal_pct`、`shield_reduction`、`dash_speed`、`vfx_profile`、`sfx`、`action_start_interval`。每处改动都要在 `notes` 里写明理由。
- `stat_mult` 每项必须在 [0.7, 1.4] 之内。它在关卡与席位加成之前作用于阶段倍率。
- `action_interval_multiplier` 必须在 [0.6, 1.5] 之内，乘到 `combat.action_start_interval` 或招式的 `action_start_interval` 上。`move_speed_multiplier` 必须在 [0.75, 1.3] 之内，乘到 `speed` 上。
- `ai_profile` 字段：`aggression`、`flank_bias`、`strafe_bias`、`retreat_hp_ratio`、`chase_seconds`、`guard_bias`、`kite_bias`、`commit_seconds`、`react_min`、`react_max`、`misread_chance`。缺省依次取 `role_profiles[role]` → `stances[stance]` → 形态值（后者覆盖前者）。不同定位**不能**只改标签而共用同一套参数，校验器会比较 role_profiles。

### 1.2 合并顺序（battle_config.load_default）

canon → roster → battle_config → **identity**。identity 只覆盖它写出的字段。四只手工配置的进化线（pikachu / squirtle / charmander / bulbasaur）同样可以被 identity 覆盖。identity 文件缺失时回退到旧数据，并把原因记入 `merge_issues`；战斗仍能启动。

## 2. 战斗单位字段

| 字段 | 说明 |
| --- | --- |
| `role` | **改义**：五定位，由进化线固定 |
| `stance` | 当前形态的姿态 |
| `move_style` | `ranged` / `melee` / `tank` / `support`，由 `stances[stance].move_style` 决定；共享移动层只读它。原来的 `roles` 配置段改名为 `move_styles` |
| `identity_key`、`ai_profile` | 当前形态的值 |
| `identity_state` | `{counters: {id: {n, t}}, icd: {key: 秒}, temp: {...}}`，可序列化 |

`unit_ai` / `tactics_ai` 中原先的 `u.role == "melee"` 一类判断全部改为 `u.move_style`。进化时重新读取形态字段，`counters` 按定义决定保留还是清零，已损失的绝对 HP 不变（现有规则）。

## 3. 个性引擎（`scripts/battle/identity_rules.gd`）

### 3.1 规则

```json
{"id": "static_chain",
 "trigger": {"on": "hit", "moves": ["basic"], "require": {"target_status": "paralysis"}},
 "chance": 1.0, "icd": 1.2, "icd_scope": "target",
 "effects": [{"do": "chain", "count": 1, "radius": 140, "power": 5}],
 "decision": "chain_arc", "vfx": "identity_pikachu", "sfx": "identity_pikachu"}
```

**触发 `trigger.on`**

| 值 | 时机 |
| --- | --- |
| `hit` | 本单位招式对敌造成伤害后 |
| `cast` | 招式结算时 |
| `damaged` | 受到伤害后 |
| `dash_end` | 突进结束；`require.dash_hit` 区分是否命中 |
| `status_applied` | 本单位给敌人施加了状态 |
| `ally_low` | 每 0.5 秒检查同队在场单位 HP 低于 `require.ally_hp_below` |
| `periodic` | 每 `interval` 秒 |
| `moved` | 累计移动距离达到 `distance` |
| `enter` / `evolve` / `kill` | 入场 / 进化 / 击倒 |
| `signature_hit` | 绝招命中 |
| `enemy_windup` | 敌方在 `radius` 内开始前摇，且招式 power ≥ `min_power` |

**`trigger.moves` 过滤**：`basic`（两小技能）、`signature`、`partner`、`any`，或具体 move id（可以是 base_id）。

**`require` 条件**（可组合）：`target_status`、`target_status_stacks {status, min}`、`self_status`、`counter {id, min}`、`target_hp_below`、`self_hp_below`、`self_hp_above`、`distance_min`、`distance_max`、`dash_hit`、`target_is_active`、`ally_present`、`alone`、`stance_temp`。

**效果 `effects[].do`**

| 值 | 说明 |
| --- | --- |
| `bonus_damage` | `{power, type?, to: target / area, radius?}` |
| `chain` | `{count, radius, power, falloff}`：跳到附近其他敌方单位或木桶，不回到原目标 |
| `apply_status` | `{status, duration?, to: target / self / ally / area_enemy / area_ally, radius?}` |
| `knockback` | `{distance, duration}`：沿施放者 → 目标方向推开，受墙夹限 |
| `self_dash` | `{dir: toward / away / strafe / behind_target, distance, duration}` |
| `blink` | `{to: flank / away / line_of_fire, distance}`：瞬移，起点和终点都发事件 |
| `zone` | `{id, radius, duration, at: target / self / trail, interval, affects: enemy / ally, power?, dot_pct?, status?, status_duration?, heal_pct?}`：持续区域，非碰撞体 |
| `shield` | `{to: self / ally / active_ally, duration, reduction}`：复用 `apply_shield`；作用于他人时，伙伴乘 `support_mult` |
| `heal` | `{to, pct}`：复用 `heal_unit` |
| `counter_add` / `counter_set` / `counter_consume` | `{id, n}`；`counter_consume` 加上 `{per_stack_power}` 时，按消耗层数结算一次 `bonus_damage` |
| `buff` | `{status, duration}`：只能是 statuses 中已定义的状态；引擎新增 `haste`（`action_interval_mult`）、`fortify`、`untargetable` 等由引擎 Agent 定义 |
| `cooldown` | `{moves: basic / <id>, reduce?: 秒, reset?: true}`：**不能**作用于绝招 |
| `temp_stance` | `{id, duration}`：临时姿态，写入 `identity_state.temp`；例如缩壳、潜地。`untargetable` 最长 1.2 秒，并受免疫窗口约束 |
| `redirect` | `{fraction, duration, radius}`：护卫期间队友所受伤害按比例转给自己 |
| `reflect` | `{fraction}`：只在 `damaged` 规则里使用 |
| `grab` | `{duration}`：短眩晕（复用 stun 的控制免疫），并把目标拉到身前 |

`counters` 定义：`{id: {max, decay_seconds, keep_on_evolve, keep_on_swap}}`。

### 3.2 引擎不变量（自动测试强制）

1. 只用 `sim.rng`，按 tick 推进，不读帧率或墙钟。
2. 识别出的个性伤害走伪招式 `identity:<family>:<rule>`（kind `identity`，`power` 与 `type` 来自规则）。它经过 `compute_damage` 与 `rules.on_damage`，按实际伤害 / 目标最大 HP 推进抽牌。伪招式伤害**不**再触发 `hit` 类规则，防止递归；不加绝招进度；不乘 `basic_attack_damage_mult`。
3. `hit`、`status_applied`、`damaged` 规则的 `icd ≥ limits.min_hit_icd`（默认 0.5 秒）。`power ≤ 0` 的命中不推进抽牌（现有规则）。状态与控制仍走 `apply_status`，免疫窗口照常生效。
4. 伙伴：规则照常生效，伤害乘伙伴倍率。治疗 / 护盾 / 转伤乘 `support_mult`，单次收益上限为 `limits.partner_support_cap`。
5. 不生成碰撞障碍，不改 `terrain`（地形只由 field 招式改变）。
6. 每次规则生效发 `identity_proc` 事件：`{unit_id, side, family, form, identity_key, rule_id, effects: [do...], target_id, position, to?, vfx, sfx, decision?}`。区域另发 `zone_spawned` / `zone_expired`，`knockback`、`blink` 也各自发事件。
7. 快照：每个单位写出 `role`、`stance`、`move_style`、`identity_state`；顶层写出 `zones`（id、owner、side、position、radius、time_left、affects、vfx）。`load_snapshot` 完整恢复，断线重连后定位、姿态、计数和区域一致。服务端协议号 +1（5 → 6）。

## 4. AI 战术包（`scripts/battle/role_tactics.gd`）

建在共享寻路、避让、弹道闪避和绝招逃离之上，由 `unit_ai._think` 在选位与出手前调用，返回意图（目标点覆盖、是否出手、是否撤离）。每次**进入**一种模式发一次 `ai_decision {unit_id, side, decision, target_id}`，不要每 tick 发。

| 定位 | 必须的决策事件 | 行为 |
| --- | --- | --- |
| Attacker | `line_of_fire`、`kite_step` | 保持有效射程；选位避开其他敌方身体的遮挡；被贴近时有限撤步（冷却 + 次数预算） |
| Speedster | `wait_window`、`flank_commit`、`disengage` | 在威胁距离边缘侧翼游走；敌方高威力招式进 CD 或正在前摇时（按反应延迟 + `misread_chance` 读取）切入，切入持续 `commit_seconds`，之后脱离 |
| All-Rounder | `trade_commit`、`tactical_retreat` | 按双方 HP 比、自身 CD 就绪情况与 `retreat_hp_ratio` 决定继续换血还是撤离 |
| Defender | `guard_intercept`、`hold_line` | 站在威胁与队友 / 伙伴之间；敌人切向队友时拦截；1v1 时稳步压近，不撤退 |
| Supporter | `support_assist`、`self_sustain` | 先评估治疗 / 增益 / 减益收益；独自在场时进入自保循环：拉开距离，用伤害技与自疗 |

个性规则可以另外带 `decision`（例如 `charge_release`、`burrow_emerge`），在 `identity_proc` 中携带。每个定位在种子对战日志里都必须出现自己的决策事件。

## 5. 表现层

1. 定位徽章五种，颜色与形状都不同（色弱也能区分），出现在：单位血条、队伍选择、图鉴列表与详情、HUD 换人 / 伙伴牌、蛋孵化结果。图鉴可按五定位筛选。
2. 图鉴详情只显示定位徽章与定位名；不显示定位说明、来源（官方 / 项目）、姿态和设计卡（打法、强项、弱点、反制、进化质变）。这些文案仍保留在内容表里供测试与后续使用。
3. `identity_proc` 按 `vfx` 查找 profile，先查进化线文件的 `vfx_profiles`，再查全局。查不到时按效果类型回退：chain 用 bolt，knockback 用 streak，zone 画圆，shield 用 dome，counter 画层数标记，dash 和 blink 用速度线，charge 用 converge。区域按快照绘制，危险区优先于装饰。
4. 音效：`identity_proc.sfx` 先查进化线文件的 `sfx_sounds`，再查全局 sounds，缺失时静音。音频文件取自 `asset_library/packs/` 内已收集的 Kenney CC0 包，复制到 `assets/audio/identity/`，并在 `assets/audio/README.md` 记录来源。**禁止从网络下载。**
5. 手机竖屏 375×667 下技能预警和定位徽章清晰可辨，按钮不被特效遮挡。

## 6. 文案键（i18n）

| 键 | 所在表 | 所有者 |
| --- | --- | --- |
| `role.<role>`、`role.<role>.desc`、`role_source.<src>`、`stance.<stance>` | `content.json` | UI Agent |
| `identity.<form>.playstyle`、`.strength`、`.weakness`、`.counter`、`.ai_loop`、`.moves`、`.ultimate`、`.partner`；`.evolve`（第一阶段以外的形态） | `data/i18n/identity_<batch>.json`（area 名 `identity_a` … `identity_d`） | 各批次内容 Agent |
| `identity.<family>.<identity_key>.name` | 同上 | 同上 |

中英文都必须写，键集合两种语言一致（test_i18n_tables 会查）。

## 7. 批次分工

| 批次 | 进化线 |
| --- | --- |
| a | pikachu、squirtle（引擎 Agent 做参考实现）、charmander、bulbasaur、caterpie、weedle、pidgey、rattata、spearow、ekans、sandshrew |
| b | nidoran-f、nidoran-m、clefairy、vulpix、jigglypuff、zubat、oddish、paras、venonat、diglett、meowth |
| c | psyduck、mankey、growlithe、poliwag、abra、machop、bellsprout、tentacool、geodude、ponyta、slowpoke |
| d | magnemite、farfetchd、doduo、seel、grimer、shellder、gastly、onix、drowzee、krabby、voltorb |
| e1 | exeggcute、cubone、hitmonlee、hitmonchan、lickitung、koffing、rhyhorn、chansey、tangela |
| e2 | kangaskhan、horsea、goldeen、staryu、mr-mime、scyther、jynx、electabuzz、magmar |
| e3 | pinsir、tauros、magikarp、lapras、ditto、eevee、jolteon、flareon、porygon |
| e4 | omanyte、kabuto、aerodactyl、snorlax、articuno、zapdos、moltres、dratini、mewtwo、mew |

内容 Agent 交付：

- 本批的 `data/identity/<family>.json`。
- `data/i18n/identity_<batch>.json`。
- `assets/audio/identity/*.ogg`。
- `tests/test_identity_<batch>.gd`：每条线都要有脚本化场景，证明招牌规则触发、反制条件生效，种子对战中出现对应决策事件。

不得改动引擎、UI 和其他批次的文件。

## 8. 校验器（`tests/creatures/test_identity_data.gd`，引擎 Agent 写）

- 44 条线、100 个形态全部有 `identity_key`，且指向的个性至少含一条规则。
- 每条线至少一条规则的签名唯一。签名 = `trigger.on` + 排序后的 `require` 键 + 排序后的 `effects.do`。
- 引用的状态、招式、vfx、sfx 都存在；数值都在限幅内；两小技能规则满足。
- `role` 与 index 一致；`role_source` 合法；`unite` / `unite_extended` 必须带 `source_url`。
- `audit.implemented = true` 的形态不能是占位：必须有规则，并且 `auto_verified` 指向存在的测试文件。`phone_verified` 只能由人工改为 true。

## 9. 平衡与回归（平衡阶段）

每对组合 200 个种子，验收线：

| 指标 | 门槛 |
| --- | --- |
| 1v1 全体超时率 | < 5% |
| Supporter / Defender 镜像局超时率 | < 15% |
| 各定位对全体胜率 | 40%–60% |
| 高频形态每分钟抽牌 | ≤ 1.3 × 中位数 |
| 2v2 伙伴的治疗 / 护盾 / 转伤 | 不超过上限 |

断线重连快照往返一致。8 分钟上限照旧。

审计表 `docs/unite_combat_audit.md` 由 `tools/identity_audit.py` 从数据生成，列为：设计 → 实现 → 自动验证 → 手机实机验证。

## 10. 引擎实现说明

本节由引擎 Agent 编写，是第 1.2、2、3、4、8 节的**实际语义**。内容 Agent 只改数据；需要新原语时回报主 Agent。参考实现：`data/identity/pikachu.json`、`data/identity/squirtle.json`，测试 `tests/creatures/test_identity_core.gd`（原语）、`tests/creatures/test_identity_a_ref.gd`（参考线）、`tests/creatures/test_identity_data.gd`（校验器）。

### 10.1 文件与 API

| 文件 | 内容 |
| --- | --- |
| `scripts/battle/identity_rules.gd` | 规则引擎（`sim.identity`）：触发入口、条件、效果、区域 `sim.zones`、快照辅助 |
| `scripts/battle/role_tactics.gd` | 五定位战术包（`unit_ai.roles`），发 `ai_decision` |
| `scripts/battle/battle_config.gd` | `apply_identity(base, bundle, notes)` 合并个性层；`move_style(id)`（原 `role(id)`，后者保留为别名）、`identity_section()`、`identity_limit(key, default)`、`identity_def(family, key)`、`base_move_id(id)`、`identity_move_id(family, rule)`；`merge_issues`（问题）与 `identity_notes`（骨架形态的回退提示，不算问题） |
| `scripts/battle/identity_data.gd` | 新增 `override_for_tests(families, roles_override)`（测试注入，`reload()` 恢复）与 `bundle()` |
| `data/identity/roles.json` | `role_profiles`、`stances`（`move_style` + 可选 `ai_profile`）、`temp_stances`、`limits` |

合并（`load_default`）：canon → roster → battle_config → identity。`battle_config.json` 的 `roles` 段已改名 `move_styles`。

### 10.2 合并写入的字段（阶段条目 `creatures.<family>.evolution.stages[n]`）

| 字段 | 来源 / 语义 |
| --- | --- |
| `creature.unite_role`、`creature.family_id` | 进化线 `role`（五定位，固定） |
| `form_id`、`role_source`、`stance`、`identity_key` | 形态同名字段；未知姿态 / 个性 id 记 issue 并忽略 |
| `move_style` | `stances[stance].move_style`。若为 `ranged` / `support`，但两小技能里没有 power > 0 的 `projectile` / `volley`，回退旧职业（阶段 `role` → `creature.role`）：implemented 形态记 issue，骨架形态记 `identity_notes` |
| `ai_profile` | `role_profiles[role]` → `stances[stance].ai_profile` → 形态 `ai_profile`，后者覆盖前者 |
| `preferred_range` | 形态值 |
| `action_interval_mult` / `move_speed_mult` | `action_interval_multiplier` / `move_speed_multiplier`，越界时夹到 [0.6, 1.5] / [0.75, 1.3] 并记 issue |
| `hp_mult` / `attack_mult` / `defense_mult` / `speed_mult` | 原阶段倍率 × `stat_mult`（每项夹到 [0.7, 1.4]）；原始 `stat_mult` 另存 `identity_stat_mult`。席位加成仍在其后相乘 |
| `move_overrides`、`moves`（阶段 1）、`signature`、`partner_skill` | 形态 `moves`（两个已存在的招式 id）、`signature`（kind 必须为 signature）、`partner_skill`（不能是 signature）。阶段 1 同时写回 creature 顶层字段 |
| `identity_vfx` / `identity_sfx` | 形态 `vfx` / `sfx`，作为 `identity_proc.vfx` / `.sfx` 的缺省 |

`move_tuning` 生成派生招式 `<move_id>@<form_id>`：复制基础招式，覆盖可调字段（见 1.1 列表），`notes` 存为 `tuning_notes`，加 `base_id`。只能调本形态实际使用的招式（两小技能、绝招或伙伴技能），否则记 issue。派生的绝招 / 伙伴技能不会被后续阶段继承：后续阶段没有显式覆盖时写回原招式 id。

伪招式：每条规则注册 `identity:<family>:<rule_id>`（kind `identity`；`power` / `type` 取第一个伤害效果，缺省 0 与进化线属性；另带 `family`、`identity_key`、`rule_id`、`vfx_profile`、`sfx`）。同一进化线不同形态可以复用规则 id，复用者共享一个伪招式（结算时 power / type 仍取各自效果的值）。

`config.identity` 段：`{limits, role_profiles, stances, temp_stances, families: {fid: {role, identities, vfx_profiles, sfx_sounds, forms: {form_id: stage}}}}`。

### 10.3 战斗单位

`role`（五定位；无个性数据时按旧职业映射：ranged → attacker、melee → all_rounder、tank → defender、support → supporter）、`move_style`、`stance`、`form_id`、`identity_key`、`ai_profile`、`action_interval_mult`、`move_speed_mult`（已乘进 `speed`）、`identity_vfx`、`identity_sfx`、`identity_state`。`apply_stage` 每次进化重算这些字段（定位不变）。

`identity_state`（全部可 JSON 序列化）：

| 键 | 语义 |
| --- | --- |
| `counters` | `{id: {n, t}}`：n 层数；t 距衰减的剩余秒（0 = 不衰减） |
| `icd` | `{key: 剩余秒}`；key = `rule_id`（`icd_scope: self`，缺省）或 `rule_id|目标单位 id`（`icd_scope: target`） |
| `temp` | 临时姿态 `{id, t, immobile?, no_attack?, untargetable?, damage_taken_mult?, front_arc_deg?}`；空 = 无 |
| `timers` | `{rule_id: 累计秒}`（periodic）、`@ally_low`、`@strafe_sign`（内部） |
| `moved` | `{rule_id: 累计像素}`（moved） |
| `motion` | 强制位移 `{vx, vy, t, kind}`（击退 / 自身突进） |
| `redirect` | 护卫转伤 `{fraction, t, radius}` |

出手节拍：`action_cooldown = (招式 action_start_interval 或 combat.action_start_interval) × sim.action_interval_multiplier(u)`，后者 = `u.action_interval_mult` × 状态的 `action_interval_mult`（`haste` 为 0.7）。受伤倍率：`sim.damage_taken_mult(target, attacker)` = 状态 `damage_taken_mult` × 临时姿态 `damage_taken_mult`。

新增状态（battle_config statuses）：`haste`（`action_interval_mult` 0.7）、`fortify`（`damage_taken_mult` 0.75）、`exposed`（`damage_taken_mult` 1.15）、`untargetable`（`untargetable: true`，任何来源的时长都夹到 `limits.untargetable_max`；`immune_tag` untargetable，结束后 3 秒内不能再次进入）。`BattleUnit.is_targetable()` 对 untargetable 状态返回 false：投射物穿过、绝招不命中、AI 不选为目标。

### 10.4 规则

```json
{"id": "strafe_shot", "trigger": {"on": "hit", "moves": ["canon_thunder_shock"], "require": {...}},
 "chance": 1.0, "icd": 1.6, "icd_scope": "self", "effects": [...], "decision": "strafe", "vfx": "identity_pikachu", "sfx": "identity_pikachu"}
```

- 同一个触发时机下，规则按数组顺序依次判断，每条各自计 ICD；前一条规则改变的状态（例如计数加一）对后一条可见。
- 判定顺序：`moves` 过滤 → `statuses` 过滤 → `require` → ICD → `chance`（只有 0 < chance < 1 时才用 `sim.rng` 掷一次）→ 记 ICD → 执行效果 → 发 `identity_proc`。chance 失败不记 ICD。
- `hit`、`status_applied`、`damaged` 的实际 ICD = max(`icd`, `limits.min_hit_icd`)。
- **无递归**：效果执行期间（包括区域脉冲）不会触发任何规则；伪招式伤害、规则施加的状态都不再触发 hit / damaged / kill / status_applied。

**触发时机（`trigger.on`）与上下文（ctx.target 是条件与效果里的“目标”）**

| on | 调用点 | ctx.target | 其他 |
| --- | --- | --- | --- |
| `hit` | `apply_hit` 造成 > 0 伤害后（招式；不含伪招式与持续伤害） | 受击者 | move_id、amount |
| `damaged` | 同一次命中，受击者一方 | 攻击者 | move_id、amount（`reflect` 用它） |
| `kill` | 同一次命中把目标打到 0 HP | 被击倒者 | |
| `cast` | `resolve_attack` 开始（所有 kind）、突进开始、绝招结算开始 | 当前敌方目标（可空） | move_id |
| `dash_end` | 突进结束（命中或落空） | 突进目标 | `dash_hit` = 造成了伤害 |
| `status_applied` | `apply_status` 成功（新施加、刷新或加层），且施加者与对象是敌对关系 | 状态对象 | `trigger.statuses` 可选过滤；status、move_id |
| `ally_low` | 每 `limits.ally_low_interval`（0.5 秒）检查一次；同队其他在场单位中 HP 比例最低者低于 `require.ally_hp_below`（缺省 0.5） | 离该队友最近的敌人 | ctx.ally = 该队友 |
| `periodic` | 每 `trigger.interval` 秒（≥ `periodic_interval_min`）；入场保护期间不计时 | 无 | |
| `moved` | 累计移动 ≥ `trigger.distance`（≥ `moved_distance_min`）后触发并清零。只计单位 AI 的移动；单 tick 位移 ≥ 60 像素（瞬移、入场）与强制位移不计 | 无 | |
| `enter` | 入场保护结束（主战与伙伴） | 无 | |
| `evolve` | `evolve_unit` 更新形态之后（用新形态的规则） | 无 | |
| `signature_hit` | 绝招对某个目标造成 > 0 伤害后（每个目标一次） | 该目标 | move_id |
| `enemy_windup` | 敌方开始前摇（普通招式、辅助技、伙伴技、绝招预警），两者中心距 ≤ `trigger.radius`（缺省 200）+ 双方半径，且该招式 power ≥ `trigger.min_power` | 前摇的敌人 | `moves` 过滤按**敌方**单位解释 |

没有 ctx.target 时，效果目标依次取：本单位当前敌方目标 → 最近的可攻击敌人。

**`trigger.moves`**：缺省或 null 等于 `any`。可以写字符串或数组，元素为 `basic`（本单位的两小技能）、`signature`、`partner`、`any`，或者具体招式 id；具体 id 同时匹配派生招式的 `base_id`。

**`require`**（全部满足才触发；未知键视为不满足，校验器会报错；距离一律是两单位**边缘**距离）：`target_status`、`target_status_not`、`target_status_stacks {status, min}`、`self_status`、`self_status_not`、`counter {id, min}`、`counter_below {id, max}`（n < max）、`target_hp_below`、`target_hp_above`、`self_hp_below`、`self_hp_above`（HP 比例严格小于 / 大于）、`distance_min`、`distance_max`、`dash_hit`、`target_is_active`（目标是其席位主战）、`ally_present` / `alone`（是否有同队其他在场单位）、`stance_temp`（当前临时姿态 id，"" = 无）、`ally_hp_below`（ally_low）、`self_is_partner`。

### 10.5 效果（`effects[].do`）

所有数值都按 `limits` 夹取，校验器会对 implemented 形态的越界值报错。

| do | 字段与语义 |
| --- | --- |
| `bonus_damage` | `{power, type?, to: target / area, at?: target / self, radius?}`。走伪招式与 `compute_damage`，`type` 覆盖属性。power ≤ `bonus_power_max` |
| `chain` | `{count, radius, power, falloff}`：从目标出发，每跳找离上一跳最近、未被跳过的敌方单位或已落地木桶（边缘距离 ≤ radius），第 i 跳的威力为 power × falloff^i；不回到原目标。木桶按 `barrels.defense` 结算。`identity_proc.hops = [{id, position}]` |
| `apply_status` | `{status, duration?, to: target / self / ally / active_ally / lowest_ally / area_enemy / area_ally, radius?}`；仍走 `apply_status`（保护、免疫窗口、控制互斥照常） |
| `knockback` | `{distance, duration}`：沿施放者 → 目标方向推开，`duration` 秒内匀速完成（≤ `motion_duration_max`，0 = 瞬间），每 tick 夹在边界内。施放绝招中的单位不受击退；被推者正在突进时取消突进。位移期间单位 AI 不转向、不移动，普通前摇照常计时 |
| `self_dash` | `{dir: toward / away / strafe / behind_target, distance, duration}`：自身强制位移。toward 在接触处停下；strafe 垂直于目标方向，选落点离墙更远的一侧（相同时左右交替）。处于睡眠 / 眩晕 / 麻痹短停、有效速度为 0 或正在施放绝招时不生效 |
| `blink` | `{to: flank / away / line_of_fire / behind_target, distance}`：瞬移（≤ `blink_max`），限制条件同 self_dash。flank = 目标侧面 distance 处；line_of_fire = 以自身为圆心的 12 个候选点中，没有其他敌方身体遮挡、且边缘距离最接近 `preferred_range` 的点。发 `blink {unit_id, side, from, to, mode}` |
| `zone` | `{id, radius, duration, at: target / self / trail, interval, affects: enemy / ally, power?, type?, dot_pct?, status?, status_duration?, heal_pct?}`。target = 落在目标位置；self = 跟随本单位；trail = 落在本单位当前位置不动。第一次脉冲在下一个 tick，之后每 interval 秒一次。enemy 区域对半径内（加对方半径）可攻击的敌人结算 power 伤害、dot_pct × 最大 HP 的固定伤害与 status；ally 区域对同队在场单位结算 heal_pct 与 status。每个单位最多 `max_zones_per_unit` 个区域，新区域替换最旧的（`zone_expired reason replaced`）；单位离场或倒地时它的区域结束（`owner_left`）。区域不是碰撞体，不改地形 |
| `shield` | `{to: self / ally / active_ally / lowest_ally, duration, reduction}`：调用 `apply_shield`（不叠加，只刷新）。伙伴给别人加盾时 × `support_mult`，且不超过 `partner_shield_cap` |
| `heal` | `{to, pct}`：调用 `heal_unit`，pct ≤ `heal_pct_max`。伙伴治疗别人时 × `support_mult`，单次 ≤ `partner_support_cap` × 对象最大 HP |
| `counter_add` / `counter_set` | `{id, n}`：加 / 设为 n，夹到 [0, max]，有变化时重设衰减计时；n = 0 时删除。`counters` 定义 `{max, decay_seconds, decay_step, keep_on_evolve, keep_on_swap}`：衰减到期时整段清零（`decay_step: true` 时只减一层并重新计时） |
| `counter_consume` | `{id, n?, per_stack_power?}`：消耗 n 层（缺省或 0 = 全部）；有 per_stack_power 时按消耗层数结算一次 bonus_damage（上限 `bonus_power_max`）。没有层数时什么也不做 |
| `buff` | `{status, duration}`：给自己施加 statuses 中已定义的状态 |
| `cooldown` | `{moves: basic / <id> / [..], reduce?, reset?}`：只作用于本单位两小技能的剩余 CD（reduce ≤ `cooldown_reduce_max`），绝招永不受影响 |
| `temp_stance` | `{id, duration, immobile?, no_attack?, untargetable?, damage_taken_mult?, front_arc_deg?}`：先取 `roles.json temp_stances[id]`，再用效果里的同名字段覆盖。duration ≤ `temp_stance_max`；damage_taken_mult ≥ `temp_damage_taken_min`；front_arc_deg > 0 时减伤只对正面 ±arc/2 内的攻击方生效（绕侧翼无效；immobile 期间朝向冻结）。immobile = AI 不移动、不逃预警；no_attack = 不发起任何新动作，并打断进行中的普通前摇（施放中的绝招不受影响）。untargetable 的姿态整段 ≤ `untargetable_max`，通过 untargetable 状态实现，在免疫窗口内被拒绝时整段不生效 |
| `redirect` | `{fraction, duration, radius}`：持续期间，radius（加双方半径）内的同队单位被**招式直接命中**时，fraction 的伤害改由本单位承担（伤害事件带 `redirected_from`）。伙伴护卫时 × `support_mult`，且单次 ≤ `partner_support_cap` × 被护者最大 HP。个性伤害与持续伤害不转 |
| `reflect` | `{fraction}`：只在 `damaged` 规则中有效；把 round(受到伤害 × fraction) 作为固定伤害还给攻击者（只受其护盾减免） |
| `grab` | `{duration}`：对目标施加 stun（≤ `grab_max`，同样受 stun 免疫窗口约束）；成功且目标不在施放绝招时，把它拉到身前贴身处，并发 `knockback kind=grab` |

**个性伤害**：`deal_damage` 走伪招式与 `compute_damage(attacker, target, move_id, from_partner, {power, type})`，计入相克、地形、护盾、受伤倍率、伙伴倍率、浮动与暴击；`deal_fixed`（反伤、区域 dot_pct）只受护盾减免。两者都发 `damage {…, move_id: identity:<family>:<rule>, identity: true}`，经 `rules.on_damage` 按实际伤害 / 目标最大 HP 推进抽牌（伙伴 × `draw_progress_mult`），不推进绝招，不乘 `basic_attack_damage_mult`，会唤醒睡眠。目标处于 protect 状态时发 `protect_blocked`，不扣血。

### 10.6 事件

| type | 字段 |
| --- | --- |
| `identity_proc` | `unit_id, side, family, form, identity_key, rule_id, trigger, effects: [do…], target_id, position（施放者）, vfx, sfx, move_id（伪招式）`，可选 `to`（落点：区域中心、突进 / 瞬移终点、范围中心）、`hops`（chain）、`decision`。**在该规则的效果事件之后发出**，所以同一 tick 内 damage / knockback / zone_spawned 排在它前面。规则匹配即发出，效果可能没有找到对象（例如 chain 附近没有其他目标，此时 hops 为空） |
| `zone_spawned` | `zone_id, def_id, unit_id（主人）, side, position, radius, duration, affects, vfx, follow` |
| `zone_expired` | `zone_id, def_id, unit_id, side, position, reason`（expired / replaced / owner_left） |
| `knockback` | `unit_id（被移动者）, side, source_id, from, to（预计终点，已夹边界）, distance, duration, kind`（knockback / self_dash / grab） |
| `blink` | `unit_id, side, from, to, mode` |
| `ai_decision` | `unit_id, side, decision, target_id, role` |

`evolved` 事件另带 `role, stance, move_style, form, identity_key`。

### 10.7 快照与协议

- `units.*` 新增：`stance`、`move_style`、`form`、`identity_key`、`identity_state`（`role` 已有，改义为五定位）、`shield_reduction`（实际减伤，旧快照按护盾牌）；`statuses.*.source_id`（施加者，重连后持续伤害仍归属施加者）。
- `projectiles[*]` 新增 `target_id`、`partner`（重连后伙伴倍率与指定目标一致）。
- 顶层新增 `zones`（内部字段全量：`id, def_id, owner, side, position, radius, time_left, interval, tick_left, affects, vfx, follow, power, type, dot_pct, status, status_duration, heal_pct, move_id, rule_id, partner`）与 `zones_next_id`。
- `load_snapshot` 完整恢复以上字段；`moved` 触发的位置基准重置为当前位置（内部量）。经 JSON 往返后，浮点数可能差最后一位。
- 房间协议 `protocol_version` 由 5 升到 6（`data/server_config.json`、`server_config.gd` 缺省值、`room.gd`）；`COOP_MIN_PROTOCOL` 仍为 5。

### 10.8 AI 战术包（`role_tactics.gd`）

`unit_ai._think` 的顺序：临时姿态（immobile 且 no_attack 时原地待机）→ 保护 → 逃离预警 → 自动绝招 → 伙伴技 → 辅助技 → 选目标 → 闪避 → **战术包** → 出手 → 走位。战术包返回 `{mode, goal?, hold_fire?, no_retreat?}`：goal 覆盖本 tick 的目标点（落在敌方预警内时忽略），hold_fire 本 tick 不发起普通攻击，no_retreat 关闭共享层的近身后撤。参数 = `role_profiles[role]` 与 `u.ai_profile` 合并；没有 `identity` 段时战术包不生效（旧行为）。随机只在模式切换和窗口识别时用 `sim.rng`。

| 定位 | 模式与条件 |
| --- | --- |
| attacker | `kite_step`：敌人边缘距离 < preferred_range × (0.2 + 0.35 × kite_bias) 时，沿远离方向撤 `kite_step_px`；有 `kite_cooldown` 冷却，`kite_window` 秒内最多 `kite_budget` 次；撤步期间不出手。`line_of_fire`：超出弹道射程（进入用 1.0 倍、退出用 0.85 倍，滞回），或射线被其他敌方身体挡住时，选位到 preferred_range 并绕开遮挡 |
| speedster | `wait_window`：在威胁距离（敌方伤害技最大射程 + 双方半径 + threat_margin / 2）的侧翼游走（偏转 30° + 60° × flank_bias，进入时随机选左右），近战型不出手。敌方正在前摇、施放绝招，或其最高威力小技能剩余 CD ≥ 0.8 秒时视为窗口：经 react_min..react_max 秒反应延迟、按 misread_chance 误判后切入；等待超过 `wait_patience` 秒强制切入。`flank_commit`：持续 commit_seconds（HP 低于 retreat_hp_ratio × 0.5 时提前结束）。`disengage`：撤到威胁距离 × 1.1，持续 disengage_seconds |
| all_rounder | `tactical_retreat`：HP 比例 < retreat_hp_ratio，比对手低 trade_margin 以上，且没有就绪的伤害技时，后撤 retreat_seconds；两次至少间隔 4 秒。其余时间为 `trade_commit`（不撤退） |
| defender | 有同队在场单位时 `guard_intercept`：离队友最近、在 intercept_radius 内或正瞄准队友的敌人视为威胁，经反应延迟后站到队友与威胁之间。没有队友时为 `hold_line`（稳步压近，不撤退） |
| supporter | 有队友时 `support_assist`：离队友过远（> 半径 + 2 × escort_px）时回到队友身后（相对威胁）；治疗 / 增益仍由共享层判断。独自在场时 `self_sustain`：敌人进入 preferred_range × 0.7 时拉开距离，伤害技与自疗照常 |

### 10.9 校验器（`tests/creatures/test_identity_data.gd`）

`STRICT := false`：结构性检查（定位固定、来源、姿态、数值限幅、引用存在、规则 / 效果字段、合并无问题）对所有形态生效；完整性检查（identity_key 与规则、`auto_verified` 指向的测试存在、vfx / sfx、两小技能规则、文案键）只对 `audit.implemented = true` 的形态生效；骨架形态只计数。规则签名唯一性只在有已实现形态的进化线之间比较。`STRICT := true` 时 100 个形态都必须实现。

### 10.10 与合同正文的差异

1. `stat_mult` 直接乘进阶段倍率（`hp_mult` 等），所以 `tactics_ai.evolve_hp_gain` 等按阶段倍率计算的旧代码不需要改。
2. `move_style` 的配招兼容回退（10.2），否则骨架形态会变成“support 型站桩不出手”。
3. 额外的条件键（`target_status_not`、`self_status_not`、`counter_below`、`target_hp_above`、`ally_hp_below`、`self_is_partner`）、`trigger.statuses` 过滤、效果目标 `lowest_ally`、bonus_damage 的 `at`、计数的 `decay_step`：都是通用原语的补充，没有改变原有语义。
4. 自身位移（self_dash / blink）不能绕过控制和定身；untargetable 临时姿态整段不超过 1.2 秒。
5. 同一进化线不同形态可以复用规则 id（共享伪招式）。
6. `identity_proc` 在效果之后发出，并多带 `trigger`、`move_id`、`hops`。
