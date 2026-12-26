"""The field uses real combat forms and their actual move sets."""
from creatures.growth import stat_multiplier, FAMILY_REQUIREMENTS
from creatures.roster import PARTNERS, read
from world.seas import SWIMMERS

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
# The lead partner has to be this many levels above a wild one for a throw without a battle.
CRUSH_GAP = 3
# After a won battle the wild partner lies there for this many seconds. Either trainer may throw,
# with this bonus in percentage points.
DOWN_SECONDS = 20
DOWN_HOLD = 120
DOWN_BONUS = 45
SKITTISH = set('pichu eevee abra swablu ralts dratini togepi sneasel bagon absol'.split())
CURIOUS = set('marill meowth growlithe psyduck sentret teddiursa mudkip'.split())


# Original species of chapter one. CHAPTER1_POOLS adds them to the three new zones.
# key: (name, rarity, level band, habitat, temperament). The level band is that of wild
# individuals.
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
# Seven guaranteed places per zone; the index is the rank used by wild.spawn (0-1 common ... 5-6
# rare, no direct throw). The nocturnal species gets extra weight at night (night_key in regions).
CHAPTER1_POOLS = {
    '枫树林': ['mapleling', 'pinecurl', 'tapwren', 'capfrog', 'hollowbadger', 'mistmoth',
            'crimsonhart'],
    '果园坡': ['orchardgrub', 'strawcaw', 'mapleling', 'nestkeeper', 'russetail', 'thornbeetle',
            'mistmoth'],
    '枫桥镇': ['nestkeeper', 'mapleling', 'tapwren', 'orchardgrub', 'strawcaw', 'pinecurl', 'capfrog'],
}
# The three zones of chapter one follow the twelve home zones, in the order of regions.ZONES. The
# index in POOLS is the rank.
HABITATS += [(zone, ' '.join(keys)) for zone, keys in CHAPTER1_POOLS.items()]
POOLS[:] = [row.split() for _, row in HABITATS]
# These species spawn by their own level band, not the zone's (field/population.py).
CHAPTER1_LEVELS = {k: v[2] for k, v in CHAPTER1_SPECIES.items()}
# Aggressive species of chapter one neither spawn nor roam in town or within 3 cells of a road.
CHAPTER1_AGGRESSIVE = {k for k, v in CHAPTER1_SPECIES.items()
                       if v[4] == 'aggressive'} | {'cragbadger'}
GATE_CLEARANCE = 3
# Evolution levels per family. The effective table is evolution.families in progression.json; this
# reads it.
CHAPTER1_EVOLUTION = {k: v for k, v in FAMILY_REQUIREMENTS.items() if k in CHAPTER1_SPECIES}
CHAPTER1_TEMPER = {k: v[4] for k, v in CHAPTER1_SPECIES.items()}

SKITTISH.update(k for k, t in CHAPTER1_TEMPER.items() if t == 'shy')
CURIOUS.update(k for k, t in CHAPTER1_TEMPER.items() if t == 'curious')


# Chapter two mixes original species with existing ones that appear neither at home nor in chapter
# one.
# key: (name, rarity, level band, habitat, temperament, original?). Names of original species come
# from data/chapter2, the others from FORMS.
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
# Evolved forms of the original species.
CHAPTER2_EVOLVED = {'alleyhound': 'lanewarden', 'steamsnail': 'locoshell'}
# Seven guaranteed places for each of the two zones (index = rank). The lane is a town, so it has
# no aggressive species. Nocturnal species are added near their perch (night_key and night_perch
# in regions); the clock owl only lives at the signal tower.
CHAPTER2_POOLS = {
    '柿子巷': ['platcat', 'pidgey', 'magnemite', 'murkrow', 'venonat', 'steamsnail', 'origrane'],
    '铁道旁荒地': ['oddish', 'diglett', 'alleyhound', 'steamsnail', 'tinbeetle', 'venonat', 'clockowl'],
}
HABITATS += [(zone, ' '.join(keys)) for zone, keys in CHAPTER2_POOLS.items()]
POOLS[:] = [row.split() for _, row in HABITATS]
CHAPTER2_LEVELS = {k: v[2] for k, v in CHAPTER2_SPECIES.items()}
CHAPTER2_AGGRESSIVE = {k for k, v in CHAPTER2_SPECIES.items()
                       if v[4] == 'aggressive'} | {'lanewarden'}
