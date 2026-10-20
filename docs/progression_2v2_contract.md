# 接口约定 v4：席位与队伍、单人进度存档、四席位房间、恢复票据、部署排空

**养成规则更新（2026-10-21）**：本文件中 NPC 关卡、`first_clear_reward.unlock`、首通直接解锁及对应存档／测试规则，已由 [随机 AI 挑战与孵蛋交接](egg_hatching_progression.md) 取代。实现时以该文件为准；本文件的 2v2 战斗与房间协议背景仍可参考。

**待实现的下一轮合同**：双人合作剧情是“两名真人 + 两名服务器 AI”的独立模式，不能按下文四人 PvP 的席位映射解释；见 [下一轮战斗与手机体验交接](next_combat_mobile_handoff.md) 第 8 节。协议升级与奖励结算以该节为目标，下文仍描述当前线上 v3 协议。

更新：2026-10-20。实现 [单人进度与 2v2 交接](progression_2v2_handoff.md) 前固定的数据模型与协议。与 [战斗系统接口约定](battle_contract.md)（v3 节）、[联网协议](net_protocol.md) 冲突时以本文为准；未提及的约定继续有效。改名字或字段须同步所有使用方。总体约束不变：不用 `class_name`、preload 单向依赖、核心不依赖 Node、所有数值在 `data/*.json`、玩家可见文字走 `Loc.t`。

## 1. 战斗核心：席位（side）与队伍（team）

- 构造：`BattleSim.new(config, rng_seed, draw_seeds := {}, match := {})`。`match` 为空 = 旧版 1v1（席位 `player` / `opponent`，队伍取 `config.teams`）。否则：
  ```
  match = { "mode": "1v1" | "2v2",
            "seats": [ {"side": "player", "team": "A", "roster": ["pikachu","squirtle","bulbasaur"]}, … ] }
  ```
  1v1 席位固定为 `player`（A）/ `opponent`（B）；2v2 为 `a1`、`a2`（A）与 `b1`、`b2`（B）。`roster` 为 3 个 creature id（进化线初始形态）。`draw_seeds` 按席位给。
- 新公开字段 / 方法：`sides: Array[String]`（席位顺序）、`mode`、`team_of(side) -> String`、`teammates(side) -> Array`（不含自己）、`enemy_sides(side) -> Array`、`team_sides(team) -> Array`。`teams`（side → unit ids）、`active`、`energy` 以外的所有按 side 的字典（资源、手牌、冷却、绝招）都按席位独立。
- **每席位**：独立的 3 只宝可梦、主战、手牌、精灵球、抽牌进度、专属绝招；只能对**自己**的宝可梦出牌（首版）。
- **每队**：同时最多 1 只助战伙伴（`partner_of_team(team) -> unit_id`；本队已有伙伴时任一队员打伙伴牌被拒 `partner_active`）。己方（同队）技能、投射物、绝招区域不伤害队友；AI 目标只选敌队在场单位（主战 + 伙伴），taunt 优先。
- **胜负**：一队所有席位的宝可梦都倒下 → 该队负。`winner_team`：`"A"` | `"B"` | `"draw"`；`winner` 保持兼容：1v1 为获胜席位（`player` / `opponent`），2v2 等于 `winner_team`。超时按队伍剩余 HP 比例总和判定。
- 出生点：`arena.spawns_2v2`（`a1`、`a2`、`b1`、`b2` 各一点；伙伴偏移同 v3，按队伍方向）。1v1 继续用 `arena.spawns`。
- 视角：画面与 HUD 按**观察者所在队伍**翻转（B 队观察者旋转 180°，使本队在下方）。快照 `snapshot(viewer_side)`：公开全部席位的公开状态，只含观察者自己的手牌；`viewer_side` 为 `""` 时无手牌。
- 战术 AI：`set_tactics(side, enabled: bool, profile_id := "default")`；`config.tactics_profiles`（如 `default`、`aggressive`、`defensive`、`evolver`：出牌偏好与阈值），供 NPC 关卡使用；旧 `set_tactics_enabled` 保留为别名。
- 卡牌目标查询（供 HUD 显示"换上：<名字>"等）：`card_targets(side, card_id) -> Array`，元素 `{unit_id, creature_id, stage, ok: bool, reason: String}`（swap / partner 为本席位后备；evolve 为主战并附 `next_stage`；signature 为所属单位与招式；shield 为主战）。
- 事件：所有事件的 `side` 为席位 id；新增 `team` 字段（事件所属单位的队伍）可选；`battle_ended` 增加 `winner_team`。
- 1v1 默认构造（`match` 为空）的行为、事件与快照必须与 v3 完全兼容（现有测试应保持通过，除非明确随本约定修改）。

