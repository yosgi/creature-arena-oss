# 批次 e4 战斗个性音效来源

全部用 `unzip -p <zip> '<member>' > assets/audio/identity/<family>.ogg` 从 `asset_library/packs/` 内已收集的 Kenney 包原样取出，未从网络下载、未重新编码。三个包的 `License.txt` 均为 Creative Commons Zero（CC0 1.0）。每条进化线一份，彼此不重复，也不与其他批次的 `assets/audio/identity/*.ogg` 及 `assets/audio/*.ogg` 的现有素材重复（`tests/creatures/test_identity_e4.gd` 按 MD5 检查）。

| 文件 | 来源包 | 包内文件 | 许可 | 用途 |
| --- | --- | --- | --- | --- |
| `omanyte.ogg` | `impact-sounds.zip`（Kenney Impact Sounds 1.0） | `Audio/impactPlate_light_002.ogg` | CC0 | 菊石兽 / 多刺菊石兽：缩壳、螺旋水流、触手钻击的硬壳敲击声 |
| `kabuto.ogg` | `interface-sounds.zip`（Kenney Interface Sounds 1.0） | `Audio/scratch_005.ogg` | CC0 | 化石盔 / 镰刀盔：横行刮擦、化石爪、镰刀吸取 |
| `aerodactyl.ogg` | `rpg-audio.zip`（Kenney RPG Audio） | `Audio/beltHandle1.ogg` | CC0 | 化石翼龙：俯冲时的振翅声、俯冲咬击 |
| `snorlax.ogg` | `impact-sounds.zip`（Kenney Impact Sounds 1.0） | `Audio/impactSoft_heavy_004.ogg` | CC0 | 卡比兽：肚皮弹开、泰山压顶、躺下睡觉的闷响 |
| `articuno.ogg` | `interface-sounds.zip`（Kenney Interface Sounds 1.0） | `Audio/glass_006.ogg` | CC0 | 急冻鸟：冻结、冰面、滑翔 |
| `zapdos.ogg` | `interface-sounds.zip`（Kenney Interface Sounds 1.0） | `Audio/glitch_001.ogg` | CC0 | 闪电鸟：雷云落雷、静电 |
| `moltres.ogg` | `interface-sounds.zip`（Kenney Interface Sounds 1.0） | `Audio/maximize_008.ogg` | CC0 | 火焰鸟：扇起火焰的呼啸、火焰之躯 |
| `dratini.ogg` | `impact-sounds.zip`（Kenney Impact Sounds 1.0） | `Audio/impactBell_heavy_004.ogg` | CC0 | 迷你龙 / 哈克龙 / 快龙：蜕皮、宝珠光环、多重鳞片与冲刺的钟鸣 |
| `mewtwo.ogg` | `interface-sounds.zip`（Kenney Interface Sounds 1.0） | `Audio/error_008.ogg` | CC0 | 超梦：精神击破、屏障 |
| `mew.ogg` | `interface-sounds.zip`（Kenney Interface Sounds 1.0） | `Audio/confirmation_003.ogg` | CC0 | 梦幻：回复光环、调皮瞬移、泡泡护盾 |
