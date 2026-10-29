# 联网协议与房间服务约定

> **当前基线**：房间协议 v6（1v1、四人 2v2 PvP、双人合作随机挑战 `coop_pve`）。下面的版本说明从新到旧排列；更早的正文按历史保留，与新版说明冲突处以新版为准。

> **事件增量（2026-10-28，`protocol_version` 仍为 6）**：新增公开战斗事件 `status_no_effect {unit_id, side, status, source_id, move_id}`（状态招式被属性免疫拒绝，如寄生种子对草属性；防御性反馈，AI 不会主动对免疫目标施放，正常对局很少出现；字段语义见 [战斗系统接口约定](battle_contract.md)"事件增量：属性免疫"）。只扩充 `events` 内容，不改消息结构，服务端按席位过滤时原样发给全部席位。**不升协议版本**：客户端对 `events` 中的未知 `type` 一律忽略——`battle_socket` / `remote_session` 原样转发，`ArenaView.handle_event` 的 match 落到 `_: pass`，`BattleHud.handle_event` 无匹配分支，`SfxPlayer.resolve_event` 对未映射类型返回 ""（不播放），都不报错；旧客户端只是看不到"没有效果"提示。升版本会让所有在线旧客户端 `version_mismatch` 并强制刷新，收益不抵代价。

> **决胜战支援（2026-10-29，`protocol_version` 仍为 6，只增字段）**：新 WS 意图 `support {seq, kind, unit_id?}`（只在决胜战、只给失败方，ack 拒绝原因同 `BattleSim.can_support` 或 `not_supporting`）；服务端 → 本地运行的幸存者 `lane_support`；快照新增 `guests` 与 `support`；新事件 `support_used`、`support_failed`、`support_pokeballs_changed`。见 [双人冒险](coop_duel_adventure.md)。

> **合作本地对局与开场 VS（2026-10-29，`protocol_version` 仍为 6，只增字段）**：`hello.caps`（可选，`"coop_local_v1"`）、`start.lane`、`start.intro_left`、客户端 → 服务端 `lane` 进度、`play_card.tick`、服务端 → 客户端 `lane_mode`。合作每场开局（含补赛）服务端先停 `coop_intro_seconds`（默认 2.5 秒）不推进、不收出牌，客户端显示 VS。支持本地对局的客户端在本机运行自己那一局，服务端按进度重放并比对指纹，不一致即退回快照模式。完整约定见 [合作本地对局](coop_local_lanes.md)。旧客户端不带 caps，行为不变。

> **协议 v6 更新（2026-10-21，`protocol_version` = 6）**：战斗个性（[v7 合同](v7_unite_contract.md) 第 3.2 节第 7 条）。HTTP / WS 消息结构不变，只有快照与事件扩充：`units.*` 新增 `role`（改义为 UNITE 五定位）、`stance`、`move_style`、`form`、`identity_key`、`identity_state`、`shield_reduction`，`units.*.statuses.*` 新增 `source_id`，`projectiles[*]` 新增 `target_id`、`partner`，顶层新增 `zones` 与 `zones_next_id`；新事件 `identity_proc`、`zone_spawned`、`zone_expired`、`knockback`、`blink`、`ai_decision`。v5 客户端一律 `version_mismatch`；合作入口门槛 `COOP_MIN_PROTOCOL` 仍为 5。字段语义见合同“引擎实现说明”。