### 1.1 战斗核心实现补充（2026-10-20，与上文冲突时以本节为准）

- **match 解析**：`sides` 固定为规范顺序（1v1 `["player","opponent"]`，2v2 `["a1","a2","b1","b2"]`），与 `seats` 的书写顺序无关；同 tick 的倒地 / 伙伴退场 / 自动换人、战术 AI 与单位 AI 的更新都按此顺序，保证确定性。`seat.team` 必须等于规范队伍（`player`/`a1`/`a2` → A，`opponent`/`b1`/`b2` → B），不符时报错并按规范队伍处理；未知 creature id 报错后跳过；**阵容为空、不是数组或全部未知**时 `push_warning` 并回落默认阵容，不会产生空席位。所有校验问题同时记入 `sim.match_issues: Array[String]`（静态开关 `BattleSim.report_match_issues = false` 时只记录不打印，供测试非法输入）。**缺少的席位**（含只传 `{"mode": "2v2"}`）用 `BattleSim.default_roster(config, mode, side)` 补齐：`config.room_rosters[mode][side]` → 1v1 取 `config.teams[side]`，2v2 取同队 1v1 席位的 `teams`。静态辅助：`BattleSim.canonical_sides(mode)`、`BattleSim.canonical_team(side)`、`BattleSim.default_match(config, mode)`。`data/battle_config.json` 新增 `room_rosters: {"1v1": {player, opponent}, "2v2": {a1, a2, b1, b2}}`（两队镜像对称阵容）。
- **战术 AI 默认开关**：`match` 为空或 1v1 时保持 v3（`player` 关、`opponent` 按 `tactics.opponent_enabled`）；2v2 默认**全关**，由调用方 `set_tactics` 开启。`set_tactics` 遇未知 profile `push_warning` 并回退 `default`；`set_tactics_enabled` 只改开关、不改 profile。查询：`tactics_profile(side)`。
- **tactics_profiles**：每项可含 `decision_interval`、`swap_hp_threshold`、`shield_hp_threshold`、`evolve_min_hp`、`engaged_range`、`partner_defensive_hp`、`manual_multi_hits`、`matchup_swap`（bool）、`evolve_swap_cards`、`evolve_swap_min_hp`、`pokeball_reserve`（出牌后至少留下的球数，只约束进化 / 伙伴；绝招免费不受此阈值限制）、`priority`（`"evolve"` / `"partner"` / `"signature"` 的尝试顺序）、`description`（不参与逻辑）。合并顺序：`TacticsAI.DEFAULT_PARAMS`（= v3 常量）← `config.tactics` 的 `decision_interval` / `swap_hp_threshold` / `shield_hp_threshold` ← 画像。`default` 画像不覆盖阈值，行为与 v3 逐 tick 一致。首批 `default` / `aggressive`（绝招 → 伙伴 → 进化，满级单目标也手动放绝招）/ `defensive`（留 1 球、阈值更高、偏好肉盾 / 辅助伙伴）/ `evolver`（低血也进化、1 张进化牌即换上可进化后备）。
- **新增查询**：`partner_of_team(team)`、`team_has_alive(team)`、`same_team(a, b)`、`enemy_on_field_units(side)`、`allied_on_field_units(side)`（本席位在前）、`primary_enemy(side, from)`（1v1 = 对方主战；2v2 = 最近的敌方在场主战，战术 AI 用）、`team_hp_score(team)`、`winner_team`、`side_teams`（side → team）。`other_side(side)` 保留：1v1 不变；2v2 返回对位席位（a1↔b1、a2↔b2），只供需要单一对手的旧调用方，新代码用 `enemy_sides`。`BattleUnit.team`。
- **伙伴**：`partner` 字典仍按席位（side → unit id 或 ""），每队上限通过 `partner_of_team` 判定；`get_partner_targets(side)` 在本队任一席位已有伙伴时为空；抽牌权重的 `partner_weight_when_active` 同样按本队判断。主战倒地只提升**本席位**的伙伴。伙伴入场点：`arena.spawns_2v2` 中的主战点 + `partner_spawn_offset`，B 队席位偏移旋转 180°（`arena.set_side_flipped`）。
- **同队**：`apply_hit` 对同队目标直接返回 0（兜底）；投射物只与敌队单位碰撞（穿过队友）；绝招区域、`status`（target enemy）只作用于敌队；`heal` / `status`（self / ally）只作用于同队，单位 AI 的 `ally` 治疗 / 增益可选队友席位的在场单位（需在射程内，本席位单位行为同 v3）；伤害带来的抽牌进度只在攻击方与目标不同队时计算。
- **席位全灭但队友仍在作战（2v2）**：该席位 `active` 为 ""，资源与手牌冻结（不再蓄球 / 抽牌 / 回收），所有出牌校验返回 `owner_not_active`（在 `battle_over` / `card_not_in_hand` / `unknown_card` 之后判定）。对战结束判定按队伍：本队或敌队已无存活队员 → `battle_over`。不新增"席位出局"事件（由 `unit_fainted` 与 `active == ""` 推出）。
- **胜负与事件**：`_end` 统一按队伍；`battle_ended` 在 1v1 也带 `winner_team`（`winner` 仍为席位）。事件的 `team` 字段**只在 2v2** 附加（凡带 `side` 的事件，`team = team_of(side)`），1v1 事件字段与 v3 完全一致。
- **card_targets 细则**：签名 `card_targets(side, card_id, preview := false)`。`card_id` 可为手牌实例 id 或卡牌定义 id（`signature` 只能是手牌实例）；非本局席位、他人手牌实例、未知 id → `[]`。**定义 id 不在手中**时仍列出目标，但 `preview=false`（缺省）下每项 `ok=false`、`reason` 与 `can_play_card` 相同（`card_not_in_hand`，对战已结束为 `battle_over`）；`preview=true` 按"假设持有该牌"计算各目标（卡面 / 图鉴预览用）。元素另含 `name_key`（当前阶段名 key）；evolve 另含 `next_stage`、`max_stage`、`next_name_key`（已满级时 `next_stage = max_stage`，reason `max_stage`）；signature 另含 `move_id`（ok 以"在所属单位位置施放"计算）。swap / partner 列出本席位除主战外**全部**队员（roster 顺序）：倒地 → `ok=false, reason="fainted"`（**新 reason，需在 `common.json` 增加 `reject.fainted`**）；其余 reason 与 `can_play_card(side, card_id, {"unit_id": 该队员})` 完全一致（伙伴在场时 swap 对其为 `invalid_target`；队友有伙伴时 partner 为 `partner_active`；召回冷却 `partner_cooldown`；球不足 `insufficient_pokeballs`）。
- **快照**：顶层新增 `mode`、`side_order`（席位数组）、`side_teams`（side → team）、`winner_team`；`units.*` 新增 `team`；`sides` 含全部席位。`viewer_side` 不是本局席位时按 `""` 处理（无手牌）。`load_snapshot` 按 `mode` / `side_order` / `side_teams` 重建镜像的席位结构（因此可用 `BattleSim.new(config, 1)` 构造的 1v1 镜像载入 2v2 快照，反之亦然；不带这些键的旧快照视为 1v1），每次 `load_snapshot` 后镜像所有席位的战术 AI 都关闭（席位不变时也关闭）；席位结构变化（如 2v2 → 1v1）时删除旧席位在抽牌流、战术 AI、伙伴翻转、卡牌状态等按席位字典中的残留键，并清理已不存在单位的内部记录；`can_play_card(viewer_side, …)` 与 `card_targets(viewer_side, …)` 与服务端一致（有测试覆盖）。
- **随机流**：每席位一条抽牌流，标签 `"draw:<side>"`（2v2 为 `draw:a1` 等）；服务端应为每个席位传独立的 64 位密码学种子。
（客户端，`scripts/progress/`）

