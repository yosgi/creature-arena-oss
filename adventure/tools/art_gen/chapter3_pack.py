"""Builds the battle data of chapter three's original creatures (data/chapter3/creatures.json) and
their texts (data/i18n/chapter3.json).

Works like chapter1_pack.py: every move has a new id (ch3_*) and copies numbers and mechanics from
an existing one (TEMPLATE), so the battle core needs nothing new. Run again after editing:

    python3 adventure/tools/art_gen/chapter3_pack.py
"""
import copy
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / 'data/chapter3/creatures.json'
I18N = ROOT / 'data/i18n/chapter3.json'
IDENTITY = ROOT / 'data/identity'
# Templates only come from moves of the series, never from another original pack, which would
# chain templates.
ORIGINAL_PACKS = ('/chapter1/', '/chapter3/')

# New moves: id -> (template, type, power factor, Chinese name, English name, Chinese description)
MOVES = {
    # moss turtle and evolution
    'ch3_shell_bash': ('johto_piloswine_bulldoze', 'ground', 0.95, '背壳撞', 'Shell Bash',
                       '用长满苔藓的背壳撞向对手。'),
    'ch3_moss_spore': ('johto_hoppip_cotton_spore', 'grass', 1.0, '苔孢', 'Moss Spore',
                       '抖落苔藓孢子，让对手变慢。'),
    'ch3_mound_slam': ('johto_sudowoodo_wood_hammer', 'grass', 1.0, '丘背重压', 'Mound Slam',
                       '把小丘般的背壳整个压下去。'),
    'ch3_hillock_quake': ('johto_donphan_earthquake', 'ground', 0.8, '山丘震', 'Hillock Quake',
                          '背上的小丘一沉，震动四周的地面。'),
    'ch3_moss_mantle': ('johto_ledyba_reflect', 'grass', 1.0, '苔衣', 'Moss Mantle',
                        '苔藓覆盖附近队友，短暂提高防御。'),
    # shovel mole and evolution
    'ch3_shovel_claw': ('hoenn_crust_claw', 'ground', 0.85, '铲爪', 'Shovel Claw', '用铲子般的前爪挖向对手。'),
    'ch3_sand_toss': ('hoenn_silt_pellet', 'ground', 1.0, '扬沙', 'Sand Toss', '扬起一把沙子，打中的对手会变慢。'),
    'ch3_burrow_strike': ('johto_dunsparce_drill_run', 'ground', 1.0, '掘地突袭', 'Burrow Strike',
                          '钻进沙里，从对手脚下冲出来。'),
    'ch3_tunnel_collapse': ('johto_gligar_sand_tomb', 'ground', 1.0, '地道塌方', 'Tunnel Collapse',
                            '挖空落点下方，让沙土塌下来困住对手。'),
    'ch3_loosen_ground': ('johto_gligar_screech', 'ground', 1.0, '刨松地面', 'Loosen Ground',
                          '刨松对手脚下的地面，让它防御下降。'),
    # terracotta soldier and general
    'ch3_clay_fist': ('hoenn_plate_backhand', 'rock', 0.95, '陶拳', 'Clay Fist', '挥出沉重的陶土拳头。'),
    'ch3_clay_armor': ('johto_pineco_iron_defense', 'rock', 1.0, '陶甲', 'Clay Armor',
                       '绷紧身上的陶甲，短暂提高防御。'),
    'ch3_bronze_halberd': ('hoenn_iron_double', 'steel', 1.05, '青铜戟', 'Bronze Halberd',
                           '挥动青铜长戟横扫面前的对手。'),
    'ch3_phalanx_stomp': ('johto_steelix_heavy_slam', 'steel', 1.0, '列阵踏', 'Phalanx Stomp',
                          '陶俑列阵向前重踏，震动一条直线上的对手。'),
    'ch3_shield_wall': ('johto_steelix_block', 'rock', 1.0, '盾墙', 'Shield Wall', '举起陶盾护住在场队友。'),
    # stele snake and king
    'ch3_glyph_beam': ('johto_misdreavus_psybeam', 'psychic', 1.0, '碑文光', 'Glyph Beam',
                       '鳞上的碑文亮起，射出一道光。'),
    'ch3_sand_script': ('johto_stantler_imprison', 'psychic', 1.0, '沙书咒', 'Sand Script',
                        '用沙写下咒文，打乱对手出招的节奏。'),
    'ch3_stele_ray': ('johto_xatu_psyshock', 'rock', 1.0, '碑光', 'Stele Ray', '整块石碑般的身体放出强光。'),
    'ch3_glyph_storm': ('johto_espeon_psychic', 'psychic', 1.0, '碑文风暴', 'Glyph Storm',
                        '碑文化作沙暴，在落点卷起一圈。'),
    'ch3_stone_gaze': ('johto_umbreon_mean_look', 'rock', 1.0, '石瞳', 'Stone Gaze', '石碑般的目光锁住对手。'),
    # wooden puppet and guardian
    'ch3_vine_strings': ('hoenn_loose_thread', 'grass', 1.0, '藤丝', 'Vine Strings', '甩出几根藤丝抽向对手。'),
    'ch3_bark_curse': ('johto_spinarak_string_shot', 'ghost', 1.0, '树皮咒', 'Bark Curse',
                       '被诅咒的树皮缠住对手，让它变慢。'),
    'ch3_puppet_lash': ('johto_misdreavus_hex', 'ghost', 1.0, '傀儡鞭', 'Puppet Lash',
                        '牵动藤丝，把对手当傀儡一样甩打。'),
    'ch3_mimic_grove': ('johto_murkrow_night_shade', 'ghost', 0.9, '拟态林', 'Mimic Grove',
                        '幻化出几个假木偶，扰乱落点附近的对手。'),
    'ch3_tangle_roots': ('johto_spinarak_sticky_web', 'grass', 1.0, '盘根', 'Tangle Roots',
                         '地下盘根缠住附近的对手。'),
    # heartwood sprout
    'ch3_sap_pellet': ('johto_sunkern_absorb', 'grass', 0.95, '树汁弹', 'Sap Pellet', '弹出一滴凝固的树汁。'),
    'ch3_heartwood_pulse': ('johto_cleffa_heal_pulse', 'grass', 1.0, '心木脉动', 'Heartwood Pulse',
                            '心木的脉动为队友恢复体力。'),
    'ch3_sprout_bloom': ('johto_meganium_synthesis', 'grass', 1.0, '新芽绽放', 'Sprout Bloom',
                         '头顶的新芽绽开，让附近队友恢复体力。'),
    'ch3_ironbark_ward': ('hoenn_wish_pocket', 'steel', 1.0, '铁木护', 'Ironbark Ward',
                          '铁质树皮护住附近队友，提高防御。'),
    # Elderheart
    'ch3_elderwood_ram': ('hoenn_rampart_ram', 'grass', 1.0, '古木冲撞', 'Elderwood Ram', '千年的树干向前冲撞。'),
    'ch3_heartwood_lance': ('johto_bellossom_giga_drain', 'steel', 0.8, '心木枝矛', 'Heartwood Lance',
                            '铁质的枝条像长矛一样刺出。'),
    'ch3_millennium_grove': ('hoenn_fault_march', 'grass', 0.9, '千年林海', 'Millennium Grove',
                             '树根在落点破土而出，长成一片古林。'),
    'ch3_heartwood_aegis': ('hoenn_jirachi_cover', 'steel', 1.0, '心木庇护', 'Heartwood Aegis',
                            '千年心木护住在场队友。'),
}

