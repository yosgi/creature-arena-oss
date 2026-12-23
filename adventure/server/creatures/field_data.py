"""The field uses real combat forms and their actual move sets."""
from creatures.roster import PARTNERS, read
from creatures.growth import stat_multiplier, FAMILY_REQUIREMENTS

HABITATS = [
    ('雾松林', 'shroomish teddiursa treecko shuppet misdreavus umbreon absol'),
    ('北风山', 'machop geodude sneasel aron skarmory bagon beldum'),
    ('月见洞', 'zubat gastly abra mawile sableye larvitar onix'),
    ('赤岩谷', 'houndour magby growlithe cyndaquil vulpix charmander flareon'),
    ('常青林', 'caterpie weedle chikorita bulbasaur mankey pinsir heracross'),
    ('风车草原', 'ponyta nidoran-m hoppip swablu torchic jolteon snorlax'),
    ('牧场', 'mareep igglybuff sentret togepi kangaskhan ralts espeon'),
    ('星落湖', 'wooper psyduck marill totodile mudkip dratini lapras'),
    ('岩岸', 'geodude trapinch rhyhorn kabuto aron larvitar onix'),
    ('潮汐镇', 'meowth psyduck marill pichu seel eevee ditto'),
    ('白沙滩', 'shellder marill psyduck squirtle mudkip eevee dratini'),
    ('沉船湾', 'wooper shellder shuppet gastly kabuto sableye lapras'),
]
POOLS = [row.split() for _, row in HABITATS]
WEIGHTS = [30, 30, 13, 12, 10, 4, 1]
# Rarity follows the habitat weights. All modifiers are percentage points.
CATCH_BASE = (34, 34, 24, 24, 14, 8, 4)
SNEAK_RADIUS = 64
SNEAK_DELAY = .6
# 等级碾压：带头伙伴比野生的高这么多级，才能不打直接投球。
CRUSH_GAP = 3
# 对战赢了，野生伙伴趴在原地这么多秒；只有赢的人能投，成功率加这么多个百分点。
DOWN_SECONDS = 20
DOWN_HOLD = 120
DOWN_BONUS = 45
SKITTISH = set('pichu eevee abra swablu ralts dratini togepi sneasel bagon absol'.split())
CURIOUS = set('marill meowth growlithe psyduck sentret teddiursa mudkip'.split())


