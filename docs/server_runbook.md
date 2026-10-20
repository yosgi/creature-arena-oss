# 房间服务端运行手册

更新：2026-10-21。实现 [联网协议](net_protocol.md)、[接口约定 v4](progression_2v2_contract.md) 第 3、4 节与 [接口约定 v6](v6_contract.md) 第 7 节中的权威服务端（headless Godot 进程）：房间协议 **v5**（`protocol_version` = 5；1v1、四人 2v2 PvP、**双人合作随机挑战 `coop_pve`**）、恢复票据、合作结算凭据（`claim_token` → `coop_result`，持久化，服务重启后可取回）、服务器重启处理与部署排空。代码在 `server/`，入口 `server/server_main.gd`。v4 及更早客户端（`protocol_version` ≤ 4）一律收到 `version_mismatch`；v4 的 `coop_story`（关卡 + 资格上报）已删除。

## 本地启动

```sh
godot --headless --path . -s res://server/server_main.gd -- \
  --http-port=8080 --ws-port=8081 --web-root=build/web
```

- HTTP：`http://localhost:8080`（房间 API、`/healthz`、网页静态文件、`/join/<token>` 回落 `index.html`）。
- WebSocket：`ws://localhost:8081`（战斗连接，任意请求路径均可，反向代理用 `/ws`）。
- `build/web/` 不存在时服务仍可启动：`/` 与 `/join/*` 返回一段说明页，其余静态路径 404。
- 启动时会实例化一次 `BattleSim` 校验 v2 接口（`play_card`、`snapshot` 等）；缺失则记录 `battle_core_unavailable` 并以非零码退出。核心未实现契约 1 节的 `match` 参数（`team_of` 等）时照常启动，但记录 `battle_core_2v2_unavailable`，创建 2v2 / coop_pve 房间回 400 `mode_unavailable`。
- 启动时读取合作随机挑战的内容（只读）：合法队伍成员来自 `data/roster_001_100.json` + `data/battle_config.json`，对手素材来自 `pve_encounters_path`（默认 `res://data/pve_encounters.json`），由客户端单人与服务端共用的 `scripts/progress/pve_rules.gd` 读取与校验。素材缺失 / 非 JSON / 校验不通过 / 规则脚本缺失 / 任一难度抽不出合格的合作对手时 **fail closed**：记录结构化日志 `coop_pve_unavailable`（`path`、`reason`、`issues` 条数、前 5 条 `first_issues`），只停用 coop_pve（建房回 400 `mode_unavailable`），1v1 / 2v2 照常；成功时记录 `coop_pve_ready`（`path`、`content_version`、各难度合作模板数 `templates`）。随后加载合作结算凭据文件（见“合作结算凭据持久化”），`server_started` 日志带 `modes`、`coop_results`（已加载记录数）与 `coop_results_path`（绝对路径）。
- 停止：Ctrl+C 或结束进程。房间全部在内存中，重启即丢失（进行中的对局会断开）；部署前用排空避免中断对局，见“部署排空”。合作结算凭据在磁盘上，重启不丢。
- 健康检查：`curl http://localhost:8080/healthz` → `{"ok":true,"rooms":n,"draining":false,"active_matches":m,"protocol_version":5}`。`rooms` 为未关闭房间数；`active_matches` 为 playing + countdown 房间数（含 coop_pve）。另有 `config_hash`（战斗内容指纹，含 `data/moves_canon.json`）：部署冒烟时与本地 `BattleConfig.load_default().fingerprint()` 比对，不同说明服务端与网页的招式库 / 数值不一致。

测试（不要加 `--import` / `--editor` / `--export`）：

```sh
godot --headless --path . -s res://tests/test_server_rooms.gd      # 桩战斗核心，1v1：API / 状态机 / 幂等 / 限流 / 重连 / 静态文件 / 日志
godot --headless --path . -s res://tests/test_server_real_core.gd  # 真实 BattleSim：1v1 主流程 + 2v2 四席位（核心需实现 match 参数）
godot --headless --path . -s res://tests/test_server_abuse.gd      # 对抗性：坏帧 / 洪泛 / 连接耗尽 / 每 IP 上限 / 席位释放 / 重赛离线 / 种子
godot --headless --path . -s res://tests/test_server_v3.gd         # 协议 v3 起：2v2 四客户端全流程、断线暂停与队伍判负、双连接 4000、
                                                                   # 恢复票据、服务器重启、排空端点验签、drain_server.sh 跑通
godot --headless --path . -s res://tests/test_server_coop.gd       # 协议 v5 coop_pve：素材 fail closed、难度 / 队伍校验、set_difficulty、每场随机对手
                                                                   # （开战才公开、重赛重抽不重复、席位加成 / 地形透传）、胜负 / 断线 / 离开、
                                                                   # coop_result 字段与隐私、claim 接口、重启后取回、ack、过期、并存回归
```

`test_server_rooms.gd` / `test_server_real_core.gd` 占用 18080–18085 端口（`test_server_real_core.gd` 另跑真实核心 + 生产素材的 coop_pve：席位加成作用在 AI 单位、两个 AI 同时行动），`test_server_abuse.gd` 占用 18086–18089，`test_server_v3.gd` 占用 18092–18095 与 19080/19081（`drain_server.sh` 对本地实例），`test_server_coop.gd` 占用 18100–18105（对手素材用测试自己写到 `user://test_server_pve_encounters.json` 的夹具，经配置 `pve_encounters_path` 指给服务端）；测试服务端的合作结算文件按端口写到 `user://test_coop_results_<port>.json` / `user://test_coop_store_*.json`，结束时删除，不碰本机的 `user://coop_results.json`；都自带整体超时（150 秒），结束时关闭所有端口，并断言全程零引擎 error / warning。`test_server_v3.gd` 需要本机有 `ssh-keygen`（OpenSSH ≥ 8.2，支持 `-Y sign/verify`）、`bash`、`curl`、`python3`；它在 `user://server_v3_keys/` 生成临时 ed25519 密钥与临时 allowed_signers（经配置 `deploy_signers_path` 指给服务端），结束时删除，不读写 `tools/ci/deploy_signers`。

## 命令行参数

| 参数 | 说明 |
| --- | --- |
| `--config=<path>` | 配置文件，默认 `res://data/server_config.json` |
| `--http-port=` / `--ws-port=` | 端口 |
| `--web-root=` | 网页目录；相对路径相对项目目录，也可用绝对路径或 `res://` |
| `--public-ws-url=` | 返回给客户端的 `ws_url`（生产必填，如 `wss://game.example.com/ws`）；为空时用 `ws://<请求 Host>:<ws_port>` |
| `--bind=` | 监听地址，默认 `*`；与反向代理同机部署时用 `127.0.0.1`，不要把两个端口直接暴露到公网 |
| `--<配置键>=` | 配置文件中任意键都可覆盖，下划线写成连字符，如 `--reconnect-grace=20` |

未知参数或非数字的数值参数会直接报错退出（退出码 2）。

## 配置项（`data/server_config.json`，键名为契约，数值可调）

