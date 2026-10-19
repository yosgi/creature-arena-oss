# 房间服务端运行手册

更新：2026-10-19。实现 [联网协议](net_protocol.md) 中的权威服务端（headless Godot 进程）。代码在 `server/`，入口 `server/server_main.gd`。

## 本地启动

```sh
godot --headless --path . -s res://server/server_main.gd -- \
  --http-port=8080 --ws-port=8081 --web-root=build/web
```

- HTTP：`http://localhost:8080`（房间 API、`/healthz`、网页静态文件、`/join/<token>` 回落 `index.html`）。
- WebSocket：`ws://localhost:8081`（战斗连接，任意请求路径均可，反向代理用 `/ws`）。
- `build/web/` 不存在时服务仍可启动：`/` 与 `/join/*` 返回一段说明页，其余静态路径 404。
- 启动时会实例化一次 `BattleSim` 校验 v2 接口（`play_card`、`snapshot` 等）；缺失则记录 `battle_core_unavailable` 并以非零码退出。
- 停止：Ctrl+C 或结束进程。房间全部在内存中，重启即丢失（进行中的对局会断开）。
- 健康检查：`curl http://localhost:8080/healthz` → `{"ok":true,"rooms":n,"protocol_version":1}`。

测试（不要加 `--import` / `--editor` / `--export`）：

```sh
godot --headless --path . -s res://tests/test_server_rooms.gd      # 桩战斗核心，覆盖 API / 状态机 / 幂等 / 限流 / 重连 / 静态文件 / 日志
godot --headless --path . -s res://tests/test_server_real_core.gd  # 真实 BattleSim v2 跑主流程
godot --headless --path . -s res://tests/test_server_abuse.gd      # 对抗性：坏帧 / 洪泛 / 连接耗尽 / 每 IP 上限 / 席位释放 / 重赛离线 / 种子
```

前两个测试占用 18080–18085 端口，`test_server_abuse.gd` 占用 18086–18089；都自带整体超时（150 秒），结束时关闭所有端口，并断言全程零引擎 error / warning。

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
| `protocol_version` | 1 | 与客户端不一致时 HTTP 400 / WS `version_mismatch` |
| `snapshot_hz` | 15 | 每席位快照频率 |
| `countdown_seconds` | 3.0 | 双方准备后的倒计时 |
| `room_idle_timeout` | 600 | 等待 guest、双方已加入但无操作、结束后无操作的关闭时限；关闭的房间再保留同样时长返回 410，之后清除（邀请变 404） |
| `reconnect_grace` | 30 | 对战中断线的暂停宽限，超时判弃权 |
| `max_pauses_per_seat` | 3 | 每席位每局可触发暂停的次数，用尽后断线不再暂停 |
| `max_messages_per_second` | 20 | 每席位 WS 消息上限（在解码之前计数，坏帧也算），超出丢弃并回 `rate_limited`；每连接每秒超过 5 倍帧数直接断开 |
| `max_rooms_per_ip_per_minute` | 10 | 每 IP 每分钟创建房间上限；加入尝试另计一份同样的上限（防邀请令牌穷举） |
| `max_rooms` | 30 | 未关闭房间总数上限，超出 503 `server_full`（容量估算见下） |
| `max_live_rooms_per_ip` | 3 | 同一客户端 IP 同时存活（未关闭）的房间数上限，超出 429 `rate_limited` |
| `seat_connect_timeout` | 60 | 席位占据后这么多秒内从未连上 WS：host → 房间关闭（`host_never_connected`）；guest → 席位释放、回到 `waiting_for_guest`、旧凭证作废、同一邀请可再加入（`guest_never_connected`，解决加入响应丢失造成的幽灵 guest） |
| `max_ws_connections` | 512 | WS 连接总数上限 |
| `max_pending_ws` | 64 | 鉴权前（握手 + hello 完成前，含鉴权前就在关闭中的）WS 连接上限；满额时淘汰最老的未鉴权连接 |
| `max_ws_per_ip` | 8 | 每客户端 IP 的 WS 连接上限（含已鉴权）；满额时淘汰该 IP 最老的未鉴权连接，没有则拒绝（握手回 429） |
| `ws_hello_timeout` | 3.0 | TCP 接入后须在此秒数内完成 WebSocket 握手（裸连接占位防护） |
| `ws_auth_timeout` | 10.0 | 握手完成后须在此秒数内收到 hello；超时回非致命 `error hello_timeout` 并关闭，客户端按断线重连（不会丢失席位） |
| `ws_preauth_max_frames` | 4 | 鉴权前每连接最多接收的帧数（含控制帧），超出直接断开 |
| `ws_idle_timeout` | 30 | 已鉴权连接这么多秒没有任何入站帧视为断线（客户端每 5 秒 ping）；0 关闭 |
| `trusted_client_ip_header` | `""` | 可信对端时优先采用的客户端 IP 头，如 `CF-Connecting-IP`；空 = 用 `X-Forwarded-For` 最右项 |
| `trusted_proxies` | `""` | 除回环外额外信任的代理对端 IP，逗号分隔（精确匹配，不支持网段） |