# Chapters one and two together for wild.spawn: own level bands, and aggressive species away from
# towns and exits.
SPECIES_LEVELS = {**CHAPTER1_LEVELS, **CHAPTER2_LEVELS}
ROAMING_AGGRESSIVE = CHAPTER1_AGGRESSIVE | CHAPTER2_AGGRESSIVE
CHAPTER2_EVOLUTION = {k: v for k, v in FAMILY_REQUIREMENTS.items() if k in CHAPTER2_SPECIES}
CHAPTER2_TEMPER = {k: v[4] for k, v in CHAPTER2_SPECIES.items()}
SKITTISH.update(k for k, t in CHAPTER2_TEMPER.items() if t == 'shy')
CURIOUS.update(k for k, t in CHAPTER2_TEMPER.items() if t == 'curious')

# Chapter three: half original species, half existing ones not seen in earlier chapters.
# key: (name, rarity, level band, habitat, temperament, original). Elderheart is a legend at a
# fixed place and is not in POOLS.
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
# Seven guaranteed places per zone; the index is the rank. Nocturnal Ledyba gets extra weight at
# night (night_key in regions). Zones are matched by id, not by index.
CHAPTER3_POOLS = {
    'deepwood': ['mossback', 'hoppip', 'aipom', 'bellsprout', 'ledyba', 'barkling', 'heartsprout'],
    'elder_heart': ['aipom', 'hoppip', 'mossback', 'ledyba', 'bellsprout', 'barkling',
                    'heartsprout'],
    'wind_stones': ['dunemole', 'shuckle', 'spearow', 'hoppip', 'ekans', 'terracot', 'glyphsnake'],
    'sand_halls': ['shuckle', 'dunemole', 'ekans', 'spearow', 'mossback', 'terracot', 'glyphsnake'],
}
CHAPTER3_ZONE_NAMES = {'deepwood': '常青深林', 'elder_heart': '古树之心', 'wind_stones': '风蚀石阵',
                       'sand_halls': '沙下回廊'}
HABITATS += [(CHAPTER3_ZONE_NAMES[z], ' '.join(keys)) for z, keys in CHAPTER3_POOLS.items()]
POOLS[:] = [row.split() for _, row in HABITATS]
CHAPTER3_LEVELS = {k: v[2] for k, v in CHAPTER3_SPECIES.items()}
# Aggressive species of chapter three (and their evolutions) keep 3 cells away from roads as well.
CHAPTER3_AGGRESSIVE = {k for k, v in CHAPTER3_SPECIES.items()
                       if v[4] == 'aggressive'} | {'weepinbell', 'arbok'}
# Evolution levels per family (evolution.families in progression.json).
CHAPTER3_EVOLUTION = {k: v for k, v in FAMILY_REQUIREMENTS.items() if k in CHAPTER3_SPECIES}
CHAPTER3_TEMPER = {k: v[4] for k, v in CHAPTER3_SPECIES.items()}
CHAPTER3_TEMPER[CHAPTER3_LEGEND] = 'shy'
SKITTISH.update(k for k, t in CHAPTER3_TEMPER.items() if t == 'shy')
CURIOUS.update(k for k, t in CHAPTER3_TEMPER.items() if t == 'curious')
# Chapter three also uses its own level bands and keeps aggressive species away from towns and
# roads (field/population.py).
SPECIES_LEVELS.update(CHAPTER3_LEVELS)
ROAMING_AGGRESSIVE |= CHAPTER3_AGGRESSIVE

# Chapter four: half original species, half existing ones not seen in earlier chapters. Only
# Koffing and Snubbull are aggressive, and neither spawns in the harbour town.
# key: (name, rarity, level band, habitat, temperament, original). The faceless figure is only
# seen from afar: it is not in POOLS and cannot be challenged.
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
# Evolved forms of the original species.
CHAPTER4_EVOLVED = {'lanternwisp': 'lanternshade', 'pendulyn': 'horolynx',
                    'mirrormoth': 'kaleidomoth'}
# Seven guaranteed places per zone; the index is the rank. The harbour is a town, so it has no
# aggressive species. Nocturnal species get extra weight at night (night_key in regions). Zones
# are matched by id.
CHAPTER4_POOLS = {
    'fog_harbor': ['seel', 'slowpoke', 'krabby', 'lanternwisp', 'mirrormoth', 'hazefox',
                   'paperkoi'],
    'clock_district': ['pendulyn', 'lanternwisp', 'natu', 'slowpoke', 'snubbull', 'umbrellow',
                       'hazefox'],
    'fog_woods': ['umbrellow', 'slowpoke', 'krabby', 'koffing', 'mirrormoth', 'snubbull',
                  'hazefox'],
}
CHAPTER4_ZONE_NAMES = {'fog_harbor': '雾港古城', 'clock_district': '钟楼区', 'fog_woods': '城外雾林'}
HABITATS += [(CHAPTER4_ZONE_NAMES[z], ' '.join(keys)) for z, keys in CHAPTER4_POOLS.items()]
POOLS[:] = [row.split() for _, row in HABITATS]
CHAPTER4_LEVELS = {k: v[2] for k, v in CHAPTER4_SPECIES.items()}
CHAPTER4_AGGRESSIVE = {k for k, v in CHAPTER4_SPECIES.items()
                       if v[4] == 'aggressive'} | {'weezing', 'granbull'}
