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
      "audit": {"design": true, "implemented": true, "auto_verified": "tests/test_identity_a.gd", "phone_verified": false}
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
2. 图鉴详情显示：定位与来源（官方 / 官方起点·项目延伸 / 项目）、姿态，以及设计卡（打法、强项、弱点、反制、进化质变）。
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

内容 Agent 交付：

- 本批的 `data/identity/<family>.json`。
- `data/i18n/identity_<batch>.json`。
- `assets/audio/identity/*.ogg`。
- `tests/test_identity_<batch>.gd`：每条线都要有脚本化场景，证明招牌规则触发、反制条件生效，种子对战中出现对应决策事件。

不得改动引擎、UI 和其他批次的文件。

## 8. 校验器（`tests/test_identity_data.gd`，引擎 Agent 写）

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