已鉴权连接永远不会被淘汰，所以 `max_ws_connections` 应 ≥ `max_pending_ws` + 2 × `max_rooms` + 余量（默认 512 ≥ 64 + 60）。

代码内固定的防护上限（`server/http_server.gd`、`server/ws_server.gd`）：请求头 8 KB、正文 16 KB、请求读取超时 10 秒、写出无进展 30 秒、HTTP 连接 256（非可信对端单 IP 32）、WS 握手请求头 8 KB、单条 WS 消息 16 KB（超出以 1009 关闭）、WS 发送积压 1 MB 视为慢客户端断开、关闭握手等待 2 秒。

容量估算（v3，`max_rooms` = 30）：单线程实测（Apple M1）v3 每次 step 约 175 µs（双方常驻伙伴约 195 µs），每份快照编码约 0.52 ms / 4.8 KB；每个对战中的房间约 5.3 ms（30 Hz sim）+ 15.6 ms（15 Hz × 双席位快照）≈ 21 ms CPU/秒，30 房 ≈ 0.63 核，出站约 4.3 MB/s。v2 的 12 ms/房估算已不适用。假设：单进程单核、对局全部处于 playing（等待中的房间几乎不耗 CPU）、主循环 120 FPS 上限。未知项：真实 BattleSim 在后期单位 / 投射物较多时的峰值开销、目标机器（Graviton 等）上的单核性能、GC 抖动；上线前应在目标实例上压测后再调。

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
- 代理与服务端之间的访问日志：服务端访问日志已把 `/join/<token>` 记为 `/join/[redacted]`；**代理自己的访问日志也会记录完整 URL**，需在代理侧对 `/join/` 路径关闭或脱敏访问日志（nginx 可为 `location /join/` 单独设 `access_log off;`，Caddy 默认不开访问日志）。
- 静态文件响应带 `Referrer-Policy: no-referrer`，避免邀请链接经 Referer 泄漏。

## 日志

stdout 单行 JSON：`{"ts":"<UTC ISO8601>","level","event","room_id",...}`。主要事件：`server_started`、`http_request`、`room_created`、`room_joined`、`room_state`（from/to/reason）、`ws_hello`、`seat_connected` / `seat_disconnected`、`battle_paused` / `battle_resumed` / `grace_expired`、`battle_started` / `battle_finished`、`rate_limited`、`ws_auth_failed`、`room_purged`；另有 `seat_released`（幽灵 guest 释放）、`room_create_ip_cap`、`ws_idle_timeout`、`ws_no_client_ip_header`、`log_suppressed` 及上面列出的滥用类 `ws_*` 事件。任何客户端输入都不会产生引擎 ERROR / WARNING 输出（`test_server_abuse.gd` 断言），stdout 只有单行 JSON。

令牌（invite / session）与 `Authorization` 头从不写入日志；日志层另有兜底：丢弃名字含 token / authorization 的字段，并把任何 64 位 hex 片段替换为 `[redacted]`。

## 已知限制

- 手机切后台或浏览器标签页隐藏时，Godot Web 主循环会停止，客户端不再发心跳；`ws_idle_timeout`（30 秒）后服务端按断线处理：大厅中取消准备，对战中暂停并进入宽限（计入 `max_pauses_per_seat`），回到前台后客户端自动重连。用同一浏览器的两个标签页做双人测试时，后台标签页会因此断线重连，属预期行为。

