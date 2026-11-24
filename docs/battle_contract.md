# 战斗系统接口约定（v3：三人队伍、职业、伙伴、进化、木桶、中英文与音效）

**后续变更待实现**：固定换人牌、进化保持已损失 HP 点数、伙伴削弱与扩展招式的目标合同见 [下一轮战斗与手机体验交接](next_combat_mobile_handoff.md)。下文的随机换人牌、进化保持 HP 比例和旧伙伴数值仅描述当前代码基线。

更新：2026-10-19。v3 按 [v3 战斗设计](combat_v3_design.md) 与 [本地化与音效设计](localization_audio_design.md) 改造；**本节覆盖下文 v2 中的冲突条目**，未提及的 v2 约定（总体约束、坐标与视角翻转、非追踪投射物、精灵球与抽牌进度、绝招预警与结算、伤害公式、随机流隔离、快照编码、私有事件规则）继续有效。改动名字或字段须同步所有使用方。

## v3 配置（`data/battle_config.json`，`version: 3`，键名即契约）

- **删除**：`cards.terrain_grass`、`cards.terrain_water`、`arena.obstacles`。`terrains` 段与地形效果保留，改由技能（`moves.*.kind = "field"`）触发。
- `teams`：每方 3 只（creature id 数组，可重复物种；单位 id 仍为 `<side>_<slot>`）。全队 3 只都倒地判负。
- `roles`：`ranged` / `melee` / `tank` / `support` → 行为画像 `{decision_interval: [min, max], range_factor: [min, max]（相对 preferred_range）, wander_angle_deg, strafe_weight, retreat_when_closer_than（相对 preferred_range 的比例，0 表示不后撤）, chase_low_hp_weight, guard_ally_weight, barrel_interest}`。随机只发生在决策层：每隔 decision_interval 内随机时长选一个短期位置目标（按 range_factor 与 wander_angle_deg 在合理角度内变化），之后朝目标连续平滑移动，不逐帧重抽方向。随机数来自公开流 `sim.rng`。
- `creatures.*` 新增：`role`；`partner_skill`（move id，阶段 1）；`evolution: {max_stage: 2|3, stages: [ {stage: 1, name_key, hp_mult, attack_mult, defense_mult, speed_mult, move_overrides: {旧 move_id: 新 move_id}, partner_skill?, signature?}, … ]}`。阶段收益为**相对基础形态的总倍率**（不复利）；`stages[0]` 是阶段 1（倍率 1.0）。两阶与三阶按设计表配置不同曲线，三阶的阶段 2 必须带技能变化（move_overrides 或 partner_skill 升级）。自动绝招在 `stage == max_stage` 时解锁。
- `moves.*.kind` 扩展：`melee`、`projectile`、`signature`（沿用），`heal`（`target: self|ally|active_ally`，`heal_pct`）、`status`（`target: enemy|self|ally`，`status` id，`duration`）、`field`（`terrain` id，复用 `terrains.*.duration`）、伙伴技能 kind：`volley`（多发非追踪投射物：`count`、`spread_deg`、`power`）、`dash`（突进至目标附近并近战：`power`、`dash_speed`）、`guard`（给本方主战护盾 + 对自身施加 taunt：`shield_reduction`、`duration`）、`heal`（同上）。所有 move 带 `cooldown`、`range`、`windup`、`vfx`、`sfx`（音效 id，可空）。
- `statuses`：状态定义 id → `{attack_mult?, defense_mult?, speed_mult?, damage_taken_mult?, heal_pct_per_second?, damage_pct_per_second?, taunt?: bool}`；同 id 再次施加刷新时长，不叠层。首批：`atk_up`、`def_up`、`slow`、`regen`、`burn`、`mark`（受到伤害 ×1.25）、`taunt`（敌方单位 AI 优先以其为目标）。
- `cards` 普通池：`swap`、`shield`、`partner`、`evolve`；`signature` 仍由蓄力生成。
  - `partner`：`cost`、`weight`、`duration`（助战秒数）、`recall_cooldown`（同一队员退场后不可再召秒数）、`target: "bench_unit"`。
  - `evolve`：`cost`、`weight`、`target: "own_active"`。
  - `signature` 新增：`manual_priority_window`（秒，专属牌生成后仅允许手动的窗口）、`auto_costs_pokeballs`（bool，初版 false）。
  - `draw_rules`：`recycle_draw_progress`（永久失效牌回收时返还的抽牌进度）、`partner_weight_when_active`（已有助战伙伴时伙伴牌权重倍率，0 = 暂停）、`evolve_weight_when_active_final`（战斗核心新增：在场主战已是最终阶段、但队里仍有未满级存活队员时进化牌权重倍率，避免暂时打不出的进化牌堆满手牌；缺省 1.0）。
- `barrels`：`max_active`、`interval`、`warning`（落地前预警秒数）、`hp`、`radius`、`spawn_margin`、`avoid_spawn_radius`、`defense`（战斗核心新增：木桶受伤 = `max(damage.min, round(power × 攻击方有效攻击 / defense))`，无浮动、无属性相克、不消耗 sim.rng）、`reward: {amount, kinds: ["draw", "pokeball"]}`（最后一击方由 sim.rng 在 kinds 中随机一种，加该方对应进度 `amount`）。
- `arena`：`size`、`tile`、`spawns`（每方主战出生点）、`partner_spawn_offset`（伙伴相对主战出生点的偏移）。无障碍：单位只受地图边界约束；`has_line_of_sight` 恒为 true。

