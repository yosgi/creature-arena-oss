# 战斗系统接口约定

更新：2026-10-19。战斗核心、场上 AI、战场画面、移动端 UI 并行开发前先约定的数据结构、事件和文件归属。改动本文件中的名字或字段须同步所有使用方。

## 总体约束

- Godot 4.7，GDScript，静态类型尽量写全。**不使用 `class_name`**；跨文件引用一律 `const X := preload("res://...")`，这样全新克隆不依赖 `.godot/global_script_class_cache.cfg`。依赖方向单向，禁止循环 preload：
  `battle_config ← battle_unit ← battle_arena ← unit_ai / tactics_ai ← battle_sim ← (view, ui) ← battle_main`。
  AI 文件拿到的 `sim` 参数用无类型或 `RefCounted`，避免反向 preload。
- 战斗核心（`scripts/battle/`）不依赖任何 Node、场景树、贴图或输入，可在 `godot --headless -s` 中独立运行。
- 时间推进：`advance(delta)` 累加真实时间，按 `sim.tick_rate` 固定步长调用 `step()`；单次 `advance` 最多补 10 步，防止卡顿后追帧爆炸。随机数只用 sim 自带的 `RandomNumberGenerator`，种子在构造时注入，同种子同输入结果必须完全一致。
- 所有数值来自 `data/battle_config.json`，代码中不得写死费用、伤害、时长。UI 文案用英文大写（默认字体可能缺 CJK 字形）。

## 坐标

- 战场世界坐标：原点左上，x 向右、y 向下，尺寸 `arena.size` = 480×576（15×18 格，每格 32）。玩家在下方，对手在上方。
- 画面层负责把世界坐标等比缩放进 HUD 给出的战场矩形，保持宽高比，四周留边。
- 朝向：`BattleUnit.facing` 为单位向量。八方向索引（与 PMD 精灵图行序一致）：0 下、1 右下、2 右、3 右上、4 上、5 左上、6 左、7 左下。换算函数放在 `scripts/view/sprite_library.gd` 的 `static func dir_index(v: Vector2) -> int`。

## 配置 `data/battle_config.json`

键名即契约，数值可调。主要段落：`sim`、`energy`、`commands`（swap / terrain 的 cost、cooldown、enter_delay）、`terrains`（neutral / grass / water：display_name、description、duration、type_multiplier、speed_multiplier、heal_per_second_pct）、`type_chart`（攻击属性 → 防守属性 → 倍率，缺省 1.0）、`damage`、`creatures`、`moves`（kind = `melee` | `projectile`；`vfx` 是画面层使用的贴图路径，核心忽略）、`teams`、`tactics`、`arena`（size、tile、spawns、obstacles 的 `rect` = [x, y, w, h]）。

伤害公式（核心实现，结果取整，下限 `damage.min`）：
`power × attack / defense × type_chart[move.type][target.type] × terrain.type_multiplier[move.type] × rng(1 ± variance)`

地形规则：改场地后 `duration` 秒自动回到 neutral。grass 让 grass 招式伤害 ×1.5，并让双方在场单位每秒回复 2% 最大 HP；water 让 water 招式 ×1.5、fire 招式 ×0.5，所有单位移速 ×0.8。

## 核心类

`scripts/battle/battle_config.gd`（RefCounted）
- `static func load_default() -> BattleConfig`、`static func from_dict(d: Dictionary) -> BattleConfig`（测试可传入修改后的字典）。
- 公开 `data: Dictionary` 及便捷访问：`creature(id) -> Dictionary`、`move(id) -> Dictionary`、`terrain(id) -> Dictionary`、`command(id) -> Dictionary`、`type_multiplier(atk_type, def_type) -> float`。

