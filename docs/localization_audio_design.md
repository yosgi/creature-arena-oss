# v3 中英文与音效设计

状态：2026-10-19 新增范围；**设计与素材准备，当前运行代码尚未实现**。与 [v3 战斗设计](combat_v3_design.md) 一起交给 Claude 主 Agent。首批目标语言为简体中文 `zh_CN` 和英文 `en`，音效先覆盖卡牌、战斗与关键反馈；背景音乐不在这次范围内。

## 中英文

- 所有玩家可见文字走稳定的本地化 key：主菜单、房间邀请与错误、准备／重连／结果、卡牌名和说明、宝可梦与招式名、职业、进化阶段、伙伴状态、木桶奖励、战斗反馈、设置与音量。现有脚本里的大写英文提示也要迁移，不能只翻译菜单。
- 默认根据浏览器／系统语言选中文或英文；其他语言落到英文。主菜单与战斗中的设置入口都可随时切换语言，选择保存在本设备，刷新和重连后保留。语言只改变本地呈现，不进入战斗随机种子、服务端结算或房间协议。
- 服务端继续返回稳定错误码、卡牌 ID、招式 ID 和事件数据；客户端把它们映射为两种语言。变量文案使用占位符（例如 `{name}`、`{seconds}`、`{amount}`），不要拼接英文片段或把已翻译文本用于逻辑判断。
- 翻译表必须按 key 完全对齐，缺失 key 时开发版报告，正式版回退到英文。数字、秒数和费用在两种语言下都保持清楚；宝可梦名称可用官方常见译名，招式中文名在同一词表中统一。
- Web 包需自带许可明确、覆盖简体中文的字形。手机 360×640 下检查两种语言的卡牌名、按钮、错误信息和竖屏布局；长文案可换行或显示说明气泡，不能缩到不可读。

| key 示例 | 简体中文 | English |
| --- | --- | --- |
| `menu.solo` | 单人练习 | Solo Practice |
| `menu.friend` | 好友对战 | Play with a Friend |
| `card.partner` | 伙伴助战 | Partner Assist |
| `card.evolve` | 进化 | Evolve |
| `status.partner_time` | 助战剩余 {seconds} 秒 | Partner: {seconds}s left |
| `status.signature_auto` | 自动绝招即将释放 | Auto signature incoming |
| `error.no_bench` | 没有可用的后备宝可梦 | No available reserve Pokémon |

## 音效与混音

本次只要求音效，不预设音乐。音效由**已结算的战斗事件或本地 UI 交互**触发；联网模式不能因预测、ack 和快照重复播放同一事件。绝招要分为蓄满提示、预警／蓄势、释放、命中或落空；进化与伙伴入场也需要能让玩家立即辨认的独立声音。

| 优先级 | 事件 | 初版音色方向 |
| --- | --- | --- |
| 高 | 绝招蓄满／预警／释放／命中，进化完成，胜负 | 有层次的上升提示、蓄势、冲击和尾音；同一绝招声组按事件时间衔接 |
| 中 | 伙伴入场与技能、护盾、治疗／增益、木桶空投／破坏、换人、宝可梦倒地 | 短而明确，和攻击命中声区分 |
| 低 | 普通攻击发射／命中、抽牌、得球、拖牌释放、按钮点击／拒绝 | 轻量、可重复听，避免高频刺耳 |

- 用 SFX 总音量滑杆和静音按钮；默认适中，设置跨刷新保留。高优先级声音压低短时间内的普通攻击声；同类命中声设最短触发间隔和同时播放上限，避免多只宝可梦／木桶碰撞时爆音。
- 手机浏览器常要求首次手势后才可播放音频：在用户第一次点击／触摸后启用音频；在此之前游戏仍可正常运行，不能卡在无声等待。切后台和断线重连时停止持续音，恢复后不补播旧事件。
- 声音是视觉信息的补充。即使静音，绝招预警、木桶降落、进化完成、伙伴退场和资源奖励仍有清楚的视觉提示。
- 初版从 [已收集音效](../assets/audio/README.md) 中挑选。Kenney 的 CC0 文件可用于原型；绝招最终版本可在同一事件映射上替换或叠加专用素材。逐个事件集中配置音频路径、音量、音高变化和并发限制，不在多个 UI／视图脚本中散写路径。