## v3 规则要点

- **在场单位**：每方 `active[side]`（主战，唯一）+ 可选 `partner[side]`（助战伙伴，unit id 或 ""）。`BattleUnit.is_partner`。敌方单位 AI、投射物、绝招与 status 都把双方在场的主战与伙伴视为合法目标；`taunt` 优先。
- **伙伴牌**：目标必须是本方存活、benched、不在 `partner_cooldown` 中的队员；本方已有伙伴、目标正处于换人入场、对战结束 → 拒绝（不扣牌不扣球）。入场位置为本方主战出生点 + 偏移，经 `entering` 后独立行动，使用其两招小技能，并在助战期内**最多一次**伙伴技能（AI 选择时机）。伙伴受到的伤害计入本体 HP；伙伴倒地即该队员倒地。持续时间结束 → 回 benched（保留 HP 与状态清除），进入 `recall_cooldown`。伙伴不蓄绝招、不生成专属牌、不自动绝招，但其造成的有效伤害按本方抽牌进度公式计算（受每次命中上限）。
- **换人与伙伴**：swap 不能把当前伙伴作为换入目标（拒绝 `invalid_target`）；主战倒地时自动派出后备（优先非伙伴的存活 benched；若只剩伙伴，伙伴结束助战并成为主战）。同 tick 事件顺序：伤害 → 倒地（`unit_fainted`）→ 伙伴退场（`partner_returned`）→ 自动换人（`unit_swapped` forced）→ 胜负判定（`battle_ended`）。
- **进化牌**：只作用于本方主战（target `{"unit_id": 主战}` 或缺省）；已到 `max_stage` → 拒绝 `max_stage`；主战 entering / channeling → `unit_busy`。进化提升一阶段：按新阶段倍率重算 max_hp / attack / defense / speed，**保持 HP 比例**（向下取整，至少 1）；应用 move_overrides / partner_skill / signature 变化；阶段属于该队员，换人保留，重赛重置。
- **自动绝招**：主战处于 `max_stage` 且其专属牌已在手中、在"满级 + 作为主战在场且已完成入场"状态下累计超过 `manual_priority_window` 秒仍未打出时（下场 / 入场中 / 未满级时计时归零，换回场或刚满级都重新给满窗口），单位 AI 在有合法且合适的目标点时自动打出**同一张牌**：走与手动相同的校验与结算（`card_played` 带 `auto: true`），消耗该牌与蓄力；`auto_costs_pokeballs=false` 时不扣球（精灵球不足也可自动出）。一次释放只结算一次。
- **辅助技能**：`heal` / `status` / `field` 作为小技能之一，由单位 AI 按需使用（如自身或同伴 HP 低于阈值才治疗）；`field` 走 v2 的地形状态与效果。
- **木桶**：按 `interval` 在中立区域（避开出生点、在场单位与当前绝招预警区）预警后落地；**不参与移动碰撞**。普通攻击（近战命中判定、非追踪投射物路径）、伙伴攻击、手动与自动绝招区域都会对其造成伤害；HP 归零时最后一击方获得奖励进度。木桶伤害不计入"命中敌人"的抽牌进度。单位 AI 只在敌人暂时不可打、木桶很近或收益明显时转火（按职业 `barrel_interest`）。
- **抽牌资格与废牌**：抽牌时按当前状态调整权重——全队（存活队员）都已到最终阶段 → 不抽 evolve；无存活后备 → 不抽 swap 与 partner；已有伙伴 → partner 权重 × `partner_weight_when_active`。手中卡牌**永久失效**（swap/partner：本方再无存活后备；evolve：全队存活队员都已最终阶段）时立即回收：移出手牌、返还 `recycle_draw_progress` 抽牌进度，发 `card_recycled`（私有）。暂时不可用的牌留在手中，HUD 显示原因。

- **木桶与投射物**：`projectiles.hit_any_enemy=true` 时木桶与敌方单位一样会拦下路径上的非追踪投射物（临时掩体），这是首轮实现的选择，待试玩评估。
- **自动绝招费用**：`auto_costs_pokeballs=false` 时自动释放不扣球，手动仍需 3 球；首轮平衡需观察玩家是否总是等自动释放。

## v3 公开接口增量（`battle_sim.gd`）

```
var partner: Dictionary        # side -> unit_id 或 ""
var barrels: Array             # Dictionary: id, position, hp, max_hp, state("warning"|"landed"), time_left
func get_partner_unit(side: String)          # BattleUnit 或 null
func get_on_field_units(side: String) -> Array
func get_partner_targets(side: String) -> Array   # 可被伙伴牌指定的队员 id
```
`BattleUnit` 新增：`role`、`evolution_stage`、`max_evolution_stage`、`is_partner`、`partner_time_left`、`partner_skill_used: bool`、`partner_cooldown: float`、`statuses: Dictionary`（status id → 剩余秒）、`signature_ready_time: float`（专属牌生成以来的秒数，用于手动优先窗口）。`get_side_state(side)` 增加 `partner_unit_id`。

拒绝原因新增：`max_stage`、`partner_active`（本方已有伙伴）、`partner_cooldown`、`invalid_target`（含把伙伴当换入目标）。原 `same_terrain` 不再由手牌产生（保留给技能内部）。

## v3 事件增量

