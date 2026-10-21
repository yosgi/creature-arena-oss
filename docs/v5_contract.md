# 接口约定 v5：常驻换人、进化 HP、伙伴削弱、原作招式与状态、体型、图鉴、触摸列表、合作剧情、孵蛋

**2026-10-21 新产品规则**：[随机 AI 挑战与孵蛋交接](egg_hatching_progression.md) 已取消顺序关卡、每日挑战、首通奖励与合作关卡资格。本文第 4 节及相关 `stage_id`／`daily`／奖励源字段只描述当前 v5 实现，不能用于下一版设计；战斗、触摸、图鉴与双人合作的通用约定仍有效。

**战斗节奏后续要求**：现有普通攻击冷却与独立技能轮换过快；共享出手节拍、招式演出和网络一致性以 [战斗节奏交接](battle_pacing_handoff.md) 为目标。当前代码尚未实施。

更新：2026-10-21。实现 [下一轮战斗与手机体验交接](next_combat_mobile_handoff.md) 与 [孵蛋系统交接](egg_hatching_progression.md) 前固定的接口。与旧约定（[battle_contract.md](battle_contract.md) v3 节、[progression_2v2_contract.md](progression_2v2_contract.md)、[net_protocol.md](net_protocol.md)）冲突时以本文为准；产品规则以两份交接文档为准。总体约束不变：不用 `class_name`；核心不依赖 Node；数值在 `data/*.json`；玩家可见文字走 `Loc.t`；存储 / 日志时间一律 UTC（带 Z），展示层才换算本地时间。

## 1. 战斗核心规则变化

### 1.1 常驻换人牌
- 每席位开局即有且只有一张 swap 实例，`card_id = "<side>_swap"`（固定，跨快照 / 重连不变），在 `get_hand(side)` 中**总是第一个**元素。打出成功扣 `cards.swap.cost` 球，实例**不移除**。swap 不在抽牌池（`cards.swap.weight` 废弃）、不被回收、不计入随机手牌上限。
- 随机普通牌上限 `resources.draw.hand_max = 3`（护盾 / 伙伴 / 进化），开局随机 `start_hand = 2`；绝招仍独立。`get_side_state(side).hand_count` 仍为实际持有实例总数（含 swap 与 signature）；新增 `random_hand_count`（不含 swap / signature）供 HUD 显示"手牌 x/3"。
- 不可用原因（`can_play_card`）沿用：`swap_in_progress`、`no_bench`、`invalid_target`（目标为伙伴）、`insufficient_pokeballs`、`owner_not_active`（席位出局）。新增 `swap_cooldown`：同席位两次手动换人最短间隔 `cards.swap.min_interval`（默认 3 秒，防止抖动，对玩家与 AI 都生效）。
- 战术 AI：常驻牌下只在"健康收益或克制收益"超过 `tactics_profiles.*.swap_gain_threshold` 时换人，并遵守 `swap_min_interval`。

### 1.2 进化 HP
`new_hp = clamp(new_max_hp - (old_max_hp - old_hp), 1, new_max_hp)`，只对存活的合法单位。`evolved` 事件与快照的 `hp/max_hp` 为新值；护盾、状态、绝招 CD 不重置。卡面说明 key `card.evolve.desc` 改为"进化增加最大 HP，已损 HP 保留"。

### 1.3 伙伴削弱（`cards.partner`，全部可配置）
`duration: 5.0`、`recall_cooldown: 18.0`、`attack_mult: 0.8`（伙伴普通攻击与伙伴技能伤害）、`support_mult: 0.8`（伙伴治疗 / 护盾有效量）、`draw_progress_mult: 0.5`（伙伴造成伤害带来的抽牌进度）、`field_max_duration`（伙伴技能触发的地形持续上限，默认 = duration）。费用 2、每队 1 只、每次最多一次伙伴技能不变。