| 键 | 默认 | 作用 |
| --- | --- | --- |
| `protocol_version` | 5 | 与客户端不一致时 HTTP 400 / WS `version_mismatch`（v4 及更早客户端会收到明确的版本不匹配）。不可用命令行覆盖 |
| `snapshot_hz` | 15 | 每席位快照频率 |
| `countdown_seconds` | 3.0 | 全部席位准备后的倒计时 |
| `room_idle_timeout` | 600 | 等待室（有空席位或已满）无操作、结束后无操作的关闭时限；关闭的房间再保留同样时长返回 410，之后清除（邀请变 404） |
| `reconnect_grace` | 30 | 对战中断线的宽限：暂停期间、或暂停次数用尽后离线，超过宽限该席位所在**队伍**判负（`forfeit`） |
| `max_pauses_per_seat` | 3 | 每席位每局可触发全场暂停的次数；用尽后断线不再暂停（战斗继续），但宽限照常计时 |
| `max_messages_per_second` | 20 | 每席位 WS 消息上限（在解码之前计数，坏帧也算），超出丢弃并回 `rate_limited`；每连接每秒超过 5 倍帧数直接断开 |
| `max_rooms_per_ip_per_minute` | 10 | 每 IP 每分钟创建房间上限；加入尝试另计一份同样的上限（防邀请令牌穷举） |
| `max_rooms` | 30 | 未关闭房间的**负载单位**上限：1v1 计 1，2v2 与 coop_pve 计 `room_weight_2v2`；超出 503 `server_full`（容量估算见下） |
| `room_weight_2v2` | 3 | 2v2 与 coop_pve 房间的容量权重（2v2 实测约为 1v1 的 2.7 倍，coop 估算见下） |
| `max_live_rooms_per_ip` | 3 | 同一客户端 IP 同时存活（未关闭）的房间数上限，超出 429 `rate_limited` |
| `seat_connect_timeout` | 60 | 开战前（`waiting_for_guest` / `both_joined`）席位连续不在线超过这么多秒（从未连上 WS，或断线后未回来）：房主 `s0` → 房间关闭（`host_never_connected` / `host_left`）；其他席位 → 释放、回到 `waiting_for_guest`、凭证与恢复票据作废、同一邀请可再加入（`guest_never_connected` / `seat_disconnected`） |
| `resume_ticket_ttl` | 900 | 恢复票据有效期（秒）：自签发 / 最后一次使用起算；席位在线期间不过期，断线后从断线时刻起算；房间关闭即失效 |
| `drain_result_linger` | 30 | 排空中对局结束后保留结果的秒数，之后房间以 `server_update` 关闭 |
| `drain_max_seconds` | 2700 | 排空自动失效（dead-man switch）：每次 drain 请求把截止设为“现在 + 该值”，到期自动恢复开房（日志 `drain_expired`）。应大于 CI 的 `DRAIN_TIMEOUT` + 部署耗时 |
| `deploy_signers_path` | `tools/ci/deploy_signers` | 排空请求验签用的 allowed_signers 文件；相对路径相对项目（发布）目录。文件缺失 → 排空请求一律 401 |
| `ssh_keygen_path` | `ssh-keygen` | 验签所用 `ssh-keygen`（需 OpenSSH ≥ 8.2，支持 `-Y verify`；Ubuntu 20.04 起自带） |
| `max_admin_requests_per_ip_per_minute` | 10 | `/api/admin/drain` 每 IP 每分钟请求上限（所有请求都计，含 429 / 400 / 401）。没有全局配额；验签并发与排队上限见“部署排空” |
| `coop_results_path` | `user://coop_results.json` | 合作结算凭据文件（原子写；见“合作结算凭据持久化”）。生产建议用绝对路径，如 `--coop-results-path=/var/lib/creature-arena/coop_results.json` |
| `coop_result_ttl` | 604800 | 合作结算记录保留秒数（7 天，自对局结束起算）；到期后 `/api/coop/result` 回 404，定期（每 60 秒）与启动时清除 |
| `coop_result_max_records` | 2000 | 结算记录条数上限（≈ 0.86 MB）；超出时先清除不可领奖（`rewardable: false`）的记录，再按到期先后清除（日志 `coop_results_capped`） |
| `max_coop_claims_per_ip_per_minute` | 30 | `/api/coop/result` 与 `/api/coop/ack` 合计每 IP 每分钟请求上限，超出 429 `rate_limited` |
| `pve_encounters_path` | `res://data/pve_encounters.json` | 合作随机挑战的对手素材（格式见 [v6 契约](v6_contract.md) 第 2 节，与客户端单人共用）。只在启动时读取一次；改内容需重启。不可用时只停用 coop_pve（见“本地启动”）。测试用 `user://` 夹具 |
| `max_ws_connections` | 512 | WS 连接总数上限 |
| `max_pending_ws` | 64 | 鉴权前（握手 + hello 完成前，含鉴权前就在关闭中的）WS 连接上限；满额时淘汰最老的未鉴权连接 |
| `max_ws_per_ip` | 8 | 每客户端 IP 的 WS 连接上限（含已鉴权）；满额时淘汰该 IP 最老的未鉴权连接，没有则拒绝（握手回 429） |
| `ws_hello_timeout` | 3.0 | TCP 接入后须在此秒数内完成 WebSocket 握手（裸连接占位防护） |
| `ws_auth_timeout` | 10.0 | 握手完成后须在此秒数内收到 hello；超时回非致命 `error hello_timeout` 并关闭，客户端按断线重连（不会丢失席位） |
| `ws_preauth_max_frames` | 4 | 鉴权前每连接最多接收的帧数（含控制帧），超出直接断开 |
| `ws_idle_timeout` | 30 | 已鉴权连接这么多秒没有任何入站帧视为断线（客户端每 5 秒 ping）；0 关闭 |
| `trusted_client_ip_header` | `""` | 可信对端时优先采用的客户端 IP 头，如 `CF-Connecting-IP`；空 = 用 `X-Forwarded-For` 最右项 |
| `trusted_proxies` | `""` | 除回环外额外信任的代理对端 IP，逗号分隔（精确匹配，不支持网段） |

已鉴权连接永远不会被淘汰，所以 `max_ws_connections` 应 ≥ `max_pending_ws` + 2 × `max_rooms` + 余量（默认 512 ≥ 64 + 60；按负载单位计，2v2 的 4 条连接对应 2 个单位，上限不变）。

代码内固定的防护上限（`server/http_server.gd`、`server/ws_server.gd`）：请求头 8 KB、正文 16 KB、请求读取超时 10 秒、写出无进展 30 秒、HTTP 连接 256（非可信对端单 IP 32）、WS 握手请求头 8 KB、单条 WS 消息 16 KB（超出以 1009 关闭）、WS 发送积压 1 MB 视为慢客户端断开、关闭握手等待 2 秒。

容量估算（`max_rooms` = 30 个负载单位）：