CHAPTER4_EVOLUTION = {k: v for k, v in FAMILY_REQUIREMENTS.items() if k in CHAPTER4_SPECIES}
CHAPTER4_TEMPER = {k: v[4] for k, v in CHAPTER4_SPECIES.items()}
CHAPTER4_TEMPER[CHAPTER4_LEGEND] = 'curious'
SKITTISH.update(k for k, t in CHAPTER4_TEMPER.items() if t == 'shy')
CURIOUS.update(k for k, t in CHAPTER4_TEMPER.items() if t == 'curious')
SPECIES_LEVELS.update(CHAPTER4_LEVELS)
ROAMING_AGGRESSIVE |= CHAPTER4_AGGRESSIVE


# Chapter five: half original species, half existing electric, flying and mountain species not
# seen earlier.
# key: (name, rarity, level band, habitat, temperament, original). Thundrel is a legend that only
# appears on top of the gorge in a thunderstorm and is not in POOLS.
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
# Elekid belongs to the electabuzz family, and species() collects forms by family, so add the
# family name here.
CHAPTER5_FAMILIES = {'electabuzz'}
CHAPTER5_ORIGINAL = {k for k, v in CHAPTER5_SPECIES.items() if v[5]} | {CHAPTER5_LEGEND}
# Seven guaranteed places per zone; the index is the rank and the last one is the rare local
# species. Zones are matched by id.
CHAPTER5_POOLS = {
    'thunder_gorge': ['voltfinch', 'sandshrew', 'stormwolf', 'elekid', 'gligar', 'nimbray',
                      'aerodactyl'],
    'cliff_wind': ['doduo', 'voltfinch', 'gligar', 'stormwolf', 'sandshrew', 'nimbray',
                   'aerodactyl'],
    'lab_yard': ['labmouse', 'voltorb', 'cablesnake', 'elekid', 'voltfinch', 'nimbray',
                 'glitchling'],
}
CHAPTER5_ZONE_NAMES = {'thunder_gorge': '雷鸣峡谷', 'cliff_wind': '断崖风道', 'lab_yard': '废弃研究所外院'}
HABITATS += [(CHAPTER5_ZONE_NAMES[z], ' '.join(keys)) for z, keys in CHAPTER5_POOLS.items()]
POOLS[:] = [row.split() for _, row in HABITATS]
CHAPTER5_LEVELS = {k: v[2] for k, v in CHAPTER5_SPECIES.items()}
# Aggressive species of chapter five keep 3 cells away from roads.
CHAPTER5_AGGRESSIVE = {k for k, v in CHAPTER5_SPECIES.items()
                       if v[4] == 'aggressive'} | {'stormfang'}
# Evolution levels by species key (evolution.families in progression.json; Elekid has its own
# key).
CHAPTER5_EVOLUTION = {k: v for k, v in FAMILY_REQUIREMENTS.items() if k in CHAPTER5_SPECIES}
CHAPTER5_TEMPER = {k: v[4] for k, v in CHAPTER5_SPECIES.items()}
CHAPTER5_TEMPER[CHAPTER5_LEGEND] = 'shy'
SKITTISH.update(k for k, t in CHAPTER5_TEMPER.items() if t == 'shy')
CURIOUS.update(k for k, t in CHAPTER5_TEMPER.items() if t == 'curious')
SPECIES_LEVELS.update(CHAPTER5_LEVELS)
ROAMING_AGGRESSIVE |= CHAPTER5_AGGRESSIVE


# Fish of the lake (swimmers.py): not in the main game's adventure roster, only seen and caught in
# the lake.
LAKE_SPECIES = {'goldeen', 'poliwag', 'horsea', 'staryu'}
# Species only met while riding at sea (seas.LIFE).
LAKE_SPECIES |= {'tentacool', 'chinchou', 'corsola', 'qwilfish', 'mantine'}
EXTRA = LAKE_SPECIES | {'magikarp', 'raikou', 'entei', 'suicune', 'ho-oh', 'mew', 'celebi',
                        'scyther', 'farfetchd'}


def on_land(z):
    """(species, weights) of the zone's list that walk, in its order. Those that only swim are met in the water
    (activities/sea_life.py) or on the hook."""
    rows = [(k, w) for k, w in zip(POOLS[z], WEIGHTS) if k not in SWIMMERS]
    return [k for k, _ in rows], [w for _, w in rows]