### 1.4 暴击与命中
- `combat.crit`：`base_rate`（默认 0.0625）、`mult`（默认 1.5）、`max_stage`（暴击率增益层数上限，默认 3）、`stage_rates`（各层暴击率，如 [0.0625, 0.125, 0.5, 1.0]）。只对造成伤害的命中判定；随机数来自公开流 `sim.rng`（服务端权威、同种子可重放）。`damage` 事件新增 `critical: bool`。
- 非指向投射物只按碰撞判定命中，**不再有隐藏命中骰**；原作命中率映射为 `spread_deg` / `windup` / 弹速（写在招式数据中）。

### 1.5 状态框架（`statuses` 扩展）
每个状态定义：`stat`（`attack` / `defense` / `speed` / `crit_stage` / 无）、`mult` 或 `stage_delta`、`duration`、`max_stacks`、`refresh`（`refresh_duration` | `add_stack` | `ignore`）、`clear_on`（`swap` / `faint`）、`control`（`paralysis` | `sleep` | `stun` | 无）、`dot_pct`、`heal_pct`、`protect`（布尔，短时屏障：免疫伤害与新状态）、`immune_tag`（同类控制免疫时长）。控制类必须有有限时长并在结束后给 `immune_tag` 免疫窗口，禁止无限控制。快照 `units.*.statuses` 改为 `{status_id: {time_left, stacks, source}}`（`source` 为施加该状态的招式 id，可空；可选字段，旧客户端忽略）。`status_applied` 增加 `stacks`、`move_id`；新增 `status_stacks_changed`（同样带 `move_id`）。

### 1.6 招式库（原作招式）
- 新文件 `data/moves_canon.json`（内容方维护）：`{"schema_version": 1, "source_policy": "...", "moves": {move_id: {...}}, "learnsets": {family_id: {stage_n: {"moves": [两招小技能], "signature": id, "partner_skill": id, "source": {...}}}}}`。每个招式：`canon: {game: "scarlet-violet" | 最近主线版本, api_id, name_en, name_zh, type, category: "physical"|"special"|"status", summary_en, summary_zh, source_url}`（原作资料字段，仅展示 / 追溯）与本游戏字段 `kind`（`melee` | `projectile` | `volley` | `dash` | `signature` | `status` | `heal` | `field` | `protect`）、`power`、`range`、`windup`、`cooldown`、`projectile_speed`、`spread_deg`、`shape`、`radius` / `width`、`status`、`status_target`（`self` | `ally` | `enemy` | `area_enemy` | `area_ally`）、`vfx_profile`（见 3.2）、`sfx`。原作的物理 / 特殊分类**不参与伤害公式**。
- `battle_config.gd` 在 `load_default()` 中按 `moves_canon.json` → `roster_001_100.json` → `battle_config.json` 的顺序合并招式（后者覆盖前者同名招式只用于第一批四只手工配置）；learnsets 中的配招覆盖 roster 中同 family 同阶段的模板配招。
- 合法性：每个 learnset 条目必须给出 `source`（版本 + 学习方式：升级 / 招式机 / 蛋招式 / 教学），由内容校验测试检查"招式存在、双语 key 存在、vfx_profile 存在、sfx 存在"。

### 1.7 体型
阶段数据新增 `visual_scale`（画面）与 `radius_mult`（碰撞 / 受击半径），默认按同线阶段 1.00 / 1.10 / 1.20（二阶最终 1.12），可逐只覆盖。核心使用 `radius * radius_mult`：出生点、边界夹取、软避让、近战接触、投射物命中、木桶距离全部用新半径。快照 `units.*.visual_scale`、`units.*.radius`。

### 1.8 合作剧情（核心侧）
复用 2v2 `match`：真人席位 `a1`、`a2`（A 队），AI 席位 `b1`、`b2`（B 队）由调用方 `set_tactics(side, true, profile)` 启用。`match.seats[*].roster` 由服务端从客户端提交的队伍（校验后）与关卡 `coop_enemy_teams` 填入。胜负沿用队伍规则。

### 1.9 战斗核心实现补充（2026-10-21，与上文冲突时以本节为准）