- 1v1（实测，Apple M1）：v3 战斗每次 step 约 175 µs（双方常驻伙伴约 195 µs），每份快照编码约 0.52 ms / 4.8 KB；每个对战中的 1v1 房间约 5.3 ms（30 Hz sim）+ 15.6 ms（15 Hz × 2 席位快照）≈ 21 ms CPU/秒，出站约 144 KB/s。
- 2v2（Apple M1 单线程实测，2026-10-20，含 serde 编码优化后）：每 step 约 360 µs（1v1 约 185 µs），每份快照编码约 0.45 ms / 8.7 KB（1v1 约 0.28 ms）。每房 ≈ 30 × 0.36 + 15 × 4 × 0.45 ≈ 38 ms CPU/秒（1v1 ≈ 14 ms），出站约 520 KB/s/房。因此 2v2 计 3 个负载单位（`room_weight_2v2` = 3）。未计入事件编码、WebSocket I/O 与 GC；EC2 单核可能比 M1 慢 1.5–2 倍，上线后按实际负载调整。
- 上限：30 单位 = 30 个 1v1 房（≈ 0.42 核，按上面 1v1 约 14 ms/房）、或 10 个 2v2 房（≈ 0.38 核、出站 ≈ 5.2 MB/s）、或混合（如 4 个 2v2 + 18 个 1v1）。v2 的 12 ms/房估算已不适用。
- coop_pve（估算，未单独压测）：sim 与 2v2 相同为四席位（每 step 约 360 µs，另有 b1 / b2 两个战术 AI 按 `decision_interval` 决策，相对单位 AI 与碰撞可忽略），快照只发给 2 个真人（15 × 2 × 0.45 ms）。每房 ≈ 30 × 0.36 + 15 × 2 × 0.45 ≈ 24 ms CPU/秒（约 1v1 的 1.7 倍），出站约 260 KB/s/房。按契约计入 `room_weight_2v2`（= 3，保守）：30 单位 = 10 个合作房间。另有每局结束一次结算文件原子重写：记录约 430 B/条，2000 条上限时约 0.86 MB、重写约 35 ms（M1 实测 5000 条 85 ms，按比例），通常待领取记录只有几十条，重写 < 1 ms。上线后若实测合作房 CPU 明显低于 2v2，可单独调低权重（需改代码中的 `Room.weight_for`）。
- 假设：单进程单核、对局全部处于 playing（等待中的房间几乎不耗 CPU）、主循环 120 FPS 上限。未知项：后期单位 / 投射物峰值、目标机器（Graviton / 当前 EC2 实例）的单核性能、GC 抖动。权重按“2v2 每房 CPU ÷ 1v1 每房 CPU”（38 ÷ 14 ≈ 2.7 → 3）取整；代码兜底默认值与配置一致为 3。上线前在目标实例上压测再调 `max_rooms`。

## 房间协议要点（v3 起，v5 仍有效；服务端行为）

- 模式与席位：`POST /api/rooms {protocol_version: 5, mode: "1v1" | "2v2" | "coop_pve"}`（缺省 1v1，其他值——含已删除的 `coop_story`——400 `bad_request`；coop_pve 见下一节）。席位 `s0`…`s3`，`s0` 为房主；1v1 `s0→player/A`、`s1→opponent/B`；2v2 `s0→a1/A`、`s1→b1/B`、`s2→a2/A`、`s3→b2/B`，加入按 `s1`、`s2`、`s3` 顺序填空位。阵容按席位取 `battle_config.room_rosters[mode][side]`（缺省回落 `teams`），由 `server/battle_sim_factory.gd` 补进 `match` 参数；1v1 仍用空 `match`（与 v3 核心完全兼容）。
- 状态名沿用 v1：`waiting_for_guest` = 仍有空席位，`both_joined` = 全部席位已加入。等待时即可准备；全部席位已加入、在线并准备才倒计时；重赛须全部席位在线并同意（排空中回 ack `server_draining`）。
- 断线：对战中任一席位断线 → 全场暂停（每席位 `max_pauses_per_seat` 次），宽限到期 → 该队判负 `forfeit`（`result.forfeit_seat` 为断线席位）；暂停次数用尽的席位断线不暂停，但宽限照常计时。主动 `leave` → 本队立即判负。等待室断线 → 取消准备，`seat_connect_timeout` 后释放（房主则关闭房间，reason `host_left`）。非房主开战前离开 → 空出席位、所有人取消准备、同一邀请可再加入。
- `result`：`{winner_team: "A"|"B"|"draw", winner_side, reason: knockout|time_limit|forfeit, forfeit_seat?}`；`winner_side` 1v1 为获胜席位的 side、2v2 等于 `winner_team`。
- 错误码：房主离开 / 房间结束后用邀请加入 → 410 `room_closed`（正文带 `reason`：`host_left`、`idle_timeout`、`server_update`、`all_left` 等）；席位已满 → 409 `room_full`；邀请未知或已清除 → 404 `invite_not_found`；排空中 → 503 `server_draining`；核心不支持 2v2 → 400 `mode_unavailable`。
- 同凭证双连接：保留新连接，旧连接以 4000（reason `replaced`）关闭。
- 快照：`sim.snapshot(该席位 side)`，只含本人手牌；事件按观察席位裁剪（其他席位——含队友——的 `card_drawn` / `signature_ready` 删 `card`，`card_recycled` 删 `card_id` / `def_id` / `reason`，`card_rejected` 只给本人）。每席位独立 63 位 CSPRNG 抽牌种子。

## 合作随机挑战 coop_pve（协议 v5，给房间客户端的接口）

两名真人（A 队 `a1` / `a2`）对两个服务端 AI（B 队 `b1` / `b2`）。房主选难度（`easy` / `normal` / `hard`），**每场开战时服务端随机生成对手**（模板、两个 AI 的阵容 / 画像 / 席位加成、开局地形），重赛重新生成且不与上一场同模板。没有关卡、没有资格门槛：奖励由各客户端按 `coop_result.difficulty` 与胜负在本机结算（品质分 easy 0 / normal 1 / hard 2）。与四人 PvP 2v2 是不同模式：席位映射不同、AI 席位不占邀请位。1v1 与四人 2v2 的行为不变（只多了下面标注“所有模式”的字段）。

**建房 / 加入**

- `POST /api/rooms {protocol_version: 5, mode: "coop_pve", difficulty, team: [3 个 family_id]}` → 201，正文同其他模式（`room_id, mode, seat:"s0", side:"a1", team:"A", session_token, resume_ticket, invite_token, invite_path, ws_url`），另带 `difficulty` 与 `roster`（本席位队伍）。注意：请求里的 `team` 是 family 数组，响应里的 `team` 仍是队伍字母。
- `POST /api/rooms/join {protocol_version: 5, invite_token, team: [3 个 family_id]}` → 200 `{…, seat:"s1", side:"a2", team:"A", difficulty, roster}`（`difficulty` 为房间当前难度）。`/resume` 响应同样带 `difficulty` / `roster`。
- 校验（只做格式与内容存在性）：`difficulty` 必须是字符串 `easy` / `normal` / `hard`（大小写敏感），否则 400 `invalid_difficulty`；`team` 恰好 3 个互不相同的合法阶段 1 `family_id`（`data/roster_001_100.json` 中 `stage == 1` 且 `id == family_id`，并在战斗配置中存在），否则 400 `invalid_team`（加入时缺 `team` 同样）。校验顺序：`server_draining` → 模式（`bad_request` / `mode_unavailable`）→ `invalid_difficulty` → `invalid_team` → 限流 / 容量。`room_full` 在第 3 个真人时出现；`mode_unavailable`：核心不支持 match，或对手素材不可用（fail closed）。