## Claude 实现与验收

1. 先抽出玩家可见文案 key 和中英文词表；语言切换独立于战斗状态；再处理各界面、卡牌、职业／进化、网络错误和事件反馈。
2. 建立一处音效事件映射和播放层，区分本地 UI 声与服务端确认的战斗声；将声音归属与视角绑定，让自己受击／对手受击可有不同音量或位置。
3. 验证两种语言下从主菜单到单人结算及双人邀请／断线提示全流程无漏译、无 key 直出；在 360×640 上可读。切语言后当前手牌、HP、房间凭证和对战进度不变。
4. 在手机浏览器验证首触后能听到声音、静音和音量持久化；连续投射物和伙伴同时攻击不爆音；断线重连不重复播放绝招或木桶事件。无音频设备时战斗仍可完成。

## 实现说明（应用层、本地化与音效，2026-10-19）

**文件**

| 文件 | 作用 |
| --- | --- |
| `scripts/i18n/loc.gd` | 静态 Loc API；新增便捷查询 `pokemon_name / move_name / card_name / card_desc / role_name / status_name / terrain_name / reject_text / error_text / error_title / language_name` 与 `reload_tables()`（经 preload 常量调用 `Loc.reload()` 会命中 GDScript 资源自身的 `reload()`，请用 `reload_tables()`） |
| `data/i18n/common.json` | 通用词、对战结果、`error.<code>` 与 `error.<code>.title`（协议与客户端全部错误码 + `error.unknown`）、`reject.<reason>`（契约 v2+v3 与客户端合成原因 + `reject.unknown`） |
| `data/i18n/content.json` | `pokemon.<id>.stage<n>`、`move.<id>`、`card.<def_id>(.desc)`、`role.*`、`status.*`、`terrain.*(.desc)`、`type.*` |
| `data/i18n/app.json` | 主菜单、房间（连接 / 大厅 / 邀请 / 结果）、错误页、战斗横幅 `banner.*`、设置 |
| `scripts/app/settings_store.gd` | 设置存储：language、sfx_volume（0..1，默认 0.7）、muted |
| `scripts/app/settings_panel.gd` | 设置覆盖层：语言（中文 / English）、音效音量滑杆、静音开关 |
| `scripts/audio/sfx_player.gd` | 音效播放层（Node） |
| `data/sfx_config.json` | 音效定义与事件 / UI 映射（全项目唯一出现音频路径的地方） |

**设置存储**：Web 版写 `localStorage["creature_arena.settings"]`（JSON，经 `web_bridge.local_get/local_set`），桌面版写 `user://settings.cfg`。首次运行没有保存过语言时，Web 用 `navigator.languages[0]`（取不到退回 `OS.get_locale()`），桌面用 `OS.get_locale()`，经 `Loc.normalize` 映射：中文（含繁体与地区变体）→ `zh_CN`，其余 → `en`。设置不写 sessionStorage、不进入任何网络消息，席位凭证与之互不影响。

**语言切换**：`app_main` 启动时 `settings.apply_locale()`；菜单、房间页、设置层、战斗屏在 `_enter_tree/_exit_tree` 订阅 / 退订 `Loc`，切换时只重写文字。远程会话不再保存英文文案：等待页用 `busy_key`，横幅保存 `banner.*` key 与参数，`get_banner()` 按当前语言生成，战斗屏在语言切换时重新下发给 HUD。错误页文案由 `app_errors.gd` 经 Loc 生成，逻辑只看错误码。所有 app 屏幕的 Label / Button 经 `UiStyle` 使用 `Loc.font()`；`project.godot` 的 `gui/theme/custom_font` 指向同一字体，引擎默认主题与 `ThemeDB.fallback_font` 也随之可显示中文。