> **协议 v5 更新（2026-10-21，`protocol_version` = 5）**：合作模式改为**双人合作随机挑战 `coop_pve`**，`coop_story` 删除（v4 客户端一律 `version_mismatch`；用 v5 发 `mode: "coop_story"` → 400 `bad_request`）。1v1 / 2v2 不变。变化要点：
> - 建房 `POST /api/rooms {protocol_version: 5, mode: "coop_pve", difficulty: "easy"|"normal"|"hard", team: [3 个 family_id]}` → 201，正文另带 `difficulty`、`roster`；加入 `POST /api/rooms/join {protocol_version: 5, invite_token, team}`（响应同样带 `difficulty`、`roster`）。错误：`invalid_difficulty`、`invalid_team`、`room_full`、`mode_unavailable`（对手素材不可用时服务端 fail closed，只停用 coop_pve）。
> - 无资格门槛：`ready {ready: bool}`（v4 的 `eligible` 被忽略）。新 WS 意图 `set_difficulty {difficulty}`：仅房主；开战前（含倒计时，会取消）与一场结束后（`finished`）可用；难度变化时两人 `ready` / 重赛投票清零、`encounter` 回到 `null`；拒绝 `not_host` / `invalid_difficulty` / `invalid_state`。`set_stage` 删除（发了回 `error bad_message`）；`set_team` 同 v4。
> - RoomState（所有模式）：删除 `stage_id` 与 `seats.*.eligible`；新增 `difficulty`（非合作为 `""`）与 `encounter`：开战前 `null`，开战时由服务端用自己的 CSPRNG 种子调用 `PveRules.pick(data, difficulty, "coop", seed, 上一场模板)` 生成后为 `{template_id, npc_name_key, terrain}`；AI 伪席位 `b1` / `b2` 的 `roster` / `profile` 开战前为 `[]` / `""`、开战后为本场阵容。倒计时期间不公开对手；重赛重新生成且不与上一场同模板。
> - `start`（合作）：`match_seq`、`battle_id`、本席位 `claim_token`、`difficulty`、`encounter`。AI 席位的席位加成（`start_stage` / `stat_mult`）由服务端写入 match、核心生效，快照中的单位数值即最终值。
> - `coop_result`：`{room_id, battle_id, match_seq, difficulty, template_id, winner_team, seat, side, reason, battle_reason, rewardable, finished_at_utc}`（删除 `stage_id`、`eligible`）；`rewardable` = A 队胜且该席位正常打完（`knockout` / `time_limit`）。持久化、`POST /api/coop/result`、`POST /api/coop/ack` 同 v4（请求体 `protocol_version: 5`）。
> - 开局时抽不出合格对手（内容异常）：不开局，两席位收到 `{"t":"error","code":"encounter_unavailable"}`，准备清零。
> 完整约定见 [接口约定 v6](v6_contract.md) 第 7 节与 [服务端运行手册](server_runbook.md) 的“合作随机挑战 coop_pve”一节。
>
> **协议 v4（已被 v5 取代）**：新增双人合作剧情 `coop_story`（两名真人 a1 / a2 对服务端 AI b1 / b2）：建房 / 加入带 `stage_id` 与 `team`，`ready` 带 `eligible`，新 WS 意图 `set_stage` / `set_team`，`start` 带 `match_seq`（所有模式）与合作专用的 `battle_id`、本席位 `claim_token`，新消息 `coop_result`，新接口 `POST /api/coop/result` 与 `POST /api/coop/ack`（结算凭据持久化，服务重启后可取回）。战斗规则升到 v5（常驻换人牌、进化保留已损 HP、伙伴削弱、暴击与状态框架、原作招式库），`config_version` = 5。完整约定见 [接口约定 v5](v5_contract.md) 第 1、5 节（第 5 节已被 v6 第 7 节取代）。
>
> **协议 v3 更新（2026-10-20，`protocol_version` = 3）**：房间支持 1v1 / 2v2（四席位 `s0`–`s3`、A / B 两队）、恢复票据 `POST /api/rooms/resume`、服务器重启后的 `room_not_found` 终止码、部署排空 `POST /api/admin/drain` 与 `server_draining` / `room_closed(server_update)`。完整模型以 [接口约定 v4](progression_2v2_contract.md) 第 3、4 节为准，运行与部署见 [服务端运行手册](server_runbook.md)。下文 v1 / v2 正文中"host / guest、双方"等描述按"全部席位"理解；与 v4 约定冲突处以 v4 为准。