**RoomState**（所有模式都含 `difficulty`、`encounter`、`match_seq`、`seats.*.bot`；非合作模式中 `difficulty` 为 `""`、`encounter` 为 `null`、`bot` 为 false。v4 的 `stage_id` 与 `seats.*.eligible` 已删除）

- `difficulty`：房间当前难度（房主可改，见 `set_difficulty`）。
- `encounter`：开战前（含倒计时）为 `null`；开战时公开为 `{template_id, npc_name_key, terrain}`（`terrain` 为 `""` / `grass` / `water`），`finished` 期间保留上一场的值，下一次倒计时开始或房主改难度时回到 `null`。**对手在倒计时期间不公开**：倒计时被取消（取消准备 / 断线 / 改难度 / 改队伍）后重新开始会重新抽取，客户端无法借此“刷”对手。
- `seats` 有 4 项：真人 `s0`、`s1`（`bot: false`，带 `roster`）与 AI 伪席位 `b1`、`b2`（键即 side；`bot: true`，`joined / connected / ready` 恒为 true，带 `roster` 与 `profile`）。AI 的 `roster` / `profile` 与 `encounter` 同步：开战前为 `[]` / `""`，开战后为本场阵容（family id）与战术画像。`rematch` 只含真人席位。
- `match_seq`：每次开局 / 重赛进入 `playing` 时 +1（所有模式），也在 `start` 中下发。

**WS 意图**（客户端 → 服务端，均带 `seq`，按原 ack 规则）

| t | 字段 | 说明 |
| --- | --- | --- |
| `ready` | `ready: bool` | 两名真人都 `ready` 且都在线即倒计时。v4 的 `eligible` 字段被忽略（任何类型都不报错） |
| `set_difficulty` | `difficulty: string` | 仅房主；可在开战前（`waiting_for_guest` / `both_joined` / `countdown`）与一场结束后（`finished`，换难度再来）使用。难度变化时：两人的 `ready` 与重赛投票清零、倒计时取消（回到 `both_joined`）、`encounter` 回到 `null`、AI 阵容清空。难度不变：ack ok，什么也不改。拒绝：`not_host`、`invalid_difficulty`、`invalid_state`（非 coop、对战中或已关闭）；`difficulty` 不是字符串 → `bad_message` |
| `set_team` | `team: [3 个 family_id]` | 同 v4：仅开战前（含倒计时，会取消）：改本席位队伍，本席位取消准备。拒绝：`invalid_team`、`invalid_state` |

v4 的 `set_stage` 已删除，发送会得到 `error bad_message`（未知消息类型，不消耗 seq）。

**开战**：两名真人都准备 → 倒计时开始时，服务端用 **服务端 CSPRNG 种子**（`Secure.random_seed()`，不由任何客户端输入派生、不下发、不记日志）调用 `PveRules.pick(data, difficulty, "coop", seed, 上一场模板 id)` 抽取对手，再做服务端二次校验：两个 AI 阵容都非空且全部为战斗配置中的已知 creature（≤ 3 只）、画像未知回落 `default`、席位加成夹到契约范围（`start_stage` 整数 ≥ 1、`stat_mult` 各项 [1.0, 1.25]，缺省值不写入 match）、地形必须是战斗配置中的地形。不合格（素材被改坏等）→ **不开局**：两人取消准备 / 重赛投票、回到 `both_joined`（重赛时停在 `finished`），两席位收到 `{"t":"error","code":"encounter_unavailable"}`，日志 `encounter_unavailable`。合格时构造 2v2 match：`a1` / `a2` 为真人提交的队伍；`b1` / `b2` 为本场 `coop[0]` / `coop[1]` 阵容，并带席位加成（`match.seats[i].start_stage` / `stat_mult`，[v6 契约](v6_contract.md) 第 3 节，由核心生效）；a1 / a2 战术 AI 关闭，b1 / b2 `set_tactics(side, true, profile)`；模板 `terrain` 非空时由 `b1` 开局展开一次（`set_terrain(terrain, "b1")`，与客户端单人一致，倒计时期间 sim 不推进）。四个席位各有独立的 63 位抽牌种子。倒计时结束进入 `playing` 时公开对手（RoomState 广播先于 `start`）。

`start` 消息：所有模式带 `match_seq`；coop_pve 另带 `battle_id`（16 字节 hex）、**本席位的** `claim_token`（32 字节 hex，只发给本席位；本席位对战中重连时 `start` 补发同一个令牌）、`difficulty`（本场难度）与 `encounter`（同 RoomState）。

**断线 / 离开**：沿用全场暂停、恢复票据与宽限判负；宽限到期或对战中 `leave` → **A 队整队判负**（`result.reason = forfeit`，`forfeit_seat` 为该席位）。服务端不会让 AI 接管掉线玩家的出牌；暂停次数用尽后离线的席位，其单位仍按单位 AI 自动作战，但若对局在其离线期间结束，该席位的结果 `reason = disconnected`、不可发奖。一名真人的宝可梦全灭时另一名继续（由核心按队伍判定胜负）。重赛须两名真人都在线并同意，新一局重新抽取对手（不与上一场同模板），有新的 `battle_id` 与新的 `claim_token`。开战前房主离开 → 房间关闭（`host_left`）；队友开战前离开 → 席位空出，同一邀请可再加入。

**排空 / 容量**：与其他模式相同——排空时未开战的合作房间以 `server_update` 关闭，`playing` 的打完（结算照常持久化），结束后不可重赛；容量按 `room_weight_2v2` 计。

**coop_result**（每局结束——任何结果——产生，每个真人席位一份）

```
{room_id, battle_id, match_seq, difficulty: "easy"|"normal"|"hard", template_id,
 winner_team: "A"|"B"|"draw"|"none", seat: "s0"|"s1", side: "a1"|"a2",
 reason, battle_reason, rewardable, finished_at_utc: "YYYY-MM-DDTHH:MM:SSZ"}
```

