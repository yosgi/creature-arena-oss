# 手机战斗界面（v2：手牌与拖拽出牌）

更新：2026-10-19。本文记录当前 v2 界面；下一版还需按 [v3 战斗设计](combat_v3_design.md) 加入伙伴、进化、木桶，按 [本地化与音效设计](localization_audio_design.md) 加入中英文和声音。当前对应 [战斗系统接口约定 v2](battle_contract.md) 与 [手牌与三招制](card_combat_design.md)。保留 v1 的纵向结构（顶部双方状态、中央完整战场、底部操作区），底部从三个指令按钮改为"精灵球 + 抽牌进度 + 手牌 + 绝招槽"，出牌方式改为拖拽。宝可梦仍由 AI 自主移动与攻击，玩家只通过手牌干预。

## 布局（基准画布 720×1280 竖屏，随窗口等比缩放）

| 区域 | 基准高度 | 内容 |
| --- | --- | --- |
| 顶部 | 206（约 16%） | 左 YOU / 右 RIVAL 状态卡（名字、HP 条、队伍圆点，护盾生效时 HP 条描边）；跨界倒计时；地形信息带（当前场地 + 剩余秒数、效果说明、对手精灵球数与手牌数） |
| 战场 | 758（约 59%） | 480×576 世界等比缩放居中（基准下缩放约 1.32），四周深色留边；状态横幅（暂停 / 断线）浮在战场顶部 |
| 底部 | 316（约 25%） | 资源行、反馈行、卡牌行、底部 32 安全边 |

底部细节（相对底部区域顶边）：

- 资源行（中心 y=38）：5 个精灵球图标 + "x/5"；下一个空球内用扇形显示精灵球进度。右半为 DRAW 进度条与手牌数 "x/4"（满手时进度条变灰、数字变橙）。
- 反馈行（基线 y=96，24 号字）：事件文案；拖拽期间改为操作提示（DROP ON A BENCH POKEMON / RELEASE TO PLAY / LOW BALLS - RELEASE TO TRY ANYWAY / RELEASE TO CANCEL）。
- 卡牌行（y=112，高 180）：左侧 4 个普通卡槽（各约 120 宽），右侧绝招槽（164 宽，单手右拇指最易触及）。空槽为虚线框，下一个空槽从底部按抽牌进度填充并显示百分比。
- 后备宝可梦已生成的绝招卡：以 136×52 小卡浮在绝招槽正上方（反馈行右端），金色暗框 + "OWNER BENCHED"，不可拖动，轻点可看说明。

卡面：

- 普通卡：顶部类型色条（换人紫、护盾青、地形按场地色）、左上费用（精灵球小图标，个数 = 费用）、中部图标、名称（两词时分两行）、不可用时底部橙色原因简写：LOW BALLS / NO BENCH / SWAPPING / ACTIVE（同场地）/ OVER 等。不可用的卡半透明。
- 绝招槽（未蓄满）：在场宝可梦名、蓄力进度环与百分比（冷却中显示剩余秒数）、招式名、CHARGING / COOLDOWN。
- 绝招卡（就绪）：金色脉冲外发光，刚生成时一圈白光；宝可梦名、费用、招式名、READY 或原因（LOW BALLS / BUSY / COOLDOWN / OWNER BENCHED）。
- 新抽到的卡从小放大弹出；被拒的卡左右抖动、边框变红。

## 视角

HUD 与画面都接收 `viewer_side`。`opponent`（双人房间 guest 席位）时战场绕中心旋转 180°（含单位朝向、投射物方向、预警区域、地形障碍），本方永远在屏幕下方；HUD 的 YOU / RIVAL、手牌、精灵球、拖拽目标、事件文案都按 viewer_side 解释。翻转只作用于位置与方向，精灵、HP 条、文字保持正立。屏幕 ↔ 世界换算由 `ArenaView.screen_to_world / world_to_screen` 负责并已含翻转；HUD 与 ArenaView 必须处于同一坐标系（同一父节点、原点对齐），HUD 通过 `set_arena_view(view)` 取得换算并在布局变化时同步 `field_rect`。

## 出牌交互

按下卡牌 → 移动超过 14 基准像素即进入拖拽（否则视为轻点）→ 松手判定落点。

| 牌 | 合法落点（任一） | 发出的 target |
| --- | --- | --- |
| swap | ① 拖动时在战场底部、紧贴手牌区上方弹出的**目标条**中的后备头像卡（每个存活后备一张，220×118）；② 战场上本方在场单位 110 基准像素内（取默认后备 `get_swap_target`）；③ 顶部 YOU 状态卡（落在某个后备圆点附近取该后备，否则默认后备） | `{"unit_id": 后备}` |
| shield | ① 目标条中的本方在场单位卡；② 本方在场单位 110 基准像素内；③ YOU 状态卡 | `{"unit_id": 在场单位}` |
| terrain | 战场（480×576 区域）任意处 | `{"point": 世界坐标}`（仅用于演出起点） |
| signature | 战场任意处，松手点即瞄准点 | `{"point": screen_to_world(松手点)}` |