# ---- 第一章原创物种（枫树林、果园坡、枫桥镇；见 docs/content_expansion_plan.md §3 M1）----
# 物种登记在这里；三片新野外的 POOLS 由 CHAPTER1_POOLS 接在家乡 12 片后面（见下方 HABITATS +=）。
# key: (中文名, 稀有档, 等级带, 栖息地, 性格)。稀有档沿用计划表；等级带是野生个体的等级范围。
CHAPTER1_SPECIES = {
    'mapleling': ('枫铃鼠', 0, (6, 9), '枫树林', 'playful'),
    'pinecurl': ('松壳刺猬', 1, (6, 9), '枫树林', 'shy'),
    'tapwren': ('啄木小鹟', 1, (6, 9), '枫树林', 'curious'),
    'orchardgrub': ('蜜果虫', 0, (6, 8), '果园坡', 'lazy'),
    'strawcaw': ('稻草鸦', 1, (7, 9), '果园坡', 'playful'),
    'nestkeeper': ('孵巢鸟', 2, (7, 9), '枫桥镇', 'friendly'),
    'capfrog': ('蘑伞蛙', 2, (7, 10), '枫树林', 'lazy'),
    'hollowbadger': ('树洞獾', 2, (8, 10), '枫树林', 'aggressive'),
    'russetail': ('落叶狐', 3, (8, 10), '果园坡', 'shy'),
    'thornbeetle': ('刺棘甲虫', 3, (8, 10), '果园坡', 'aggressive'),
    'mistmoth': ('雾翅蛾', 4, (9, 10), '枫树林', 'shy'),
    'crimsonhart': ('红枫鹿', 5, (10, 10), '枫树林', 'friendly'),
}
# 每片新野外 7 个保底位，下标就是 wild.spawn 里的 rank（0～1 常见 … 5～6 罕见、不能直投）。
# 位置有限，个别物种比计划表的稀有档后移了一两位；夜行的雾翅蛾在枫树林夜里另行加权（regions 的 night_key）。
CHAPTER1_POOLS = {
    '枫树林': ['mapleling', 'pinecurl', 'tapwren', 'capfrog', 'hollowbadger', 'mistmoth', 'crimsonhart'],
    '果园坡': ['orchardgrub', 'strawcaw', 'mapleling', 'nestkeeper', 'russetail', 'thornbeetle', 'mistmoth'],
    '枫桥镇': ['nestkeeper', 'mapleling', 'tapwren', 'orchardgrub', 'strawcaw', 'pinecurl', 'capfrog'],
}
# 第一章的三片野外接在家乡 12 片后面（顺序和 regions.ZONES 一致）。POOLS 的下标就是 rank。
HABITATS += [(zone, ' '.join(keys)) for zone, keys in CHAPTER1_POOLS.items()]
POOLS[:] = [row.split() for _, row in HABITATS]
# 第一章物种按自己的等级带出生（不是区域的等级带），见 wild.Field.spawn。
CHAPTER1_LEVELS = {k: v[2] for k, v in CHAPTER1_SPECIES.items()}
# 第一章的好斗物种：不在小镇、也不在通路 3 格以内出生或游荡（验收第 5 条）。
CHAPTER1_AGGRESSIVE = {k for k, v in CHAPTER1_SPECIES.items() if v[4] == 'aggressive'} | {'cragbadger'}
GATE_CLEARANCE = 3
# 按家族配置的进化等级（每一档进化一个数）。真正生效的表在 progression.json 的 evolution.families，
# 这里从那里读，避免两处不一致。
CHAPTER1_EVOLUTION = {k: v for k, v in FAMILY_REQUIREMENTS.items() if k in CHAPTER1_SPECIES}
CHAPTER1_TEMPER = {k: v[4] for k, v in CHAPTER1_SPECIES.items()}

SKITTISH.update(k for k, t in CHAPTER1_TEMPER.items() if t == 'shy')
CURIOUS.update(k for k, t in CHAPTER1_TEMPER.items() if t == 'curious')