- `difficulty` / `template_id`：本场开战时的难度与对手模板（`finished` 后房主再改难度不影响已产生的结果）。v4 的 `stage_id`、`eligible` 已删除。
- `reason`（本席位视角）：`knockout` / `time_limit`（结束时在线、完成了战斗）；`left`（本席位对战中主动离开）；`disconnected`（本席位宽限到期判负，或对局结束时不在线）；`teammate_forfeit`（队友离开 / 断线导致 A 队判负）；`aborted`（对局进行中服务进程正常退出，`winner_team = "none"`）。`battle_reason` 为整局结束原因（`knockout` / `time_limit` / `forfeit` / `aborted`）。
- `rewardable = winner_team == "A"` 且 `reason ∈ {knockout, time_limit}`（A 队胜且该席位正常打完；无资格门槛）。客户端只对 `rewardable: true` 发奖，品质分取 `difficulty`，以 `coop:<battle_id>` 幂等。
- 下发：先原子写入结算文件，再以 WS `{"t":"coop_result", "result": {…}, "claim_token": 本席位令牌}` 发给在线席位；`finished` 状态下重连会补发本席位最近一局的 `coop_result`。
- 取回：`POST /api/coop/result {protocol_version: 5, claim_token}` → 200 `{result: {…}}`；未知 / 已确认 / 已过期 / 格式不符 → 404 `claim_not_found`。服务重启后仍可取回（保留期内）。
- 确认：`POST /api/coop/ack {protocol_version: 5, claim_token}` → 200 `{acked: true, removed: bool}`（幂等：重复确认也是 200、`removed: false`）；令牌格式不符 → 400 `bad_request`。客户端在本地存档写入成功后再 ack；ack 只删除本席位的记录。
- 客户端注意事项：
  - 对局进行中记录尚未生成，有效令牌也回 404；房间仍存活（对局中 / 刚断线）时**不得**因 404 丢弃待结算令牌，只在超过保留期或已确认后丢弃（客户端按“首次 404 起 2 小时后丢弃”处理）。进程非正常崩溃时该局无记录，令牌永远 404，按同一规则过期丢弃。
  - 必须在收到 `start` 时就保存 `claim_token`（连同 `difficulty`）：取消再来一局的倒计时后房间回到 `both_joined`，不再补发上一局的 `coop_result`，只能用保存的令牌经 HTTP 取回。
  - `ack` 回 `removed: true` 只表示内存中已删除；若写盘失败，重启后记录会重新出现。客户端按 `coop:<battle_id>` 幂等结算，重复取回不会重复发奖。
  - 服务进程关闭时正在进行的对局记为 `aborted`（不发奖），先写盘，再向在线席位推送 `coop_result`，然后才关闭连接。
- 监控：结算文件持续写失败（如损坏文件改名失败）时只有日志 `coop_results_save_failed`，`/healthz` 不反映；建议对该日志事件告警。另建议对 `coop_pve_unavailable`（启动时）与 `encounter_unavailable`（开局时）告警。
- 两接口：仅 `POST`（其他 405），有 CORS；每 IP 每分钟合计 `max_coop_claims_per_ip_per_minute` 次（429）；`protocol_version` 不符 → 400 `version_mismatch`。令牌只在请求正文中，不进 URL / 日志。

## 合作结算凭据持久化

- 文件：`coop_results_path`，默认 `user://coop_results.json`。headless 服务端的 `user://` 在 Linux 上是服务进程用户的 `$HOME/.local/share/godot/app_userdata/Creature Arena/`（EC2 上以 ubuntu 运行时即 `/home/ubuntu/.local/share/godot/app_userdata/Creature Arena/coop_results.json`），在发布目录之外，**部署 / 回滚不会覆盖它**。实际绝对路径见启动日志 `server_started.coop_results_path`。
- 格式：`{"format":"creature-arena-coop-results","schema_version":1,"records":{<sha256(claim_token) hex>: {result, created_unix, expires_unix}}}`。只存令牌的 SHA-256，从不存明文；`claim_token` 明文只在其房间存续期间留在内存中（用于给本席位重连补发），房间关闭即清除。
- 原子写：每局结束（两个席位一次）、每次 ack、过期清理时整文件重写：先写 `<path>.tmp`，flush / close 成功后 `rename` 覆盖（POSIX 原子；未做 fsync，掉电可能丢最后一次写入）。写失败记 `coop_results_save_failed`，旧文件保持不变，该结果仍可经 WS 与本进程内存取回，重启后丢失。
- 加载只读：启动时加载，过期记录只在内存中剔除；文件损坏时记 `coop_results_corrupt` 并从空集合开始，**第一次写盘前**把原文件改名为 `<path>.corrupt-<unix>` 保留现场（不静默覆盖）。因此部署脚本在 18090 / 18091 上试启动的候选进程只读这个文件，不会与在线进程争写。
- 保留与磁盘占用：`coop_result_ttl` 默认 7 天，每 60 秒清理一次；上限 `coop_result_max_records`（默认 2000）条，约 430 B/条 → 最多约 0.86 MB（加同样大小的临时文件）。正常情况下客户端领取后立即 ack，文件只有几十条。只有一个进程可以使用同一个文件（单进程部署，不支持多实例共享）。
- 运维：备份 / 迁移时停服后复制该文件即可；删除该文件 = 所有未领取的合作结算凭据作废（玩家将无法补领奖励）。

## 恢复票据

- `create` / `join` / `resume` 的 HTTP 响应各签发一次 `resume_ticket`（32 字节 CSPRNG hex，与 `session_token` 分开）；`welcome` 不签发。服务端只存 SHA-256（席位上一份、管理器里一份摘要 → room_id 索引），比较用定长比较。
- `POST /api/rooms/resume {protocol_version, resume_ticket, room_id?}` → 200 `{room_id, mode, seat, side, team, session_token, resume_ticket, ws_url}`：单次使用，成功即同时轮换会话凭证与票据；旧会话凭证立即作废，旧 WS 连接以 4000 关闭。被顶替的在线席位按离线处理直到新连接 hello，但**不暂停、不计 `pauses_used`**（否则可借 `/resume` 无限暂停），宽限照常计时，RoomState 中该席位的 `grace_left` 给出剩余秒数。`/resume` 本身不算活跃：不刷新房间空闲计时与等待室的 `seat_connect_timeout` 释放计时，只有 WS hello 成功才算（防止只调 `/resume` 不连 WS 的席位 / 房间永不释放）。席位的 `last_seq` 保留，客户端继续用 `next_seq = max(next_seq, last_seq + 1)`。
- 失败：未知 / 过期 / 已用 / 已撤销 → 401 `ticket_invalid`；票据所属房间已结束或不存在 → 404 `room_not_found`（房间已结束时正文带 `reason`，如排空关闭的 `server_update`）；请求带了 `room_id` 且该房间不存在或已结束（服务器重启后的典型情况）→ 404 `room_not_found`；排空中恢复到未开战的房间 → 404 `room_not_found`、正文 `reason: "server_update"`（排空时这些房间已被关闭；客户端据此提示“服务器即将更新”）；限频与加入相同（每 IP 每分钟 `max_rooms_per_ip_per_minute` 次，另计）。
- RoomState 每个席位带 `grace_left`：对战中离线席位距本队判负的剩余秒数（包括暂停次数用尽、未触发全场暂停的离线席位，以及被 `/resume` 顶替的席位），在线或非对战时为 0。客户端据此显示倒计时（服务端在状态变化时广播，不逐秒推送）。
- 有效期：`resume_ticket_ttl`（默认 15 分钟）自签发 / 最后一次使用起算，席位在线期间不过期、断线后从断线时刻起算（避免长对局中关标签后无法回席）；主动 `leave`、等待室席位释放、房间关闭即撤销。
- 票据只出现在 HTTP 请求 / 响应正文中，不进 URL、不进日志（日志层丢弃名含 ticket 的字段并把 64 位 hex 片段替换为 `[redacted]`）。

## 服务器重启 / 房间不存在

- 新进程没有任何房间：`hello` 回 `error room_not_found` 后关闭（终止错误，不是 `unauthorized`；客户端提示“房间已结束（服务器已更新或重启）”并提供重新开房，不重连）；`/resume` 回 401 `ticket_invalid`（带 `room_id` 时 404 `room_not_found`）。
- 已关闭但尚未清除的房间：`hello` 回 `error room_closed`（带 `reason`）。