| type | 字段 |
| --- | --- |
| `partner_summoned` | side, unit_id, duration |
| `partner_skill_used` | side, unit_id, move_id, target_id, position |
| `partner_returned` | side, unit_id, reason（timeout / fainted / battle_over / promoted） |
| `evolved` | side, unit_id, stage, max_stage, name_key, auto_signature_unlocked, max_hp, hp |
| `status_applied` | unit_id, side, status, duration, source_id |
| `status_expired` | unit_id, side, status |
| `skill_used` | unit_id, side, move_id, kind, target_id（heal / status / field 类小技能；伤害类沿用 attack_started） |
| `barrel_warning` | barrel_id, position, land_in |
| `barrel_landed` | barrel_id, position, hp |
| `barrel_damaged` | barrel_id, hp, max_hp, amount, source_id, side |
| `barrel_broken` | barrel_id, position, side, reward_kind（draw / pokeball）, amount |
| `card_recycled` | side, card_id, def_id, reason, refund — **私有**（发给对方时删除 card_id、def_id 与 reason；回收张数可从公开的 hand_count / draw_progress 推出，属接受的公开信息） |
| `card_played` 增加 | `auto`（bool） |
| `heal` 增加 | `source_id`、`move_id` |
| `terrain_changed` 增加 | `by_unit`（技能施放者 id，可空） |

## 事件增量：属性免疫（2026-10-28）

| type | 字段 |
| --- | --- |
| `status_no_effect` | unit_id, side, status, source_id, move_id（公开事件；2v2 另带 team） |

- 只在状态是招式**主效果**时发：`kind: status`，或 `power <= 0` 的非个性招式施加的状态被状态定义的 `immune_types` 拒绝（`BattleSim.apply_status` 的属性免疫分支，如妙蛙草的寄生种子对草属性的走路草 / 派拉斯）。`unit_id` / `side` 是免疫的目标，`source_id` 是施放者。不发 `status_applied`，状态不生效。伤害招式命中后的附带状态、大招脉冲的附带状态（如 storm 的冰冻 / 减速）、个性伪招式（`kind: identity`，含其区域脉冲）与无 `move_id` 的施加被免疫时都不发，避免以后给烧伤 / 冰冻等加 `immune_types` 时每次命中都提示。
- 属性免疫的判断先于保护：目标处于保护中且属性免疫时**照样发** `status_no_effect`（保护语义不变，状态招式打保护目标本来就静默拒绝，不发 `protect_blocked`）。其他拒绝原因（目标倒地、同类免疫窗口、已有更高优先级控制、refresh=ignore 等）不发；伤害招式被保护挡下仍只发 `protect_blocked`。
- **防御性反馈**：单位 AI 选目标时已跳过属性免疫的目标（`unit_ai._status_useful`），前摇期间目标不变、目标换下后招式落空，所以目前正常对局中基本不会出现；它为手动施放、范围状态招式（`area_enemy` 对范围内全部敌人施加）带上 `immune_types` 状态、以及其他施加来源预留，保证真出现时施放方看得到"没有效果"而不是毫无反馈。
- 事件名不用 `status_immune`，以免与 `BattleUnit.status_immune`（同类免疫窗口）混淆。
- 判断只依赖配置与单位当前属性，服务端与本地模拟一致。客户端表现：目标头顶"没有效果"飘字（`battle.fx.no_effect`）、HUD 反馈行（`battle.feed.status_no_effect` / `battle.feed.rival_status_no_effect`）、音效 `events.status_no_effect → no_effect`。
- 网络兼容：新增事件类型，消息结构不变，`protocol_version` 不升；旧客户端的画面、HUD、音效对未知事件类型一律忽略（见 [联网协议](net_protocol.md) 顶部说明）。

## v3 快照增量

`units.*` 增加：`role, evolution_stage, max_evolution_stage, is_partner, partner_time_left, partner_skill_used, partner_cooldown, statuses, signature_ready_time`；顶层增加 `partner`（side → id）、`barrels`；`sides.*` 增加 `partner_unit_id`。`load_snapshot` 须完整还原这些字段并保持 `can_play_card` 与服务端一致。

## v3 战斗核心实现补充（2026-10-19，与上文冲突时以本节为准）