# ---- 第二章（柿子巷、铁道旁荒地；见 docs/content_expansion_plan.md §3 M2）----
# 一半是原创物种（剧情和招牌角色：站台猫、巷尾犬、蒸汽蜗、铁皮甲虫、钟表鸮、纸鹤灵），
# 另一半沿用仓库里已有、家乡和第一章都没出现过的形态，替换计划表里的同生态位：
#   邮筒鸽 → 波波（pidgey）　电线雀 → 小磁怪（magnemite）　柿子蝠 → 黑暗鸦（murkrow）
#   荒草兔 → 走路草（oddish）　铁轨蜥 → 地鼠（diglett）　夜灯蛾 → 毛球（venonat）
# key: (中文名, 稀有档, 等级带, 栖息地, 性格, 原创?)。原创物种的中文名以 data/chapter2 为准，沿用形态的名字由 FORMS 给。
CHAPTER2_SPECIES = {
    'platcat': ('站台猫', 0, (8, 11), '柿子巷', 'friendly', True),
    'pidgey': ('波波', 0, (8, 11), '柿子巷', 'curious', False),
    'oddish': ('走路草', 1, (8, 10), '铁道旁荒地', 'shy', False),
    'diglett': ('地鼠', 1, (9, 11), '铁道旁荒地', 'lazy', False),
    'magnemite': ('小磁怪', 2, (9, 11), '柿子巷', 'playful', False),
    'murkrow': ('黑暗鸦', 2, (9, 12), '柿子巷（夜）', 'shy', False),
    'alleyhound': ('巷尾犬', 2, (9, 12), '铁道旁荒地', 'aggressive', True),
    'steamsnail': ('蒸汽蜗', 3, (10, 12), '铁道旁荒地', 'lazy', True),
    'venonat': ('毛球', 3, (10, 12), '枫桥站外（夜）', 'curious', False),
    'tinbeetle': ('铁皮甲虫', 4, (11, 12), '道岔附近', 'aggressive', True),
    'clockowl': ('钟表鸮', 5, (12, 12), '旧信号塔顶（夜）', 'shy', True),
    'origrane': ('纸鹤灵', 6, (12, 12), '柿子巷（黄昏）', 'playful', True),
}
CHAPTER2_ORIGINAL = [k for k, v in CHAPTER2_SPECIES.items() if v[5]]
CHAPTER2_REUSED = [k for k, v in CHAPTER2_SPECIES.items() if not v[5]]
# 原创物种的进化形（巷尾犬 → 护巷犬，蒸汽蜗 → 机车螺）。
CHAPTER2_EVOLVED = {'alleyhound': 'lanewarden', 'steamsnail': 'locoshell'}
# 两片新野外各 7 个保底位（下标 = rank）。柿子巷是小镇，不放好斗物种（验收第 5 条：主街不刷凶猛种）。
# 夜里柿子巷多出黑暗鸦、荒地的旧信号塔一带多出钟表鸮、枫桥站外多出毛球（regions 的 night_key / night_perch）。
# 钟表鸮只住信号塔顶，不进柿子巷的保底位（评审 C8）；那一格给了从荒地爬上来、趴在小吃摊烟囱边取暖的蒸汽蜗（评审 C11：原来重复放了波波）。
CHAPTER2_POOLS = {
    '柿子巷': ['platcat', 'pidgey', 'magnemite', 'murkrow', 'venonat', 'steamsnail', 'origrane'],
    '铁道旁荒地': ['oddish', 'diglett', 'alleyhound', 'steamsnail', 'tinbeetle', 'venonat', 'clockowl'],
}
HABITATS += [(zone, ' '.join(keys)) for zone, keys in CHAPTER2_POOLS.items()]
POOLS[:] = [row.split() for _, row in HABITATS]
CHAPTER2_LEVELS = {k: v[2] for k, v in CHAPTER2_SPECIES.items()}
CHAPTER2_AGGRESSIVE = {k for k, v in CHAPTER2_SPECIES.items() if v[4] == 'aggressive'} | {'lanewarden'}
# 第一、二章合起来给 wild.spawn 用：按物种自己的等级带出生；好斗的不在小镇、不在出入口附近出生或游荡。
SPECIES_LEVELS = {**CHAPTER1_LEVELS, **CHAPTER2_LEVELS}
ROAMING_AGGRESSIVE = CHAPTER1_AGGRESSIVE | CHAPTER2_AGGRESSIVE
CHAPTER2_EVOLUTION = {k: v for k, v in FAMILY_REQUIREMENTS.items() if k in CHAPTER2_SPECIES}
CHAPTER2_TEMPER = {k: v[4] for k, v in CHAPTER2_SPECIES.items()}
SKITTISH.update(k for k, t in CHAPTER2_TEMPER.items() if t == 'shy')
CURIOUS.update(k for k, t in CHAPTER2_TEMPER.items() if t == 'curious')