- **配置**：`data/battle_config.json` `version` 升为 5（服务端 `config_version` 随之变化）。`config_version` 只随规则大版本变化；战斗内容指纹 `BattleConfig.fingerprint()`（合并 canon → roster → battle_config 后按键排序序列化的 SHA-256 前 16 位）随招式库 / 数值 / 进化线变化，`moves_canon.json` 缺失回退也会改变它。服务端在 `start` 消息、`/healthz` 与 `battle_started` 日志中给出 `config_hash`，客户端与本地指纹不同即记 `config_mismatch` 并警告（多为网页缓存了旧版本）。新段落：`combat`（`crit`、`stat_stage_step: {attack: 0.5, defense: 0.5, speed: 0.2}`、`stat_stage_max: 6`、`control_max_duration: 4.0`、`control_immune_seconds: 3.0`）、`body_scale.stage_defaults: {"1": [1.0], "2": [1.0, 1.12], "3": [1.0, 1.1, 1.2]}`、`canon_merge.override_handcrafted`（缺省 false）。`cards.swap` 删除 `weight`，新增 `min_interval: 3.0`、`persistent: true`；`resources.draw.hand_max = 3`、`start_hand = 2`。
- **1.1 常驻换人牌**：实例字段与其他牌相同（`{card_id: "<side>_swap", def_id: "swap", kind: "swap", arg: "", unit_id: "", move_id: ""}`），开局即在手牌首位，**不发 `card_drawn`**（也不占用 `<side>_c<n>` 计数）。`get_side_state` / 快照 `sides.*` 新增 `random_hand_count` 与 `swap_cooldown`（剩余秒，公开）。`rules.add_card(…, "swap")` 返回已有实例（去重），`load_snapshot` 对观察者手牌去重并保证首位、旧快照缺失时补建。`swap_cooldown` 只由手动出牌（玩家与战术 AI）触发，倒地自动换人不触发也不扣球；判定顺序在 `swap_in_progress`、`no_bench` 之后、`insufficient_pokeballs` 之前。后备全倒时牌不回收，原因 `no_bench`；席位出局为 `owner_not_active`。**新拒绝原因 `swap_cooldown` 需要 `reject.swap_cooldown` 文案**。
- **战术 AI 换人**：低血换人与克制换人要求 `swap_gain`（HP 比例差 + 0.25 × log2 克制比改善）≥ `swap_gain_threshold`；所有换人（含进化换人）距上次 ≥ `swap_min_interval`，且 2 × 间隔内不换回刚换下的单位。缺省 `default 0.2 / 6 s`、`aggressive 0.3 / 8 s`、`defensive 0.15 / 5 s`、`evolver 0.2 / 6 s`。
- **1.2 低血进化**：画像新增 `evolve_rescue`（缺省 true）。HP 比例 ≥ `evolve_min_hp` 照常进化；低于时只在"当前 HP ≤ 预计即将受到的伤害（`TacticsAI.incoming_threat`：射程附近敌人各一记最强招式取浮动上限 + 暴击期望、覆盖自己的绝招预警、飞向自己的投射物、2 秒持续伤害）< 当前 HP + 进化增量"时进化。`evolved` 事件另带 `visual_scale`、`radius`。
- **1.3 伙伴**：`damage` 事件新增 `by_partner: bool`；投射物记录发射时是否为伙伴（伙伴退场后命中仍按伙伴倍率）。伙伴打木桶同样 × `attack_mult`。治疗有效量 × `support_mult`（heal_pct），守护的护盾减伤比例 × `support_mult`。伙伴施加的持续效果在施加时记录 `by_partner`（伙伴退场后继续结算仍按伙伴倍率；刷新 / 叠层时与 `source` 一样以最后施加者为准，整组层数共用其倍率）：持续伤害 × `attack_mult`（damage 事件 `by_partner: true`，抽牌进度 × `draw_progress_mult`），持续治疗 × `support_mult`；快照 `units.*.statuses.<id>` 在伙伴施加时多一个 `by_partner: true`。
- **1.4 暴击**：随机数顺序为先浮动、再暴击（暴击率在 (0, 1) 才掷）。招式可选 `crit_stage`（高暴击招式）叠加到攻击方暴击阶段后夹到 `max_stage`；状态 `crit_immune: true` 免暴击。`power <= 0` 的命中、持续伤害（`critical: false`）、木桶伤害都不判暴击。招式可选 `status_chance`（缺省 1.0，< 1 时用公开流掷附加状态；这是附加效果几率，不是命中骰）。
- **1.5 状态**：`BattleUnit.statuses` 仍为 `status_id → 剩余秒`（视图兼容），层数在 `BattleUnit.status_stacks`、免疫窗口在 `BattleUnit.status_immune`；`BattleUnit.status_view()` 返回快照格式。快照 `units.*.statuses` = `{status_id: {time_left, stacks, source}}`（`source` 为施加该状态的招式 id，无则 `""`；`load_snapshot` 恢复并兼容旧的浮点格式），另有 `units.*.immunities`（`immune_tag → 剩余秒`）。`status_applied` 与 `status_stacks_changed` 带 `stacks`、`move_id`（不是招式施加时为 `""`）；`status_expired` 增加 `reason`（`expired` / `woke` / `replaced` / `swap` / `faint`）。阶段倍率：+n = 1 + step × n，−n = 1 / (1 + step × n)，全部状态阶段合计夹在 ±`stat_stage_max`。`refresh` 缺省 `refresh_duration`（刷新时长只延长不缩短，即取新旧较大值，层数不变，发 `status_applied`）；控制类状态已在身上时再次施加一律拒绝（不续时、不发事件），防止交替命中形成无限控制；`add_stack` 未满层时 +1 并刷新时长（发 `status_stacks_changed`），满层只刷新（发 `status_applied`）。`clear_on` 缺省 `["swap", "faint"]`（伙伴退场按 swap；倒地全清含免疫窗口；未清除的状态在后备期间不计时）。控制：同时最多一个，`priority` 高者可覆盖（被覆盖的发 `reason: replaced`）；时长夹到 `control_max_duration`；`immune_duration`（缺省控制类 `control_immune_seconds`）在自然结束 / 唤醒 / 被覆盖后开启同 `immune_tag` 免疫；睡眠被造成伤害的命中唤醒（持续伤害不唤醒）；睡眠 / 眩晕施加时打断前摇与突进（施放中的绝招不受影响）；麻痹按 `check_interval` 以公开流掷 `stop_chance`，命中则 `stop_seconds` 原地不动、不出手（进行中的前摇照常完成）。保护：挡直接命中（含投射物与绝招，发新事件 `protect_blocked {unit_id, side, source_id, move_id}`，投射物结束于该单位）与敌方新状态；不挡持续伤害；`protect` 状态自带 `immune_tag`，结束后短时不能再开。状态招式 `status_target`（旧键 `target`）：`area_enemy` / `area_ally` 以施放者为圆心、半径 `radius`（缺省 `range`）；时长缺省取状态定义的 `duration`。`power <= 0` 的 melee / projectile 带 `status` 时只施加状态（不发 `damage`、不推进抽牌进度），单位 AI 只在目标可被施加时使用。`skill_used.kind` 新增 `protect`。核心提供的状态 id（需要 `status.<id>` 文案）：`attack_up_1`、`attack_up_2`、`defense_up_1`、`defense_up_2`、`speed_up_2`、`crit_up_2`、`attack_down_1`、`defense_down_1`、`speed_down_1`、`paralysis`、`sleep`、`stun`、`protect`、`toxic`、`crit_guard`（另保留旧的 `atk_up`、`def_up`、`slow`、`regen`、`burn`、`mark`、`taunt`、`poisoned`）。
- **1.6 合并**：canon 招式缺 `type` 取 `canon.type`（小写），缺 `display_name` 取 `canon.name_en` 大写，缺 `windup` / `cooldown` / `range` / `power` / `vfx` / `sfx` 补缺省；`kind` 不在核心列表的招式整条跳过。learnset 阶段键接受 `"1"` / `"stage_1"` / `"stage1"`；`moves` 数量须与模板一致且全部存在，`signature` 必须是 `kind: signature`，否则该项跳过。learnset 缺省只覆盖来自 roster 的进化线，`canon_merge.override_handcrafted: true` 时也覆盖第一批手工配置。所有跳过记入 `config.merge_issues`；文件缺失 / 非法 JSON 时回退为模板招式并记入 `merge_issues`。`load_default` 在 `merge_issues` 非空时打印一次警告（部署时文件缺失或截断可被发现）。`BattleConfig.merge_sources(base, roster, canon)` 为可测试的纯函数。
- **1.7 体型**：`BattleUnit.base_radius`、`visual_scale`、`radius_mult`、`radius`（= base × mult）；进化后夹回边界。
- **1.8 合作**：`BattleSim.coop_match(stage_def, team_a1, team_a2) -> {match, profiles: {b1, b2}, tactics: {a1: false, a2: false, b1: true, b2: true}, issues: Array[String]}`（`coop_profiles` 缺省取关卡 `tactics_profile`，再缺省 `default`；`coop_enemy_teams` 缺失时 b 席位回落 `default_roster` 并在 `issues` 说明）；`sim.apply_coop(coop)` 按结果调用 `set_tactics`。单位 AI 对四个席位的在场单位都运行，a1 / a2 只是不自动出牌。