`scripts/battle/battle_unit.gd`（RefCounted）
- `id: String`（如 `player_0`）、`side: String`（`player` | `opponent`）、`slot: int`、`creature_id`、`display_name`、`type`
- `max_hp: int`、`hp: int`、`attack`、`defense`、`speed`、`radius`、`preferred_range`、`move_ids: Array[String]`
- `position: Vector2`、`facing: Vector2`
- `state: String`：`benched` | `entering` | `idle` | `seeking` | `approaching` | `retreating` | `attacking` | `hurt` | `fainted`
- `target_id: String`、`current_move_id: String`、`action_time_left: float`、`move_cooldowns: Dictionary`
- `is_alive() -> bool`、`is_on_field() -> bool`（entering 至 hurt 之间的状态）、`hp_ratio() -> float`

`scripts/battle/battle_arena.gd`（RefCounted）：尺寸、障碍、出生点、`resolve_move(from: Vector2, to: Vector2, radius: float) -> Vector2`（边界与障碍碰撞，沿障碍滑动）、`has_line_of_sight(a, b) -> bool`、`is_blocked(p, radius) -> bool`。

`scripts/battle/unit_ai.gd`：单个在场单位的寻敌 / 接近 / 保持距离 / 攻击决策；状态变化通过 sim 发 `ai_state_changed`。
`scripts/battle/tactics_ai.gd`：对手的换人 / 改场地简单规则（`tactics.opponent_enabled` 控制），只能调用 `sim.execute_command`，与玩家走同一条校验路径。

`scripts/battle/battle_sim.gd`（RefCounted）
```
func _init(config, rng_seed: int = 1)
var config; var arena
var tick_rate: int; var elapsed: float
var units: Dictionary          # unit_id -> BattleUnit
var teams: Dictionary          # side -> Array[String]，按 roster 顺序
var active: Dictionary         # side -> unit_id，无在场单位时为 ""
var energy: Dictionary         # side -> int
var cooldowns: Dictionary      # side -> { "swap": float, "terrain": float } 剩余秒数
var terrain: String            # neutral | grass | water
var terrain_time_left: float
var projectiles: Array         # 每项 Dictionary：id, move_id, owner_id, target_id, position, velocity
var is_over: bool; var winner: String   # "" | player | opponent | draw
func advance(delta: float) -> void
func step() -> void
func drain_events() -> Array          # 取出并清空自上次以来的事件
func can_execute(side: String, command: String, arg: String = "") -> Dictionary   # {ok, reason, cost}
func execute_command(side: String, command: String, arg: String = "") -> bool
func get_command_cost(command: String, arg: String = "") -> int
func get_active_unit(side: String)    # BattleUnit 或 null
func get_bench_units(side: String) -> Array
func other_side(side: String) -> String
```
命令：`("swap", "")`、`("terrain", "grass")`、`("terrain", "water")`。拒绝原因：`battle_over`（含任一方已无存活单位）、`insufficient_energy`、`cooldown`、`no_bench`（无可换的存活后备）、`swap_in_progress`、`same_terrain`、`unknown_command`。校验通过才扣能量、进冷却。

在场单位倒地后：若后备还有存活单位则自动派出（不扣能量），否则该方败北。超出 `match_time_limit`：按双方剩余 HP 比例总和判胜，相等为 draw。

## 事件

`drain_events()` 返回 Dictionary 数组，每项含 `type` 和 `time`（sim elapsed）。字段：

| type | 字段 |
| --- | --- |
| `battle_started` | — |
| `unit_spawned` | unit_id, side, creature_id, position |
| `ai_state_changed` | unit_id, state, target_id |
| `attack_started` | unit_id, target_id, move_id, windup |
| `projectile_launched` | projectile_id, unit_id, target_id, move_id, from, to |
| `projectile_ended` | projectile_id, move_id, position, hit(bool) |
| `damage` | source_id, target_id, move_id, amount, hp, max_hp, effectiveness, terrain_multiplier |
| `heal` | unit_id, amount, hp, max_hp |
| `unit_fainted` | unit_id, side |
| `unit_swapped` | side, out_id, in_id, forced(bool) |
| `energy_changed` | side, energy, delta, reason（hit_dealt / hit_taken / ally_fainted / command） |
| `command_executed` | side, command, arg, cost |
| `command_rejected` | side, command, arg, reason |
| `terrain_changed` | terrain, duration, by_side |
| `terrain_expired` | terrain（过期的那一种） |
| `battle_ended` | winner, reason（knockout / time_limit） |