- **随机流**：`sim.rng`（公开流）现在用于伤害浮动、单位 AI 决策层（短期位置点、侧移换向、木桶转火、闪避反应）、木桶刷新位置与奖励种类。抽牌流隔离不变。
- **职业 AI**：决策层每 `decision_interval` 内随机时长选一次"锚定在目标上的短期位置点"（目标移动时位置点随之平滑移动）；移动层转向速率上限 600°/s、接近位置点减速、到达后停下，与其他在场单位软避让（沿切向滑动）。行为常量在 `unit_ai.gd` 顶部。目标选择覆盖敌方主战与伙伴，taunt 优先，近战画像加权追残血，肉盾画像加权"离本方伙伴近的敌人"。
- **招式 target_id**：`attack_started` / `projectile_launched` / `ai_state_changed` 的 `target_id` 可以是木桶 id（`barrel_<n>`）。
- **事件字段补充**：`projectile_ended` 新增 reason `barrel` 与字段 `barrel_id`（未命中木桶为 ""；不再出现 `obstacle`）；`unit_spawned` 增加 `is_partner`（bool）；持续伤害（burn）发 `damage`，`move_id` 为 ""，`source_id` 为施加者，另带 `status`；`skill_used` 在前摇开始时发，另带 `windup`，效果（`heal` / `status_applied` / `terrain_changed`）在前摇结束时发；`partner_skill_used` 同样在前摇开始时发（`position` 为目标位置）；`heal` 为 0 点时不发；地形回血 `source_id` / `move_id` 为 ""。
- **伙伴**：入场点 = `arena.spawns[side] + partner_spawn_offset`，opponent 方偏移旋转 180°；入场同时发 `partner_summoned` 与 `unit_spawned(is_partner=true)`，入场保护时长沿用 `cards.swap.enter_delay`；助战倒计时从召唤开始。伙伴牌缺省目标 = `get_partner_targets` 的第一个；`get_partner_targets` 在已有伙伴时返回空。伙伴技能 AI 在条件满足时（远程齐射：目标在射程内；突进：目标在射程内且未贴身；守护：主战受压 / HP 偏低；治疗：主战 HP 偏低）使用，剩余不足 2 秒时兜底使用。对战结束时在场伙伴发 `partner_returned(battle_over)` 并回到 benched（在 `battle_ended` 之前）。
- **状态**：换下、伙伴退场（timeout / battle_over）、倒地时清空状态并逐个发 `status_expired`；伙伴被提升为主战时保留状态与护盾。`status` 字段出现在伤害招式上（如 volley 的 mark、dash 的 burn）时命中后施加；出现在 heal 招式上时施加给被治疗者。
- **进化**：被 `move_overrides` 替换的招式继承原槽位的剩余冷却（进化不白送冷却）；手中该单位的专属牌 `move_id` 随新阶段绝招更新（无事件，经快照 / get_hand 可见）。
- **自动绝招**：`sim.play_card_auto(side, card_id, target)`（单位 AI 内部使用）；校验失败不发 `card_rejected`。瞄准用 `sim.best_signature_aim(u, move_id) -> {point, hits}`（覆盖最多敌方在场单位的点，按 aim_lead 预判），没有射程内目标时不自动释放、继续等待。战术 AI 与测试 bot 在满级时只在能命中 ≥2 个敌人时手动抢先，否则交给自动。
- **抽牌原因**：废牌回收返还与木桶 draw 奖励推进抽牌进度时，若因此抽牌，`card_drawn.reason` 为 `natural`；木桶 pokeball 奖励得球时 `pokeballs_changed.reason` 为 `natural`。
- **废牌判定**："本方再无存活后备"指除主战外没有存活队员（助战中的伙伴算后备，伙伴在场时手里的 swap / partner 只是暂时不可用，不回收）。
- **战术 AI**：新增克制换人（在场单位被克制且有克制对手的健康后备）与进化换人（满级在场且手里 ≥2 张进化牌时换上可进化的后备），两者至少间隔 10 秒；低血换人按"HP 比例 + 克制加成"选人。
- **同 tick 批量伤害**：绝招同时命中多个单位时先结算全部伤害，再统一按"倒地 → 伙伴退场 → 自动换人"处理（避免被提升的伙伴在同一次结算中因进入 entering 而免伤）。

## 中英文（`scripts/i18n/loc.gd`）

- 静态 API：`Loc.t(key: String, params: Dictionary = {}) -> String`（`{name}` 式占位符），`Loc.set_locale(code)`（`"zh_CN"` | `"en"`），`Loc.get_locale()`，`Loc.subscribe(callable)` / `Loc.unsubscribe(callable)`（语言切换通知），`Loc.font() -> Font`（覆盖中英文的 Noto Sans SC 子集；所有自绘 / Label 文字一律使用它，不再用 `ThemeDB.fallback_font`）。缺 key：开发版 `push_warning` 一次并回退英文，再缺则显示 key。
- 词表：`data/i18n/<area>.json`，结构 `{"en": {key: text}, "zh_CN": {key: text}}`，两种语言 key 必须完全一致（有测试校验）。分区与归属：`common.json`（通用、错误码 `error.*`、拒绝原因 `reject.*`）、`content.json`（`pokemon.<creature_id>.stage<n>`、`move.<move_id>`、`card.<def_id>` / `card.<def_id>.desc`、`role.<role>`、`status.<status_id>`、`terrain.<id>`）、`app.json`（菜单、房间、设置）、`battle.json`（HUD 与战斗反馈）。
- 服务端与核心只发稳定 id / 错误码，不发文案；不得用翻译后文本做逻辑判断。新增汉字后运行 `python3 tools/subset_cjk_font.py` 重建字体子集。

## 音效

- `data/sfx_config.json`：`{"sounds": {sfx_id: {path, volume_db, pitch_jitter, min_interval, max_concurrent, priority}}, "events": {event_type: sfx_id 或 {条件映射}}, "ui": {ui_id: sfx_id}}`。所有路径只出现在这一处。
- `scripts/audio/sfx_player.gd`（Node）：`play_event(ev, viewer_side)`（只对已结算战斗事件播放；本方 / 对方可不同音量）、`play_ui(ui_id)`、`set_volume(linear)`、`set_muted(bool)`；同类最小间隔与并发上限、高优先级短时压低普通命中；首次用户手势前不阻塞。HUD 发 `ui_sound(ui_id: String)` 信号，由应用层接到播放层。

## v3 文件归属（并行开发期间）