## 2. 画面与 HUD

- HUD 底部卡牌行第 1 槽固定渲染 `<side>_swap`（标注"常驻 · 每次 1 球"），第 2–4 槽为随机牌，资源行显示"手牌 x/3"（`random_hand_count`）。打出换人不播消失 / 补抽动画。
- 暴击飘字（更大、带"暴击 / CRIT"）；状态图标显示层数与剩余秒数，主战与伙伴分开。
- **招式特效**：`data/vfx_profiles.json`（表现方维护）定义可组合的 VFX 基元组合：`cast`（起手 / 蓄力形状）、`travel`（弹道外观 / 拖尾）、`impact`（命中冲击）、`aura`（持续状态标记）、`low`（低特效模式保留的关键轮廓）。每个 `moves_canon` 招式引用一个 `vfx_profile`；同属性不同招式（如电磁波与十万伏特）必须引用不同 profile。视图由 `skill_used` / `attack_started` / `damage` / `status_*` 事件驱动，重连后由快照中的状态恢复持续特效。
- 体型：`unit_view` 按 `visual_scale` 绘制，脚底锚点不变，形态切换短暂缩放过渡；HUD / 图鉴头像固定框裁切。

## 3. 应用与触摸

- **触摸列表**：`scripts/ui_kit/touch_list.gd`（新）提供可复用的"列表条目点击 vs 滚动"判定：按下后移动 < `TAP_SLOP`（10 逻辑像素，按显示缩放换算）且抬起才算点击；纵向超过阈值则交给 `ScrollContainer` 并取消子条目点击；惯性滚动结束不触发点击；鼠标 / 滚轮 / 键盘焦点保持可用。图鉴、编队、关卡列表、蛋背包、设置与房间页的可滚动列表统一使用；战斗 HUD 卡牌拖拽不受影响。
- **图鉴**：筛选（全部 / 已解锁 / 已遇见 / 未遇见、属性含第二属性、职业、阶段）、搜索（编号、中文名、英文名，未遇见条目的名字不参与匹配）、排序（编号）、结果数与一键清除；详情页可滚动，展示形态数据、当前配招（读取与战斗相同的配置）、进化变化与解锁来源（v5 起为"孵蛋获得"或初始）、稀有度（仅已遇见 / 已解锁）。切换语言保留筛选、滚动位置与打开的条目。新文案在 `data/i18n/pokedex.json`。