## 部署排空

服务端选择方案 A（排空），不持久化房间。

- `POST /api/admin/drain {action: "drain" | "undrain", ts, nonce, signature}`：签名消息 `"creature-arena-drain\n" + action + "\n" + ts + "\n" + nonce + "\n"`，命名空间 `creature-arena-drain`，签名者 `creature-arena-ci`。服务端把消息与签名写入 `user://drain_verify/` 下的临时文件，执行 `ssh-keygen -Y verify -f <deploy_signers> -I creature-arena-ci -n creature-arena-drain -s <sig> < <msg>`（`OS.create_process` 原样 argv，不经 shell 拼接，输出丢弃），返回 0 才接受；之后删除临时文件。`|now − ts| ≤ 300` 秒；nonce（32 位小写 hex）排队 / 验签期间占位、验签通过后登记，10 分钟内不可重用；每 IP 每分钟 `max_admin_requests_per_ip_per_minute` 次（超出 429），没有全局配额，未鉴权请求不能耗尽合法 CI 的额度。排空到 `drain_max_seconds`（默认 45 分钟）自动失效，CI 中断或 undrain 失败也不会让生产长期拒绝开房。字段格式错误 → 400；签名不符、signers 文件缺失、ts 越界、nonce 重放 → 一律 401 `unauthorized`（具体原因只记在服务端日志 `admin_drain_rejected.reason`）。成功 → 200 `{ok, draining, active_matches}`。
- 排空中：创建 / 加入 → 503 `server_draining`；未进入 `playing` 的房间立即关闭（客户端收到 `room` + `error room_closed`，reason `server_update`）；`playing` 的比赛继续到结束，结束后不允许重赛，结果展示 `drain_result_linger` 秒后以 `server_update` 关闭；对战中的席位仍可重连 / `/resume`。RoomState 带 `draining: true`。`undrain` 恢复正常（已关闭的房间不恢复）。新进程启动时总是非排空。
- 验签异步：请求通过格式 / ts / nonce 检查后入队，HTTP 响应延后到验签完成；同时最多 2 个 `ssh-keygen` 子进程（单个超过 2 秒杀掉判失败），排队 + 运行总数上限 16，满时只对**新来的**请求回 429（已在排队的不受影响），排队超过 8 秒回 429。主循环不阻塞（测试：16 个慢验签 + 8 个溢出的洪泛中 poll 最长约 6 ms，合法签名请求重试后成功）。`drain_server.sh` 对 429 / 5xx / 网络错误退避重试。验签通过即生效（即使发起请求的连接已断开）。
- 已知限制：nonce 只在内存中，签名请求被截获后可在 ts 窗口（±300 秒）内对**新启动的进程**重放一次 drain；影响被 `drain_max_seconds` 限定（期间不能开房）。签名消息格式由契约固定，未加入进程实例 id。

### 配置 deploy_signers（一次性，用户操作）

1. 取 CI 私钥（GitHub secret `EC2_DEPLOY_SSH_KEY` 对应的那把）的公钥：`ssh-keygen -y -f <CI 私钥文件>`。
2. 写入仓库文件 `tools/ci/deploy_signers`（单行，可提交，公钥不是机密）：
   ```text
   creature-arena-ci namespaces="creature-arena-drain" ssh-ed25519 AAAA…（上一步输出的公钥） creature-arena-ci
   ```
3. 提交并合并（与 v3 服务端同一次或更早）。服务端读取**正在运行的**发布目录内的这份文件（`deploy_signers_path` 默认 `tools/ci/deploy_signers`，每次请求重新读取），所以新公钥要先随一次部署上线，下一次部署的排空才能用它验签；文件缺失时排空端点一律 401，`tools/ci/drain_server.sh` 会在本地缺文件时调用前直接失败并说明原因。线上缺文件时可直接写入 `/home/ubuntu/creature-arena/tools/ci/deploy_signers`（无需重启）。
4. 轮换密钥：先把新公钥加一行（两行并存）并部署，再更换 secret，最后删掉旧行。

### 手动排空 / 恢复

```sh
EC2_DEPLOY_SSH_KEY="$(cat <CI 私钥文件>)" tools/ci/drain_server.sh            # 排空并等待对局结束（默认最多 30 分钟）
EC2_DEPLOY_SSH_KEY="$(cat <CI 私钥文件>)" tools/ci/drain_server.sh undrain    # 恢复开房
curl -s https://<api 域名>/healthz                                              # 看 draining / active_matches
```

环境变量：`DRAIN_BASE_URL`（默认 `https://arena-api.example.com`）、`DRAIN_TIMEOUT`（秒，默认 1800）、`DRAIN_POLL_INTERVAL`（秒，默认 15）、`DRAIN_SEND_ATTEMPTS`（默认 6，429 / 5xx / 网络错误时退避 5、10、20、30、30 秒重试；400 / 401 不重试并给出原因）、`DEPLOY_SIGNERS`（本地预检用的 signers 路径，默认 `tools/ci/deploy_signers`）。脚本需要 `ssh-keygen`（OpenSSH ≥ 8.2，`-Y sign`）、`curl`、`python3`。

### 上线后端到端验证（手动，一次）

v3 首次部署后、下一次自动部署之前做一次，确认签名链路通，不影响玩家：

1. EC2 上确认验签工具：`ssh -V`（需 OpenSSH ≥ 8.2）且 `ssh-keygen -Y verify 2>&1 | head -1` 输出用法而不是 “unknown option”；确认 `/home/ubuntu/creature-arena/tools/ci/deploy_signers` 存在且是 CI 公钥。
2. 在持有 CI 私钥的机器上执行 `undrain`（服务器本就未排空，无副作用）：`EC2_DEPLOY_SSH_KEY="$(cat <CI 私钥>)" tools/ci/drain_server.sh undrain`，应输出 `{"ok":true,"draining":false,...}` 与 `drain: server undrained`。若得到 HTTP 401，按脚本提示检查线上 `deploy_signers` 与本机时钟。
3. 可选完整演练（选没人对战的时候，`curl -s https://arena-api.example.com/healthz` 看 `active_matches` 为 0）：`DRAIN_TIMEOUT=60 EC2_DEPLOY_SSH_KEY=… tools/ci/drain_server.sh` 应很快输出 `safe to deploy`；随后**立即**执行第 2 步的 `undrain`，并确认 `/healthz` 的 `draining` 回到 `false`（忘记的话 `drain_max_seconds` 45 分钟后也会自动解除）。
4. 服务端日志中应看到对应的 `admin_drain_accepted` / `server_draining` / `server_undrained`。

## 生产部署（反向代理终止 TLS）

服务端只讲明文 HTTP / WS，TLS 由反向代理终止。两个端口只监听 `127.0.0.1`：

```sh
godot --headless --path /srv/creature-arena -s res://server/server_main.gd -- \
  --bind=127.0.0.1 --http-port=8080 --ws-port=8081 \
  --web-root=/srv/creature-arena/build/web --public-ws-url=wss://game.example.com/ws
```

Caddy（自动证书）：