# ---- 第三章（常青深林、古树之心、风蚀石阵、沙下回廊；见 docs/content_expansion_plan.md §3 M3）----
# 一半是原创物种（剧情要用的碑文蛇、陶俑兵、苔背龟、古木偶、心木幼株，外加沙铲鼹），
# 另一半借用仓库里已有、但家乡和第一、二章都没出现过的物种，代替计划表里的暂定名：
#   蕨翼鸟 → 毽子草（hoppip）  树冠猴 → 长尾怪手（aipom）  藤绕蛇 → 喇叭芽（bellsprout）
#   萤尾蜥 → 芭瓢虫（ledyba）  陶片虫 → 壶壶（shuckle）    蝎尾蜥 → 阿柏蛇（ekans）  风沙鸢 → 烈雀（spearow）
# key: (中文名, 稀有档, 等级带, 栖息地, 性格, 原创)。千年心木是传说，只在古树之心的地点出现，不进 POOLS。
CHAPTER3_SPECIES = {
    'mossback': ('苔背龟', 0, (11, 14), '常青深林', 'lazy', True),
    'hoppip': ('毽子草', 1, (11, 14), '常青深林', 'friendly', False),
    'aipom': ('长尾怪手', 1, (12, 14), '古树之心', 'playful', False),
    'bellsprout': ('喇叭芽', 2, (12, 15), '常青深林', 'aggressive', False),
    'ledyba': ('芭瓢虫', 3, (13, 15), '古树之心', 'playful', False),
    'barkling': ('古木偶', 4, (14, 15), '古树之心', 'curious', True),
    'heartsprout': ('心木幼株', 6, (15, 15), '古树之心', 'shy', True),
    'dunemole': ('沙铲鼹', 0, (11, 14), '风蚀石阵', 'shy', True),
    'shuckle': ('壶壶', 1, (11, 14), '风蚀石阵', 'curious', False),
    'ekans': ('阿柏蛇', 2, (12, 15), '沙下回廊', 'aggressive', False),
    'spearow': ('烈雀', 3, (13, 15), '风蚀石阵', 'friendly', False),
    'terracot': ('陶俑兵', 4, (14, 15), '沙下回廊', 'lazy', True),
    'glyphsnake': ('碑文蛇', 5, (15, 15), '沙下回廊', 'shy', True),
}
CHAPTER3_LEGEND = 'elderheart'
CHAPTER3_ORIGINAL = {k for k, v in CHAPTER3_SPECIES.items() if v[5]} | {CHAPTER3_LEGEND}
# 每片野外 7 个保底位，下标就是 rank。夜行的芭瓢虫在古树之心夜里另行加权（regions 的 night_key）。
# 区域按字符串 ID 对应（第二章会在合并时把自己的区域插在前面，这里不依赖下标）。
CHAPTER3_POOLS = {
    'deepwood': ['mossback', 'hoppip', 'aipom', 'bellsprout', 'ledyba', 'barkling', 'heartsprout'],
    'elder_heart': ['aipom', 'hoppip', 'mossback', 'ledyba', 'bellsprout', 'barkling', 'heartsprout'],
    'wind_stones': ['dunemole', 'shuckle', 'spearow', 'hoppip', 'ekans', 'terracot', 'glyphsnake'],
    'sand_halls': ['shuckle', 'dunemole', 'ekans', 'spearow', 'mossback', 'terracot', 'glyphsnake'],
}
CHAPTER3_ZONE_NAMES = {'deepwood': '常青深林', 'elder_heart': '古树之心', 'wind_stones': '风蚀石阵', 'sand_halls': '沙下回廊'}
HABITATS += [(CHAPTER3_ZONE_NAMES[z], ' '.join(keys)) for z, keys in CHAPTER3_POOLS.items()]
POOLS[:] = [row.split() for _, row in HABITATS]
CHAPTER3_LEVELS = {k: v[2] for k, v in CHAPTER3_SPECIES.items()}
# 第三章的好斗物种（喇叭芽、阿柏蛇和它们的进化形）：同样不在通路 3 格以内出生或游荡。
CHAPTER3_AGGRESSIVE = {k for k, v in CHAPTER3_SPECIES.items() if v[4] == 'aggressive'} | {'weepinbell', 'arbok'}
# 按家族配置的进化等级（progression.json 的 evolution.families）。
CHAPTER3_EVOLUTION = {k: v for k, v in FAMILY_REQUIREMENTS.items() if k in CHAPTER3_SPECIES}
CHAPTER3_TEMPER = {k: v[4] for k, v in CHAPTER3_SPECIES.items()}
CHAPTER3_TEMPER[CHAPTER3_LEGEND] = 'shy'
SKITTISH.update(k for k, t in CHAPTER3_TEMPER.items() if t == 'shy')
CURIOUS.update(k for k, t in CHAPTER3_TEMPER.items() if t == 'curious')
# 第三章的物种同样按自己的等级带出生；好斗的不在小镇和通路旁边出生、游荡（wild.Field.spawn）。
SPECIES_LEVELS.update(CHAPTER3_LEVELS)
ROAMING_AGGRESSIVE |= CHAPTER3_AGGRESSIVE