## 4. 单人存档 v2 与孵蛋

- `schema_version: 2`（v1 → v2 迁移：保留全部 v1 字段；`egg_marks = 0`、`eggs = []`、`claimed_egg_sources = []`、`rare_drought = 0`、`egg_awards_count = 0`、`incubator_egg_id = null`、`time_floor_utc = updated_at`；**已有首通不补印记**；旧解锁全部保留；首次加载提示规则变化）。蛋结构见孵蛋交接第 5 节；另加 `tier`、`family_id`（`commemorative` 蛋为 `""`）、`commemorative: bool`。
- 奖励源 ID：剧情 `stage:<stage_id>:first_clear`；每日 `daily:<UTC 日期 YYYY-MM-DD>:<slot 0-2>`；合作与单人同一玩家同一源只计一次。`claimed_egg_sources` 为持久完整集合（不截断）。第三枚印记在**同一事务**中：印记 −3、生成蛋（稀有度 → 池 → 未拥有家族等概率；空池按"稀有 → 珍稀 → 常见 → 稀有"循环；全满发纪念蛋；稀有保底第 10 颗）、`egg_awards_count +1`、`rare_drought` 更新、记录源。抽蛋随机数：`SHA-256(player_id + ":" + egg_awards_count)` 派生的确定性 RNG（同一档同一序号结果唯一，重放不变）。
- `data/egg_pools.json`：`{"schema_version":1, "tiers": {"common": {"weight":0.70,"hatch_sec":3600,"families":[...]}, "rare_plus"…}, "rare_pity": 10, "commemorative_hatch_sec": 3600, "content_version": "2026-10-21"}`，池成员按孵蛋交接第 3 节，初始三家不入池。
- `data/npc_stages.json`：`first_clear_reward.unlock` 移除，改为 `first_clear_reward: {"egg_mark": 1}`；新增 `coop_enemy_teams: [[3 个 family], [3 个 family]]`、`coop_profiles: [profile, profile]`；新增 `daily_templates`（每日挑战生成所需的阵容 / 地形 / 画像模板与章节门槛）。每日挑战在通关 `stage_03` 后开放，按 `date + slot + content_version` 稳定种子生成 3 个不同挑战，至少一个可用初始三只挑战。
- 孵化：1 个孵化槽；开始时写 `started_at_utc` / `ready_at_utc`；显示 `max(0, ready − now_floor)`，`now_floor = max(now_utc, time_floor_utc)`（时间回拨不让已孵好的蛋变回未完成）；轻点"孵化"揭晓并在同一事务把家族加入 `unlocked`。背包显示最多 9 颗，其余在队列中保存。
- 合作奖励（客户端）：`progress_service.settle_coop(result: Dictionary) -> {ok, rewards, error}`，`result` 来自服务端 `coop_result`（见第 5 节），幂等键 `player_id + battle_id`；资格（双方前置）由服务端结果中的 `eligible: true` 与本地前置复核共同决定；写入成功后才展示。结算凭据在待结算期间以 `pending_coop_results`（不含房间会话令牌与恢复票据；含服务端 `claim_token`，领取成功后删除）保存在存档中。
- 多标签：沿用 Web Locks 单写者；奖励源结算作为一次事务。