- 内容 id：图鉴条目用 `data/roster_001_100.json` 的 `forms[].id`（100 个）；可编队与解锁单位用**进化线 id**（`family_id`，取阶段 1 形态 id，44 个）。不用显示名称做主键。
- `data/npc_stages.json`：`{"schema_version": 1, "starter_families": [3 个 family id], "stages": [ {id, name_key, team: [3 个 family id], power, tactics_profile, requires: [stage id], first_clear_reward: {unlock: [family id…]}} ]}`。全新玩家从起始 3 只出发，沿 `requires` 必须能解锁全部 44 条进化线（内容校验测试）。NPC 只用现有战术 AI + profile，不复制战斗逻辑。
- 存档（JSON，本机持久存储；Web 用 `localStorage`，桌面用 `user://`）：
  ```
  { "format": "creature-arena-save", "schema_version": 1, "player_id": 随机 128 位 hex,
    "revision": 单调递增整数, "updated_at": UTC ISO8601（带 Z）,
    "unlocked": [family id], "seen": [form id], "stage_clears": {stage_id: {"first_clear_at": UTC}},
    "claimed_rewards": [reward id（= "stage:<id>:first_clear"）], "settled_battles": [最近 64 个 battle_id],
    "team": [3 个 family id], "settings": {language, sfx_volume, muted} }
  ```
  键：`creature_arena.save.v1`（主）与 `creature_arena.save.v1.backup`（最近一次校验通过的副本）。房间会话令牌、恢复票据**绝不**写入存档或导出文件。