```caddy
game.example.com {
	encode zstd gzip
	handle /ws* {
		reverse_proxy 127.0.0.1:8081
	}
	handle {
		reverse_proxy 127.0.0.1:8080
	}
}
```

nginx：

```nginx
server {
    listen 443 ssl http2;
    server_name game.example.com;
    ssl_certificate     /etc/letsencrypt/live/game.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/game.example.com/privkey.pem;

    gzip on;
    gzip_types application/javascript application/wasm application/json text/css;

    location /ws {
        proxy_pass http://127.0.0.1:8081;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;   # WS 按客户端 IP 限连接依赖它
        proxy_read_timeout 120s;   # 客户端每 5 秒 ping，留足余量
    }

    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        client_max_body_size 16k;
    }
}
```

- 客户端 IP（HTTP 与 WS 同一套规则，`server/client_ip.gd`）：仅当对端是回环地址（同机反向代理）或在 `trusted_proxies` 中时，服务端才依次采用 `trusted_client_ip_header` 指定的头、`X-Forwarded-For` 最右一项（代理追加的那一项）、`X-Real-IP`；直连的非可信请求一律忽略这些头。头的值只接受 IP 字符（hex 数字、`.`、`:`，≤ 45 字符），否则忽略。按 IP 的创建 / 加入限流、存活房间上限、WS 每 IP 连接上限都依赖这一点，代理必须追加真实客户端地址（上面两例都会；nginx 的 `/ws` 段也要设 `X-Forwarded-For`）。
- WS 握手头：Godot 的 `WebSocketPeer.accept_stream` 不暴露服务端收到的握手头，所以 WS 端口改为自行实现 RFC 6455 服务端（`server/ws_server.gd`：Upgrade 握手、掩码帧、分片、ping/pong、关闭握手，不协商扩展与子协议），握手头可读、按客户端 IP 计数。可信代理却没带任何客户端 IP 头的连接不参与按 IP 计数（只受 `max_ws_connections` / `max_pending_ws` 约束），启动后首次出现时记一行 `ws_no_client_ip_header` 警告——看到它说明代理配置漏了 `X-Forwarded-For`，此时应在代理侧配置 `limit_conn`（nginx）或等效的每 IP 连接上限。
- 反向代理天然挡住“裸 TCP 不握手”的占槽：nginx / Caddy 收齐请求头后才连上游，所以经代理时服务端看到的每条 WS 连接都带客户端 IP。直接暴露 WS 端口（不推荐）时在 accept 时即按对端 IP 计数。
- 经 Cloudflare 代理：Cloudflare → 源站代理 → 本服务时，`X-Forwarded-For` 最右项是 Cloudflare 边缘节点而不是玩家。设置 `--trusted-client-ip-header=CF-Connecting-IP`。**前提**：源站只接受来自 Cloudflare 的流量（防火墙只放行 Cloudflare 公布的 IP 段，或用 Cloudflare Tunnel），否则绕过 Cloudflare 直连源站的人可以伪造 `CF-Connecting-IP`；也可在 nginx 用 `set_real_ip_from <Cloudflare 网段>` + `real_ip_header CF-Connecting-IP` 后改为传 `$remote_addr`。若代理与本服务不在同机，把代理地址写进 `--trusted-proxies=`。
- 代理与服务端之间的访问日志：服务端访问日志已把 `/join/<token>` 记为 `/join/[redacted]`；**代理自己的访问日志也会记录完整 URL**，需在代理侧对 `/join/` 路径关闭或脱敏访问日志（nginx 可为 `location /join/` 单独设 `access_log off;`，Caddy 默认不开访问日志）。恢复票据与排空签名只在 POST 正文中，代理默认不记正文；不要为 `/api/*` 打开正文日志。
- `/api/admin/drain` 需要经代理可达（CI 从 GitHub runner 调用）；它不带 CORS 头。若前面有 Cloudflare 的 WAF / Bot 防护，需放行该路径的 POST，否则排空脚本会失败（部署随之停止，不会中断对局）。
- 静态文件响应带 `Referrer-Policy: no-referrer`，避免邀请链接经 Referer 泄漏。

## 日志

stdout 单行 JSON：`{"ts":"<UTC ISO8601>","level","event","room_id",...}`。主要事件：`server_started`（含 `modes`、`config_hash`）、`http_request`、`room_created`（含 `mode`、`load`）、`room_joined`、`seat_joined`、`room_state`（from/to/reason）、`ws_hello`、`seat_connected` / `seat_disconnected`（含 `why`）、`battle_paused` / `battle_resumed` / `grace_expired`（含 `team`）、`battle_started` / `battle_finished`（含 `winner_team`）、`rate_limited`、`ws_auth_failed`（`reason`: `bad_credentials` / `room_not_found` / `not_hello`）、`room_purged`；v3 新增 `room_resumed` / `seat_resumed`、`resume_ticket_expired`、`room_resume_rate_limited`、`server_draining` / `server_undrained`、`admin_drain_accepted` / `admin_drain_rejected`（`reason`: `stale_ts`、`nonce_replayed`、`verify_failed`、`signers_missing`、`bad_*` 等）/ `admin_drain_rate_limited`、`battle_core_2v2_unavailable`；v5 合作随机挑战：`coop_pve_ready` / `coop_pve_unavailable`（启动时，见“本地启动”）、`difficulty_changed`、`team_changed`、`encounter_unavailable`（`difficulty`）、`coop_result_recorded`（`battle_id`、`difficulty`、`template_id`、`winner_team`、`persisted`）、`coop_result_fetched` / `coop_result_acked`（`seat`、`battle_id`）、`coop_claim_rate_limited`、`coop_results_loaded` / `coop_results_purged` / `coop_results_capped` / `coop_results_corrupt` / `coop_results_corrupt_moved` / `coop_results_save_failed`，`room_created` 带 `difficulty`（非合作为 `""`），`battle_started` 带 `match_seq`、`config_hash`（合作另带 `battle_id`、`difficulty`、`template_id`；不记对手种子），`battle_finished` 带 `match_seq`、`battle_id`；另有 `seat_released`、`room_create_ip_cap`、`ws_idle_timeout`、`ws_no_client_ip_header`、`log_suppressed` 及上面列出的滥用类 `ws_*` 事件。任何客户端输入都不会产生引擎 ERROR / WARNING 输出（`test_server_abuse.gd` 断言），stdout 只有单行 JSON。

令牌（invite / session）、恢复票据、`claim_token`、排空签名与 nonce、`Authorization` 头从不写入日志；日志层另有兜底：丢弃名字含 token / ticket / authorization / secret / signature / nonce 的字段，并把任何 64 位 hex 片段替换为 `[redacted]`。

## 已知限制

- 手机切后台或浏览器标签页隐藏时，Godot Web 主循环会停止，客户端不再发心跳；`ws_idle_timeout`（30 秒）后服务端按断线处理：大厅中取消准备，对战中暂停并进入宽限（计入 `max_pauses_per_seat`），回到前台后客户端自动重连。用同一浏览器的两个标签页做双人测试时，后台标签页会因此断线重连，属预期行为。