**设置入口**：主菜单"设置"按钮；战斗中 HUD 发 `settings_requested()` → `battle_screen.settings_requested` → `app_main.open_settings(true)`。覆盖层只是叠在最上层的 Control，会话照常 `update`，不暂停本地或服务端时钟。

**字体重建**：新增或修改中文文案后运行 `python3 tools/subset_cjk_font.py`（源字体 `.asset-cache/fonts/NotoSansSC-Regular.otf`），然后让 Godot 重新导入 `assets/fonts/NotoSansSC-Subset.otf`（打开编辑器或执行一次导出）。`tests/app/test_i18n_tables.gd` 会逐字检查子集源文件与 `Loc.font()` 是否覆盖全部词表字符；后者在重新导入前会报缺字。

**音效映射**：`data/sfx_config.json` 的 `sounds` 定义每个 sfx id（path、volume_db、可选 pitch、pitch_jitter、min_interval、max_concurrent、priority 1–3）；`events` 把战斗事件映射到 sfx id，可写条件：`own_only`（仅本方，如抽牌、拒绝、绝招蓄满）、`cases`（`min` 数值下限，如得球 `delta >= 1`、伤害 `amount >= 16` 或 `effectiveness >= 1.5` 为重击；`equals`，如 signature 出牌；`nonempty`，如绝招 `hit_ids` 命中 / 落空；`equals_viewer`，如胜负）、`side_from`（无 side 字段时由单位 id 推出归属，用于对方音量）；`ui` 映射 `ui_click / card_pick / card_drop / card_reject`。`mix` 设对方事件衰减、声部上限与压低参数。初版多个 sfx id 复用 11 个占位 OGG，用不同音高 / 音量区分，替换素材只改这个文件。招式覆盖按 `move_sounds`（基础招式 id）→ `type_sounds`（招式属性，`{type: {cast / impact / pulse / status: sfx id}}`；目前电、火、冰、水、毒、地面 / 岩石、飞行各有命中音，只替换普通 `damage` 命中，绝招结算与重击仍用通用音）→ 通用映射。只由画面时序决定的声音（进化蓄力 / 揭晓、精灵球开球 / 回收）由 `ArenaView.sfx_cue` 发出 `view_*` 事件，经同一 `events` 映射与过时规则播放；对应的 sim 事件 `evolved` / `unit_swapped` 不配音（低特效跳过变形时只有揭晓声）。胜负不配短音（胜利 / 失败音乐同帧开始），平局放 `battle_draw`。

**播放与节流**：`battle_screen` 把分发给画面 / HUD 的每个已结算事件交给 `sfx.play_event(ev, viewer_side)`，HUD 的 `ui_sound(ui_id)` 与菜单 / 房间按钮交给 `play_ui`。同一 sfx id 有最短间隔与并发上限，全局最多 12 个声部；priority 3（绝招、进化、胜负）播放后 0.6 秒内 priority 1 的普通命中降低 9 dB；对方事件降低 4 dB。静音或音量 0 时不发声并停止正在播放的声音。Web 端首个点击 / 触摸 / 按键前直接丢弃声音（不排队），失去焦点 / 切后台时停止全部声音。远程会话在重连同步快照前由 `battle_socket` 丢弃 events；战斗屏另对时间早于当前 sim 时间 0.75 秒以上的事件只更新画面不补播声音。

**测试**：`tests/app/test_i18n_tables.gd`（词表对齐、配置 / 错误码 / 拒绝原因覆盖、Loc API、字体逐字覆盖）、`tests/app/test_i18n_lint.gd`（app / ui 脚本中写死的玩家可见文字）、`tests/app/test_app_settings.gd`（语言检测与持久化、设置层、菜单即时刷新、设置层不暂停会话）、`tests/view/test_audio_sfx.gd`（配置完整性、映射、节流、并发、压低、静音与音量持久化、首触解锁），`tests/app/test_app_sessions.gd` 增加 HUD 新信号、重连不补播、切换语言不改会话、v3 快照远程镜像一致。
