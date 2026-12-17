# 素材清单

本次收集日期：2026-10-20。项目内包含 CC0 场景与特效，以及供个人原型使用的《宝可梦不可思议迷宫》角色参考素材。角色动画也会进入公开网页导出。

| 位置 | 内容 | 作者 / 来源 | 使用条件 |
| --- | --- | --- | --- |
| `terrain/*.png`、`../asset_library/catalog/terrain.csv` | 8 张俯视地图图集：草地、森林、城镇、农田、沙地、雪地、冰、水、熔岩等；16、20、32 像素规格 | Shade、Kenney、marionline、Spring Spring、Ogrebane；逐图来源见索引 | CC0；仓库内收录 |
| `effects/spells/`、`effects/particles/`、`../asset_library/catalog/effects.csv` | 22 张像素技能动画图条、71 张粒子贴图，按属性和用途建立索引 | DevWizard、Kenney；逐图来源见索引 | CC0；仓库内收录 |
| `effects/pixelated_lightning.png` | 像素电光效果 | 13rice，[Radial lightning effect](https://opengameart.org/content/radial-lightning-effect) | CC0；仓库内收录 |
| `props/barrel.png` | 场上补给木桶像素图条（21×27 一格 × 4：完好 / 裂纹 / 重裂 / 受击白剪影） | 项目原创，`tools/vfx/gen_barrel_sprite.py` 逐像素生成；曾比对 Kenney Roguelike RPG 的木桶格，9×11 像素过小、与土色地面同色，未采用 | 项目自有；仓库内收录 |
| `audio/*.ogg` | 11 个初版界面、卡牌、命中与木桶音效；映射见 [音效清单](audio/README.md) | Kenney `interface-sounds.zip`、`impact-sounds.zip` | CC0；仓库内收录，尚未接入运行代码 |
| `pokemon/{mapleling,pinecurl,tapwren,orchardgrub,strawcaw,nestkeeper,capfrog,hollowbadger,cragbadger,russetail,thornbeetle,mistmoth,crimsonhart,emberstag}/` | 第一章 14 个原创伙伴形态的八方向动画（待机、行走、攻击、受击、倒地） | 项目原创，`tools/prologue/art_gen/creatures.py` 用椭球部件程序化渲染生成；只沿用现有角色 `AnimData.xml` 的帧数与时长，不读取、不描摹任何现有角色图。对照表见 `docs/art/chapter1_creatures.png` | 项目自有；仓库内收录 |
| `pokemon/` | 第一世代全国图鉴 001–151 个形态的八方向动画；每只按需收录运行所需动作 | CHUNSOFT 与 SpriteCollab 投稿者；每只见 `credits.txt`，经 [PMD SpriteCollab](https://github.com/PMDCollab/SpriteCollab) 整理 | 个人原型使用；已收录进仓库与公开网页，见下方来源说明 |

## 宝可梦角色素材

丰缘首批公开 22 条进化线，共 42 个形态。动作取自同一 PMD SpriteCollab 本地快照，每个角色目录附带原始 `AnimData.xml` 和 `credits.txt`，按运行所需导入动画。

第二世代全国图鉴编号 152–251 共 100 个形态均已接入。每个目录均保留原始 `credits.txt` 与 `AnimData.xml`，只导入实际使用的动作。具体动作回退与来源见 [第二世代接入记录](../docs/johto_roster_rollout.md)。

四个初始测试角色均有 `Walk`、`Idle`、`Attack`、`Pain`、`HitGround` 五组动画。第一世代 151 个编号形态已接入；部分没有 `Pain` / `HitGround`，运行时依次使用 `Hurt` / `Faint`，仍无倒地帧时以 `Sleep` 姿态配合淡出。PNG 的 8 行对应 8 个朝向，每行动画帧数可从同目录的 `AnimData.xml` 读取，不能假设所有角色都是同一帧数。另保留 `*-Offsets.png` 和 `*-Shadow.png`，方便后续对齐身体和阴影。实际 `credits.txt` 表明这四组是 **CHUNSOFT 官方原作图**。

SpriteCollab 的 [使用政策](https://github.com/PMDCollab/SpriteCollab#submission-and-use-policy)和 [CC BY-NC 4.0 文本](https://github.com/PMDCollab/SpriteCollab/blob/master/LICENSE.md)说明了社区投稿的非商业与署名条件；它不能替原作权利人授权官方角色图、宝可梦形象或商标。当前根据项目所有者要求，将这些角色用于公开可访问的个人原型；这不表示已取得原作权利人的授权。

四个初始角色参考版本：SpriteCollab `d7bec2755646d0ea6ee6027630635b2be62e4788`；其余形态取自 `f31f25893fe2358e73bc9582f2de9a445ddaa9ad`。151 个形态的运行图片已收录在仓库；`tools/fetch_pokemon_reference.sh` 可重取最初 11 个形态。若将来使用社区补绘角色，还应按对应目录的 `credits.txt` 标注作者，并重新核查每项素材的权利。

## 第一章原创伙伴

枫树林、果园坡的 12 个原创物种和 2 个进化形（岩爪獾、炽枫鹿）是本仓库自己生成的原创作品，不属于 SpriteCollab 或任何系列作品素材。
每个目录的 `credits.txt` 注明生成脚本和借用帧时长的参考角色。改造型、配色或动画后重新运行 `python3 tools/prologue/art_gen/creatures.py`，
会同时更新图集、`AnimData.xml`、`data/battle_sprite_silhouettes.json` 中对应条目和对照表。

## 使用建议

- 地图图集以 16×16 为主，季节图集为 20×20，独立雪地图集为 32×32。不同套图不要直接混用同一 TileSet 格子大小；可在 Godot 中按整数倍放大，保持像素边缘清晰。
- 角色原始格子大小不同。导入前按各角色 `AnimData.xml` 的 `FrameWidth`、`FrameHeight` 和帧数切图。
- `Pain` 可作为命中反馈，`HitGround` 用于倒地；技能效果可以与 `Attack` 同时播放。

## 扩展包

`assets/effects/spells/` 包含 DevWizard 全部 22 张技能 PNG；`assets/effects/particles/` 有 Kenney 的 71 张 512×512 静态粒子贴图。地图、UI、特效和音效的原始 CC0 包及校验信息见 [扩展素材库](../asset_library/README.md)。

## 地形与技能特效索引

- [地形索引](../asset_library/catalog/terrain.csv)：记录每张图的像素尺寸、格子大小、地形类别、来源和裁切注意事项。Kenney Roguelike 图集的格子之间有 1 像素间距，具体见 `terrain/kenney_roguelike_sheet_info.txt`；Ogrebane 图集有边距，应手工裁切。
- [特效索引](../asset_library/catalog/effects.csv)：记录逐张图片尺寸、技能建议属性、帧尺寸、帧数和来源。`spells/` 是横向动画图条；`particles/` 是单张静态图，应用作 Godot 粒子纹理，不能当作动画帧。
- 属性分类是本项目的使用建议，并非素材原作者给出的宝可梦技能名称。电系已有电光和火花；毒系、虫系等仍需通过现有可着色特效或后续专用素材补齐。
- 这些 CC0 图集的画风不完全统一。正式地图应先选定一套主图集，其他套按需要重绘或调色。