| 负责方 | 文件 |
| --- | --- |
| 战斗核心 | `scripts/battle/*`、`tests/test_battle_*.gd`、`data/battle_config.json`（结构按本节，数值可调） |
| 战斗表现（画面 + HUD） | `scripts/view/*`、`scripts/ui/*`、`tests/test_view_*`、`tests/test_ui_*`、`tests/view_*`、`tests/ui_*`、`data/i18n/battle.json`、`docs/mobile_battle_ui.md` |
| 应用、本地化、音效 | `scripts/app/*`、`scripts/i18n/*`、`scripts/audio/*`、`data/i18n/{common,content,app}.json`、`data/sfx_config.json`、`scenes/*`、`export_presets.cfg`、`project.godot`、`tests/test_app_*`、`tests/test_i18n*`、`tests/test_audio*` |
| 主 Agent（集成） | `docs/*`（除上表）、`server/*` 与 `data/server_config.json`（协议版本升至 2、私有事件过滤）、`scripts/net/*`、`tests/test_server_*`、`tests/run_all.gd`、`tests/test_integration*`、`tools/*`、`README.md` |

---

# v2 约定（历史基线，被上文 v3 覆盖的条目以 v3 为准）

更新：2026-10-19。v2 按 [手牌与三招制](card_combat_design.md) 用"精灵球 + 手牌 + 专属绝招"取代 v1 的能量与指令按钮；联网部分见 [联网协议](net_protocol.md)。改动本文件中的名字或字段须同步所有使用方。

## 总体约束（沿用 v1）

- Godot 4.7，GDScript，静态类型尽量写全。**不使用 `class_name`**；跨文件引用一律 `const X := preload("res://...")`。依赖方向单向，禁止循环 preload：
  `battle_config ← battle_unit ← battle_arena ← card_rules / unit_ai / tactics_ai ← battle_sim ← (view, ui, server, app)`。
  AI 和 card_rules 拿到的 `sim` 参数用无类型或 `RefCounted`。
- 战斗核心（`scripts/battle/`）不依赖 Node、场景树、贴图、输入或网络，可在 `godot --headless -s` 中独立运行；服务端直接复用同一份核心，单人与双人不维护两套规则。
- 时间推进：`advance(delta)` 按 `sim.tick_rate` 固定步长调 `step()`，单次最多补 10 步。随机数（含抽牌）只用 sim 自带 RNG，种子构造时注入，同种子同输入必须逐 tick 一致。计时比较使用 `TIME_EPSILON` 容差。
- 所有数值来自 `data/battle_config.json`（键名即契约，数值可调）。UI 文案英文大写。

## 坐标与视角

- 世界坐标：原点左上，480×576（15×18 格，每格 32）。`player` 方出生在下方，`opponent` 方在上方。
- **视角翻转**：双人房间中 guest 席位操控 `opponent` 方。画面与 HUD 都接收 `viewer_side`（`player` | `opponent`）：`viewer_side == "opponent"` 时世界坐标绕战场中心旋转 180° 显示，使本方永远在屏幕下方；HUD 的"YOU / RIVAL"、手牌、拖拽目标都按 viewer_side 解释。屏幕 → 世界换算由 ArenaView 负责并已包含翻转。
- 朝向八方向索引同 v1（0 下 … 7 左下），翻转视角时画面层自行把朝向旋转 180° 再取索引。

## 配置新增段落

- `resources.pokeballs`：start、max、natural_interval（秒/个）、on_damage_taken_per_hp_ratio、per_hit_cap。受击推进"精灵球进度"：`min(per_hit_cap, damage / max_hp × on_damage_taken_per_hp_ratio)`，进度满 1.0 得 1 球；自然增长 `1 / natural_interval` 每秒。满上限时进度停在 0 不再累积。
- `resources.draw`：start_hand、hand_max、natural_interval、on_damage_dealt_per_hp_ratio、per_hit_cap。造成伤害推进"抽牌进度"，公式同上（以目标 max_hp 计）。手牌满时进度停在 1.0，空出位置后立即抽。
- `cards`：卡牌定义 id → {display_name, cost, weight, target, ...}。`kind` 缺省为 id 本身（swap / shield / signature），地形牌 `kind = "terrain"` 且带 `arg`。`weight` 为普通抽牌池权重；**signature 不在抽牌池**（无 weight）。当本方没有存活后备时 swap 权重视为 0。
- `cards.shield`：damage_reduction、duration。护盾不叠加，再打出刷新剩余时间。
- `cards.signature`：`cost = 0`；`stage_cooldowns = [30, 25, 20]`（按当前进化阶段选择，在场按时间推进 CD，下场暂停，进化保留已有进度）；`charge_seconds` 仅作旧配置回退值。默认 `on_damage_dealt_per_hp_ratio = 0`、`per_hit_cap = 0`，普通命中不加速；`cooldown_after_play` 保留兼容字段，当前为 0。
- `creatures.*.signature`：该宝可梦的绝招 move_id。`creatures.*.moves` 仍是两招小技能，由单位 AI 自主使用。
- `moves.*`：`kind` 增加 `signature`，带 `shape`（`circle` | `line`）、`range`（施放点距施放者的最大距离）、circle 用 `radius`、line 用 `width`（长度 = range）、`windup`（预警时长）。
- `projectiles`：aim_lead（0 = 瞄准发射瞬间目标位置，1 = 按目标当前速度完全预判）、max_travel_factor（最大飞行距离 = move.range × 该值）、hit_any_enemy（命中路径上任一可被攻击的敌方单位）。
- `tactics`：opponent_enabled、decision_interval、swap_hp_threshold、shield_hp_threshold。删除 v1 的 `energy`、`commands` 段。

## 规则要点

