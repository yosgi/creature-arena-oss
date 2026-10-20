# 手机战斗界面（v5：常驻换人、状态与按招式区分的特效、体型；v4：看得懂的卡牌、2v2 战场可读性；v3：伙伴、进化、木桶、中英文与音效信号）

v5 增量见下方"v5"一节（对应 [接口约定 v5](v5_contract.md) 第 2 节与 [下一轮战斗与手机体验交接](next_combat_mobile_handoff.md) 第 1、2、4.1、5 节）。与 v4 / v3 描述冲突处以 v5 为准；下文 v4"四个普通卡槽"改为"第 1 槽常驻换人 + 3 个随机槽"。图鉴／编队／关卡触摸滑动不属于本层。

## v5：常驻换人、状态、招式特效、体型

### HUD

- **第 1 卡槽固定渲染常驻换人牌** `<side>_swap`（`_is_fixed_swap`：kind = swap 且 card_id = `"<viewer_side>_swap"`）。卡面效果行写"常驻 · 每次 n 球"（`battle.card.effect.swap_fixed`，n 取 `get_card_cost`），内框双线 + 顶条钉形标记；轻点详情写"常驻第 1 格，打出后不消失：每次换人消耗 n 球。可换上：……"。随机牌（护盾 / 伙伴 / 进化）从第 2 槽排起；手中没有常驻换人牌（旧核心）时按旧规则从第 1 槽排。
- **打出不播动画**：合法松手后常驻换人牌不隐藏、不飞回（等待结算期间原地变暗），`card_drawn` 不弹出，永不进入回收动画；结算后仍在第 1 槽、ID 不变。
- **不可用时置灰写原因**：沿用卡面原因行；新增 `swap_cooldown` → `battle.short.swap_cooldown`"冷却 n 秒"（n 取 `get_side_state().swap_cooldown`，至少 1）。无后备 / 换人中 / 球不足等原因不变。`swap_cooldown` 属临时原因，拖到后备上仍可松手由权威方裁决。
- **资源行"手牌 x/3"**：`battle.hud.hand_count`，x = `random_hand_count`（缺省时数手中非绝招、非常驻换人的牌），上限 `resources.draw.hand_max`（v5 = 3）；下一张牌的抽牌进度画在第 x+2 槽。对手信息"n 张牌"也用 `random_hand_count`（协议 `hand_count` 含义不变，仍是实际实例数）。
- **进化 / 伙伴说明**：进化卡面"最大HP提升 已损HP保留"，详情"进化增加最大 HP，已损 HP 保留"；伙伴卡面按 `cards.partner.duration`（5 秒），详情写"后备助战 5 秒（伤害 80%，抽牌进度 50%），之后休息 18 秒"（`attack_mult` / `draw_progress_mult` / `recall_cooldown`）。
- **状态条（1v1 状态卡）**：名字行右侧为主战的状态图标条，底行"伙伴 n 秒"左侧为伙伴的状态条（伙伴色描边），各自独立。每项 = 类别图标 + "×层 剩余整秒"（层数 > 1 才写 ×n），放不下的省略（战场头顶行完整）。`get_status_strip(side)` 返回最近一帧条目。2v2 紧凑卡不画状态条，看战场头顶行。
- **头像裁切**：头像按帧的不透明包围盒取正方形（偏上），不同体型精灵都在固定圆框内看得见；像素不可读时退回中心 62%。
- **反馈行**：本方 / 队友暴击"X 打出了暴击！"，对手暴击"对手的 X 打出了暴击！"；守住挡下（`protect_blocked`）"X 守住了攻击"。

### 战场

- **头顶状态行**：每个在场单位（主战、伙伴各自一行）在 HP 条 / 星标之上画状态行，Overlay 屏幕像素排版（字号不低于物理 10 px）：深色底板 + 类别图标 + "×层 秒"，最多 4 项，其余"+n"。伙伴的状态行加伙伴色描边；相邻单位的状态行重叠时向上错开。控制 / 保护排最前，其后减益、增益。`get_status_rows()` 返回最近一帧。
- **状态类别**（`vfx_library.gd`，画面与 HUD 共用）：按状态 id（含 `attack_up_1` / `speed_up_2` 这类带强度后缀的 id）→ 类别；未知 id 按 `statuses` 配置字段推断（`control` / `protect` / `stat` + `mult` 或 `stage_delta` 正负 / `heal_pct` / `dot_pct` / 旧字段）。类别：speed_up、attack_up、crit_up、defense_up、speed_down、attack_down、defense_down、paralysis、sleep、stun、protect、heal、burn、poison、mark、taunt、other。快照 `statuses` 兼容 `{id: 秒}`、`{id: {time_left, stacks}}` 与本地 BattleUnit 的 `statuses` + `status_stacks`。
- **控制**：麻痹 = 精灵黄色闪烁 + 间歇抽动 + 动作放慢 + 身边折线电花与淡电网；睡眠 = 精灵偏蓝变暗 + 动作停住 + 上浮 Zzz；眩晕 = 左右摇晃 + 绕头星。三者脚下都有控制色旋转虚线圈（无法正常行动）。
- **守住**：蜂窝六角屏障（强轮廓 + 扫光，区别于护盾牌的圆形气泡与伙伴守护的单层六边形罩），剩余不足 0.6 秒闪烁，结束时六角碎片；挡下攻击（`protect_blocked`，或旧格式 amount 0 + `protected`）时屏障涟漪 + "守住！"。
- **暴击**（`damage.critical`）：伤害数字放大到 60（普通 42）并改金色，上方"暴击！ / CRIT!"，白闪 + 金色星形冲击 + 外环，轻微震屏。
- **体型**：`unit_view` 读快照 `visual_scale`（缺省时按阶段 +6%），以脚底为锚点缩放；目标值变化时 0.45 秒过渡（ease-out + 最多 12% 的短暂额外放大）。HP 条高度 = 64 × max(1, 体型)，头顶标签、状态行、特效锚点（身体中心 22 × 体型）随之抬高；碰撞半径每帧跟快照 `radius`。