> **v3 更新（2026-10-19）**：`protocol_version` 升为 **2**（v3 规则与 v2 客户端不兼容，旧客户端会收到 `version_mismatch`）。消息格式不变；新卡牌（partner / evolve）仍走 `play_card`。快照与事件增加 v3 字段（见 [战斗系统接口约定](battle_contract.md) v3 节）。私有事件新增 `card_recycled`：发给对方时删除 `card_id`、`def_id` 与 `reason`（reason 可推出牌的种类），只保留 side 与 refund；回收时机本身仍可经 `hand_count` / `draw_progress` 推出张数，这是契约接受的公开信息。语言设置只在客户端本地，不进入任何消息。

更新：2026-10-19。实现 [模式与房间设计](modes_and_rooms.md) 的服务端、客户端共用约定。战斗规则与快照格式见 [战斗系统接口约定](battle_contract.md)。`protocol_version` 当前为 2（v3），见 `data/server_config.json`。

## 进程与部署形态

- 服务端是同一 Godot 项目的 headless 进程：`godot --headless --path . -s res://server/server_main.gd -- [--http-port=8080] [--ws-port=8081] [--web-root=build/web] [--public-ws-url=wss://example/ws] [--config=res://data/server_config.json]`。命令行参数覆盖 `data/server_config.json`。
- 一个进程内含：HTTP（房间 API + 网页静态文件 + `/join/<token>` 回落到 `index.html`）与 WebSocket（战斗连接）两个端口，房间与每个房间的 `BattleSim` 都在内存中。
- 生产环境由反向代理终止 TLS：`https://<domain>/` 与 `/api/*` → HTTP 端口，`wss://<domain>/ws` → WS 端口，并设置 `--public-ws-url`。本地开发直接用 `http://localhost:8080` 与 `ws://localhost:8081`。实际域名、证书与托管由部署时确定（未在本仓库实现）。
- 服务端不得把房主手机当权威：所有伤害、碰撞、抽牌、胜负只在服务端 `BattleSim` 计算。
- 日志为单行 JSON（`{"ts": UTC ISO8601, "level", "event", "room_id", ...}`），**不得记录 invite_token 与 session_token**。

## 标识与凭证

- `room_id`：16 字节随机 hex。`invite_token`：32 字节随机 hex（`Crypto.generate_random_bytes`），只能用于占据 guest 席位，一旦 guest 席位已被占用或房间关闭即失效。`session_token`：每个席位一个 32 字节随机 hex，用于 WS 鉴权与重连；与 invite_token 分开保存和校验，比较用定长比较。
- 席位：`host`（操控 `player` 方，屏幕下方）与 `guest`（操控 `opponent` 方，客户端翻转视角后同样显示在下方）。

## HTTP API（JSON，`Content-Type: application/json`）

所有响应带 `protocol_version`。错误响应：`{"error": code, "message": 英文说明, "protocol_version": 1}`。

| 方法 路径 | 请求 | 成功响应 | 错误 |
| --- | --- | --- | --- |
| `POST /api/rooms` | `{"protocol_version":1}` | 201 `{room_id, seat:"host", side:"player", session_token, invite_token, invite_path:"/join/<invite_token>", ws_url}` | 400 `version_mismatch`，429 `rate_limited`，503 `server_full` |
| `POST /api/rooms/join` | `{"protocol_version":1, "invite_token"}` | 200 `{room_id, seat:"guest", side:"opponent", session_token, ws_url}` | 400 `version_mismatch`，404 `invite_not_found`（未知或已过期），409 `room_full`，410 `room_closed`，429 `rate_limited` |
| `GET /api/rooms/<room_id>` | 头 `Authorization: Bearer <session_token>` | 200 `{room: RoomState}` | 401 `unauthorized`，404 `room_not_found` |
| `POST /api/rooms/<room_id>/leave` | 同上鉴权 | 200 `{room: RoomState}` | 401，404 |
| `GET /healthz` | — | 200 `{ok:true, rooms:n, protocol_version, config_hash?}` | — |
| `GET /`、静态文件、`GET /join/<token>` | — | 网页文件；`/join/*` 返回 `index.html` | 404 |

