# 战斗音效素材

`combat/` 中的音效为项目原创合成素材。可用 `python3 tools/audio/render_combat_cues.py` 重建，需安装 `oggenc`。轻击、重击、连段、护盾、战斗交互及大招演出使用 32 kHz 单声道 Vorbis 文件。大招的蓄力、释放与落点音效在 `data/sfx_config.json` 的 `signature_sounds` 中按招式配置。

## 初版音效素材

从 `asset_library/packs/` 中已收集的 Kenney CC0 音效包选出少量 OGG，供下一版实现直接引用。源包分别为 `interface-sounds.zip` 与 `impact-sounds.zip`，包内 `License.txt` 标明 CC0；下表是初步事件映射，需在游戏中试听、调音量并允许后续替换。当前运行代码尚未播放这些文件。

| 文件 | 来源 | 建议事件 |
| --- | --- | --- |
| `ui_click.ogg` | interface `click_002.ogg` | 菜单按钮 |
| `card_draw.ogg` | interface `open_002.ogg` | 抽到卡牌 |
| `card_play.ogg` | interface `drop_001.ogg` | 出牌确认 |
| `card_reject.ogg` | interface `error_002.ogg` | 出牌拒绝 |
| `resource_gain.ogg` | interface `confirmation_002.ogg` | 得球或奖励进度 |
| `signature_ready.ogg` | interface `bong_001.ogg` | 绝招蓄满 |
| `evolution.ogg` | ~~interface `maximize_006.ogg`~~，第三批已替换，见下 | 进化揭晓 |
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
| ~~`status_debuff.ogg`~~ | interface | `Audio/minimize_009.ogg` | 原样 | 第三批已替换为下表同名文件 |
| `status_poison.ogg` | interface | `Audio/drop_003.ogg` | 单声道 + 归一 | `status_poison`：中毒 / 剧毒 / 寄生种子的气泡声 |
| ~~`status_burn.ogg`~~ | interface | `Audio/scratch_005.ogg` | 原样 | 与 identity/kabuto.ogg 重复，第三批已替换为下表同名文件 |
| `faint.ogg` | interface | `Audio/minimize_006.ogg` | 原样 | `faint`：倒下的下坠音（evolution.ogg 的反向） |
| `critical.ogg` | impact | `Audio/impactPlate_heavy_000.ogg` | 单声道 + 归一 | `critical`：更亮更脆的暴击命中 |
| `shield.ogg` | interface | `Audio/glass_001.ogg` | 原样 | `shield`：护盾展开 |
| `protect.ogg` | interface | `Audio/maximize_007.ogg` | 原样 | `protect`：守住屏障升起 |
| ~~`evolution_charge.ogg`~~ | interface | `Audio/maximize_004.ogg` | 原样（配置里 pitch 0.45 拉长到约 0.93 秒） | 第三批已替换为下表同名文件 |
| ~~`partner_summon.ogg`~~ | interface | `Audio/maximize_009.ogg` | 原样 | 第三批已替换为下表同名文件 |
| ~~`ball_open.ogg`~~ | interface | `Audio/pluck_002.ogg` | 单声道 + 归一 | 第三批已替换为下表同名文件 |
| ~~`ball_recall.ogg`~~ | interface | `Audio/minimize_004.ogg` | 原样 | 第三批已替换为下表同名文件 |
| `cast_swish.ogg` | rpg | `cloth4.ogg` | 单声道 + 归一 | `cast_light`：没有专属音效的普通招式起手轻挥 |
| `battle_draw.ogg` | impact | `Audio/impactBell_heavy_000.ogg` | 单声道 + 归一 | `battle_draw`：平局结束钟声（胜负由结果音乐负责） |

`evolution.ogg` 现只用于进化揭晓（`evolution`），文件已在第三批替换；`battle_win` / `battle_end` / `swap` 三个 sfx id 已删除。


## 第三批：外部音效包（属性命中、精灵球、进化、状态）

下载到独立目录检查授权与内容后，只取需要的片段：去掉开头空白、截取主体（0.3–1.0 秒）并淡出、混成单声道、峰值归一到约 -1.5 dB，再用 `oggenc -q 2 --resample 32000` 编为 OGG Vorbis。仓库只含处理后的片段，不含原始包。

| 文件 | 来源 | 包内文件 | 用途（sfx id） |
| --- | --- | --- | --- |
| `types/hit_electric.ogg` | lentikula《Basic Spell Impacts》，CC0 | `Lightning Spell Impact 3.wav` | `hit_electric`：电系命中 |
| `types/hit_fire.ogg` | 同上 | `Fire Spell Impact 3.wav` | `hit_fire`：火系命中 |
| `types/hit_ice.ogg` | 同上 | `Ice Spell Impact 5.wav` | `hit_ice`：冰系命中 |
| `types/hit_water.ogg` | 同上 | `Water Spell Impact 4.wav` | `hit_water`：水系命中 |
| `types/hit_poison.ogg` | leohpaz《8 magic attacks》，CC-BY 4.0 | `46_Poison_01.wav` | `hit_poison`：毒系命中 |
| `types/hit_ground.ogg` | 同上 | `30_Earth_02.wav` | `hit_ground`：地面 / 岩石系命中 |
| `types/hit_flying.ogg` | 同上 | `25_Wind_01.wav` | `hit_flying`：飞行系命中 |
| `evolution_charge.ogg` | 同上 | `45_Charge_05.wav`（截 1.0 秒） | `evolution_charge`：进化剪影段蓄力 |
| `evolution.ogg` | Juhani Junkala《512 Sound Effects (8-bit style)》，CC0 | `General Sounds/Positive Sounds/sfx_sounds_powerup2.wav` | `evolution`：进化揭晓 |
| `ball_open.ogg` | 同上 | `General Sounds/Pause Sounds/sfx_sounds_pause4_in.wav` | `ball_open`：精灵球开球（上行短音） |
| `ball_recall.ogg` | 同上 | `General Sounds/Pause Sounds/sfx_sounds_pause4_out.wav` | `ball_recall`：吸回精灵球（下行短音） |
| `partner_summon.ogg` | 同上 | `Movement/Portals and Transitions/sfx_movement_portal1.wav` | `partner_summon`：伙伴登场 |
| `status_buff.ogg` | leohpaz《8 heals and buffs》，CC-BY 4.0 | `16_Atk_buff_04.wav` | `buff`：能力提升 |
| `status_debuff.ogg` | 同上 | `21_Debuff_01.wav` | `status_debuff`：能力下降、减速 |
| `status_sleep.ogg` | 同上 | `44_Sleep_01.wav` | `status_sleep`：入睡 |
| `heal.ogg` | 同上 | `02_Heal_02.wav` | `heal`：直接回复 |
| `status_burn.ogg` | lentikula《Basic Spell Impacts》，CC0 | `Fire Spell Impact 1.wav`（截 0.35 秒） | `status_burn`：灼伤生效 |

来源页面：[Junkala](https://opengameart.org/content/512-sound-effects-8-bit-style)（包内 `INFO.txt` 声明 CC0）、[lentikula](https://lentikula.itch.io/freecc0-basic-spell-impacts-sfx)（CC0）、[leohpaz 8 magic attacks](https://opengameart.org/content/8-magic-attacks) 与 [8 heals and buffs](https://opengameart.org/content/8-heals-and-buffs-sfx)（CC-BY 4.0）。**leohpaz 的两套需要署名**：游戏内「设置 → 致谢」写明 "Sound effects by leohpaz (CC-BY 4.0)"；删除或替换这些文件时同步更新致谢。挑选时未试听，只按名称、时长和音高走向判断，需在游戏中试听后再调整。