### 招式特效（`data/vfx_profiles.json` + `scripts/view/vfx_library.gd`）

profile = 可组合基元：`cast`（起手 / 蓄力形状）、`travel`（投射物外观 `shape`、拖尾 `trail`、大小 `size`；无投射物的招式在施放者与目标之间画一次性 `beam` 基元）、`impact`（命中冲击）、`aura`（该招式施加状态时的持续特效 id）、`low`（低特效模式保留的关键轮廓）。基元字段：`p` 名称、`at` 锚点（caster / caster_feet / target / target_feet / point）、`from`（caster / sky）、`color`（type = 招式属性色或 #rrggbb）、`life`、`delay`，其余按基元（见 JSON 的 `primitives`）。

| 事件 | 播放 |
| --- | --- |
| `attack_started` | cast（施放者） |
| 投射物（每帧） | travel 外观与拖尾（orb / flame / droplet / leaf 有序列帧时用序列帧；bolt / ring / star / needle / rock / wisp / crescent / shard / fist / blob / clod 画矢量轮廓） |
| `damage`（非绝招） | impact（目标）；近战 / 冲刺另画 beam |
| `skill_used`（变化 / 治疗 / 保护 / 场地） | cast → beam（有目标时）→ impact；攻击类不重复 cast |
| `signature_telegraph` | 原有预警 + cast（放大 1.25） |
| `signature_resolved` | 原有绝招结算 + impact（落点，放大 1.6） |
| `partner_skill_used` | 原有伙伴演出 + cast；守护 / 治疗另播 impact |
| `status_applied` | 记录 profile.aura；类别轮廓（电网 / Zzz / 绕头星 / 屏障 / 剑 / 双箭头 / 暴击标记）+ 状态名（多层写 ×n） |

**解析顺序**：招式的 `vfx_profile` → 同名 profile（连字符视为下划线）→ `kind_defaults[kind]`（status / heal / field / protect / guard / dash）→ `type_defaults[属性][projectile | melee | signature]` → `fallback`。引用不存在的 id 时安全回退，不报错。全部 18 个属性都有三类缺省（roster 模板招式按此兜底）。

**持续特效**（每帧按单位当前状态画，快照恢复 = 状态在即可）：施加时记录的 profile.aura 优先；没有记录时取本地核心的 `status_sources[状态].move_id` 对应 profile；再按 `status_auras[状态 id]` / 类别推断。afterimage 速度残影（最近位置的青白剪影 + 身后速度线）、blades 环绕剑影 + 攻击标记、focus 聚焦光晕 + 暴击标记、guard_up 防御扫光、static 麻痹电花、zzz、stars、barrier 守住屏障、regen、flames、bubbles、slow、debuff、mark、taunt。

**低特效模式**：`ArenaView.set_effect_density(d)`，d ≤ 0.45（`LOW_DENSITY`）时 `is_low_effects()`：只播 profile.low 的基元（缺省取 `key` 基元，再缺省取第一个），持续特效减到关键轮廓（1 个残影、2 片剑影、屏障只画外轮廓……），近战粒子贴图与弹道花式拖尾省略；绝招预警、命中数字、暴击 / 守住文字照常。2v2 拥挤自动降到 0.6 不算低特效模式。

**契约样例的识别点**：

| 招式 | cast | travel / beam | impact | aura |
| --- | --- | --- | --- | --- |
| 高速移动 agility | 速度线 + 残影圈 + 上冲双箭头 | — | 脚下扁环 | afterimage |
| 剑舞 swords_dance | 4 把环绕剑影 + 剑徽 | — | 红色星形 | blades |
| 聚气 focus_energy | 向内聚焦光线 + 延迟白闪 + 暴击标记 | — | 收缩金环 | focus |
| 电磁波 thunder_wave | 扇形电弧 | 同心弧形波推向目标 | 菱形电网 + 脚下环 | static |
| 十万伏特 thunderbolt | 火花 + 聚焦 | 折线电弹 / 施放者 → 目标的折线雷 | 3 道自天而降的折线雷 + 闪光 + 环 | — |
| 守住 protect | 蜂窝六角屏障 + 收缩脚环 | — | 白色屏障闪 | barrier |
| 自我再生 recover | 绿光内聚 + 脚下环 | — | 十字上升 + 绿色光柱 | regen |