# Species: a list of forms in order of evolution. Original dex numbers of chapter three start at
# 9301. / stats: max_hp, attack, defense, speed, tuned after existing species in the same role
# (Aron, Natu, Misdreavus, Chikorita, Lugia); stage2 factors follow chapter one and second stages
# of Johto and Hoenn (1.2 to 1.36).
SPECIES = [
    dict(family='mossback', type='grass', second='ground', hp=212, atk=12, df=14, spd=50,
         role='tank', unite='defender',
         stance='bulwark', range=70, radius=16, scale=0.8, color='6f8f4a', partner='stone_guard',
         moves=['ch3_shell_bash', 'ch3_moss_spore'], sig='ch3_hillock_quake',
         skill='ch3_moss_mantle',
         forms=[('mossback', '苔背龟', 'Mossback'), ('mossmound', '苔丘龟', 'Mossmound')],
         stage2=dict(second='ground', hp=1.34, atk=1.2, df=1.32, spd=0.95, scale=1.08,
                     moves=['ch3_mound_slam', 'ch3_moss_spore'])),
    dict(family='dunemole', type='ground', second='', hp=190, atk=14, df=11, spd=72, role='melee',
         unite='all_rounder',
         stance='bruiser', range=50, radius=15, scale=0.76, color='c9a46a', partner='sand_snare',
         moves=['ch3_shovel_claw', 'ch3_sand_toss'], sig='ch3_tunnel_collapse',
         skill='ch3_loosen_ground',
         forms=[('dunemole', '沙铲鼹', 'Dunemole'), ('dunedelver', '掘砂鼹', 'Dunedelver')],
         stage2=dict(second='rock', hp=1.34, atk=1.3, df=1.26, spd=1.04, scale=1.02,
                     moves=['ch3_shovel_claw', 'ch3_burrow_strike'])),
    dict(family='terracot', type='rock', second='steel', hp=220, atk=12, df=15, spd=46, role='tank',
         unite='defender',
         stance='bulwark', range=60, radius=16, scale=0.82, color='b0663e', partner='stone_guard',
         moves=['ch3_clay_fist', 'ch3_clay_armor'], sig='ch3_phalanx_stomp',
         skill='ch3_shield_wall',
         forms=[('terracot', '陶俑兵', 'Terracot'), ('terrarch', '陶俑将', 'Terrarch')],
         stage2=dict(second='steel', hp=1.32, atk=1.26, df=1.34, spd=0.96, scale=1.1,
                     moves=['ch3_bronze_halberd', 'ch3_clay_armor'])),
    dict(family='glyphsnake', type='psychic', second='rock', hp=182, atk=14, df=10, spd=78,
         role='ranged', unite='attacker',
         stance='controller', range=140, radius=14, scale=0.8, color='c8b27a', partner='mind_bind',
         moves=['ch3_glyph_beam', 'ch3_sand_script'], sig='ch3_glyph_storm', skill='ch3_stone_gaze',
         forms=[('glyphsnake', '碑文蛇', 'Glyphsnake'), ('stelewyrm', '碑王蛇', 'Stelewyrm')],
         stage2=dict(second='rock', hp=1.3, atk=1.3, df=1.2, spd=1.08, scale=1.06,
                     # The final form is a boss, so both moves deal damage: with only control
                     # moves the opponent hardly loses health in a duel (see balance_report.py).
                     moves=['ch3_stele_ray', 'ch3_glyph_beam'])),
    dict(family='barkling', type='grass', second='ghost', hp=186, atk=12, df=11, spd=70,
         role='support', unite='supporter',
         stance='controller', range=130, radius=14, scale=0.76, color='7a5b3a',
         partner='decoy_guard',
         moves=['ch3_vine_strings', 'ch3_bark_curse'], sig='ch3_mimic_grove',
         skill='ch3_tangle_roots',
         forms=[('barkling', '古木偶', 'Barkling'), ('groveward', '林守偶', 'Groveward')],
         stage2=dict(second='ghost', hp=1.3, atk=1.24, df=1.24, spd=1.06, scale=1.02,
                     moves=['ch3_puppet_lash', 'ch3_vine_strings'])),
    dict(family='heartsprout', type='grass', second='steel', hp=190, atk=12, df=12, spd=74,
         role='support', unite='supporter',
         stance='healer', range=140, radius=13, scale=0.7, color='9fd27a', partner='vital_pulse',
         moves=['ch3_sap_pellet', 'ch3_heartwood_pulse'], sig='ch3_sprout_bloom',
         skill='ch3_ironbark_ward',
         forms=[('heartsprout', '心木幼株', 'Heartsprout')]),
    # Legend: tougher than Lugia and Ho-Oh, with attack and speed well below the strongest ones
    # such as Groudon and Rayquaza (hp 257, atk 18).
    dict(family='elderheart', type='grass', second='steel', hp=240, atk=15, df=14, spd=78,
         role='tank', unite='all_rounder',
         stance='bruiser', range=70, radius=18, scale=1.2, color='5a7a3a', partner='verdant_mend',
         moves=['ch3_elderwood_ram', 'ch3_heartwood_lance'], sig='ch3_millennium_grove',
         skill='ch3_heartwood_aegis',
         forms=[('elderheart', '千年心木', 'Elderheart')]),
]