`ws_url`：配置了 `public_ws_url` 时用它，否则 `ws://<请求 Host 的主机名>:<ws_port>`。浏览器跨端口访问 API 时需要 CORS：对 `/api/*` 返回 `Access-Control-Allow-Origin: *`、允许 `Authorization, Content-Type` 头，并响应 `OPTIONS` 预检。

## 房间状态

`created → waiting_for_guest → both_joined → ready → countdown → playing → finished → closed`

- `created` 只在服务端内部瞬时存在；创建成功即 `waiting_for_guest`。
- guest 加入 → `both_joined`；任一方准备状态变化在 `both_joined` 内记录；双方都准备 → `ready` → 立即进入 `countdown`（`countdown_seconds`）→ `playing`。countdown 期间任一方取消准备或离开 → 回到 `both_joined` / `waiting_for_guest`。
- `playing` 中断线：若该席位暂停次数未超 `max_pauses_per_seat`，战斗暂停（不推进 sim）并通知另一方，宽限 `reconnect_grace` 秒；超过次数则不暂停、继续战斗。宽限内重连 → 恢复；宽限结束仍未回来 → 判该方弃权（`finished`，reason `forfeit`）。主动 `leave` 视同立即弃权。
- `finished`：双方都发 `rematch` → 重新初始化 sim 与随机种子 → `countdown`。任一方离开 → 另一方看到对手已离开，房间在双方都离开或 `room_idle_timeout` 后 `closed`。
- `waiting_for_guest` 中 host 离开或空等超过 `room_idle_timeout` → `closed`。`closed` 房间在内存中保留一段时间以返回 410，之后清除。
- RoomState：
```
{ room_id, state, protocol_version, countdown_left (秒, 仅 countdown),
  seats: { host: {joined, connected, ready, side:"player", pauses_used},
           guest: {joined, connected, ready, side:"opponent", pauses_used} },
  paused: bool, pause_seat: "", grace_left: 秒,
  result: {} | {winner_side, winner_seat, reason: knockout|time_limit|forfeit},
  rematch: {host: bool, guest: bool} }
```

## WebSocket 消息

文本帧，每帧一个 JSON 对象，经 `scripts/net/serde.gd` 编解码（Vector2 为 `{"__v2":[x,y]}`）。字段 `t` 为消息类型。

客户端 → 服务端：

| t | 字段 | 说明 |
| --- | --- | --- |
| `hello` | v, room_id, session_token | 连接后第一条；鉴权失败回 `error` 后关闭。重连同样发 hello。 |
| `ready` | seq, ready(bool) | 仅 both_joined / countdown 有效 |
| `play_card` | seq, card_id, target | 仅 playing 且未暂停；target 同战斗契约，point 为世界坐标 |
| `rematch` | seq | 仅 finished |
| `leave` | seq | 任意时刻 |
| `ping` | ts | 心跳，每 5 秒 |

服务端 → 客户端：

| t | 字段 | 说明 |
| --- | --- | --- |
| `welcome` | seat, side, room, last_seq | hello 成功；`last_seq` 为服务端已处理的该席位最大 seq |
| `room` | room | RoomState 变化时发 |
| `start` | seed_hidden(true), config_version, tick_rate, config_hash? | 进入 playing 时发；随后立即发完整 `snapshot`。`config_hash` 为服务端战斗内容指纹（含招式库，见 v5 契约），客户端与本地指纹比对判断内容是否一致 |
| `snapshot` | tick, state | `sim.snapshot(该席位 side)`，频率 `snapshot_hz`；重连后先发一次完整快照 |
| `events` | tick, events | 每个产生事件的 tick 发一次，已按席位过滤私有字段 |
| `ack` | seq, ok, reason | 对每个带 seq 的意图恰好一个 ack；重复 seq 返回缓存的同一 ack，**不会重复执行** |
| `paused` | seat, grace_left | 对方断线暂停 |
| `resumed` | — | 恢复 |
| `error` | code, message | `version_mismatch`、`unauthorized`、`bad_message`、`rate_limited`、`room_closed`、`hello_timeout`（非致命） |
| `pong` | ts | 回显 |