电磁波与十万伏特同为电属性，但前者是"弧形波 + 网格"、后者是"折线雷击"，轮廓不同。其余具名 profile（现有 27 招、`moves_canon.json` 引用的全部 vfx_profile 与常见原作招式，共 300+）由同属性视觉语法（火 = 火舌 / 烟、水 = 水滴 / 气泡、电 = 折线 / 火花、草 = 叶片、超能力 = 环 / 螺旋、幽灵 = 鬼火、岩石 = 棱角块、地面 = 裂地 / 泥……）加招式原型组合，测试保证**同属性的具名 profile 轮廓签名（cast / travel / impact 的基元集合与弹道外观）两两不同**。数据由脚本生成后手工可读（一行一个基元）；新增招式时在 `profiles` 中加条目，或依赖属性缺省。

### 音效（`data/sfx_config.json`，节流规则不变）

新增 `critical`（暴击）、`protect_block`（守住挡下：`protect_blocked` 事件与旧格式 `damage.protected`）、`protect`（施加守住）、`status_control`（麻痹 / 睡眠 / 眩晕，或事件带 `control` 字段）、`buff`（速度 / 攻击 / 暴击率 / 防御提升与 `status_stacks_changed`）。条件映射新增 `in`（字段值属于列表）；`event_side` 能从 2v2 单位 id（`a1_0`、`b2_1`）推出席位。

### 中英文

新增 / 修改 `battle.json`：`battle.hud.hand_count`、`battle.card.effect.swap_fixed`、`battle.tip.swap_fixed`、`battle.short.swap_cooldown`、`battle.card.effect.evolve`、`battle.tip.evolve`、`battle.tip.partner`、`battle.fx.crit`、`battle.fx.protected`、`battle.fx.status_stacks`、`battle.feed.crit` / `rival_crit` / `protected`、`battle.status.*`（v5 状态名，content 尚未提供 `status.<id>` 时使用；带强度后缀的 id 退回基础名）。新增汉字均已在字体子集内（GB2312 一级）：住剧常晕每率痹眩睡第驻麻（相对全部词表的新字）。

### mock、演示与测试

- `tests/view_mock_sim.gd` 升级到 v5：常驻换人牌（首位、不移除、不回收、`swap_cooldown`）、`random_hand_count` / `swap_cooldown`、状态 `{time_left, stacks}` 与叠层事件、控制与守住（`protect_blocked`）、`damage.critical`（独立 RNG，`force_crit_next`）、进化保留已损 HP、`visual_scale` / `radius`、伙伴 5 秒 / 18 秒 / ×0.8 / ×0.5；配置缺 v5 字段时补样例招式与状态。`ui_mock_sim` 关闭自然暴击。
- 截图：`godot --path . --write-movie <dir>/f.png --fixed-fps 10 --quit-after 150 res://tests/view_demo.tscn -- --scenario=v5 --locale=zh_CN`（时间轴见脚本头注释：高速移动、剑舞 ×2、聚气、暴击、电磁波、十万伏特、守住、自我再生、进化体型、睡眠 / 眩晕、低特效）；`res://tests/ui_demo.tscn -- --scenario=v5`（常驻换人两次、冷却原因、进化 / 伙伴详情、状态条、暴击、守住、无后备）。
- 测试：`test_view_arena` 增加 profile 全量实例化（全阶段 × 全 / 低特效）、基元全部实现、同属性轮廓互异、解析与回退、moves_canon 引用齐全、事件驱动表现、状态行层数 / 秒数（主战与伙伴分行）、控制与守住、快照恢复、低特效、暴击、体型；`test_ui_hud` 增加常驻换人（连续两次仍在第 1 槽、ID 不变、扣两次球、冷却 / 无后备原因、不回收）、手牌 x/3、进化 / 伙伴说明、状态条、360×640 两种语言字号；`test_audio_sfx` 增加 v5 映射与节流。


更新：2026-10-20。本文记录战斗表现层（`scripts/view/*` 画面 + `scripts/ui/battle_hud.gd` HUD + 共用的 `scripts/ui/battle_text.gd`、`scripts/ui/team_view.gd`），对应 [单人进度与 2v2 交接](progression_2v2_handoff.md) 的"P0：玩家必须看懂牌"与"P1：四人手机战场可读性"、[接口约定 v4](progression_2v2_contract.md) 第 1 节、[战斗系统接口约定](battle_contract.md) 顶部 v3 节与仍有效的 v2 约定、[本地化与音效设计](localization_audio_design.md)。v4 增量见下方"v4：卡牌 P0"与"v4：2v2"两节，与 v3 描述冲突处以 v4 为准；1v1 的布局、颜色与交互保持 v3 不变（卡面内容按 P0 重排）。宝可梦仍由 AI 自主移动与攻击，玩家只通过手牌干预。

## v4：卡牌 P0（不查文档也能看懂）

卡面（普通卡基准 120×180；360×640 手机上约 60×90 物理像素，全部文字 ≥ 10 物理像素、两种语言都不截断）：

| 行 | 内容 |
| --- | --- |
| 1 | 左：费用（精灵球小图标，放不下时"球 ×N"）；右：类型图标（换人双箭头 / 护盾 / 伙伴双头像 / 进化上箭头 + 星） |
| 2 | 短名称 `battle.card.short.<def_id>`（换人 / 护盾 / 伙伴 / 进化；Swap / Shield / Partner / Evolve），不用 SWAP 等配置大写标签 |
| 3 | 一句效果 `battle.card.effect.*`（最多两行，按配置数值填参：受伤 -40% 持续 2 秒、后备助战 8 秒……） |
| 4 | 目标预览：换人 / 伙伴 = 当前可选后备的头像（最多 2 个，**卡面不预写单一目标**）；进化 = 当前主战头像 → 下一形态头像（阶段精灵）；护盾 = 主战头像。不可打时整行换成橙色简写原因（球不足 / 无后备 / 已满级 / 冷却 n 秒……） |

