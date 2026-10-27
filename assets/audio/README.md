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

## 第二批战斗音效（声音修正）

同样来自 `asset_library/packs/` 的 Kenney CC0 包（`interface-sounds.zip` = Kenney Interface Sounds 1.0，`impact-sounds.zip` = Kenney Impact Sounds，`rpg-audio.zip` = Kenney RPG Audio，包内 `License.txt` 均为 CC0）。单声道原件用 `unzip -p` 原样取出；包内为立体声的文件用 Blender 5.2 自带的 Audaspace（`aud`）混成单声道、峰值归一到约 -1.5 dB 后重新编码为 OGG Vorbis（48 kbps），以减小移动端体积。

| 文件 | 来源包 | 包内文件 | 处理 | 用途（sfx id） |
| --- | --- | --- | --- | --- |
| `status_control.ogg` | interface | `Audio/question_004.ogg` | 原样 | `status_control`：麻痹 / 睡眠 / 眩晕 / 冰冻落地（替换 error 提示音） |
| `status_debuff.ogg` | interface | `Audio/minimize_009.ogg` | 原样 | `status_debuff`：攻击 / 防御 / 速度下降、减速的下行音 |
| `status_poison.ogg` | interface | `Audio/drop_003.ogg` | 单声道 + 归一 | `status_poison`：中毒 / 剧毒 / 寄生种子的气泡声 |
| `status_burn.ogg` | interface | `Audio/scratch_005.ogg` | 原样 | `status_burn`：灼伤的噼啪声 |
| `faint.ogg` | interface | `Audio/minimize_006.ogg` | 原样 | `faint`：倒下的下坠音（evolution.ogg 的反向） |
| `critical.ogg` | impact | `Audio/impactPlate_heavy_000.ogg` | 单声道 + 归一 | `critical`：更亮更脆的暴击命中 |
| `shield.ogg` | interface | `Audio/glass_001.ogg` | 原样 | `shield`：护盾展开 |
| `protect.ogg` | interface | `Audio/maximize_007.ogg` | 原样 | `protect`：守住屏障升起 |
| `evolution_charge.ogg` | interface | `Audio/maximize_004.ogg` | 原样（配置里 pitch 0.45 拉长到约 0.93 秒） | `evolution_charge`：进化剪影变形段的上升蓄力 |
| `partner_summon.ogg` | interface | `Audio/maximize_009.ogg` | 原样 | `partner_summon`：伙伴登场 |
| `ball_open.ogg` | interface | `Audio/pluck_002.ogg` | 单声道 + 归一 | `ball_open`：精灵球落地开球 |
| `ball_recall.ogg` | interface | `Audio/minimize_004.ogg` | 原样 | `ball_recall`：换下时被吸回精灵球 |
| `cast_swish.ogg` | rpg | `cloth4.ogg` | 单声道 + 归一 | `cast_light`：没有专属音效的普通招式起手轻挥 |
| `battle_draw.ogg` | impact | `Audio/impactBell_heavy_000.ogg` | 单声道 + 归一 | `battle_draw`：平局结束钟声（胜负由结果音乐负责） |

`evolution.ogg` 现只用于进化揭晓（`evolution`）；`battle_win` / `battle_end` / `swap` 三个 sfx id 已删除。

