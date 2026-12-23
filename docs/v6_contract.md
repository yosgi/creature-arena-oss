# 接口约定 v6：随机 AI 挑战与孵蛋（实现用）

更新：2026-10-21。产品规则以 [随机 AI 挑战与孵蛋交接](egg_hatching_progression.md) 为准；本文件固定各实现方之间的接口，供并行开发。v5 中战斗、触摸、图鉴、孵化器、时间下限与多标签可靠性的约定继续有效（[v5_contract.md](v5_contract.md) 第 1–3 节）；v5 第 4 节（关卡 / 每日 / 首通奖励源）与第 5 节（`coop_story` 关卡资格）被本文件取代。

## 1. 难度与品质分

- 难度 id：`easy` / `normal` / `hard`（顺序固定）。品质分：easy 0、normal 1、hard 2。
- 每次**胜利** +1 印记并记录该场品质分；第 3 次胜利在同一存档事务中：写入奖励源、按三场品质分之和查概率表抽稀有度 → 在该池未拥有进化线中抽取（无空蛋规则、稀有保底、纪念蛋与 v5 相同）→ 生成蛋 → 清空待计品质分、`egg_marks` 归 0、`egg_awards_count` +1、更新 `rare_drought`。
- 概率表放在 `data/egg_pools.json` 新键 `quality_weights`（不在 UI 硬编码）：

```json
"quality_weights": [
  {"min": 0, "max": 1, "weights": {"common": 0.70, "uncommon": 0.25, "rare": 0.05}},
  {"min": 2, "max": 3, "weights": {"common": 0.60, "uncommon": 0.30, "rare": 0.10}},
  {"min": 4, "max": 5, "weights": {"common": 0.50, "uncommon": 0.35, "rare": 0.15}},
  {"min": 6, "max": 6, "weights": {"common": 0.40, "uncommon": 0.40, "rare": 0.20}}
]
```

传说池权重恒为 0。孵化时长按实际抽中的稀有度（1 / 2 / 4 小时），纪念蛋 1 小时。蛋的抽取随机数沿用 `SHA-256(player_id:egg_awards_count)`。

## 2. 随机对手素材与生成（`data/pve_encounters.json` + `scripts/progress/pve_rules.gd`）

客户端单人与服务端合作共用同一个纯逻辑脚本（只 preload，无 `class_name`，无场景树依赖）。

```json
{
  "schema_version": 1,
  "content_version": "2026-10-21",
  "difficulties": {"easy": {"quality": 0, "power": 1}, "normal": {"quality": 1, "power": 3}, "hard": {"quality": 2, "power": 5}},
  "templates": [
    {"id": "forest_swarm", "difficulty": "easy", "npc_name_key": "progress.npc.bug_catcher",
     "team": ["caterpie", "weedle", "paras"], "tactics_profile": "default", "tactics_enabled": true, "terrain": "grass",
     "seat_bonus": {"start_stage": 1, "stat_mult": {"hp": 1.0, "attack": 1.0, "defense": 1.0}},
     "weight_solo": 1, "weight_coop": 1,
     "coop": [{"roster": ["caterpie", "weedle", "paras"], "profile": "default"}, {"roster": ["pidgey", "rattata", "spearow"], "profile": "default"}],
     "coop_seat_bonus": {"start_stage": 1, "stat_mult": {"hp": 1.0, "attack": 1.0, "defense": 1.0}}}
  ]
}
```