绝招卡（164 宽）：所属宝可梦名 + 费用、蓄力 / 自动倒计时环、招式名、一句效果（范围伤害 / 直线伤害）、READY / n 秒后自动 / 原因。头像取精灵库 idle 朝下第一帧的中心区域（`ArenaView.sprites`；未接画面层时画配置的占位色圆点）。

目标来源：核心契约 `sim.card_targets(side, card_id)`（`{unit_id, creature_id, stage, ok, reason, next_stage?, move_id?}`；swap / partner 列出全部非主战队员，倒地为 `fainted`）。sim 没有该方法时按 v3 规则自行列出。`fainted` 与契约中会让目标"不可落"的原因一样处理。

轻点卡牌：详情气泡（标题 = 名称 · 消耗 n 球）。换人"可换上：A、B"，伙伴写助战 / 休息秒数与"可召唤：…"，进化"皮卡丘 → 雷丘（阶段 2/2）：属性提升……"（已满级则写"已是最终阶段"），绝招写所属宝可梦、形状、射程、蓄势与自动释放时机。

拖动时写出目标名字（反馈行 + 战场瞄准标签 + 目标条）：

| 牌 | 悬停在合法目标 | 目标条 |
| --- | --- | --- |
| swap | "换上：<名字>"（两个后备时随手指所在头像切换） | 每个后备一张头像卡（头像 + 名字 + 星标 + HP）；助战中的伙伴灰显"助战中"；没有后备时目标条位置显示"没有可换上的后备"，卡面写"无后备" |
| partner | "召唤：<名字>" | 全部非主战队员：可召唤 / 冷却 n 秒 / 助战中 / 已倒下 / 已有伙伴 |
| evolve | "皮卡丘 → 雷丘" | 单张加宽头像卡：标签"当前 → 下一形态"，头像行 当前 → 下一形态 + "阶段 1 > 2"；满级"已满级"不可落 |
| shield | "护盾：<名字>" | 主战 |
| signature | "<所属宝可梦>：<招式>，松手释放"（未进入战场时"……，在战场上瞄准"） | 无（战场任意点） |

临时原因（球不足等）仍可松手："换上：X（球不足，仍可尝试）"。不可落目标写原因："不可用：冷却 8 秒""不可用：只能对自己的宝可梦出牌"。

**"→" 字形**：当前字体子集（`assets/fonts/NotoSansSC-Subset.otf`）没有 U+2192。文案照常写"→"；`BattleText.shown / draw_text` 在字体缺该字形时用等宽全角空格排版、在占位处画矢量箭头（HUD 与画面层的单行、两行文字和标签都走这条路径）。主 Agent 重建字体子集并重新导入后自动改用字形。

## v4：2v2

- **席位 / 队伍**：HUD 与画面接受任意 `viewer_side`（1v1 的 player / opponent，2v2 的 a1 / a2 / b1 / b2）。队伍、队友、敌方席位取 `sim.team_of / teammates / enemy_sides / sides / mode`（`team_view.gd`，旧 sim 按席位名推断）。观察者在 B 队时画面旋转 180°（`set_viewer_side` 可先于 `setup` 调用，`setup` 时按 `sim.team_of` 校正），本队两名玩家永远在下方。
- **关系配色（team_view.gd，HUD 与画面共用）**：本人青 `4fc3f7`、队友紫 `b48cff`、敌队红 `ff6b5e`；伙伴：本队薄荷绿（外圈仍用本人 / 队友色）、敌队橙。用于单位底圈、HP 条阵营标记、绝招预警（本人青 / 队友紫 / 敌队红黄 + 旋转虚线与行进箭头）、头顶标签、紧凑状态卡竖条与头像描边、玩家标签。1v1 只出现本人 / 敌队两色，与 v3 一致。
- **顶部（高度不变，基准 206）**：4 张紧凑状态卡（基准 333×68，两行两列）：左列 我方 / 队友，右列 对手 1 / 对手 2（`enemy_sides` 顺序）。每张：关系色竖条；当前主战头像（关系色描边，倒下变暗）+ 压在头像下沿的玩家标签（我方 / 队友 / 对手1、对手2；YOU / ALLY / FOE1、FOE2）；主战名 + 阶段星；右上 3 枚队员圆点（在场 / 助战 / 后备冷却 / 倒地，同 v3）；HP 条（条内 `HP x / y`）；他人卡右侧精灵球数。计时器移到信息带中央，信息带一行：左场地 + 剩余秒数，右场地说明。对手绝招 / 伙伴 / 进化 / 自动绝招使对应敌方卡闪红框。`get_status_card_rect("you"|"mate"|"foe1"|"foe2")`、`get_player_card_rect(side)`。
- **只对自己的宝可梦出牌**：队友单位可见但不是落点。拖到队友在场主战 / 伙伴附近或队友状态卡 → 不出牌、抖动、`card_reject`，反馈行"不可用：只能对自己的宝可梦出牌"；战场上该单位画红色目标框并在头顶写原因（`set_aim_preview({kind: "blocked", unit_id, valid: false, reason_text})`）。目标条只列自己的队员；每队同时一只伙伴（队友已有伙伴时自己的伙伴牌全部"已有伙伴"）。
- **事件文案**：队友的伙伴 / 进化 / 绝招预警与命中 / 自动绝招 / 倒地 / 换人 / 木桶 / 场地使用 `battle.feed.mate_*`（友方色、普通优先级，不当作警报）；敌队沿用 rival 文案与警报。
- **战场标签避让**：头顶 / 脚下标签每帧先收集（瞄准 > 敌队绝招预警 > 本人 / 队友预警 > 本人自动倒计时 > 他人自动倒计时 > 木桶倒计时 > 玩家标签），按优先级放置：原位 → 上 / 下错开一格，仍放不下时换简短版本（只留秒数），木桶倒计时与脚下玩家标签可省略；2v2 中他人的自动绝招倒计时直接只显示秒数。所有标签夹在战场矩形内。2v2 飘字遇到已放置的标签向上错开。`ArenaView.get_overlay_labels()` 返回最近一帧的标签矩形（测试保证互不重叠）。
- **玩家标签**：2v2 每名玩家的在场主战脚下有与状态卡一致的小标签（我方 / 队友 / 对手 n），拥挤时省略。
- **特效密度**：2v2 或同屏 ≥ 5 个单位时 `EffectLayer.density = 0.6`（火花 / 碎片 / 十字粒子数量与同时存在的特效上限按比例减少，飘字上限约减半）；`ArenaView.set_effect_density(d)` 可固定（低端机），`d <= 0` 恢复自动。
- **结算**：按 `battle_ended.winner_team`（2v2 的 `winner` 本身就是队伍）与观察者队伍判断胜 / 负 / 平；2v2 多一行"我方队伍获胜（剩余 a : b）"（双方存活宝可梦数，`get_result_team_text()`）；双人模式投票后按钮显示"等待其他玩家"。1v1 没有 winner_team 时仍按席位判断。
- **mock**：`tests/view_mock_sim.gd`（及 `ui_mock_sim.gd`）构造第 4 个参数 `match`（空 = 1v1；`default_match_2v2()` = a1 / a2 在下方、b1 / b2 在上方），提供 `mode / sides / team_of / teammates / enemy_sides / team_sides / partner_of_team / card_targets / winner_team`，同队技能 / 投射物 / 绝招不伤队友，2v2 演示脚本两队各召唤伙伴并同时出现敌我预警。