# ---- 第四章（雾港古城、钟楼区、城外雾林；见 docs/content_expansion_plan.md §3 M4）----
# 一半是原创物种（提灯魂、旧伞妖、钟摆猫、碎镜蛾、雾面狐、纸灯鲤），另一半借用仓库里已有、
# 家乡和第一、二、三章都没出现过的物种，代替计划表里的暂定名：
#   港口海兽 → 小海狮（seel）  码头懒兽 → 呆呆兽（slowpoke）  运河蟹 → 大钳蟹（krabby）
#   钟楼石像鸟 → 天然雀（natu）  雾沼蛤蟆 → 瓦斯弹（koffing）  看门犬 → 布鲁（snubbull）
# 好斗的只有两种（瓦斯弹、布鲁），都不在雾港古城（小镇）里出生。
# key: (中文名, 稀有档, 等级带, 栖息地, 性格, 原创)。幻之「无名者」只在雾里远远看见，不进 POOLS，也不能挑战。
CHAPTER4_SPECIES = {
    'seel': ('小海狮', 0, (14, 17), '雾港古城', 'playful', False),
    'slowpoke': ('呆呆兽', 0, (14, 17), '雾港古城', 'lazy', False),
    'lanternwisp': ('提灯魂', 1, (14, 17), '钟楼区（夜）', 'friendly', True),
    'umbrellow': ('旧伞妖', 1, (14, 17), '城外雾林', 'friendly', True),
    'krabby': ('大钳蟹', 2, (15, 18), '雾港古城', 'curious', False),
    'natu': ('天然雀', 2, (15, 18), '钟楼区', 'lazy', False),
    'pendulyn': ('钟摆猫', 2, (15, 18), '钟楼区', 'playful', True),
    'koffing': ('瓦斯弹', 3, (16, 18), '城外雾林', 'aggressive', False),
    'mirrormoth': ('碎镜蛾', 3, (16, 18), '城外雾林', 'curious', True),
    'snubbull': ('布鲁', 4, (16, 18), '钟楼区', 'aggressive', False),
    'hazefox': ('雾面狐', 4, (17, 18), '城外雾林', 'shy', True),
    'paperkoi': ('纸灯鲤', 5, (17, 18), '雾港古城（夜）', 'shy', True),
}
CHAPTER4_LEGEND = 'faceless'
CHAPTER4_ORIGINAL = {k for k, v in CHAPTER4_SPECIES.items() if v[5]} | {CHAPTER4_LEGEND}
CHAPTER4_REUSED = [k for k, v in CHAPTER4_SPECIES.items() if not v[5]]
# 原创物种的进化形（提灯魂 → 宫灯魂，钟摆猫 → 钟楼猫，碎镜蛾 → 万镜蛾）。
CHAPTER4_EVOLVED = {'lanternwisp': 'lanternshade', 'pendulyn': 'horolynx', 'mirrormoth': 'kaleidomoth'}
# 每片野外 7 个保底位，下标就是 rank。雾港古城是小镇，不放好斗物种；夜里古城的运河边多出纸灯鲤、
# 钟楼区多出提灯魂（regions 的 night_key）。区域按字符串 ID 对应。
CHAPTER4_POOLS = {
    'fog_harbor': ['seel', 'slowpoke', 'krabby', 'lanternwisp', 'mirrormoth', 'hazefox', 'paperkoi'],
    'clock_district': ['pendulyn', 'lanternwisp', 'natu', 'slowpoke', 'snubbull', 'umbrellow', 'hazefox'],
    'fog_woods': ['umbrellow', 'slowpoke', 'krabby', 'koffing', 'mirrormoth', 'snubbull', 'hazefox'],
}
CHAPTER4_ZONE_NAMES = {'fog_harbor': '雾港古城', 'clock_district': '钟楼区', 'fog_woods': '城外雾林'}
HABITATS += [(CHAPTER4_ZONE_NAMES[z], ' '.join(keys)) for z, keys in CHAPTER4_POOLS.items()]
POOLS[:] = [row.split() for _, row in HABITATS]
CHAPTER4_LEVELS = {k: v[2] for k, v in CHAPTER4_SPECIES.items()}
CHAPTER4_AGGRESSIVE = {k for k, v in CHAPTER4_SPECIES.items() if v[4] == 'aggressive'} | {'weezing', 'granbull'}
CHAPTER4_EVOLUTION = {k: v for k, v in FAMILY_REQUIREMENTS.items() if k in CHAPTER4_SPECIES}
CHAPTER4_TEMPER = {k: v[4] for k, v in CHAPTER4_SPECIES.items()}
CHAPTER4_TEMPER[CHAPTER4_LEGEND] = 'curious'
SKITTISH.update(k for k, t in CHAPTER4_TEMPER.items() if t == 'shy')
CURIOUS.update(k for k, t in CHAPTER4_TEMPER.items() if t == 'curious')
SPECIES_LEVELS.update(CHAPTER4_LEVELS)
ROAMING_AGGRESSIVE |= CHAPTER4_AGGRESSIVE


