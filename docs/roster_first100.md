# 全国图鉴前 100 个编号：内容接入说明

更新：2026-10-20。本地内容基线，尚未部署。后续产品工作见 [单人进度与 2v2 交接](progression_2v2_handoff.md)。

## 已接入

- `data/roster_001_100.json`：按全国图鉴编号 001–100 排列的 100 个形态；每条有稳定 ID、中英文名、主要/次要属性、进化线 ID、阶段和精灵目录。100 个形态归为 44 条在此编号范围内起始的进化线；后来世代才出现的前置或后续形态不计入本批次。
- `assets/pokemon/`：100 个形态各有运行所需的 PNG、`AnimData.xml` 和原始 `credits.txt`。优先加载原始动作；缺少 `Pain`/`HitGround` 时映射 `Hurt`/`Faint`，仍缺倒地帧时使用 `Sleep`；大针蜂没有独立待机帧时以走路帧代替。部分角色的倒地动作因此只是过渡表现。
- `BattleConfig.load_default()` 合并 40 条新增进化线与公共技能模板；原有皮卡丘、杰尼龟、小火龙、妙蛙种子四条定制进化线保持优先。每条进化线都有两招小技能、一招绝招、一招伙伴技能和可达的进化阶段。新增内容用职业与属性模板起步，数值和演出需要后续试玩平衡与逐只设计。
- 主菜单“选择队伍”可从 44 个初始形态中选三只，单人练习使用该队伍；Web 保存于本机 `localStorage`，桌面保存于 `user://solo_team.json`。好友房间仍沿用当前固定队伍，正式的解锁与存档系统尚未接入。
- `data/i18n/content.json` 包含 100 个形态的英文、简体中文名称及新增技能文字；字形已加入网页字体子集。

## 数据来源与更新

编号、进化关系、双语名称、基础属性取自 [PokéAPI 数据仓库](https://github.com/PokeAPI/pokeapi/tree/master/data/v2/csv) 的 `pokemon_species.csv`、`pokemon_species_names.csv`、`pokemon.csv`、`pokemon_types.csv` 和 `pokemon_stats.csv`；角色参考图取自 [PMD SpriteCollab 快照](https://github.com/PMDCollab/SpriteCollab/tree/f31f25893fe2358e73bc9582f2de9a445ddaa9ad) 默认形态目录。各形态作者与许可见本地 `credits.txt` 和 [素材清单](../assets/ASSETS.md)。此项目按所有者要求作为个人原型使用，不代表取得官方宝可梦形象的授权。

## Claude 接手时的边界

当前 100 个形态是**内容与单人试玩基线**。玩家尚不能通过 NPC 首通逐个解锁；图鉴三态、可靠单人存档、账号同步、多人自选队伍和 2v2 房间均未完成。接入单人进度时，应把 `forms` 作为图鉴唯一来源，以 `family_id` 控制可编队的初始形态；对局内进化阶段只改变该局单位，不直接授予永久解锁。不要把 100 个形态错误地当成 100 个可独立编队的初始种类。

内容校验：`godot --headless --path . -s res://tests/test_roster_100.gd`，另有精灵、翻译、战斗和选队测试。内容表中的技能为当前可运行模板，不等于 100 只宝可梦的最终专属招式。调整技能时同时更新双语文字与战斗测试。