- **单手拇指可达**：本方单位常在屏幕下半部；换人 / 护盾的目标条固定出现在战场最下沿（手牌区正上方约 1 个卡高内），拇指从手牌上滑一小段即可命中，无需够到顶部状态卡。顶部 YOU 卡只是备用落点。
- 拖动中卡牌跟随手指，绘制在手指侧上方（屏幕右半时偏左、左半时偏右），进入战场后缩小到 55% 并半透明，避免挡住落点与预览；手指处画十字准星（白 = 当前位置合法，红 = 不合法）。
- 战场预览经 `ArenaView.set_aim_preview({kind, point, unit_id, valid, ...})`：绝招显示与真实结算一致的 circle / line 区域（从施放者当前位置出发、circle 中心截到射程、line 长度 = 射程）、射程虚线圈与招式名；换人 / 护盾高亮本方在场单位（换人显示 "SWAP IN 名字"）；地形全场色调 + 起点波纹。`valid=false`（`can_play_card` 不通过，如精灵球不足）时预览变红并标注原因。
- 松手在合法落点 → 发 `card_play_requested(card_id, target)`；即使本地预判不可打出（如 LOW BALLS）也发，由 sim / 服务器裁决（远程镜像可能落后一个快照），被拒时收到 `card_rejected`：卡牌飞回、抖动，反馈行显示原因（NOT ENOUGH POKE BALLS 等）。
- 发出后卡牌暂时从手中隐藏，等待卡牌真正离开手牌；1.5 秒内没有结果（远程 ack 未到）则飞回原位。
- 松手在非法位置或拖回底部手牌区 → 卡牌 0.22 秒飞回，不发信号。
- 轻点卡牌：战场底部弹出 2.4 秒的说明气泡（名称、费用、效果、该怎么拖），不出牌；轻点空的绝招槽显示当前蓄力进度说明。
- 战场区域的触摸与 v1 一样穿透给下层（`_has_point` 在战场区返回 false）；拖拽一旦从卡牌开始，后续移动 / 松开由 GUI 触摸焦点与鼠标焦点继续送到 HUD，所以拖进战场不会丢失。结算覆盖层出现时拦截全部输入。
- 触摸 / 模拟鼠标去重：`emulate_mouse_from_touch` 会为一次触摸同时产生触摸与鼠标事件（顺序因平台而异，Web 浏览器还可能在 touchend 后补发鼠标事件）。同一时刻只跟随第一个来源；另一来源在 350 毫秒、48 基准像素内（相对上一次按下或松开位置）的按下视为影子，连同其后续事件一起忽略。

## 战场表现

- **非追踪投射物**：按 `sim.projectiles` 的位置绘制，朝向 = velocity 方向，带运动拖尾；命中单位出火花，撞障碍 / 出界为尘土，射程耗尽淡出。
- **绝招预警**（windup 期间）：区域填充随前摇加深、内层从中心 / 起点按进度填满；外圈从 1.6 倍（line 为 1.7 倍宽）收缩到区域边界作为倒计时；边框闪烁频率从 3 Hz 升到 12 Hz。本方预警为青色；**对方预警为红色填充 + 黄色闪烁边、旋转虚线外环（circle）或流动的 V 形箭头（line）**，同时整个战场边框红色脉冲，反馈行显示 "RIVAL CHARGING 招式名!"。施放者脚下有施法光环，头顶显示招式名与剩余秒数（对方红底）。
- **结算**：circle 用招式 vfx 序列帧放大到 2.5 倍半径 + 落雷折线 + 两道冲击环；line 为外辉 + 白芯光束，vfx 序列帧沿方向滚动平铺，末端冲击环；均伴随屏幕震动 0.35 秒（未命中时减弱）和 0.16 秒的全屏闪光（只覆盖战场矩形）、大号招式名飘字，未命中时加 "MISS"。
- **取消**：预警轮廓碎裂成灰色碎片下落淡出，施放者头顶 "CANCELLED"。
- **护盾**：单位身上半透明气泡（高光弧 + 旋转光点），剩余 0.6 秒时闪烁；施加时播放护盾序列帧，结束时破裂光环；受击时气泡亮一下。
- **远程模式**（`set_remote_mode(true)`）：单位显示位置对快照位置指数逼近（速率 14/秒，超过 96 世界单位直接跳到目标，如换人出生点）；投射物在两次快照之间按 velocity 外推，最多 0.35 秒且不超过 `travel_left`；绝招倒计时在快照之间本地连续递减。
- 字号：战场飘字与标签不低于 10 屏幕像素。

## 事件反馈文案（英文大写）