# ---- 第五章（雷鸣峡谷、断崖风道、废弃研究所外院；见 docs/content_expansion_plan.md §3 M5）----
# 一半原创（电纹鼠、电羽雀、云鳐、缆线蛇、雷鬃狼、噪点灵，外加传说鸣霆），另一半借用仓库里已有、
# 但家乡和第一、二、三章都没出现过的物种。第四章（并行开发）借用幽灵 / 水 / 岩石 / 超能系，
# 这里借用的偏电、飞行和山地：穿山鼠、电击怪、嘟嘟、天蝎、霹雳电球，稀有位是化石翼龙。
# key: (中文名, 稀有档, 等级带, 栖息地, 性格, 原创)。鸣霆是传说，只在雷雨天的峡谷顶出现，不进 POOLS。
CHAPTER5_SPECIES = {
    'voltfinch': ('电羽雀', 0, (17, 20), '雷鸣峡谷', 'friendly', True),
    'sandshrew': ('穿山鼠', 1, (17, 20), '雷鸣峡谷', 'shy', False),
    'stormwolf': ('雷鬃狼', 2, (18, 21), '雷鸣峡谷', 'aggressive', True),
    'elekid': ('电击怪', 3, (18, 21), '雷鸣峡谷', 'playful', False),
    'doduo': ('嘟嘟', 0, (17, 20), '断崖风道', 'curious', False),
    'gligar': ('天蝎', 2, (18, 21), '断崖风道', 'playful', False),
    'nimbray': ('云鳐', 4, (19, 21), '断崖风道', 'lazy', True),
    'aerodactyl': ('化石翼龙', 6, (21, 21), '断崖风道', 'aggressive', False),
    'labmouse': ('电纹鼠', 0, (17, 20), '废弃研究所外院', 'curious', True),
    'voltorb': ('霹雳电球', 1, (17, 20), '废弃研究所外院', 'lazy', False),
    'cablesnake': ('缆线蛇', 3, (18, 21), '废弃研究所外院', 'aggressive', True),
    'glitchling': ('噪点灵', 5, (20, 21), '废弃研究所外院', 'shy', True),
}
CHAPTER5_LEGEND = 'thundrel'
# 电击怪在图鉴里属于电击兽家族（electabuzz）：species() 按家族收形态，这里补上家族名。
CHAPTER5_FAMILIES = {'electabuzz'}
CHAPTER5_ORIGINAL = {k for k, v in CHAPTER5_SPECIES.items() if v[5]} | {CHAPTER5_LEGEND}
# 每片野外 7 个保底位，下标就是 rank；排在最后的是本区的稀有物种。区域按字符串 ID 对应。
CHAPTER5_POOLS = {
    'thunder_gorge': ['voltfinch', 'sandshrew', 'stormwolf', 'elekid', 'gligar', 'nimbray', 'aerodactyl'],
    'cliff_wind': ['doduo', 'voltfinch', 'gligar', 'stormwolf', 'sandshrew', 'nimbray', 'aerodactyl'],
    'lab_yard': ['labmouse', 'voltorb', 'cablesnake', 'elekid', 'voltfinch', 'nimbray', 'glitchling'],
}
CHAPTER5_ZONE_NAMES = {'thunder_gorge': '雷鸣峡谷', 'cliff_wind': '断崖风道', 'lab_yard': '废弃研究所外院'}
HABITATS += [(CHAPTER5_ZONE_NAMES[z], ' '.join(keys)) for z, keys in CHAPTER5_POOLS.items()]
POOLS[:] = [row.split() for _, row in HABITATS]
CHAPTER5_LEVELS = {k: v[2] for k, v in CHAPTER5_SPECIES.items()}
# 好斗的雷鬃狼（和进化形雷暴狼）、缆线蛇、化石翼龙：不在通路 3 格以内出生或游荡。
CHAPTER5_AGGRESSIVE = {k for k, v in CHAPTER5_SPECIES.items() if v[4] == 'aggressive'} | {'stormfang'}
# 按物种键配置的进化等级（progression.json 的 evolution.families；电击怪按自己的键 elekid 配）。
CHAPTER5_EVOLUTION = {k: v for k, v in FAMILY_REQUIREMENTS.items() if k in CHAPTER5_SPECIES}
CHAPTER5_TEMPER = {k: v[4] for k, v in CHAPTER5_SPECIES.items()}
CHAPTER5_TEMPER[CHAPTER5_LEGEND] = 'shy'
SKITTISH.update(k for k, t in CHAPTER5_TEMPER.items() if t == 'shy')
CURIOUS.update(k for k, t in CHAPTER5_TEMPER.items() if t == 'curious')
SPECIES_LEVELS.update(CHAPTER5_LEVELS)
ROAMING_AGGRESSIVE |= CHAPTER5_AGGRESSIVE