- 单进程、纯内存：无持久化、无水平扩展；重启（含崩溃）丢失全部房间，客户端收到 `room_not_found` / `ticket_invalid`。计划内部署靠排空避免中断对局；崩溃无法恢复。多实例需要粘性路由（同一房间的 HTTP 与 WS 落到同一进程），本版未实现。
- 主循环限 120 FPS 轮询；单进程同时承载的房间数受 GDScript 性能限制，`max_rooms` 默认 30 个负载单位（1v1 计 1、2v2 计 3，见“容量估算”），上线前需在目标实例上压测。
- 排空只在“没有进行中的对局”时放行部署；对局持续不断时最多等 `DRAIN_TIMEOUT`（默认 30 分钟）后放弃本次部署（恢复开房、工作流失败），需稍后重跑。排空期间新玩家无法开房（503 `server_draining`）。
- `/resume` 单次使用：若 200 响应在网络上丢失，旧票据已作废、新票据未送达，该席位只能等宽限到期（对战中本队判负）或从邀请重新加入（开战前）。
- 房主通过恢复票据回到等待室时，服务端不再返回邀请链接（只存摘要）；客户端需自行在本地连同票据保存 `invite_path`，否则 2v2 房间无法再分享。
- 恢复票据有效期在席位在线期间不计时（对契约“最后一次使用 / 签发起算”的解释：在线即视为使用中），断线后 `resume_ticket_ttl` 内可用。浏览器本地保存的票据被他人拿到时，在有效期内可顶替该席位（旧连接 4000 被踢）；票据只存 `localStorage`，不进 URL / 日志 / 导出。
- 等待室里房主断线超过 `seat_connect_timeout`（默认 60 秒，加上 `ws_idle_timeout` 的探测时间约 90 秒）房间就会关闭；手机切到聊天应用分享邀请时间过长会遇到。
- Godot `TCPServer` 的 listen backlog 固定为 8：两次主循环轮询（约 8 ms）之间到达的新连接超过 8 条时，多出的会被内核直接拒绝（经代理时表现为 502，客户端会重试）。约等于每端口每秒 ~960 个新连接的接入上限。
- `max_pending_ws` 满额时淘汰最老的未鉴权连接：能抵御单一来源（受 `max_ws_per_ip` 约束）和突发；来自大量不同 IP 的持续洪泛仍可能在合法连接完成 hello 前把它挤掉，需要在代理 / CDN 层做 DDoS 防护。
- WS 消息只接受 ASCII 文本（协议字段本就是 ASCII；含非 ASCII 字节、`\u0000` 转义、三位及以上指数的数字一律按 `bad_message` 处理）——这些输入会让 Godot 的 UTF-8 / JSON 解析打印引擎错误，所以在解析前拒绝。HTTP 正文与 URL 路径同样处理。
- 滥用类 WS 日志（`ws_rejected`、`ws_evicted`、`ws_bad_handshake`、`ws_handshake_timeout`、`ws_preauth_flood`、`ws_frame_flood`、`ws_protocol_error`、`ws_message_too_big`、`ws_bad_message`、`ws_auth_failed`、`ws_version_mismatch`、`ws_slow_client`）按事件每 10 秒最多 10 行，其余汇总为一行 `log_suppressed {event, suppressed}`。`http_request` 访问日志仍是每请求一行（HTTP 有每 IP 连接上限，没有日志采样）。
- HTTP 只实现最小子集：每个连接一个请求（`Connection: close`）、不支持分块请求正文 / `Range` / 条件请求 / 压缩（压缩交给反向代理）。
- 被限流丢弃的消息不执行、不回 ack、不消耗 seq（只回一次 `error rate_limited`）。服务端只要求 seq > last_seq；客户端约定：`play_card` 待确认超过 1.5 秒或收到 `rate_limited` 即作废、不按原 seq 重发，之后用更大的 seq（可跳号、从不复用），重连后 `next_seq = max(next_seq, last_seq + 1)`。
- 坏消息（统一 `bad_message` 路径）：解码结果不是对象、字段类型不符（含 `target` 不是对象、`target.point` 不是有限 Vector2、`card_id` 不是字符串、`ready` 不是布尔、`ping.ts` 不是数字 / 短字符串）。鉴权前：回 `error bad_message` 后关闭。鉴权后：已在解码前计入限流；带合法 seq 的意图消耗该 seq 并回 `ack{ok:false, reason:"bad_message"}`（重复 seq 回缓存 ack），其余回 `error bad_message`，连接保持。原先 `target` / `point` 类型不对回 `invalid_target`，现改为 `bad_message`；越界坐标等语义错误仍由战斗核心回 `invalid_target`。
- 开局 / 重赛前要求全部席位都在线：`ready` 与 `rematch` 只有全部席位都 connected 时才进入 countdown；`finished` 中断线的席位清除 ready 与重赛投票（回来需重新投票）。倒计时结束时若有席位不在线（断线尚未被察觉等），**取消开局回到 `both_joined`**（不进入暂停），不在线席位取消准备。
- 对局种子：主种子与每席位抽牌种子（`BattleSim` 第三个参数 `draw_seeds`）都是独立的 8 字节 CSPRNG 正整数（清最高位，63 位有效），只在服务端内存中，不进快照、事件与日志。
- 非房主在开战前离开后席位空出，同一邀请链接可再次占用；房主在开战前离开直接关闭房间（reason `host_left`）。
- 每局开始（含重赛）重置各席位 `pauses_used`。
- 平局时 `result.winner_team` 与 `result.winner_side` 都为 `"draw"`。v2 的 `winner_seat` 已移除。
- ack 的非出牌拒绝原因（契约未列）：`invalid_state`（当前状态不接受该意图）、`bad_message`（字段类型错误）、`opponent_left`（有席位已离开时请求重赛）、`server_draining`（排空中请求重赛）。HTTP 层另有契约外的通用错误：400 `bad_request`、400 `mode_unavailable`、404 `not_found`、405 `method_not_allowed`、408 / 413 / 431 / 501。
- 服务端发出 error / ack 后约 0.25 秒才真正关闭 WS：Godot 原生 `WebSocketPeer` 客户端在同一次 `poll()` 内完成关闭握手时会丢弃尚未读取的消息。
- coop_pve 没有可信进度：服务端只保证“A 队按规则打赢了服务端生成的该难度对手”，不防客户端改本地存档；`rewardable` 是服务端视角的结论，奖励仍由客户端本机结算。
- coop_pve 的对手素材只在启动时读取；运行中替换 `pve_encounters.json` 不生效，需重启（排空后部署）。
- coop_pve 中对局结束时不在线的席位（含暂停次数用尽后离线、被 `/resume` 顶替尚未重连的瞬间）一律记为 `disconnected`、不可发奖，即使队伍获胜。
- `aborted` 结果只在进程正常退出（主循环结束并调用 `GameServer.stop()`）时记录；崩溃或被强杀时进行中的合作对局没有结算记录，客户端持有的 `claim_token` 会得到 404（应在多次 404 后放弃并清除待结算项）。部署前的排空保证计划内重启时没有进行中的对局。
- `claim_token` 明文在其房间存续期间（最长到房间关闭）保留在服务端内存，用于给本席位重连补发；持久化与日志中都只有摘要。
- 结算文件每次写入整文件重写并阻塞主循环（2000 条上限时约 35 ms）；未做 fsync。
