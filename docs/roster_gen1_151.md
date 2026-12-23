# 第一世代 151 只接入

2026-10-21。运行时图鉴与战斗共用 `data/roster_001_151.json`，按全国图鉴 001–151 排序。151 个形态归入 81 条可编队、可通过孵蛋解锁的战斗进化线；先前的 001–100 数据与存档 family id 保持稳定。服务端合作房间的合法阵容也读取同一文件。

101–151 的中英文名、属性、基础种族值与进化关系来自 PokéAPI CSV；默认形态的八方向待机、走路、攻击动画来自本地 SpriteCollab 快照。所有 51 个新形态都通过运行时精灵读取器校验。多数没有独立倒地帧，沿用 Hurt / Faint / Sleep 回退，不能视为新制作的完整受击动画。每个角色的原始作者记录保留在 `assets/pokemon/<id>/credits.txt`。

新增的 37 条战斗进化线有本作五定位、移动姿态、按形态变化的基础属性和两小技能、绝招、伙伴技；招式使用现有属性模板，新形态的专属被动、原作逐招配招与独立特效尚未逐只制作。霹雳电球现可进化为顽皮雷弹。鲤鱼王进化暴鲤龙有明显属性跃升。伊布目前在战斗内默认进化为水伊布；雷伊布、火伊布作为独立可孵化、可编队角色接入。三分支的进化选择界面留待单独实现。

孵蛋池覆盖全部 78 条非初始进化线。传说蛋池含急冻鸟、闪电鸟、火焰鸟、超梦、梦幻：三场胜利品质分达到 4 才有 0.5% 概率，到 6 为 1%。所有蛋获得后均可立即孵化；所中池已空时，空池循环会找到尚未获得的家族，不会过早发纪念蛋。旧存档以既有 family id 继续读取。

重建新批次需 PokéAPI `data/v2/csv` 与本地 SpriteCollab 快照：`python3 tools/build_gen1_151.py --csv-dir <csv目录> --archive <SpriteCollab.zip>`。重建后运行 `python3 tools/subset_cjk_font.py <NotoSansSC-Regular.otf>`，并跑 `godot --headless --path . -s res://tests/creatures/test_roster_151.gd`、`test_progress_content.gd`、`test_eggs.gd`、`test_pokedex.gd`。素材来源和公开使用范围见 `assets/ASSETS.md`。