- **非追踪投射物**：发射时按瞄准点确定方向与速度，此后不转向；与障碍、地图边界、可被攻击的敌方单位（`is_targetable()`，entering 不可被攻击）真实碰撞；超过最大飞行距离消失。目标下场不再取消投射物。
- **单位 AI**：除 v1 行为外须 (1) 在敌方远程招式就绪或有敌方投射物飞来时做横向走位，使闪避可被观察到；(2) 位于敌方绝招预警区域内时优先移出区域；(3) 施放绝招期间（`channeling`）原地不动。
- **精灵球与抽牌**：见上。初始手牌 `start_hand` 张由 sim RNG 抽取，开局发 `card_drawn`（reason=start）。
- **专属绝招**：每只宝可梦一个蓄力进度 0..1，**只在该宝可梦在场（非 entering）时**按 `1/charge_seconds` 每秒和命中加速增长；下场时保留并暂停。满 1.0 时生成一张该宝可梦的 signature 卡（`card.unit_id` 为所属单位），进度停在 1.0，直到该卡被打出（同一宝可梦最多持有一张）。signature 卡**不计入 hand_max**，只在所属宝可梦在场且不在 entering / channeling 时可打出。打出后进度归 0 重新蓄力；`cooldown_after_play` > 0 时先等待该时长。
- **绝招结算**：打出时以目标点确定预警区域（circle：中心 = 目标点，距施放者超过 range 时截到 range；line：起点 = 施放者当前位置，方向指向目标点，长度 = range），**区域在打出瞬间固定**。施放者进入 `channeling` 状态 `windup` 秒，期间发 `signature_telegraph`；结束时对区域内所有可被攻击的敌方单位按伤害公式结算（护盾、地形同样生效），发 `signature_resolved`。施放者在预警期间倒地或下场则取消，发 `signature_cancelled`（卡已消耗）。
- **伤害公式**：`power × attack / defense × type_damage_multiplier × terrain.type_multiplier × (1 − shield) × rng(1 ± variance)`，取整，下限 `damage.min`。
- 属性伤害倍率按 `type_chart` 合并双属性，合并结果高于 1 时按 `damage.type_advantage_scale` 保留伤害加成。默认单弱点 1.4 倍，双弱点 2.2 倍。
- **胜负**：同 v1（全灭判负、同 tick 全灭 draw、超时按剩余 HP 比例）。倒地自动派出后备（不消耗卡牌）。

## 核心类与公开接口

`battle_config.gd`、`battle_unit.gd`、`battle_arena.gd` 沿用 v1（字段可增不可删）。`BattleUnit` 新增：`signature_move_id: String`、`signature_charge: float`（0..1）、`signature_cooldown: float`、`shield_time_left: float`、`velocity: Vector2`（上一 tick 位移 / dt，供预判与画面使用）；`state` 新增 `channeling`。

新增 `scripts/battle/card_rules.gd`（RefCounted，可选拆分）：抽牌、精灵球、绝招蓄力、出牌校验与生效逻辑，由 sim 调用。

`scripts/battle/battle_sim.gd` 公开接口：
```
func _init(config, rng_seed: int = 1)
var config; var arena; var tick_rate: int; var tick: int; var elapsed: float
var units: Dictionary; var teams: Dictionary; var active: Dictionary
var terrain: String; var terrain_time_left: float
var projectiles: Array     # Dictionary: id, move_id, owner_id, side, position, velocity, travel_left
var telegraphs: Array      # Dictionary: id, unit_id, side, move_id, shape, center, origin, direction, radius, length, width, time_left, windup
var is_over: bool; var winner: String; var end_reason: String
func advance(delta: float) -> void
func step() -> void
func drain_events() -> Array
func get_active_unit(side: String)
func get_bench_units(side: String) -> Array      # 存活的 benched 单位
func other_side(side: String) -> String
func get_swap_target(side: String) -> String
func set_tactics_enabled(side: String, enabled: bool) -> void
func get_side_state(side: String) -> Dictionary  # {pokeballs, pokeball_progress, draw_progress, hand_count}
func get_hand(side: String) -> Array             # 普通卡 + signature 卡，按获得顺序；元素见下
func get_card_cost(card_id: String, side: String) -> int
func can_play_card(side: String, card_id: String, target: Dictionary = {}) -> Dictionary  # {ok, reason, cost}
func play_card(side: String, card_id: String, target: Dictionary = {}) -> bool
func snapshot(viewer_side: String) -> Dictionary # 见"快照"
func load_snapshot(snap: Dictionary) -> void     # 客户端镜像：用快照覆盖状态，不推进
```
卡牌实例（`get_hand` 元素，Dictionary）：`card_id`（实例 id，如 `player_c7`，每方单调递增，确定性）、`def_id`（cards 中的键）、`kind`（swap / shield / terrain / signature）、`arg`（地形 id 或 ""）、`unit_id`（signature 所属单位，否则 ""）、`move_id`（signature 的招式，否则 ""）。

出牌目标 `target`（Dictionary）：
- swap：`{"unit_id": 本方存活后备}`；缺省时用 `get_swap_target`。
- shield：`{"unit_id": 本方在场单位}`；缺省为本方在场单位。
- terrain：`{}` 或 `{"point": Vector2}`（战场内任意点，仅用于演出起点）。
- signature：`{"point": Vector2}` 世界坐标瞄准点，必填。

拒绝原因：`battle_over`、`card_not_in_hand`、`insufficient_pokeballs`、`invalid_target`、`swap_in_progress`、`no_bench`、`same_terrain`、`owner_not_active`、`unit_busy`（施放者 entering / channeling）、`signature_cooldown`、`unknown_card`。校验失败状态不变（卡留在手里、不扣球）。