幂等与重放：每个席位的 `seq` 从 1 单调递增；服务端保存该席位已处理的最大 seq 及最近 64 个 ack。`seq <= last_seq` 的消息不执行，只重发缓存 ack（缓存外的回 `ok:false, reason:"stale_seq"`）。同一张卡第二次打出会因 `card_not_in_hand` 被拒绝。客户端重连后用 `welcome.last_seq` 决定下一条 seq。限流：每席位每秒超过 `max_messages_per_second` 条的消息丢弃并回 `error rate_limited`（ack 仍按 seq 规则）。

`play_card` 的 ack `reason` 与战斗契约的拒绝原因一致，另有 `not_playing`、`paused`、`stale_seq`。合作本地对局的出牌另有 `invalid_tick`，且 ack 在服务端重放到该 tick 时才发出，可能晚于出牌超时（见 [合作本地对局](coop_local_lanes.md)）。

## 实现后的补充约定（2026-10-19）

- 额外启动参数：`--bind=<地址>`，以及 `--<配置键>=值` 覆盖任意已有配置键。启动时检查 BattleSim v2 接口，缺失则非零退出。
- 被限流的消息直接丢弃：不执行、不回 ack、不占用 seq，每个窗口只回一次 `error rate_limited`；超过上限 5 倍断开连接。
- 非出牌意图的 ack 拒绝原因另有 `invalid_state`、`bad_message`、`opponent_left`。HTTP 通用错误：400 `bad_request`、404 `not_found`、405、408、413、431、501。
- host 开战前离开 → 房间关闭；guest 开战前离开 → 席位空出、旧凭证作废、同一邀请可再次加入；开战前或倒计时中断线 → 该席位取消准备。
- 平局 `result.winner_side = "draw"`、`winner_seat = ""`。每局开始（含重赛）重置 `pauses_used`。`room` 消息只在离散状态变化时发。
- 重连顺序：welcome（RoomState 已为恢复后状态）→ start（对战中）→ 完整快照 → 双方各收 `resumed`。
- 服务端发出 error / ack 后约 0.25 秒才关闭 WS（Godot 客户端在同一次 poll 中完成关闭握手会丢未读消息）。
- 服务端只保存令牌的 SHA-256；日志丢弃名含 token / authorization 的字段并把 64 位 hex 片段替换为 `[redacted]`。反向代理的访问日志需自行关闭或脱敏 `/join/<token>`，见 [服务端运行手册](server_runbook.md)。
- 客户端服务器地址解析顺序：`-- --server=<url>` > `data/client_config.json` 的 `api_base_url` > Web 版 `location.origin` > 桌面默认 `http://localhost:8080`。静态网页与房间服务分域部署（如 Cloudflare Pages + 独立后端）时填写 `api_base_url`，服务端已对 `/api/*` 开启 CORS。
- 服务端 WebSocket 为自研 RFC 6455 实现（不协商扩展 / 子协议），以便在握手阶段取得客户端 IP。配额：鉴权前连接 `max_pending_ws`、每 IP `max_ws_per_ip`、总数 `max_ws_connections`；TCP 接入后 `ws_hello_timeout`（3 秒）内须完成握手，握手后 `ws_auth_timeout`（10 秒）内须收到 hello，超时回非致命的 `error hello_timeout`（客户端按断线重连，`unauthorized` 只用于凭证校验失败）；鉴权前每连接最多 `ws_preauth_max_frames` 帧；已鉴权连接 `ws_idle_timeout`（30 秒）无入站帧视为断线；满额时淘汰最老的未鉴权连接，已鉴权连接不被淘汰。
- 消息先按连接限流再解码。只接受 ASCII 文本帧；含非 ASCII、`\u0000`、三位以上指数的数字或任何字段类型不符（target 非对象、point 非有限 Vector2、card_id 非字符串等）的消息一律 `bad_message`：鉴权前回 error 并关闭；鉴权后带合法 seq 的意图消耗该 seq 并回 `ack{ok:false, reason:"bad_message"}`，否则回 `error bad_message`。超过 16 KB 的消息以 1009 关闭。
- 容量：`max_rooms` 默认 60，每 IP 同时存活房间 `max_live_rooms_per_ip`（3）。席位 `seat_connect_timeout`（60 秒）内从未连上 WS：host → 房间关闭；guest → 释放席位、旧凭证作废、同一邀请可再加入。
- `ready` / `rematch` 要求双方在线才进入倒计时；倒计时结束时若一方离线则取消开局回到 `both_joined`；finished 中断线的席位清除准备与重赛投票。
- 对局种子为 63 位 CSPRNG；另为每方生成独立抽牌种子（`draw_seeds`），均不出现在任何消息与日志中。
- 经 Cloudflare 等 CDN 代理时用 `trusted_client_ip_header`（如 `CF-Connecting-IP`）与 `trusted_proxies` 取客户端 IP，仅对可信对端生效。
- 客户端：任何 play_card 的 `ack ok:false` 都在本地合成 `card_rejected`（同一 seq 只一次，并与服务端同 card_id 的 `card_rejected` 在 2 秒窗口内去重）。play_card 待确认超过 1.5 秒或收到 `error rate_limited` 即作废、不再重发，本地提示 `timeout`；被作废 seq 的迟到 ack 静默丢弃，以后续快照为准。seq 从不复用：重连后 `next_seq = max(next_seq, last_seq + 1)`。ready / rematch / leave 仍按原 seq 3 秒重发。
- 服务端以关闭码 4000（reason `replaced`）关闭被同一凭证顶替的旧连接；客户端收到 4000 进入终止状态，显示 "OPENED IN ANOTHER TAB"，清除本标签页凭证，不重连，也不发 leave（避免让另一标签页弃权）。
- Web 导出预设名为 `Web (Cloudflare Pages)`（沿用部署脚本 `tools/cloudflare/build.sh`）。