# 星落湖里游着的鱼（swimmers.py）：主游戏的冒险名单里没有，只在湖里看得到、钓得到。
LAKE_SPECIES = {'goldeen','poliwag','horsea','staryu'}
# 骑着伙伴出海才遇得到的（seas.LIFE）。
LAKE_SPECIES |= {'tentacool','chinchou','corsola','qwilfish','mantine'}
EXTRA = LAKE_SPECIES | {'magikarp','raikou','entei','suicune','ho-oh','mew','scyther','farfetchd'}

def species():
    wanted = EXTRA.union(*POOLS, CHAPTER1_SPECIES, CHAPTER2_SPECIES, CHAPTER3_SPECIES, [CHAPTER3_LEGEND],
                         CHAPTER4_SPECIES, [CHAPTER4_LEGEND], CHAPTER5_SPECIES, [CHAPTER5_LEGEND],
                         (p['id'] for p in PARTNERS))
    # 第一～五章的物种（原创的和沿用的）不在主游戏的冒险名单里，只在自由探索里出现。
    active = (set(read('data/adventure_roster.json')) | set(CHAPTER1_SPECIES) | set(CHAPTER2_SPECIES)
              | set(CHAPTER3_SPECIES) | {CHAPTER3_LEGEND} | set(CHAPTER4_SPECIES) | {CHAPTER4_LEGEND}
              | set(CHAPTER5_SPECIES) | {CHAPTER5_LEGEND} | CHAPTER5_FAMILIES | LAKE_SPECIES)
    groups, roots, names, first = {}, {}, {}, {}
    for path in ['data/roster_001_151.json', *read('data/roster_expansions.json')['packs']]:
        pack = read(path)
        for f in pack.get('forms', []):
            family = f['family_id']
            if family in active:
                groups.setdefault(family, []).append(f)
                if f['id'] in wanted:
                    roots[f['id']] = family
        for family, starter in pack.get('evolution_starters', {}).items():
            first[family] = starter['form_id']
    # The adventure roster merges the original Scyther family into Scizor.
    roots['scyther']='scizor'
    groups['scizor'].append(dict(id='scyther',stage=1,name_zh='飞天螳螂'))
    first['scizor']='scyther'
    if wanted - roots.keys():
        raise ValueError(f'Inactive species: {wanted - roots.keys()}')
    lines, stages = {}, {}
    for key, family in roots.items():
        # Baby forms are prepended in the battle catalog. A terminal route
        # like Espeon already begins at stage two when found in the wild.
        forms = sorted(groups[family],key=lambda f: (f['id'] != first.get(family),f['stage']))
        assert forms[0]['id'] == key
        stages[key] = forms[0]['stage']
        lines[key] = [f['id'] for f in forms]
        names.update({f['id']: f['name_zh'] for f in forms})
    return roots, lines, stages, names