- `team` / `coop[*].roster`：3 个**家族 id**（战斗配置中的 creature id，即阶段 1 的 family_id）。`terrain`：`""` / `grass` / `water`（开局由对手方展开）。`weight_coop` 为 0 或缺少 `coop` 的模板不进合作池。
- `seat_bonus`：`start_stage`（1 起，超出该线最大阶段时夹到最大阶段）、`stat_mult` 各项夹在 **[1.0, 1.25]**。困难主要靠更好的画像、阵容配合与进化阶段，不靠翻倍 HP。
- 每个难度单人模板 ≥ 4 个、合作模板 ≥ 3 个；每个模板阵容覆盖至少 2 种属性；不得生成对初始三只（妙蛙种子 / 小火龙 / 杰尼龟）全员被克制的组合（内容校验检查）。
- `PveRules` 静态接口：
  - `DIFFICULTIES: Array[String]`、`QUALITY: Dictionary`（难度 → 品质分）。
  - `load_data(path := "res://data/pve_encounters.json") -> Dictionary`：`{ok, data, issues: Array[String]}`。
  - `validate(data, known_families: Dictionary) -> Array[String]`：问题列表，空则合法。
  - `run_seed(player_id: String, seq: int) -> int`：`SHA-256("pve:%s:%d")` 取前 8 字节，清最高位得 63 位正整数。
  - `pick(data, difficulty: String, mode: String, seed: int, avoid_template_id: String = "") -> Dictionary`：`mode` 为 `"solo"` / `"coop"`；按权重用 `seed` 确定性抽取（只用自己的 `RandomNumberGenerator`），可抽到多个模板时避开 `avoid_template_id`。返回 `{template_id, difficulty, npc_name_key, terrain, quality, solo: {team, profile, tactics_enabled, seat_bonus}, coop: [{roster, profile, seat_bonus}, {…}]}`；无可用模板时 `{}`。
  - `quality_sum_weights(pools_quality_weights: Array, quality_sum: int) -> Dictionary`：取概率表行。
- 文案：遭遇名用 `npc_name_key`（复用 `progress.npc.*`），新增 NPC 名放 `data/i18n/content.json` 的 `pve.npc.<id>`（如需要）。

## 3. 战斗核心：席位加成（`match` 参数扩展）

`BattleSim.new(config, seed, draw_seeds, match)` 的 `match.seats[i]` 可选：

- `start_stage: int`：该席位所有单位以此进化阶段登场（夹到 [1, 该单位 max_stage]），HP 按新阶段满血，体型 / 招式 / 绝招按阶段生效；仍可继续进化。
- `stat_mult: {hp, attack, defense}`：在阶段倍率之后乘上，各项夹 [1.0, 1.25]；非法值忽略并记 `match_issues`。

快照中的单位数值即最终值，镜像无需理解加成。缺省与旧行为完全一致（1v1 / 2v2 回归必须不变）。

## 4. 存档 v3（`scripts/progress/save_store.gd` 等）

`schema_version` = 3，主键 / 备份键名不变，v2 全部字段保留。新增：

| 字段 | 说明 |
| --- | --- |
| `pending_win_quality: [int]` | 长度恒等于 `egg_marks`（0–2），每项 0–2 |
| `pve_run_seq: int` | 已签发的单人对局序号（单调递增） |
| `pve_settled_seq: int` | 已结算的最大单人序号；`seq <= pve_settled_seq` 的对局永不再发奖 |
| `active_run: {run_id, seq, difficulty, seed, template_id, started_at_utc} \| null` | 进行中的单人对局；刷新后恢复同一场 |
| `last_template: {difficulty: template_id}` | 避免同难度连续两场相同模板 |
| `rewarded_run_ids: [source_id]` | 最近 256 个已发奖源（`pve:<run_id>` / `coop:<battle_id>`），只作显示 / 额外防重；**幂等不依赖它** |
| `pve_stats: {difficulty: {wins, losses, abandons}}` | 统计 |

- 奖励源：单人 `pve:<run_id>`；合作 `coop:<battle_id>`（每个玩家自己的存档，席位隐含）。蛋的 `source_reward_id` 用同一字符串。
- 幂等：单人只有 `active_run.run_id` 能结算，结算事务内清空 `active_run` 并把 `pve_settled_seq` 设为该 `seq`；合作以 `pending_coop_results[].settled` + 服务端 ack 删除记录为准，`rewarded_run_ids` 兜底。
- v2 → v3 迁移：保留 `egg_marks`、蛋、计时、保底、解锁、队伍、已遇见；`pending_win_quality` 补 `egg_marks` 个 0；`stage_clears`、`claimed_egg_sources`、每日相关字段原样保留为历史（不再用于资格 / 奖励）；`pve_*` 置 0、`active_run` null；首次进入提示一次“AI 挑战改为难度随机”（tip id `pve_intro`）。v1 档先按 v5 规则升到 v2 再升 v3。旧记录不转换成胜场。

## 5. 进度服务接口（`scripts/progress/progress_service.gd`，UI 与房间客户端调用）

删除：`stage_ids`、`stage_state`、`stage_info`、`missing_requires`、`begin_stage`、`settle(stage_id, …)`、`next_challenge`、`daily_*`、`coop_eligible`、`can_play_stages`。新增 / 调整：