## 客户端应用流程（`scripts/app/`）

- 主菜单：`SOLO PRACTICE` 与 `PLAY WITH A FRIEND` 两个同等入口；Web 版若 URL 路径为 `/join/<token>` 则直接进入加入流程。
- 单人：本地 `BattleSim`（`tactics.opponent_enabled` 生效），不访问服务器；服务器不可用不影响。
- 双人：创建房间 → 等待页（房间状态、双方席位、准备、复制链接 / 系统分享、离开）→ 准备 → 倒计时 → 战斗 → 结果页（再来一局 / 离开）。错误页：链接失效、房间已满、版本不匹配、网络断开，均可返回主菜单。
- 远程战斗：客户端持有一个**不推进**的 `BattleSim` 镜像，收到 `snapshot` 时 `load_snapshot`；`events` 转发给画面与 HUD；HUD 的 `card_play_requested` 变成 `play_card` 消息。显示位置由画面层插值，投射物按速度外推。
- 凭证：Web 版把 `{room_id, seat, session_token, ws_url}` 存在 `sessionStorage`（每个标签页独立，刷新保留），刷新后自动尝试重连原席位；桌面版只在内存中保存。服务器地址：Web 版默认 `location.origin`，桌面版默认 `http://localhost:8080`，可用 `-- --server=<url>` 覆盖。
- Web 导出：`export_presets.cfg` 中 Web 预设，Compatibility 渲染、**单线程**（无 SharedArrayBuffer 依赖），导出到 `build/web/`（忽略不提交）；`html/head_include` 设 `<base href="/">` 以便 `/join/<token>` 路径下资源相对路径正确；排除 `server/*`、`tests/*`、`assets/pokemon/*` 与 `asset_library/*`。