FAMILY, LINES, START_STAGE, FORMS = species()
# 显示名层（display_names.py）：FORMS 的值是给人看的名字，可以被 display_names.json 覆盖；键是物种键，不变。
from creatures import display_names
display_names.apply(FORMS)


def display_name(key):
    return display_names.display_name(FORMS, key)



_EXPORT = read('adventure/data/field_catalog.json')
CATALOG = {k:v[:7] for k,v in _EXPORT.items() if k in FORMS}
FORM_STATS = {k:v[7] if len(v)>7 else v[3:6] for k,v in _EXPORT.items() if k in FORMS}
ROOT = {form:k for k,line in LINES.items() for form in line}

# Presentation rarity follows the existing encounter ranks; legendary and
# mythical species have their own category regardless of acquisition method.
LEGENDARY_FORMS = {'raikou', 'entei', 'suicune', 'ho-oh', CHAPTER3_LEGEND, CHAPTER4_LEGEND, CHAPTER5_LEGEND}
MYTHICAL_FORMS = {'mew'}

def partner_rarity(form, rank=None):
    if form in MYTHICAL_FORMS:
        return 'mythical'
    if form in LEGENDARY_FORMS:
        return 'legendary'
    if rank is None:
        root = ROOT.get(form, form)
        rank = min((pool.index(root) for pool in POOLS if root in pool), default=0)
    return 'very-rare' if rank >= 5 else 'rare' if rank >= 3 else 'normal'


def unit(mon,health=1):
    key=mon['key']
    # mult：等级带来的属性倍率，由 growth.stat_multiplier 统一计算，referee.gd 直接使用。
    form = mon.get('form',key)
    # 独立的终形态家族使用自己的战斗配置，伙伴册仍保留伊布作为原物种。
    battle_key = form if key == 'eevee' and form in ('jolteon','flareon','espeon','umbreon') else key
    return dict(family=FAMILY[battle_key],stage=START_STAGE[battle_key]+LINES[battle_key].index(form),
                level=mon['level'],health=health,mult=stat_multiplier(mon['level']))

def ability(form):
    types = CATALOG[form]
    for t in (types[0],types[6]):
        if t in ('water','ice'): return '渡水'
        if t in ('rock','ground','fighting','steel'): return '碎岩'
        if t in ('electric','fire','ghost','psychic'): return '照明'
    return '寻物'