- 单进程、纯内存：无持久化、无水平扩展；重启丢失全部房间。多实例需要粘性路由（同一房间的 HTTP 与 WS 落到同一进程），本版未实现。
- 主循环限 120 FPS 轮询；单进程同时承载的房间数受 GDScript 性能限制，`max_rooms` 默认 30 按 v3 单线程实测约 21 ms CPU/秒/房估算（见“容量估算”），上线前需在目标实例上压测。
- Godot `TCPServer` 的 listen backlog 固定为 8：两次主循环轮询（约 8 ms）之间到达的新连接超过 8 条时，多出的会被内核直接拒绝（经代理时表现为 502，客户端会重试）。约等于每端口每秒 ~960 个新连接的接入上限。
- `max_pending_ws` 满额时淘汰最老的未鉴权连接：能抵御单一来源（受 `max_ws_per_ip` 约束）和突发；来自大量不同 IP 的持续洪泛仍可能在合法连接完成 hello 前把它挤掉，需要在代理 / CDN 层做 DDoS 防护。
- WS 消息只接受 ASCII 文本（协议字段本就是 ASCII；含非 ASCII 字节、`\u0000` 转义、三位及以上指数的数字一律按 `bad_message` 处理）——这些输入会让 Godot 的 UTF-8 / JSON 解析打印引擎错误，所以在解析前拒绝。HTTP 正文与 URL 路径同样处理。
- 滥用类 WS 日志（`ws_rejected`、`ws_evicted`、`ws_bad_handshake`、`ws_handshake_timeout`、`ws_preauth_flood`、`ws_frame_flood`、`ws_protocol_error`、`ws_message_too_big`、`ws_bad_message`、`ws_auth_failed`、`ws_version_mismatch`、`ws_slow_client`）按事件每 10 秒最多 10 行，其余汇总为一行 `log_suppressed {event, suppressed}`。`http_request` 访问日志仍是每请求一行（HTTP 有每 IP 连接上限，没有日志采样）。
- HTTP 只实现最小子集：每个连接一个请求（`Connection: close`）、不支持分块请求正文 / `Range` / 条件请求 / 压缩（压缩交给反向代理）。
- 被限流丢弃的消息不执行、不回 ack、不消耗 seq（只回一次 `error rate_limited`）。服务端只要求 seq > last_seq；客户端约定：`play_card` 待确认超过 1.5 秒或收到 `rate_limited` 即作废、不按原 seq 重发，之后用更大的 seq（可跳号、从不复用），重连后 `next_seq = max(next_seq, last_seq + 1)`。
- 坏消息（统一 `bad_message` 路径）：解码结果不是对象、字段类型不符（含 `target` 不是对象、`target.point` 不是有限 Vector2、`card_id` 不是字符串、`ready` 不是布尔、`ping.ts` 不是数字 / 短字符串）。鉴权前：回 `error bad_message` 后关闭。鉴权后：已在解码前计入限流；带合法 seq 的意图消耗该 seq 并回 `ack{ok:false, reason:"bad_message"}`（重复 seq 回缓存 ack），其余回 `error bad_message`，连接保持。原先 `target` / `point` 类型不对回 `invalid_target`，现改为 `bad_message`；越界坐标等语义错误仍由战斗核心回 `invalid_target`。
- 开局 / 重赛前要求双方都在线：`ready` 与 `rematch` 只有双方都 connected 时才进入 countdown；`finished` 中断线的席位清除 ready 与重赛投票（回来需重新投票）。倒计时结束时若有一方不在线（断线尚未被察觉等），**取消开局回到 `both_joined`**（不进入暂停），不在线一方取消准备。
- 对局种子：主种子与每方抽牌种子（`BattleSim` 第三个参数 `draw_seeds`）都是独立的 8 字节 CSPRNG 正整数（清最高位，63 位有效），只在服务端内存中，不进快照、事件与日志。
- guest 在开战前离开后席位空出，同一邀请链接可再次占用；房主在开战前离开直接关闭房间。
- 每局开始（含重赛）重置各席位 `pauses_used`。
- 平局时 `result.winner_side` 与 `BattleSim.winner` 一致为 `"draw"`，`winner_seat` 为 `""`。
- ack 的非出牌拒绝原因（契约未列）：`invalid_state`（当前状态不接受该意图）、`bad_message`（字段类型错误）、`opponent_left`（对手已离开时请求重赛）。HTTP 层另有契约外的通用错误：400 `bad_request`、404 `not_found`、405 `method_not_allowed`、408 / 413 / 431 / 501。
- 服务端发出 error / ack 后约 0.25 秒才真正关闭 WS：Godot 原生 `WebSocketPeer` 客户端在同一次 `poll()` 内完成关闭握手时会丢弃尚未读取的消息。