反馈行按优先级覆盖：警报（对方绝招预警）> 重要（被拒、绝招结算 / 取消、倒地）> 普通（出牌、换人、护盾、地形）> 信息（抽牌、得球）；低优先级文案不打断仍在显示的高优先级文案。

| 事件 | 本方 | 对方 |
| --- | --- | --- |
| card_played | swap: "GO, 名字!"；terrain: "GRASS FIELD: 效果说明"；shield / signature 由后续事件说明 | "RIVAL SWAPPED TO 名字" / "RIVAL SET WATER FIELD" / "RIVAL PLAYED SHIELD" |
| signature_ready | "THUNDERBOLT READY!"（绝招槽白光） | — |
| signature_telegraph | "PIKACHU CHARGING THUNDERBOLT" | "RIVAL CHARGING SOLAR BEAM!"（红色闪烁） |
| signature_resolved | "THUNDERBOLT HIT!" / "THUNDERBOLT MISSED" | "RIVAL SOLAR BEAM HIT!" / "DODGED SOLAR BEAM!" |
| signature_cancelled | "THUNDERBOLT INTERRUPTED" | "RIVAL FLAMETHROWER CANCELLED" |
| shield_applied / expired | "SHIELD UP: -40% DMG 2S" / "SHIELD FADED" | "RIVAL SHIELDED 名字" |
| pokeballs_changed | 球图标闪光；受击得球时 "+1 POKE BALL FROM DAMAGE" | — |
| card_drawn | "DREW SHIELD"（新卡弹出；开局发牌不提示） | — |
| card_rejected | 原因长文案，如 "NOT ENOUGH POKE BALLS"、"OWNER IS ON THE BENCH" | —（只发给出牌方） |
| unit_fainted / unit_swapped / terrain_expired | 同 v1 | 同 v1 |

## 结算覆盖层与横幅

- `battle_ended` 后显示 VICTORY / DEFEAT / DRAW（按 viewer_side 判断）、原因（KNOCKOUT / TIME UP / FORFEIT）与用时。
- `set_result_actions("solo")`：REMATCH（`restart_requested`）+ MENU（`exit_requested`）。`set_result_actions("duo")`：REMATCH 为投票，按下后发一次 `restart_requested` 并变为 "WAITING FOR RIVAL"（再按无效）+ LEAVE（`exit_requested`）。`setup()` 重置投票状态。
- `set_status_banner(text)`：战场顶部琥珀色横幅（如 "OPPONENT DISCONNECTED 24S"），`""` 清除；不拦截输入。

## 数值（以 `data/battle_config.json` 为准，2026-10-19 取值）

精灵球开局 2、上限 5、约 12 秒自然 +1，受击加速；抽牌开局 2 张、手牌上限 4、约 15 秒自然抽 1 张，命中加速。费用：换人 1、护盾 1、地形 2、绝招 3。护盾减伤 40%、持续 2 秒。绝招在场约 30 秒蓄满，命中加速。界面文字全部从配置读取，不写死。

## 字号与可读性

所有 HUD 文字基准字号 ≥ 20，`_text` 缩小适配时下限 10 屏幕像素，因此 360×640 物理分辨率下不再出现 v1 的 9 像素丢笔画问题（`tests/test_ui_hud.gd` 在 360×640 下断言 HUD、拖拽层、说明气泡、结算层与战场标签的最小字号 ≥ 10）。卡牌费用的精灵球小图标在 360×640 下半径约 4 像素，仅作辅助，费用同时体现在说明气泡中。

## 测试与截图

- `godot --headless --path . -s res://tests/test_view_arena.gd`、`test_view_sprites.gd`、`test_ui_hud.gd`：均用 `OS.add_logger` 断言零 error / warning；HUD 输入经 `SubViewport.push_input` 走真实 GUI 路由。
- 截图：`godot --path . --write-movie <dir>/f.png --fixed-fps 10 --quit-after 150 res://tests/view_demo.tscn`（可加 `-- --viewer=opponent`、`--remote`、`--placeholders`），`res://tests/ui_demo.tscn` 同理（`-- --viewer=opponent`）。两个 demo 都用 mock sim（`tests/view_mock_sim.gd`、`tests/ui_mock_sim.gd`，v2 契约鸭子类型），不依赖开发中的战斗核心。

## 下一步需要验证

- 真机单手测试：目标条位置与 110 像素单位命中半径是否合适；绝招瞄准点就在手指下，手指会挡住落点附近（预览区域足够大时问题不大，必要时可加"瞄准点上移"偏移，需同步测试与文档）。
- 拖拽换人 / 护盾时目标条会盖住战场最下沿约 130 基准像素，本方单位恰好在那里时仍可直接落在目标条上，但看不到单位本身。
- 对方预警的醒目程度与本方角色可读性的平衡（红色填充在草地上偏棕），以及远程模式下 10–15 Hz 快照的插值观感，需要两台手机实测。