## 布局（基准画布 720×1280 竖屏，随窗口等比缩放）

| 区域 | 基准高度 | 内容 |
| --- | --- | --- |
| 顶部 | 206（约 16%） | 左 YOU / 右 RIVAL 状态卡；跨界倒计时；场地信息带（技能触发的当前场地 + 剩余秒数、场地效果说明、对手精灵球数与手牌数） |
| 战场 | 758（约 59%） | 480×576 世界等比缩放居中，四周深色留边；状态横幅（暂停 / 断线，应用层传入已本地化文字）浮在战场顶部 |
| 底部 | 316（约 25%） | 资源行（含设置齿轮）、反馈行、卡牌行、底部安全边 |

状态卡（每张约 333×116）：

- 第一行：YOU / RIVAL 标签 + 右侧 3 枚队员圆点：在场 = 强调色实心 + 白圈；**助战中** = 伙伴色（薄荷绿）+ 剩余时间白色弧 + 呼吸光晕；存活后备 = 灰色实心，**召回冷却中**叠一个暗色扇形（按剩余比例）；倒地 = 空心暗圈 + 斜线。
- 第二行：当前主战名字（进化后名字随阶段变化，如 Pikachu → Raichu）+ **阶段星标**（最终阶段数颗，已达阶段为实心金星）。
- 第三行：HP 条（护盾生效时描边）；第四行：`HP x / y`，右侧伙伴色"伙伴 n 秒"（本方或对方有助战伙伴时）。
- 对手召唤伙伴、进化或自动释放绝招时，对方状态卡边框红色闪烁 1.6 秒。

底部细节（相对底部区域顶边）：

- 资源行（中心 y=38）：5 个精灵球图标 + "x/5"（下一个空球内扇形显示进度）；抽牌标签 + 进度条 + 普通手牌数 "x/4"；**右端 64×64 设置齿轮**（右手拇指最易触及、不占战场；结算覆盖层出现时仍可点）。
- 反馈行（基线 y=96，24 号字）：事件文案；拖拽期间改为操作提示。
- 卡牌行（y=112，高 180）：左侧 4 个普通卡槽，右侧 164 宽绝招槽；后备宝可梦已生成的绝招卡以 136×52 小卡浮在绝招槽上方（"主人未在场"）。

卡面：

- 普通卡（换人紫、护盾青、伙伴薄荷绿、进化橙）：顶色条、费用（精灵球小图标；放不下时改为"球 ×N"）、图标（伙伴 = 双头像 + 加号，进化 = 上箭头 + 星）、名称（`card.<def_id>`，最多两行）、不可打时底部橙色简写原因（`battle.short.<reason>`，覆盖契约全部拒绝原因：精灵球不足 / 无目标 / 换人中 / 无后备 / 主人未在场 / 行动中 / 冷却中 / **已满级（MAX）/ 已有伙伴 / 冷却 n 秒** 等）。进化牌在主战满级时显示 MAX。
- 绝招卡：金色脉冲外发光；主人名、招式名、READY 或原因；费用为 0，不显示精灵球图标。未就绪时显示 CD 剩余秒数。**主战处于最终阶段时**：中心环改为自动倒计时环，底部显示"n 秒后自动"，窗口结束后闪烁"自动释放"；手动与自动释放都不扣球。
- 新抽到的卡从小放大弹出；被拒的卡左右抖动、边框变红；**被回收（card_recycled）的卡**变灰、缩小、上浮淡出并画回收箭头（0.8 秒），反馈行说明"已无法使用，回收（抽牌进度 +50%）"。