- 写入顺序：内存修改 → 序列化 → 写主键 → 读回并校验（解析 + 字段校验 + revision 相等）→ 成功后写备份 → 才向 UI 返回成功。任何一步失败：UI 显示"本次进度无法保存"（可重试），内存状态不当作已保存。
- 读取：校验 format / schema_version / 字段类型；旧版本做迁移（`schema_version` 升级函数链）；未知 / 已移除的 id 丢弃或映射；主存档损坏 → 尝试备份并明确告知玩家；两者都坏 → 明确提示后从新档开始（不静默）。
- 多标签：写前读取存储中的 `revision`，若大于本标签加载时的基线 → 冲突：解锁 / 遇见 / 首通 / 已领取 / 已结算集合取并集，`team` 与 `settings` 以较新为准，`revision = max + 1`，并提示"已合并其他页面的进度"。
- 战斗结算幂等：开战时生成 `battle_id`；`settle(stage_id, battle_id, result)` 只由本地战斗核心的 `battle_ended`（且胜方为玩家）触发；`battle_id` 已在 `settled_battles` 或该关首通奖励已在 `claimed_rewards` → 不重复发放。顺序：写入结果 → 校验成功 → 再展示奖励。
- 导出 / 导入：导出为带 `format`、`schema_version`、`exported_at`、`checksum`（payload 的 SHA-256）的 JSON 文本（复制 / 下载）；导入前校验格式、版本、checksum 并二次确认覆盖。
- 图鉴三态（按 form）：未遇见 / 已遇见（在 NPC 对战中出现过，含对局内进化出的形态）/ 已解锁（所属进化线已解锁）。只有已解锁进化线的阶段 1 形态可编队。

## 3. 房间协议 v3（`protocol_version` = 3）

