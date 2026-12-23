# 扩展素材库

这里归档以后做更复杂战斗时会用到的 **原始素材包**。ZIP 保留来源包的目录、许可说明和可编辑文件；当前 Godot 场景不会自动加载它们。常用的地形图集和特效 PNG 已抽取到 `assets/terrain/`、`assets/effects/spells/` 和 `assets/effects/particles/`，并建立逐图 CSV 索引；其他源文件继续留在 ZIP 中。

| 包 | 用途 | 来源 |
| --- | --- | --- |
| `roguelike-rpg-pack.zip` | 16×16 地图、场景道具和地形扩展 | [Kenney](https://kenney.nl/assets/roguelike-rpg-pack) |
| `tiny-town.zip` | 16×16 城镇和野外地块 | [Kenney](https://kenney.nl/assets/tiny-town) |
| `pixel-ui-pack.zip` | 像素风按钮、面板和图标 | [Kenney](https://kenney.nl/assets/pixel-ui-pack) |
| `ui-pack-pixel-adventure.zip` | 更多像素风界面组件 | [Kenney](https://kenney.nl/assets/ui-pack-pixel-adventure) |
| `particle-pack.zip` | 大尺寸粒子贴图与特效源图 | [Kenney](https://kenney.nl/assets/particle-pack) |
| `interface-sounds.zip` | 点击、确认、取消等界面声音 | [Kenney](https://kenney.nl/assets/interface-sounds) |
| `impact-sounds.zip` | 命中、碰撞、落地等声音 | [Kenney](https://kenney.nl/assets/impact-sounds) |
| `rpg-audio.zip` | 脚步、武器和场景反馈声音 | [Kenney](https://kenney.nl/assets/rpg-audio) |
| `pixelart-spells.zip` | 全套 22 张技能 PNG 和可编辑 Aseprite 文件 | [DevWizard / OpenGameArt](https://opengameart.org/content/pixel-art-spells) |

以上素材包的来源页面标注为 **CC0**。Kenney ZIP 内含 `License.txt`；OpenGameArt 包的授权说明见来源页面。原始包的 SHA-256、文件数和字节数记录在 `manifest.json`。

## 宝可梦八方向素材

PMD SpriteCollab 全量快照只存放在本地 `.asset-cache/SpriteCollab-master.zip`，**不提交 GitHub**。快照包含宝可梦的动作图、表情头像、形态目录和来源记录。该快照约 980 MiB，含 226,912 个文件；`catalog/pmd_snapshot.csv` 从实际文件生成，收录 4,064 个角色／形态目录，其中 3,282 个同时有走路、待机和攻击图。快照校验值和覆盖统计见 `pmd_snapshot.json`。

按索引路径提取单个角色，例如伊布：

```bash
python3 tools/extract_pmd_snapshot.py .asset-cache/SpriteCollab-master.zip 0133 assets/pokemon/eevee
```

除项目原创形态外，`assets/pokemon/` 下的目录都被 Git 忽略。如需更新本地快照，重新下载后运行：

```bash
python3 tools/index_pmd_snapshot.py .asset-cache/SpriteCollab-master.zip asset_library/catalog/pmd_snapshot.csv
```

原作游戏图与宝可梦形象的权利不因 SpriteCollab 仓库公开而转移；内部原型之外的使用要逐项确认。见 [现有素材清单](../assets/ASSETS.md)。