## 视角

HUD 与画面都接收 `viewer_side`。`opponent`（双人房间 guest 席位）时战场绕中心旋转 180°（单位与伙伴的位置和朝向、投射物方向、预警区域、木桶落点），本方永远在屏幕下方；HUD 的 YOU / RIVAL、手牌、精灵球、拖拽目标、事件文案都按 viewer_side 解释。翻转只作用于位置与方向，精灵、HP 条、徽章、文字保持正立。屏幕 ↔ 世界换算由 `ArenaView.screen_to_world / world_to_screen` 负责；HUD 与 ArenaView 须处于同一坐标系，HUD 通过 `set_arena_view(view)` 取得换算并在布局变化时同步 `field_rect`。

## 出牌交互与拖拽目标

按下卡牌 → 移动超过 14 基准像素即进入拖拽（否则视为轻点）→ 松手判定落点。

| 牌 | 合法落点（任一） | 发出的 target |
| --- | --- | --- |
| swap | ① 战场底部、紧贴手牌区上方的**目标条**中的后备头像卡（每个存活且非伙伴的后备一张，220×118）；② 本方主战 110 基准像素内（取默认后备）；③ YOU 卡（落在后备圆点附近取该后备，否则默认后备） | `{"unit_id": 后备}` |
| shield | ① 目标条中的本方主战卡；② 本方主战附近；③ YOU 卡 | `{"unit_id": 主战}` |
| partner | ① 目标条列出**全部非主战队员**：可召唤的为合法目标（"召唤伙伴"）；不可召唤的变灰 + 斜线并写原因：**冷却 n 秒**（召回冷却，向上取整）/ **助战中** / **已倒下** / 已有伙伴；② YOU 卡上对应的队员圆点 | `{"unit_id": 后备}` |
| evolve | ① 目标条中的本方主战卡，显示"阶段 n > n+1"，满级显示"已满级"且不可落；② 本方主战附近；③ YOU 卡 | `{"unit_id": 主战}` |
| signature | 战场任意处，松手点即瞄准点 | `{"point": screen_to_world(松手点)}` |

- **可落 / 不可落**：目标条与 YOU 卡落点用 `can_play_card(viewer_side, card, {"unit_id"})` 判定。`max_stage`、`partner_active`、`partner_cooldown`、`invalid_target`、`no_bench` 等永久或当前目标无效的原因 → 不可落：卡牌飞回并抖动、反馈行显示"不可用：原因"、发 `ui_sound("card_reject")`，不发出牌请求。精灵球不足、行动中等临时原因仍可松手（反馈行"球不足，仍可松手尝试"），由 sim / 服务器裁决（远程镜像可能落后一个快照）。
- **单手拇指可达**：目标条固定在战场最下沿（手牌区正上方约 1 个卡高内），拇指从手牌上滑一小段即可命中；YOU 卡只是备用落点。手指在目标条上时跟手卡牌抬到目标条上方，不遮挡头像卡。
- 拖动中卡牌绘制在手指侧上方，进入战场后缩小到 55% 并半透明；手指处画十字准星（白 = 合法，红 = 不合法）。
- 战场预览经 `ArenaView.set_aim_preview({kind, point, unit_id, valid, reason_text})`：绝招显示与真实结算一致的 circle / line 区域与射程虚线圈；换人 / 护盾高亮本方主战；**伙伴**在入场点（本方主战出生点 + `arena.partner_spawn_offset`，opponent 方取反）画旋转虚线圈与下落箭头，标签"伙伴 名字"；**进化**在本方主战画金色环与上升箭头，标签"名字 进化至阶段 n"。`valid=false` 时预览变红并标注原因。
- 松手在合法落点 → `card_play_requested(card_id, target)`；被拒时收到 `card_rejected`：卡牌飞回、抖动，反馈行显示 `reject.<reason>` 长文案。发出后卡牌暂时隐藏，1.5 秒内无结果则飞回。
- 轻点卡牌：战场底部弹出 2.6 秒的说明气泡（名称、费用、效果与拖法；伙伴牌写明助战秒数与召回冷却；满级绝招写明自动释放时机）；轻点空的绝招槽显示蓄力说明。
- 战场区域触摸穿透给下层（`_has_point` 在战场区返回 false）；拖拽一旦开始，后续移动 / 松开由 GUI 焦点继续送到 HUD。结算覆盖层出现时拦截全部输入（齿轮除外）。
- 触摸 / 模拟鼠标去重：同一时刻只跟随第一个来源；另一来源在 350 毫秒、48 基准像素内的按下视为影子并忽略（齿轮、结算按钮同样只触发一次）。

## 音效信号（HUD 不直接播放音频）