`unit_ai.gd`、`tactics_ai.gd`：tactics_ai 改为使用手牌（只调 `sim.play_card(side, …)`）：在场 HP 低于阈值且有存活后备 → swap；敌方绝招预警覆盖己方在场单位或 HP 低于 shield 阈值 → shield；有对己方有利的地形 → terrain；signature 可打出且敌方在射程内 → 瞄准敌方位置（可按 aim_lead 预判）。`tactics.opponent_enabled` 决定单人模式对手是否启用；双人模式由调用方 `sim.set_tactics_enabled(side, false)` 关闭两侧。

## 事件

`drain_events()` 返回 Dictionary 数组，每项含 `type`、`time`、`tick`。v1 的 `energy_changed`、`command_executed`、`command_rejected` 删除；其余保留（`projectile_launched` 增加 `velocity`、`side`；`projectile_ended` 增加 `reason`：`unit` / `obstacle` / `bounds` / `range`，命中单位时带 `unit_id`，并保留 move_id）。新增：

| type | 字段 |
| --- | --- |
| `pokeballs_changed` | side, pokeballs, delta, reason（natural / damage_taken / card） |
| `card_drawn` | side, card（卡牌实例），reason（start / natural / hit） — **私有** |
| `signature_ready` | side, unit_id, card（卡牌实例） — **私有**，公开部分为 side, unit_id |
| `card_played` | side, card_id, def_id, kind, arg, unit_id, target, cost |
| `card_rejected` | side, card_id, reason — 仅发给出牌方 |
| `shield_applied` | unit_id, side, duration, reduction |
| `shield_expired` | unit_id, side |
| `signature_telegraph` | telegraph_id, unit_id, side, move_id, shape, center, origin, direction, radius, length, width, windup |
| `signature_resolved` | telegraph_id, unit_id, side, move_id, hit_ids（Array） |
| `signature_cancelled` | telegraph_id, unit_id, side, reason（fainted / swapped） |

**私有事件**：`card_drawn`、`signature_ready` 的 `card` 字段只发给该 side 的观察者，服务端发给对方前删除；`card_rejected` 只发给出牌方。其余事件公开。

## 快照

`snapshot(viewer_side)` 返回只含 JSON 基础类型与 Vector2 的 Dictionary（经 `scripts/net/serde.gd` 编码传输；JSON 往返后整数变成 float，读取方须 `int()`）：
```
{ tick, elapsed, terrain, terrain_time_left, is_over, winner, end_reason,
  teams, active,
  units: { id: { id, side, slot, creature_id, hp, max_hp, position, facing, velocity, state, target_id,
                 current_move_id, action_time_left, shield_time_left, signature_charge, signature_cooldown } },
  projectiles: [...], telegraphs: [...],
  sides: { player: {pokeballs, pokeball_progress, draw_progress, hand_count}, opponent: {...} },
  hand: [卡牌实例...]  # 仅 viewer_side 的手牌；viewer_side 为 "" 时为空数组
}
```
`load_snapshot` 必须还原 view / HUD 所需的全部只读状态，并让 `can_play_card(viewer_side, …)` 给出与服务端一致的预判（服务端仍是唯一权威）。

## 实现后的补充约定（2026-10-19）

- 快照另含 `viewer_side`；`load_snapshot` 用它确定 `hand` 属于哪一方，并清空镜像 sim 构造时产生的事件。
- `hand_count` 包含 signature 卡（等于 `get_hand` 张数）；`hand_max` 只限制普通牌。
- 宝可梦倒地时，它的 signature 卡从手牌移除（不发事件）。
- `damage` 事件另有 `shielded`（bool）；`projectile_ended.unit_id` 总存在，未命中为 ""。
- 对战结束时在飞投射物以 `reason="range"` 结束，预警区域直接清空，不发 `signature_cancelled`。
- 拒绝原因判定顺序：battle_over → card_not_in_hand → unknown_card → 场上状态（swap_in_progress / no_bench / same_terrain / owner_not_active / unit_busy / signature_cooldown）→ insufficient_pokeballs → invalid_target。
- 战术 AI：低血护盾只在受压（敌方前摇 / 施法 / 有敌方投射物在飞）时打；只换到 HP 比例更高的后备，施放绝招期间不换。单位 AI 的闪避概率、反应延迟等行为常量在 `unit_ai.gd` 顶部。
- 绝招结算不考虑障碍遮挡；line 区域按两端圆头的胶囊判定，与单位身体圆重叠即命中。
- **随机流隔离（评审 N2，覆盖上文"随机数只用 sim 自带 RNG"与 `_init` 签名）**：构造改为 `_init(config, rng_seed: int = 1, draw_seeds: Dictionary = {})`。sim 有三条独立 RNG 流：`sim.rng` 为公开流，只用于伤害浮动与单位 AI 走位（其输出会体现在快照与伤害数值中）；`sim.draw_rng["player"]`、`sim.draw_rng["opponent"]` 为每方抽牌流，只决定该方手牌内容，不影响任何公开状态。种子派生统一用 `BattleSim.derive_seed(seed, label)` = SHA-256(域分隔标签 + seed) 取前 8 字节：公开流 = `derive_seed(rng_seed, "public")`；抽牌流 = `derive_seed(draw_seeds[side], "draw:<side>")`，未传该方时 = `derive_seed(rng_seed, "draw:<side>")`（单人 / 测试，确定性）。`draw_seeds` 的值必须是 int。**服务端建 sim 时必须为每方传入独立的 64 位密码学随机种子**（与主种子互不相关），否则能推出主种子的攻击者可本地重放对手抽牌。同主种子 + 同 draw_seeds + 同输入整场事件序列一致；双方不出牌时，改变一方 draw seed 只改变该方手牌，公开流逐 tick 不变。快照与 `load_snapshot` 不含任何 RNG 状态或种子。