## 5. 房间协议 v4（`protocol_version` = 4）

- 新模式 `coop_story`：`POST /api/rooms {protocol_version, mode: "coop_story", stage_id, team: [3 family_id]}`；`join` 带 `team`。两个真人席位 `s0→a1/A`、`s1→a2/A`；`b1`、`b2` 为服务端 AI（不占邀请位，RoomState 中以 `bot: true` 的伪席位展示）。服务端校验 `stage_id` 存在、`team` 为 3 个不同的合法阶段 1 `family_id`；客户端自报的解锁 / 前置资格**不可信**，服务端只做格式校验，资格由各客户端在本地判定并上报 `eligible`（`ready` 消息带 `eligible: bool`），双方都为 true 才可准备开战（文案明确"按本机进度"）。
- 开战时服务端为每个真人席位生成 `claim_token`（32 字节随机，存 SHA-256），在 `start` 中下发给本席位。战斗结束（任一结果）后服务端产生 `coop_result {room_id, stage_id, battle_id, winner_team, seat, reason, finished_at_utc}`，通过 WS 发给在线席位，并持久化到 `user://coop_results.json`（原子写；保留至该席位领取或 `coop_result_ttl`，默认 7 天），服务重启后仍可取回：`POST /api/coop/result {protocol_version, claim_token}` → 结果；`POST /api/coop/ack {protocol_version, claim_token}` → 删除该席位记录。只有 `winner_team == "A"` 且该席位未断线判负的结果可用于发奖；断线判负不发奖。
- 1v1、四人 2v2 不变（RoomState 增加 `stage_id`、`seats.*.bot`、`seats.*.eligible` 字段，旧模式中为空）。`match_seq` 加入 `start` 与 RoomState（每次开局 / 重赛 +1）。