- 房间 `mode`：`1v1`（2 席位）或 `2v2`（4 席位），创建时由房主选定。席位 id：`s0`…`s3`（`s0` 为房主）。席位 → 战斗 side / team：1v1 `s0→player/A`、`s1→opponent/B`；2v2 `s0→a1/A`、`s1→b1/B`、`s2→a2/A`、`s3→b2/B`（按加入顺序依次填空位）。队伍首版为固定阵容（按席位取 `config.teams` 或 `config.room_rosters`），不做房间内自选。
- HTTP：`POST /api/rooms {protocol_version, mode}` → `{room_id, mode, seat, side, team, session_token, resume_ticket, invite_token, invite_path, ws_url}`；`POST /api/rooms/join {protocol_version, invite_token}` → `{room_id, mode, seat, side, team, session_token, resume_ticket, ws_url}`；新增 `POST /api/rooms/resume {protocol_version, resume_ticket}` → 同 join 的返回（**新的** session_token 与 resume_ticket；旧 session_token 立即作废、旧连接以 4000 关闭；被顶替的在线席位不触发全场暂停、不计 `pauses_used`，但宽限照常计时，防止借 `/resume` 拖住比赛）。RoomState 每个席位另有 `grace_left`（对战中离线席位距本队判负的剩余秒数）。错误码新增 `server_draining`（503）、`ticket_invalid`（401：未知 / 过期 / 已用 / 已撤销）、`room_not_found`（404）。
- RoomState：`{room_id, mode, state, protocol_version, seats: {s0: {joined, connected, ready, side, team, is_host, pauses_used}, …}, paused, pause_seat, grace_left, countdown_left?, result: {winner_team, reason}, rematch: {s0: bool, …}, draining: bool}`。状态机同 v1，但"双方"改为"全部席位"：全部席位已加入、在线并准备 → 倒计时；重赛须全部席位同意。
- 断线：任一席位战斗中断线 → 全场暂停（受 `max_pauses_per_seat` 限制），宽限到期 → 该席位所在**队伍**判负（reason `forfeit`）。等待室断线 → 取消准备，`seat_connect_timeout` 后释放席位。同凭证双连接：保留新连接，旧连接以 4000 关闭（客户端终止，不重连）。
- 恢复票据：与 session_token 分开的 32 字节随机令牌；服务端只存 SHA-256；有效期：席位在线期间不计时，断线后从断线时刻起算 `resume_ticket_ttl`（配置，默认 15 分钟），且不超过房间存在期；**单次使用**，每次 `/resume` 成功后轮换；`leave` 或席位释放时撤销。每次 `welcome` 不签发新票据（只在 create / join / resume 的 HTTP 响应中签发）。客户端只存 `localStorage`（键 `creature_arena.resume`，含 room_id、过期时间、ws_url），不进 URL、日志、单人存档或导出。页面启动顺序：`/join/<token>` → sessionStorage 中的会话 → 主菜单；localStorage 中有未过期的恢复票据时，主菜单显示"回到房间"，由玩家点击后才调用 `/resume`（不自动恢复，避免新开标签页把正在对战的旧标签页以 4000 顶下线）。票据记录可附带房主的 `invite_path`（服务端只存邀请令牌摘要，恢复后不再返回），以便恢复后继续分享 2v2 邀请。
- 服务器重启 / 房间不存在：hello 返回 `error room_not_found`（非致命错误码之外的终止码），客户端显示"房间已结束（服务器已更新或重启）"并提供"重新开房"，不无限重连；`/resume` 返回 `ticket_invalid` 或 `room_not_found` 时同样。
- 快照与事件按观察席位裁剪：手牌只发本人；私有事件（`card_drawn`、`signature_ready`、`card_recycled` 的卡面字段、`card_rejected`）只对本人完整。

## 4. 部署排空（Option A）