画面与 UI 每帧既读 sim 状态（位置、HP、能量、冷却），也消费事件触发一次性反馈（受击、特效、提示文字）。

## 画面与 UI 接口

`scripts/view/arena_view.gd`（Node2D）：`setup(sim, sprites)`、`set_field_rect(rect: Rect2)`、`world_to_screen(p) -> Vector2`、`handle_event(ev: Dictionary)`。内部管理地形绘制、单位、投射物与特效，每帧读 sim。
`scripts/view/sprite_library.gd`（RefCounted）：按 `sprite_dir/AnimData.xml` 切帧，提供 idle / walk / attack / hurt / faint 五种八方向动画；目录或文件缺失时返回程序生成的占位图形（`placeholder_color`），`force_placeholders` 开关用于测试。

`scripts/ui/battle_hud.gd`（Control，全屏）：`setup(sim)`、`handle_event(ev)`、`get_field_rect() -> Rect2`；信号 `command_requested(command: String, arg: String)`、`restart_requested()`、`layout_changed(field_rect: Rect2)`。战场区域鼠标穿透。

`scripts/battle_main.gd`（`scenes/main.tscn` 根节点）：创建 sim、ArenaView、BattleHud，每帧 `sim.advance(delta)` → `drain_events()` → 分发给 view 与 HUD；HUD 的 `command_requested` 调 `sim.execute_command("player", ...)`。

## 实现后的补充约定（2026-10-19）

- `("swap", arg)` 的 arg 可为本方某个存活后备的 unit_id（对手 AI 用它指定换谁）；传 `""` 时按 roster 顺序取下一个存活后备。
- `get_bench_units(side)` 只返回存活的 benched 单位；倒地单位从 `teams` 读。
- 命令成功时事件顺序：`command_executed` → `energy_changed` → `unit_swapped` / `unit_spawned` / `ai_state_changed` 或 `terrain_changed`。地形到期只发 `terrain_expired`。
- `unit_spawned` 在开局和每次换上新单位时都发。
- 配置中没有受击硬直，核心不会把单位置为 `hurt` 状态；受击表现由画面层根据 `damage` 事件处理。
- `get_swap_target(side) -> String`：不带 arg 的 SWAP 将换上的单位 id，HUD 用它预告，保证与实际换上的一致。
- 投射物发出后即使发射方倒地或下场仍会命中并照常结算能量；目标下场会取消所有飞向它的投射物（换人可躲招）。双方同 tick 全灭判 draw。
- `match_time_limit` 必须大于 0；HUD 显示剩余时间倒计时。
- `damage.effectiveness`、`damage.terrain_multiplier` 为 float。sim 另有 `end_reason`（knockout / time_limit）。
- 单位 AI 的行为常量（保持距离比例、游走时长等）在 `unit_ai.gd` 顶部，不属于平衡数值。
- 配置用 FileAccess 读取，导出时须在 export filter 中包含 `*.json`；`AnimData.xml` 同理（仅本地素材）。

## 文件归属（并行开发期间）

| 负责方 | 文件 |
| --- | --- |
| 战斗核心 + AI | `scripts/battle/*`、`tests/test_battle_*.gd`、`data/battle_config.json` 数值（不改键名） |
| 画面与资源 | `scripts/view/*`、`tests/test_view_*.gd`、`tests/view_demo*` |
| 移动端 UI | `scripts/ui/*`、`tests/test_ui_*.gd`、`tests/ui_demo*` |
| 集成 | `scripts/battle_main.gd`、`scenes/main.tscn`、`tests/run_all.gd`、文档 |
