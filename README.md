# Pokémon Rumblefield

[Play in your browser](https://creature-arena.pages.dev/). Pokémon battle automatically while you command a three-member team with swaps, shields, evolution, partner support and Ultimates. Play solo, challenge a friend, or team up for co-op adventures.

当前版本实现了 [下一版战斗与手机体验交接](docs/next_combat_mobile_handoff.md) 的 P0 + P1（常驻换人牌、进化保留已损 HP、伙伴削弱、原作招式与暴击 / 状态、逐招特效、触摸列表、图鉴、体型、双人合作剧情）与 [孵蛋养成](docs/egg_hatching_progression.md)（随机 AI 挑战、蛋池与保底、即得即孵、存档）；共享接口见 [接口约定 v5](docs/v5_contract.md)。

俯视角、宝可梦由 AI 自主作战的战术对战游戏原型。玩家拖拽手牌干预战局：换人、护盾、伙伴、进化和每只宝可梦的专属绝招；出牌消耗精灵球。支持单人对 AI 练习和双人邀请房间。

潮汐镇的单人和双人玩法见[自由探索试玩说明](tools/prologue/README.md)，后续方向见[开放世界冒险设计](docs/open_world_adventure.md)。

## 核心循环

1. 宝可梦自动寻敌、走位闪避，并自主使用两招小技能；投射物非追踪，可被躲开。
2. 精灵球与抽牌进度随时间缓慢增长，受击加速补球、命中加速抽牌；在场宝可梦逐步蓄力生成专属绝招牌。
3. 玩家拖拽手牌到目标：换人、护盾（减伤 40%，2 秒）、草地／水域场地、绝招（有预警区域，对手可走位、护盾或换人反制）。
4. 一方的宝可梦全部失去战斗能力时结束对战。

## 当前范围

- 每方 3 只宝可梦，主战 1 只常驻场上，可用伙伴牌临时召一只后备助战；职业（远程、近战、肉盾、辅助）决定属性倾向与走位。
- 手牌：第 1 格固定为常驻换人牌（每次 1 球，有最短间隔），其余为随机的护盾、伙伴、进化（上限 3 张）；专属绝招由在场宝可梦蓄力生成，最终进化后可由 AI 自动释放（先给玩家手动优先窗口）。
- 招式取自原作（`data/moves_canon.json`，按《朱／紫》或《晶灿钻石／明亮珍珠》的可学招式配置），带能力升降、麻痹 / 睡眠 / 眩晕、守住与暴击，每招有可辨认的特效（`data/vfx_profiles.json`）。
- 养成：随机 AI 挑战每胜利 3 场得 1 颗随机蛋，获得后即可孵化并解锁对应进化线；初始为妙蛙种子、小火龙、杰尼龟。
- 1 张无障碍的小型俯视地图，定时空投可破坏的木桶（奖励抽牌或精灵球进度）；地形由宝可梦技能改变。
- 中文 / English 界面与音效，设置在主菜单与战斗中均可打开。
- 单人练习：本机战斗核心对战术 AI，无需服务器。
- 选队预览：主菜单可从第一世代 151 个形态对应的 81 条战斗进化线选择三只初始形态，单人练习队伍保存在本机；内容结构见 [第一世代图鉴接入说明](docs/roster_gen1_151.md)。
- 好友房间：1v1、四人 2v2 与双人合作剧情（两人对两个服务端 AI，胜利后各自按本机进度结算首通与印记）。房主创建房间并分享 `/join/<token>` 链接，好友在手机浏览器打开即加入；服务端权威结算，支持刷新／断线重连、弃权判定与再来一局。
- 网页包包含第一世代全国图鉴 001–151 形态的八方向动画；来源与使用范围见 [素材清单](assets/ASSETS.md)。
- 绝招按 17 种机制演出，属性绝招可生成七种短时局部场地；具体效果与数值见 [大招与场地清单](docs/ultimate_patterns_and_fields.md)。

## 运行与测试

- 用 Godot 4.7 打开项目，运行主场景 `scenes/main.tscn`（主菜单）。默认加载 `assets/pokemon/` 中的角色动画；缺失时自动使用占位角色，也可用 `godot --path . -- --placeholders` 强制预览无素材画面。
- 本地双人：先导出网页包，再启动服务端（同时提供网页、房间 API 与 WebSocket），用两个浏览器标签页或两台手机访问 `http://<本机地址>:8080/`。详见 [服务端运行手册](docs/server_runbook.md)。

```bash
godot --headless --path . --export-release "Web (Cloudflare Pages)" build/web/index.html
```

```bash
godot --headless --path . -s res://server/server_main.gd -- --web-root=build/web
```

- 全部 headless 测试（战斗核心与卡牌、平衡统计、精灵加载、战场画面、HUD、应用壳与联网客户端、房间服务端、整场集成）：

```bash
godot --headless --path . -s res://tests/run_all.gd
```

全新克隆需先在编辑器中打开一次项目（或运行 `godot --headless --path . --import`）完成资源导入。

## 代码结构

- `data/battle_config.json`：全部战斗数值（精灵球、抽牌、卡牌、绝招、地形、角色、招式、地图）；`data/server_config.json`：房间服务；`data/client_config.json`：客户端连接的房间服务地址（`api_base_url`，空则与网页同域）。
- `scripts/battle/`：纯逻辑战斗核心、卡牌规则、单位 AI、对手战术 AI、碰撞与地形，单人与服务端共用。
- `scripts/view/`：战场画面、八方向精灵与占位图形、投射物、绝招预警与演出、视角翻转与远程插值。
- `scripts/ui/battle_hud.gd`：竖屏 HUD、拖拽手牌、精灵球与抽牌进度、绝招槽。
- `scripts/app/`：主菜单、单人／双人会话、房间页面、HTTP 与 WebSocket 客户端、网页桥接。
- `scripts/net/serde.gd`：网络 JSON 编解码。`server/`：房间与权威战斗服务端。
- 接口约定见 [战斗系统接口约定](docs/battle_contract.md) 与 [联网协议](docs/net_protocol.md)；设计见 [手牌与三招制](docs/card_combat_design.md)、[模式与房间设计](docs/modes_and_rooms.md)。

## 实现交接

交给代码实现 Agent 的目标、边界、建议系统切分和验收条件见 [实现交接文档](docs/implementation_handoff.md)。

## 素材

首批地图、技能特效与第一世代全国图鉴 001–151 形态的动画已加入 `assets/`。来源、作者和使用范围见 [素材清单](assets/ASSETS.md)。

## 手机战斗界面

竖屏战斗界面：顶部双方状态与场地信息，中部战场，底部精灵球、抽牌进度、手牌与绝招槽。布局与拖拽规则见 [手机战斗界面](docs/mobile_battle_ui.md)。

## 扩展素材库

后续地图、像素 UI、技能特效和音效的完整素材包存放在 [扩展素材库](asset_library/README.md)。PMD 全量角色与头像快照只存本地忽略目录；第一世代 151 个形态的运行所需图片已提取进项目。

## Cloudflare Pages

手机浏览器预览的 Web 导出与部署流程见 [Cloudflare Pages 文档](docs/CLOUDFLARE.md)。Pages 只托管静态网页：单人练习可直接使用；双人房间需另行部署服务端（见 [服务端运行手册](docs/server_runbook.md)），并在 `data/client_config.json` 的 `api_base_url` 填写其 https 地址后重新发布。未配置时点"PLAY WITH A FRIEND"会提示 ONLINE PLAY UNAVAILABLE。