# The main game needs every line to be obtainable, as a first partner or from an egg. Legends go
# into the legendary pool, like Celebi and those of Hoenn.
EGG_TIERS = {
    'common': ['mossback', 'dunemole'],
    'uncommon': ['barkling', 'terracot'],
    'rare': ['glyphsnake', 'heartsprout'],
    'legendary': ['elderheart'],
}


def original(path):
    return any(tag in path for tag in ORIGINAL_PACKS)


def template_profiles():
    """Mechanics of the template's ultimate (ultimate_profiles), reused by the new one."""
    out = {}
    for path in json.loads((ROOT / 'data/roster_expansions.json').read_text())['packs']:
        if not original(path):
            out.update(
                json.loads((ROOT / path.removeprefix('res://')).read_text()).get(
                    'ultimate_profiles', {}))
    out.update(json.loads((ROOT / 'data/ultimate_profiles.json').read_text()).get('moves', {}))
    return out


def templates():
    out = {}
    for path in json.loads((ROOT / 'data/roster_expansions.json').read_text())['packs']:
        if original(path):
            continue
        out.update(json.loads((ROOT / path.removeprefix('res://')).read_text()).get('moves', {}))
    return out


def build_moves():
    source = templates()
    moves = {}
    for mid, (tpl, mtype, mult, zh, en, desc) in MOVES.items():
        m = copy.deepcopy(source[tpl])
        m.pop('canon', None)
        m['display_name'] = en.upper()
        m['type'] = mtype
        if m.get('power'):
            m['power'] = round(float(m['power']) * mult, 2)
        m['template'] = tpl
        moves[mid] = m
    return moves