def on_land(z):
    """(species, weights) of the zone's list that walk, in its order. Those that only swim are met in the water
    (activities/sea_life.py) or on the hook."""
    rows = [(k, w) for k, w in zip(POOLS[z], WEIGHTS) if k not in SWIMMERS]
    return [k for k, _ in rows], [w for _, w in rows]


def walker_like(z, rank):
    """The species of the zone that walks and is about as rare: (species, its rank)."""
    return min(((k, POOLS[z].index(k)) for k in on_land(z)[0]), key=lambda row: (abs(row[1]-rank), row[1]))


def species():
    wanted = EXTRA.union(*POOLS, CHAPTER1_SPECIES, CHAPTER2_SPECIES, CHAPTER3_SPECIES,
                         [CHAPTER3_LEGEND], CHAPTER4_SPECIES, [CHAPTER4_LEGEND], CHAPTER5_SPECIES,
                         [CHAPTER5_LEGEND], (p['id'] for p in PARTNERS))
    # Species of chapters one to five are not in the main game's adventure roster and only appear
    # in free exploration.
    active = (set(read('data/adventure_roster.json')) | set(CHAPTER1_SPECIES)
              | set(CHAPTER2_SPECIES) | set(CHAPTER3_SPECIES) | {CHAPTER3_LEGEND}
              | set(CHAPTER4_SPECIES) | {CHAPTER4_LEGEND} | set(CHAPTER5_SPECIES)
              | {CHAPTER5_LEGEND} | CHAPTER5_FAMILIES | LAKE_SPECIES)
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
    roots['scyther'] = 'scizor'
    groups['scizor'].append(dict(id='scyther', stage=1, name_zh='飞天螳螂'))
    first['scizor'] = 'scyther'
    if wanted - roots.keys():
        raise ValueError(f'Inactive species: {wanted - roots.keys()}')
    lines, stages = {}, {}
    for key, family in roots.items():
        # Baby forms are prepended in the battle catalog. A terminal route
        # like Espeon already begins at stage two when found in the wild.
        forms = sorted(groups[family], key=lambda f: (f['id'] != first.get(family), f['stage']))
        assert forms[0]['id'] == key
        stages[key] = forms[0]['stage']
        lines[key] = [f['id'] for f in forms]
        names.update({f['id']: f['name_zh'] for f in forms})
    return roots, lines, stages, names


FAMILY, LINES, START_STAGE, FORMS = species()
# Values of FORMS are names for people and can be overridden by display_names.json; the keys never
# change.
from creatures import display_names
display_names.apply(FORMS)


def display_name(key):
    return display_names.display_name(FORMS, key)


_EXPORT = read('adventure/data/field_catalog.json')
CATALOG = {k: v[:7] for k, v in _EXPORT.items() if k in FORMS}
FORM_STATS = {k: v[7] if len(v) > 7 else v[3:6] for k, v in _EXPORT.items() if k in FORMS}
ROOT = {form: k for k, line in LINES.items() for form in line}

# Presentation rarity follows the existing encounter ranks; legendary and
# mythical species have their own category regardless of acquisition method.
LEGENDARY_FORMS = {'raikou', 'entei', 'suicune', 'ho-oh', CHAPTER3_LEGEND, CHAPTER4_LEGEND,
                   CHAPTER5_LEGEND}
MYTHICAL_FORMS = {'mew', 'celebi'}


def partner_rarity(form, rank=None):
    if form in MYTHICAL_FORMS:
        return 'mythical'
    if form in LEGENDARY_FORMS:
        return 'legendary'
    if rank is None:
        root = ROOT.get(form, form)
        rank = min((pool.index(root) for pool in POOLS if root in pool), default=0)
    return 'very-rare' if rank >= 5 else 'rare' if rank >= 3 else 'normal'


def unit(mon, health=1):
    key = mon['key']
    # mult: attribute factor from the level (growth.stat_multiplier), used as it is by referee.gd.
    form = mon.get('form', key)
    # Final forms with their own battle setup use it, while the book still records Eevee as the
    # species.
    battle_key = (form if key == 'eevee' and form in ('jolteon', 'flareon', 'espeon', 'umbreon')
                  else key)
    return dict(family=FAMILY[battle_key],
                stage=START_STAGE[battle_key]+LINES[battle_key].index(form), level=mon['level'],
                health=health, mult=stat_multiplier(mon['level']))


def ability(form):
    types = CATALOG[form]
    for t in (types[0], types[6]):
        if t in ('water', 'ice'):
            return '渡水'
        if t in ('rock', 'ground', 'fighting', 'steel'):
            return '碎岩'
        if t in ('electric', 'fire', 'ghost', 'psychic'):
            return '照明'
    return '寻物'