- `can_play_pve() -> bool`（写者且存档可写）。
- `pve_difficulties() -> Array[String]`；`quality_of(difficulty) -> int`。
- `pending_win_quality() -> Array`；`egg_odds(quality_sum: int) -> {common, uncommon, rare}`；`next_egg_odds(difficulty) -> {common, uncommon, rare}`（若本场以该难度获胜且凑满 3 场时的概率；不足 3 场时按“剩余场次都以该难度获胜”估算），供 UI“难度越高稀有越多”的详情。
- `active_run() -> Dictionary`：空或 `{run_id, difficulty, template_id, started_at_utc, encounter}`（`encounter` 为 `PveRules.pick` 的结果）。
- `begin_pve(difficulty) -> {ok, error, run_id, battle_id, difficulty, seed, encounter, player_team, resumed}`：
  - 已有同难度 `active_run` → 原样返回（`resumed: true`，同一种子 / 敌队）。
  - 已有其他难度的 `active_run` → 记为放弃（`abandons` +1，不发奖）后签发新的。
  - 新签发：`seq = pve_run_seq + 1`，`run_id` = `store.new_id()`，`seed = PveRules.run_seed(player_id, seq)`，`pick(…, "solo", seed, last_template[difficulty])`，**先写盘**再返回（写盘失败返回 `save_failed`，不开战）。`battle_id` 等于 `run_id`。
  - 错误码：`other_tab_active`、`bad_difficulty`、`no_encounter`、`save_failed`。
- `abandon_pve() -> {ok, error}`：清空 `active_run`（不发奖）。
- `bind_battle(run_id, sim) -> bool`（同 v5，只认本地核心实例）。
- `settle_pve(run_id, sim) -> {ok, error, retryable, won, already, mark_gained, egg_marks, pending_quality: Array, quality, egg: {egg_id, tier, duration_sec} | {}, source_id}`：胜负以绑定的 sim 为准；失败也清空 `active_run`（`losses` +1）。写盘失败 `retryable: true`，保留待重试（`retry_unsettled` 照旧）。
- `take_unshown_rewards() -> [{source_id, kind: "pve" | "coop", difficulty, quality, mark_gained, egg}]`。
- 合作：`remember_coop_claim({room_id, battle_id, seat, difficulty, claim_token})`、`pending_coop_claims()`、`ack_coop_claim(token)`、`settle_coop(result)`（result 为服务端 `coop_result` 加 `claim_token`）。只在 `winner_team == "A"`、`reason ∈ {knockout, time_limit}`、`rewardable == true` 时发奖；品质分取 `result.difficulty`（非法难度 → 不发奖，reason `bad_difficulty`）。幂等键 `coop:<battle_id>`。
- `pve_stats() -> Dictionary`。孵化 / 图鉴 / 编队 / 导入导出 / 设置接口不变。

## 6. 单人界面（`scripts/app/*`）

- 单人中心：三个大按钮 **简单 / 普通 / 困难**（各显示推荐强度与“品质 +0 / +1 / +2”），上方显示孵蛋进度 `x/3`（含已计场次的难度点）与“难度越高，稀有蛋机会越高”，可展开查看概率（来自 `next_egg_odds`）。有 `active_run` 时对应按钮显示“继续上一场”，另有“放弃这一场”。保留孵蛋、编队、图鉴、立即练习（不计进度）、导出 / 导入。删除关卡列表、每日挑战、`stage_select_screen.gd`。
- 点难度 → `begin_pve` → 对手预览页（本次 NPC 名、敌队 3 只头像与名字、地形、难度、“胜利 +1 孵蛋印记”）→ 开战 / 返回（返回不放弃，`active_run` 保留）。
- 单人中心发出信号 `start_pve(difficulty: String)`（替代 `start_stage`）；`SoloSession.setup_pve(progress, begin_result)` 用 `encounter.solo` 构造对手席位（含 `seat_bonus` 写入 `match.seats`、`terrain` 开局由对手展开、`profile` / `tactics_enabled`）。结算横幅：“孵蛋进度 2/3：再赢 1 场获得蛋”或获得的蛋（稀有度 + 星数 + 时长）。
- 文案在 `data/i18n/progress.json`。360 CSS px 竖屏一屏内可见三档按钮；列表用 `touch_list`。

## 7. 房间协议 v5：合作随机挑战（`mode: "coop_pve"`）