## 6. 文件归属（并行开发期间）

| 负责方 | 文件 |
| --- | --- |
| 战斗核心 | `scripts/battle/*`、`data/battle_config.json`、`tests/test_battle_*.gd` |
| 招式内容 | `data/moves_canon.json`（新）、`data/roster_001_100.json`、`data/i18n/moves.json`（新：`move.<id>`、`move.<id>.desc`、`move.<id>.canon`）、`data/i18n/content.json`（形态名）、`tests/test_moves_canon.gd`（新）、`tests/test_roster_100.gd`、`docs/pokemon_roles_and_skill_identity.md`、`docs/moves_sources.md`（新） |
| 战斗表现 | `scripts/view/*`、`scripts/ui/*`、`data/vfx_profiles.json`（新）、`data/i18n/battle.json`、`data/sfx_config.json`、`scripts/audio/*`、`tests/test_view_*`、`tests/test_ui_*`、`tests/test_audio*`、`tests/view_*`、`tests/ui_*`、`docs/mobile_battle_ui.md` |
| 进度与孵蛋 | `scripts/progress/*`、`scripts/app/{solo_hub_screen,egg_screens*,save_dialogs}.gd`、`scripts/app/solo_session.gd`、`data/npc_stages.json`、`data/egg_pools.json`（新）、`data/i18n/progress.json`、`tests/test_progress_*.gd`、`tests/test_eggs*.gd` |
| 触摸与图鉴 | `scripts/ui_kit/*`（新）、`scripts/app/{pokedex_screen,team_picker_screen,stage_select_screen}.gd`、`data/i18n/pokedex.json`、`tests/test_touch_*.gd`、`tests/test_pokedex*.gd`、`tests/test_team_picker.gd` |
| 服务端 | `server/*`、`data/server_config.json`、`tests/test_server_*.gd`、`tests/server_stub_sim.gd`、`docs/server_runbook.md` |
| 房间客户端 | `scripts/app/{app_main,menu_screen,room_screen,remote_session,battle_socket,room_api,web_bridge,app_settings,app_errors,battle_screen,settings_*}.gd`、`data/i18n/{app,common}.json`、`tests/test_app_*.gd` |
| 主 Agent | 本文件、其他 docs、`scripts/net/*`、`scripts/i18n/*`、`tools/*`、`tests/run_all.gd`、`tests/test_integration*`、`README.md` |

跨方依赖：核心先提供 1.1–1.8 的接口（其他方先用 mock）；内容方的 `moves_canon.json` 字段以 1.6 为准；表现方的 `vfx_profile` id 列表与内容方对齐（内容方引用不存在的 profile 时由测试拦截，表现方补齐）；进度方 `settle_coop` 与房间客户端在 `remote_session` 收到 `coop_result` 时调用；服务端从 `data/npc_stages.json` 读取 `coop_enemy_teams` / `coop_profiles`（只读）。
