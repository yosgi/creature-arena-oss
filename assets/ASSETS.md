# 素材清单

本次收集日期：2026-10-19。项目内的素材分为两组：可随仓库分发的 CC0 场景与特效，以及仅在本地保留的《宝可梦不可思议迷宫》角色参考素材。

| 位置 | 内容 | 作者 / 来源 | 使用条件 |
| --- | --- | --- | --- |
| `terrain/punyworld-overworld-tileset.png` | 16×16 俯视角草地、水域、树木、石块和建筑地块 | Shade，[Puny World Tileset](https://opengameart.org/content/16x16-puny-world-tileset) | CC0；仓库内收录 |
| `effects/fireball.png` 等 8 个 PNG | 火、水、草、岩石、风系投射物与水花 | DevWizard，[Pixel Art Spells](https://opengameart.org/content/pixel-art-spells) | CC0；仓库内收录；源包仅抽取 PNG |
| `effects/pixelated_lightning.png` | 像素电光效果 | 13rice，[Radial lightning effect](https://opengameart.org/content/radial-lightning-effect) | CC0；仓库内收录 |
| `pokemon/{bulbasaur,charmander,squirtle,pikachu}/` | 八方向走路、待机、普通攻击、受击、倒地；各含动画、偏移、阴影和 XML | CHUNSOFT，经 [PMD SpriteCollab](https://github.com/PMDCollab/SpriteCollab) 整理 | **仅存本地，未提交 GitHub**；见下方说明 |

## 宝可梦角色素材

四个测试角色均有 `Walk`、`Idle`、`Attack`、`Pain`、`HitGround` 五组动画。PNG 的 8 行对应 8 个朝向，每行动画帧数可从同目录的 `AnimData.xml` 读取，不能假设所有角色都是同一帧数。另保留 `*-Offsets.png` 和 `*-Shadow.png`，方便后续对齐身体和阴影。实际 `credits.txt` 表明这四组是 **CHUNSOFT 官方原作图**。

SpriteCollab 的 [使用政策](https://github.com/PMDCollab/SpriteCollab#submission-and-use-policy)和 [CC BY-NC 4.0 文本](https://github.com/PMDCollab/SpriteCollab/blob/master/LICENSE.md)说明了社区投稿的非商业与署名条件；它不能替原作权利人授权官方角色图、宝可梦形象或商标。因此角色 PNG、XML 和 credits 只留在本地用于内部玩法验证。公开或商业发布前，须替换为有明确授权的角色素材，或取得相应授权。

参考版本：SpriteCollab `d7bec2755646d0ea6ee6027630635b2be62e4788`。本地文件可用 `tools/fetch_pokemon_reference.sh` 重取。若将来使用社区补绘角色，还应按对应目录的 `credits.txt` 标注作者，并重新核查每项素材的权利。

## 使用建议

- 地图地块为 16×16；可在 Godot 中按整数倍放大，保持像素边缘清晰。
- 角色原始格子大小不同。导入前按各角色 `AnimData.xml` 的 `FrameWidth`、`FrameHeight` 和帧数切图。
- `Pain` 可作为命中反馈，`HitGround` 用于倒地；技能效果可以与 `Attack` 同时播放。

## 扩展包

`assets/effects/spells/` 包含 DevWizard 全部 22 张技能 PNG。地图、UI、特效和音效的原始 CC0 包及校验信息见 [扩展素材库](../asset_library/README.md)。