def stage_entry(sp, n, form):
    s2 = sp.get('stage2', {}) if n == 2 else {}
    entry = dict(stage=n, form_id=form, name_key='pokemon.%s.stage%d' % (sp['family'], n),
                 sprite_dir='res://assets/pokemon/' + form, hp_mult=s2.get('hp', 1.0),
                 attack_mult=s2.get('atk', 1.0), defense_mult=s2.get('df', 1.0),
                 speed_mult=s2.get('spd', 1.0), visual_scale=s2.get('scale', sp['scale']),
                 role=sp['role'], preferred_range=sp['range'], move_overrides={})
    if n == 2:
        entry['radius_mult'] = 1.2
        moves = s2['moves']
        entry['move_overrides'] = {a: b for a, b in zip(sp['moves'], moves) if a != b}
    return entry


def build():
    moves = build_moves()
    forms, creatures, loadouts, partner_forms = [], {}, {}, {}
    dex = 9301
    for sp in SPECIES:
        n = len(sp['forms'])
        for stage, (form, zh, en) in enumerate(sp['forms'], 1):
            second = (sp.get('stage2', {}).get('second', sp['second']) if stage == 2
                      else sp['second'])
            forms.append(dict(dex=dex, id=form, name_en=en, name_zh=zh, type=sp['type'],
                              secondary_type=second, family_id=sp['family'], stage=stage,
                              max_stage=n, sprite_dir='res://assets/pokemon/' + form,
                              original=True))
            dex += 1
            form_moves = sp['moves'] if stage == 1 else sp['stage2']['moves']
            loadouts[form] = dict(moves=form_moves, signature=sp['sig'], partner_skill=sp['skill'],
                                  source=dict(note='原创物种：招式复制自现有招式（见 moves.*.template），只改名字与属性。'))
            partner_forms[form] = sp['partner']
        creatures[sp['family']] = dict(
            display_name=sp['forms'][0][2].upper(), type=sp['type'], secondary_type=sp['second'],
            max_hp=sp['hp'], attack=sp['atk'], defense=sp['df'], speed=sp['spd'],
            radius=sp['radius'],
            visual_scale=sp['scale'], preferred_range=sp['range'], moves=sp['moves'],
            sprite_dir='res://assets/pokemon/' + sp['family'], placeholder_color=sp['color'],
            signature=sp['sig'], role=sp['role'], unite_role=sp['unite'], partner_skill=sp['skill'],
            evolution=dict(max_stage=n,
                           stages=[stage_entry(sp, i, f[0]) for i, f in enumerate(sp['forms'], 1)]))
    profiles = template_profiles()
    ultimate = {sp['sig']: profiles[MOVES[sp['sig']][0]] for sp in SPECIES}
    pack = dict(content_version='2026-12-17-chapter3-creatures', default_unlocks=[], forms=forms,
                creatures=creatures, moves=moves, loadouts=loadouts, partner_forms=partner_forms,
                egg_tiers=EGG_TIERS, pve_pools=EGG_TIERS, ultimate_profiles=ultimate,
                sources=dict(species='docs/content_expansion_plan.md §3 M3',
                             sprites='adventure/tools/art_gen/chapter3.py'))
    return pack


def i18n():
    en, zh = {}, {}
    for sp in SPECIES:
        for stage, (form, name_zh, name_en) in enumerate(sp['forms'], 1):
            en['pokemon.%s.stage%d' % (sp['family'], stage)] = name_en
            zh['pokemon.%s.stage%d' % (sp['family'], stage)] = name_zh
    for mid, (_, _, _, name_zh, name_en, desc) in MOVES.items():
        en['move.' + mid] = name_en
        zh['move.' + mid] = name_zh
        en['move.%s.desc' % mid] = name_en + '.'
        zh['move.%s.desc' % mid] = desc
    return {'en': en, 'zh_CN': zh}


def identity(sp):
    forms = {}
    for stage, (form, _, _) in enumerate(sp['forms'], 1):
        forms[form] = dict(stage=stage, role_source='project', stance=sp['stance'])
    return dict(family_id=sp['family'], role=sp['unite'], batch='chapter3', forms=forms)


def main():
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(build(), ensure_ascii=False, indent=2) + '\n')
    I18N.write_text(json.dumps(i18n(), ensure_ascii=False, indent=2) + '\n')
    for sp in SPECIES:
        (IDENTITY / (sp['family']
                     + '.json')).write_text(json.dumps(identity(sp), ensure_ascii=False, indent=2)
                                            + '\n')
    print('wrote', OUT.relative_to(ROOT), I18N.relative_to(ROOT))


if __name__ == '__main__':
    main()