| 信号 | 触发 |
| --- | --- |
| `ui_sound("card_pick")` | 开始拖牌 |
| `ui_sound("card_drop")` | 合法松手、发出出牌请求 |
| `ui_sound("card_reject")` | 本方 `card_rejected` 事件；或落在不可用目标（冷却后备、满级等） |
| `ui_sound("card_return")` | 拖到非法位置 / 拖回手牌区取消，卡牌飞回 |
| `ui_sound("ui_click")` | 轻点卡牌看说明、轻点绝招槽、结算按钮、设置齿轮 |
| `settings_requested()` | 轻点设置齿轮（应用层打开语言 / 音量设置） |

战斗事件的声音由应用层按已结算事件播放；`card_rejected` 的拒绝声由 HUD 发出，应用层不要再为该事件播放，以免重复。

## 战场表现

- **木桶**（`sim.barrels` 为权威，事件补充演出）：预警期在落点画随倒计时变大变深的阴影、黄色闪烁圈与旋转虚线、下落箭头，头顶倒计时数字；落地时自上方 0.28 秒坠落、尘土环与轻微震屏；落地后显示 HP 条；受击白闪、摇晃、木屑与伤害数字；破坏时木板碎片飞散，并飘出带图标的奖励字（卡牌图标"抽牌进度 +50%" / 精灵球图标"精灵球进度 +50%"，对方获得时颜色变暗）。木桶不参与碰撞，单位可从上面经过；单位以木桶为攻击目标时前摇瞄准线指向木桶。远程模式下预警倒计时在快照之间本地连续，快照移除即不再绘制，晚到的 `barrel_broken` 仍播放碎片。
- **伙伴**：底圈改为旋转虚线双环 + 伙伴色柔光（本方薄荷绿、对方橙色），HP 条右侧伙伴徽章（菱形双点）外圈为助战剩余时间环；入场有光柱、圆环、火花与"助战！"；超时退场有残影收缩、光柱与"返回"；被提升为主战时原地光圈。伙伴技能演出：volley = 扇形射线 + 多发投射物；dash = 起止拖尾与残影圈 + 冲击环；guard = 本方主战六边形护盾罩 + 伙伴脚下嘲讽环；heal = 目标绿色十字上升 + 绿色光束。技能名在伙伴头顶飘出。
- **进化**：阶段星标画在 HP 条上方；进化瞬间精灵闪金白、体型脉冲放大，金色光柱 + 冲击环 + 火花 + 战场短暂金色闪光，飘字"进化！新名字"，最终阶段再飘"解锁自动绝招"；之后 2.2 秒金色光环。每阶体型放大 6%，最终阶段脚下常驻细金环。配置的 `evolution.stages[i]` 若给出 `sprite_dir` 则切换为该阶段精灵；**缺进化形态图时保持原图**，阶段靠星标、体型、金环区分。
- **状态**：HP 条上方一排状态图标（atk_up 红色上箭头、def_up 蓝盾、slow 紫色下箭头、regen 绿十字、burn 橙火、mark 红准星、taunt 黄色感叹号；剩余不足 1 秒闪烁）；另有持续表现：灼伤火苗、标记旋转准星、嘲讽脉冲环、缓慢地面漩涡、攻防提升上浮箭头、再生绿十字。施加时飘出状态名。持续伤害显示橙色小数字。
- **治疗**：绿色"+n"大号飘字 + 绿色十字粒子。
- **场地技能**（`terrain_changed.by_unit`）：地形从施放者位置波纹扩散切换，并在施放者头顶飘出场地名。
- **职业徽章**：HP 条左侧小圆徽章（远程 = 箭、近战 = 爪痕、肉盾 = 盾、辅助 = 十字）。
- **自动绝招**：主战处于最终阶段且专属牌已生成时，头顶显示倒计时环 + "n 秒后自动释放"（本方金色、对方红黄警示），窗口结束后显示"等待自动释放"；自动打出时头顶"自动释放！"与金色圆环，随后的预警 / 结算与手动完全相同（同一 `signature_telegraph` 流程）。
- 绝招预警与结算、取消、护盾、非追踪投射物、远程插值（单位与伙伴指数逼近、投射物外推）沿用 v2。
- 飘字与标签按 key 保存、绘制时经 Loc 解析，并夹在战场矩形内，不压到顶部面板。

## 中英文

- HUD 与画面的全部玩家可见文字经 `Loc.t(key, params)`，字体一律 `Loc.font()`。HUD / 战斗反馈文案在 `data/i18n/battle.json`（`battle.*`，en 与 zh_CN key 完全一致，测试校验占位符一致与字形覆盖）；宝可梦 / 招式 / 卡牌 / 职业 / 状态 / 场地 / 拒绝原因使用应用 agent 维护的 content key（经 `scripts/ui/battle_text.gd`；缺失时退回配置英文名，不显示原始 key）。
- 反馈、说明、结算、飘字都以 key + 参数保存，`Loc.subscribe` 在切换语言时重绘：拖拽中切换也不中断，手牌、HP、木桶等状态不变。
- 字号下限按**物理像素**计算（含 canvas_items 拉伸与父节点缩放），不低于 10；放不下时先换行（英文按空格、中文按字，最多两行），再缩小，最后加省略号，不溢出卡牌 / 按钮。英文卡面简写用短的首字母大写词（Low balls、No reserve、CD 8s、MAX）。

## 事件反馈文案

