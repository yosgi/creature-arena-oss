# 初版音效素材

从 `asset_library/packs/` 中已收集的 Kenney CC0 音效包选出少量 OGG，供下一版实现直接引用。源包分别为 `interface-sounds.zip` 与 `impact-sounds.zip`，包内 `License.txt` 标明 CC0；下表是初步事件映射，需在游戏中试听、调音量并允许后续替换。当前运行代码尚未播放这些文件。

| 文件 | 来源 | 建议事件 |
| --- | --- | --- |
| `ui_click.ogg` | interface `click_002.ogg` | 菜单按钮 |
| `card_draw.ogg` | interface `open_002.ogg` | 抽到卡牌 |
| `card_play.ogg` | interface `drop_001.ogg` | 出牌确认 |
| `card_reject.ogg` | interface `error_002.ogg` | 出牌拒绝 |
| `resource_gain.ogg` | interface `confirmation_002.ogg` | 得球或奖励进度 |
| `signature_ready.ogg` | interface `bong_001.ogg` | 绝招蓄满 |
| `evolution.ogg` | interface `maximize_006.ogg` | 进化完成 |
| `hit_light.ogg` | impact `impactGeneric_light_001.ogg` | 轻攻击命中 |
| `hit_heavy.ogg` | impact `impactPunch_heavy_000.ogg` | 重攻击或绝招命中 |
| `barrel_land.ogg` | impact `impactPlank_medium_000.ogg` | 木桶落地 |
| `barrel_break.ogg` | impact `impactWood_heavy_000.ogg` | 木桶破坏 |

这些文件是可替换的占位音效，不代表已经完成绝招的完整三段式声音设计。来源和使用许可亦见 [素材清单](../ASSETS.md)。

## 战斗个性音效（`identity/`，v7）

每条进化线一份，供 `identity_proc.sfx` 经 `data/identity/<family>.json` 的 `sfx_sounds` 查找。全部用 `unzip -p` 从 `asset_library/packs/` 内已收集的 Kenney CC0 包中原样取出，未从网络下载、未重新编码。

| 文件 | 来源包 | 包内文件 | 用途 |
| --- | --- | --- | --- |
| `identity/pikachu.ogg` | `interface-sounds.zip`（Kenney Interface Sounds 1.0，CC0） | `Audio/glitch_002.ogg` | 皮卡丘 / 雷丘：侧移、静电释放、连锁电弧的短促电噪 |
| `identity/squirtle.ogg` | `impact-sounds.zip`（Kenney Impact Sounds，CC0） | `Audio/impactSoft_heavy_001.ogg` | 杰尼龟 / 卡咪龟 / 水箭龟：缩壳、架势、水炮击退的闷响 |