`protocol_version` = **5**（v4 客户端收到 `version_mismatch`）。`coop_story` 删除；1v1 / 2v2 不变。

- 建房：`POST /api/rooms {protocol_version: 5, mode: "coop_pve", difficulty, team: [3 family]}` → 201，正文同 v4，另带 `difficulty`、`roster`。加入：`POST /api/rooms/join {protocol_version: 5, invite_token, team}`。错误：`invalid_difficulty`、`invalid_team`、`room_full`、`mode_unavailable`。
- 无资格检查：`ready {ready: bool}`（v4 的 `eligible` 被忽略）。新 WS 意图 `set_difficulty {difficulty}`（仅房主；开战前与 `finished`（换难度再来一局）可用，倒计时中会取消倒计时；成功后两人 ready 与重赛票清零；`playing` / `closed` 拒绝 `invalid_state`，另有 `not_host` / `invalid_difficulty`）。`coop_result.difficulty` 恒为该局开战时的难度，结果页只读 `coop_result`。`set_team` 同 v4。
- RoomState：`difficulty`；`encounter`：开战前 `null`，开战时服务端用自己的随机数与 `PveRules.pick(data, difficulty, "coop", seed, 上一场模板)` 生成，之后为 `{template_id, npc_name_key, terrain}`；AI 伪席位 `b1` / `b2` 的 `roster` / `profile` 在开战前为 `[]` / `""`，开战后为本场阵容。重赛重新生成。
- `start`：`match_seq`、`battle_id`、本席位 `claim_token`、`difficulty`、`encounter`。
- `coop_result`：`{room_id, battle_id, match_seq, difficulty, template_id, winner_team, seat, side, reason, battle_reason, rewardable, finished_at_utc}`；`rewardable` = A 队胜且该席位正常打完（不变）。持久化、`/api/coop/result`、`/api/coop/ack` 同 v4（请求体 `protocol_version: 5`）。
- 服务端日志与持久化仍不得出现任何令牌明文。

## 8. 文件归属（并行实现）

| 实现方 | 文件 |
| --- | --- |
| A 对手内容与核心加成 | `data/pve_encounters.json`、`scripts/progress/pve_rules.gd`、`scripts/battle/{battle_sim,battle_unit}.gd`（仅席位加成）、`data/battle_config.json`（仅 `tactics_profiles`）、`data/i18n/content.json`（仅 `pve.*`）、`tests/progress/test_pve_rules.gd`、`tests/battle/test_pve_balance.gd`（统计工具，不进总控）、`tests/battle/test_battle_v5.gd`（仅追加加成用例）、`docs/pve_encounters.md` |
| B 进度与存档 v3 | `scripts/progress/{save_store,progress_service,egg_rules,content_index,writer_lock}.gd`、删除 `scripts/progress/daily_rules.gd`、`data/egg_pools.json`、`tests/progress/test_eggs.gd`、`tests/test_progress_{save,service,content,interleave}.gd` |
| C 单人界面 | `scripts/app/{solo_hub_screen,solo_session,save_dialogs,egg_screens,egg_ui,egg_reveal,pokedex_screen,team_picker_screen,battle_screen}.gd`、新 `scripts/app/pve_preview_screen.gd`、删除 `scripts/app/stage_select_screen.gd`、`data/i18n/progress.json`、`tests/app/test_progress_ui.gd`、`tests/app/test_eggs_ui.gd`、`tests/app/test_touch_screens.gd`、`tests/app/test_pokedex.gd`、`tests/app/test_team_picker.gd` |
| D 服务端 | `server/*`、`data/server_config.json`、`tests/test_server_*.gd`、`tests/support/server_stub_sim.gd`、`docs/server_runbook.md`、`docs/net_protocol.md` |
| E 房间客户端 | `scripts/app/{room_screen,remote_session,room_api,battle_socket,app_settings,app_main,menu_screen,app_errors}.gd`、`data/i18n/{app,common}.json`、`tests/app/test_app_{coop,net,sessions,settings}.gd`、`tests/app/test_integration.gd` |
| 主 Agent | 本文件、`tests/run_all.gd`、`README.md`、`data/npc_stages.json`（全部引用移除后删除）、字体子集、`data/i18n/{battle,pokedex,moves}.json` |

跨方需要的改动：先在自己的文件里按本约定实现，若必须动他方文件，在汇报中写明由主 Agent 协调，不直接改。