#### 形态专属普攻

`data/attack_patterns.json` 按形态和现有招式 ID 指定普攻行为。出现对冲时，轻弹可被抵消或被指定刀弧切掉。重弹击穿轻弹后降低强度和伤害。技能预警和碰撞均以服务端的战斗坐标为准。

- `projectile_clash` 与 `beam_clash` 提供 `move_id`、`reply_move_id` 和交汇的 `position`。`projectile_ricochet` 提供反弹点和招式 ID。
- `beam_clash` 与 `melee_clash` 的 `hold` 以秒计，`direction` 为先手招式的方向。对波的两条 `attack_pattern_resolved` 共享 `clash_point` 和 `clash_hold`。拼刀按双方各自的实际近战形状和朝向判定，双方都能命中时才成立。僵持结束时发出各自的 `knockback`。
- 普通光束互相对波的起手容差为 0.20 秒。可格挡的加农水炮遇到普通光束时，`beam_clash.ultimate` 为 true，持续水柱使用 `guard_length` 与 `guard_until` 暂时缩短命中范围；僵持结束后恢复原长。对应的落点 `clash_point` 随快照同步。
- `projectile_cut` 每次挥砍至多发出一条，携带 `count`、`direction` 和首枚被劈开弹幕的 `position`。各发弹幕仍有自己的结束事件。
- `projectile_ended.reason` 新增 `clash`、`cut`、`returned` 和 `split`。这些情况的 `hit` 均为 `false`。
- `projectile_split` 标出分裂点和原方向。两支弹道各发出一条带 `split_child` 标记的发射事件。
- `projectile_deflected` 标出反弹点、招式和新的持有者。被拨回的弹沿反方向飞行，同一发只可反弹一次。
- `attack_pattern_warning`、`attack_pattern_resolved` 和 `attack_pattern_cancelled` 表示普通招式的预警、释放和取消。定时攻击共享快照中的 `telegraphs`，以 `pattern` 字段区分。扇形还包含弧度制的 `half_angle`。
- `dash_started` 包含突进起点 `position` 和 `direction`。发生硬直的 `dash_missed` 和 `melee_missed` 带秒数 `recovery`。
- `projectile_dodged` 只在弹道已越过原站位时发送，`position` 是闪避前的位置。分叉弹的快照用 `split_center` 和 `split_child` 保留主弹与两翼的外观。
- 连段的 `attack_pattern_resolved` 带从 0 开始的 `beat`，末段标注 `finisher`。主动破盾通过 `shield_expired.broken` 区别于到期。来自投射物的 `damage.incoming` 是弹道的实际方向。
- 疯狂植物的预警与三次破土使用同一条路径。各段只在自己的标记范围内命中。
- 快照额外携带投射物轨迹参数、剩余弹重和反弹次数。`bubble_bursts` 继续记录未发射的连射批次。

## 画面、HUD、应用层接口

- `scripts/view/arena_view.gd`：v1 接口 + `set_viewer_side(side)`、`screen_to_world(p) -> Vector2`（含翻转）、`world_to_screen(p)`；绘制非追踪投射物、绝招预警区域与出招演出、护盾；拖拽瞄准预览 `set_aim_preview(preview: Dictionary)`（`{}` 清除；`{kind, point, unit_id, valid}`）；`set_remote_mode(on: bool)`：开启时对单位位置平滑插值、对投射物按 velocity 外推。
- `scripts/ui/battle_hud.gd`：`setup(sim, viewer_side)`、`handle_event(ev)`、`get_field_rect()`、`set_arena_view(view)`（屏幕↔世界换算与瞄准预览）、`set_status_banner(text: String)`（如 "OPPONENT DISCONNECTED 24S"，"" 清除）；信号 `card_play_requested(card_id: String, target: Dictionary)`、`restart_requested()`、`exit_requested()`、`layout_changed(field_rect)`。底部为精灵球、抽牌进度、绝招槽与最多 4 张手牌，拖拽到合法目标释放出牌，非法则回手；结算覆盖层按钮在单人为 REMATCH / MENU，双人为 REMATCH（投票）/ LEAVE。
- 应用层（`scripts/app/`）组装单人 / 双人会话，见 [联网协议](net_protocol.md)。

## 文件归属（v2 并行开发期间）

| 负责方 | 文件 |
| --- | --- |
| 战斗核心 | `scripts/battle/*`、`tests/test_battle_core.gd`、`tests/test_battle_cards.gd`、`data/battle_config.json` 数值（不改键名） |
| 战斗表现（画面 + HUD） | `scripts/view/*`、`scripts/ui/*`、`tests/test_view_*.gd`、`tests/test_ui_*.gd`、`tests/view_*`、`tests/ui_*` |
| 服务端 | `server/*`、`tests/test_server_*.gd`、`data/server_config.json` 数值 |
| 应用壳与联网客户端 | `scripts/app/*`、`scenes/*`、`export_presets.cfg`、`web/*`、`tests/test_app_*.gd`、`.gitignore` |
| 主 Agent（集成） | `docs/*`、`scripts/net/serde.gd`、`tests/run_all.gd`、`tests/test_integration*.gd`、`README.md`、`scripts/battle_main.gd` 的移除 |
