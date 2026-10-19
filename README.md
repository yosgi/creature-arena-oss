# Creature Arena

俯视角、宝可梦由 AI 自主作战的战术对战游戏原型。玩家通过交换宝可梦和改变场地影响战局；这些操作消耗在对战中获得的能量。

## 核心循环

1. 宝可梦自动寻敌、移动和使用招式。
2. 双方在交战中积累能量。
3. 玩家选择交换宝可梦或改变场地，创造战术优势。
4. 一方的宝可梦全部失去战斗能力时结束对战。

## 首个原型范围

- 每方 2 只宝可梦，场上各 1 只。
- 1 张小型俯视地图。
- 交换宝可梦和 2 种场地操作。
- 清晰显示 AI 目标、招式范围、能量和场地效果。

首个可玩版本已实现：双方 AI 自动寻敌、移动、近战与远程招式；能量由造成／受到伤害和己方倒地产生；换人与草地／水域改场地都经战斗核心校验并真实改变数值（伤害倍率、回血、移速）。具体宝可梦素材的使用许可需在加入资源前逐项确认。

## 运行与测试

- 用 Godot 4.7 打开项目，运行主场景 `scenes/main.tscn`。没有本地 `assets/pokemon/` 时自动使用占位角色；有素材时可用 `godot --path . -- --placeholders` 预览无素材画面。
- 全部 headless 测试（战斗核心与平衡统计、精灵加载、战场画面、HUD、整场集成）：

```bash
godot --headless --path . -s res://tests/run_all.gd
```

全新克隆需先在编辑器中打开一次项目（或运行 `godot --headless --path . --import`）完成资源导入。

## 代码结构

- `data/battle_config.json`：全部数值（能量、费用、冷却、地形效果、角色、招式、地图）。
- `scripts/battle/`：纯逻辑战斗核心、单位 AI、对手战术 AI、碰撞与地形，不依赖场景树。
- `scripts/view/`：战场画面、八方向精灵与占位图形、技能与受击特效。
- `scripts/ui/battle_hud.gd`：竖屏 HUD 与指令按钮。
- `scripts/battle_main.gd`：组装与事件分发。接口约定见 [战斗系统接口约定](docs/battle_contract.md)。

## 下一阶段设计

手牌、非追踪投射物和每只宝可梦的三招制见 [手牌与三招制讨论稿](docs/card_combat_design.md)；单人练习与双人邀请房间见 [模式与房间设计](docs/modes_and_rooms.md)。这些机制尚未写入当前可玩版本。

## 实现交接

交给代码实现 Agent 的目标、边界、建议系统切分和验收条件见 [实现交接文档](docs/implementation_handoff.md)。

## 素材

首批地图与技能特效已加入 `assets/`。四只宝可梦的八方向动画仅保留在本地用于原型验证，不会提交到 GitHub。来源、作者和使用条件见 [素材清单](assets/ASSETS.md)。

## 手机战斗界面样机

运行主场景即为竖屏实战界面，底部为换宠、草地和水域按钮。布局与交互说明见 [手机战斗界面](docs/mobile_battle_ui.md)。

## 扩展素材库

后续地图、像素 UI、技能特效和音效的完整素材包存放在 [扩展素材库](asset_library/README.md)。PMD 全量角色与头像快照只存本地忽略目录，按需提取到项目。

## Cloudflare Pages

手机浏览器预览的 Web 导出与部署流程见 [Cloudflare Pages 文档](docs/CLOUDFLARE.md)。该发布仅包含当前单人原型；双人房间需要另行部署服务端。
