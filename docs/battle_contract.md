# 战斗系统接口约定（v2：手牌与三招制）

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
- `cards.signature`：charge_seconds（在场自然蓄满秒数）、on_damage_dealt_per_hp_ratio、per_hit_cap（命中加速）、cooldown_after_play。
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
- **伤害公式**：`power × attack / defense × type_chart × terrain.type_multiplier × (1 − shield) × rng(1 ± variance)`，取整，下限 `damage.min`。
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