- `POST /api/admin/drain`：`{action: "drain" | "undrain", ts: Unix 秒, nonce: 32 hex, signature: SSH 签名（armored）}`。签名消息 = `"creature-arena-drain\n" + action + "\n" + ts + "\n" + nonce + "\n"`，命名空间 `creature-arena-drain`。服务端把消息与签名写入临时文件，执行 `ssh-keygen -Y verify -f <仓库根>/tools/ci/deploy_signers -I creature-arena-ci -n creature-arena-drain -s <sig>`（消息经 stdin），返回 0 才接受；`|now − ts| ≤ 300`；nonce 在 10 分钟内不可重用；文件不存在或验签失败 → 401，不泄露原因细节。每 IP 限频。
- 排空中：创建 / 加入 → 503 `server_draining`（客户端提示"服务器即将更新，请稍后再开房"）；恢复到已因排空关闭的未开战房间 → 404 `room_not_found`（正文带 `reason: "server_update"`）；尚未进入 `playing` 的房间关闭（客户端收到 `room_closed`，reason `server_update`）；`playing` 中的比赛继续到结束，结束后不允许重赛（`finished` 房间结果展示后关闭）。`/healthz` 增加 `draining`、`active_matches`（playing + countdown 数）。
- CI：`tools/ci/drain_server.sh` 用 `EC2_DEPLOY_SSH_KEY` 经 `ssh-keygen -Y sign -n creature-arena-drain` 签名并调用 drain，然后每 15 秒轮询 `/healthz`，`active_matches == 0` 后返回 0；超过 `DRAIN_TIMEOUT`（默认 30 分钟）→ 调用 undrain 并失败退出（不中断比赛）。`deploy.yml` 在"Deploy room server to EC2"之前调用它。新版本进程启动时总是非排空状态。`tools/ci/deploy_signers` 格式：`creature-arena-ci namespaces="creature-arena-drain" ssh-ed25519 AAAA…`；缺失时 drain 脚本立即失败并说明原因。

## 5. 文件归属（并行开发期间）

| 负责方 | 文件 |
| --- | --- |
| 战斗核心 | `scripts/battle/*`、`tests/test_battle_*.gd`、`data/battle_config.json`（新增 `arena.spawns_2v2`、`tactics_profiles`、`room_rosters`） |
| 服务端与部署 | `server/*`、`data/server_config.json`、`tests/test_server_*.gd`、`tests/server_stub_sim.gd`、`tools/ci/*`（含新 `drain_server.sh`；**不改 `receive_server_deploy.sh`，它已安装在 EC2 上**）、`.github/workflows/deploy.yml`、`docs/server_runbook.md`、`docs/continuous_deployment.md` |
| 单人进度 | `scripts/progress/*`、`scripts/app/{solo_hub_screen,stage_select_screen,pokedex_screen,team_picker_screen,save_dialogs}*.gd`、`scripts/app/solo_session.gd`、`data/npc_stages.json`、`data/i18n/progress.json`、`tests/test_progress_*.gd`、`tests/test_roster_100.gd`、`tests/test_team_picker.gd` |
| 房间客户端 | `scripts/app/{app_main,menu_screen,room_screen,remote_session,battle_socket,room_api,web_bridge,app_settings,app_errors,battle_screen}.gd`、`data/i18n/{app,common}.json`、`tests/test_app_*.gd` |
| 战斗表现 | `scripts/view/*`、`scripts/ui/*`、`data/i18n/battle.json`、`tests/test_view_*`、`tests/test_ui_*`、`tests/view_*`、`tests/ui_*`、`docs/mobile_battle_ui.md` |
| 主 Agent | 本文件与其他 docs、`scripts/net/*`、`scripts/i18n/*`、`tools/subset_cjk_font.py`、`tests/run_all.gd`、`tests/test_integration*`、`README.md` |

app_main / menu 的单人入口接线：单人进度方提供 `scripts/app/solo_hub_screen.gd`（信号：`start_stage(stage_id)`、`start_practice(team)`、`back_requested`）与 `scripts/progress/progress_service.gd`；房间客户端方在 `app_main.gd` 中预留 `show_solo_hub()` 并按单人方汇报接线，冲突由主 Agent 集成时处理。