反馈行按优先级覆盖：警报（对手绝招预警、对手伙伴入场、对手进化、对手自动绝招）> 重要（被拒、绝招结算 / 取消、倒地、本方进化、本方自动绝招、不可落提示）> 普通（出牌、换人、护盾、伙伴、场地、木桶奖励、回收）> 信息（抽牌、得球、状态、辅助技能、木桶预警）。

| 事件 | 本方 | 对方 |
| --- | --- | --- |
| partner_summoned | "X 前来助战！" | "对手召唤了伙伴 X！"（红色闪烁 + 状态卡闪框） |
| partner_skill_used | "X 使用了 招式" | "对手伙伴使用了 招式！"（闪烁） |
| partner_returned（timeout） | "X 返回后备" | "对手伙伴已退场" |
| evolved | "进化成 X！阶段 n" / "进化成 X！解锁自动绝招" | "对手进化成了 X！"（红色闪烁 + 闪框） |
| card_played（auto） | "自动释放 招式！" | "对手自动释放 招式！"（警报 + 闪框） |
| status_applied / skill_used | "X：状态" / "X 使用了 招式" | "对手 X：状态" / "对手 X 使用了 招式" |
| terrain_changed（技能） | "X 展开了 草地场地" | "对手展开了 草地场地" |
| barrel_warning / barrel_broken | "补给木桶即将空投！" / "木桶奖励：抽牌进度 +50%"（或精灵球进度） | 同预警 / "对手击破了木桶" |
| card_recycled | "伙伴助战 已无法使用，回收（抽牌进度 +50%）" + 消失动画 | — |
| 其余 v2 事件 | 绝招就绪 / 蓄力 / 命中 / 落空 / 打断、护盾、倒地、换人、抽牌、得球、被拒（`reject.<reason>`） | 对应的对手文案 |

## 结算覆盖层与横幅

- `battle_ended` 后显示胜利 / 失败 / 平局（按 viewer_side）、原因（全员击倒 / 时间到 / 弃权）与用时。
- `set_result_actions("solo")`：再来一局（`restart_requested`）+ 主菜单（`exit_requested`）；`"duo"`：再来一局为投票，按下后变为"等待对手"（再按无效）+ 离开。`setup()` 重置投票状态。
- `set_status_banner(text)`：战场顶部琥珀色横幅，文字由应用层本地化后传入并原样显示，`""` 清除；不拦截输入。

## 测试与截图

- `godot --headless --path . -s res://tests/test_view_arena.gd`、`test_view_sprites.gd`、`test_ui_hud.gd`：均用 `OS.add_logger` 断言零 error / warning（测试中 `Loc.warn_missing = false`，另由 `test_ui_hud` 校验代码里用到的全部 `battle.*` key 在两种语言中存在、占位符一致、字体有字形）。HUD 输入经 `SubViewport.push_input` 走真实 GUI 路由。
- 截图：`godot --path . --write-movie <dir>/f.png --fixed-fps 10 --quit-after 150 res://tests/view_demo.tscn -- --locale=zh_CN`（可加 `--viewer=opponent`、`--remote`、`--placeholders`、`--no-terrain-atlas`、`--mode=2v2`（配 `--viewer=b1` 等看 B 队翻转）），`res://tests/ui_demo.tscn` 同理（`--viewer=…`、`--locale=en|zh_CN`、`--mode=2v2`、`--scenario=cards`：卡牌详情气泡与拖动时的目标名字，时间轴见脚本头注释）。两个 demo 都用 mock sim（`tests/view_mock_sim.gd`、`tests/ui_mock_sim.gd`），不依赖开发中的战斗核心。ui_demo 录屏时屏蔽桌面真实鼠标（只放行脚本注入的触摸及其模拟鼠标），避免手势被打断。
- v4 测试：`test_ui_hud` 增加每种牌两种语言的卡面元素（短名称 / 效果 / 费用 / 目标头像 / 原因）与 360×640 字号、换人两个后备 / 只剩一个 / 没有后备的目标条与名字、进化下一形态名字、伙伴与绝招所属、2v2 四张状态卡布局（A / B 队观察者、两种语言）、视角翻转、拖牌不能落在队友、队友文案与队伍结算；`test_view_arena` 增加 A / B 队视角翻转、关系配色分组、伙伴入场点、特效密度、6 单位拥挤时标签互不重叠、2v2 mock 自动对战。

## 下一步需要验证

- v4：接入真实 2v2 核心与房间后在真机检查：4 张紧凑状态卡（约 166×34 物理像素）在 360 宽下的可读性；6 只同屏时的帧率（必要时调低 `set_effect_density`）；队友与敌人密集交战时标签省略是否过多；头像在小尺寸下的辨识度（目前取 idle 帧中心，线性缩放会略糊）。
- 字体子集加入"→"（U+2192）后确认矢量回退自动关闭、字形与箭头宽度一致。

- 接入真实 v3 核心后核对：木桶命中投射物的 `projectile_ended.reason`（mock 用 `"barrel"`，画面对未知原因按"射程耗尽"处理）、伙伴入场是否另发 `unit_spawned`（画面已去重）、`signature_ready_time` 在无专属牌时的取值。
- 真机单手测试：伙伴目标条 3 张以内足够；三阶宝可梦的星标在 360 宽下约 5 像素半径，需确认可读；对方自动绝招倒计时与对方绝招预警同时出现时的醒目程度。
- 演示中单位较密集时头顶倒计时 / 技能名会与相邻单位重叠，需在真实走位下观察是否要做标签避让。
