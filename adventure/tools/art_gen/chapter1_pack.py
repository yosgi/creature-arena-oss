"""Builds the battle data of chapter one's original creatures (data/chapter1/creatures.json) and
their texts (data/i18n/chapter1.json).

Every move has a new id (ch1_*) and copies numbers and mechanics from an existing one (TEMPLATE);
only name, type and a few factors change, so the battle core needs nothing new. Run again after
editing:

    python3 adventure/tools/art_gen/chapter1_pack.py
"""
import copy
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / 'data/chapter1/creatures.json'
I18N = ROOT / 'data/i18n/chapter1.json'
IDENTITY = ROOT / 'data/identity'

# New moves: id -> (template, type, power factor, Chinese name, English name, Chinese description)
MOVES = {
    'ch1_samara_spin': ('johto_sentret_quick_attack', 'grass', 1.0, '翅果旋击', 'Samara Spin',
                        '尾巴的翅果打着旋扫向对手。'),
    'ch1_seed_flick': ('johto_chikorita_razor_leaf', 'grass', 0.95, '弹籽', 'Seed Flick',
                       '把种子弹向远处的对手。'),
    'ch1_maple_whirl': ('johto_furret_hyper_voice', 'grass', 1.0, '枫旋风', 'Maple Whirl',
                        '原地打转卷起一圈枫翅果。'),
    'ch1_samara_relay': ('johto_sentret_baton_pass', 'grass', 1.0, '翅果接力', 'Samara Relay',
                         '短暂提高在场队友的速度。'),
    'ch1_cone_roll': ('johto_marill_rollout', 'steel', 1.15, '松果滚', 'Cone Roll', '团成松果向前滚撞。'),
    'ch1_scale_brace': ('johto_pineco_iron_defense', 'steel', 1.0, '鳞甲收紧', 'Scale Brace',
                        '收紧松塔鳞片，短暂提高防御。'),
    'ch1_scale_burst': ('johto_sudowoodo_counter', 'grass', 1.0, '松鳞迸射', 'Scale Burst', '鳞片向四周迸射。'),
    'ch1_needle_shield': ('johto_ledyba_reflect', 'steel', 1.0, '松针护盾', 'Needle Shield',
                          '短暂提高附近队友的防御。'),
    'ch1_drum_peck': ('johto_natu_peck', 'flying', 1.0, '连啄', 'Drum Peck', '像敲树干一样快速连啄。'),
    'ch1_bark_chips': ('johto_cyndaquil_swift', 'normal', 1.15, '树皮屑', 'Bark Chips', '啄下的树皮屑飞向对手。'),
    'ch1_drumroll': ('johto_noctowl_hurricane', 'flying', 1.0, '啄木鼓点', 'Drumroll',
                     '一连串鼓点般的敲击震荡四周。'),
    'ch1_morning_call': ('johto_natu_tailwind', 'flying', 1.0, '晨鸣', 'Morning Call',
                         '清脆的敲击声提高附近队友的速度。'),
    'ch1_pit_spit': ('johto_wooper_mud_bomb', 'bug', 1.1, '吐果核', 'Pit Spit', '把嚼剩的果核吐向对手。'),
    'ch1_sweet_juice': ('hoenn_spore_patch', 'bug', 1.2, '甜汁', 'Sweet Juice',
                        '甩出一团黏糊糊的果汁，打中的对手会变慢。'),
    'ch1_apple_drop': ('johto_togetic_ancient_power', 'bug', 1.0, '苹果落', 'Apple Drop',
                       '在落点砸下一颗大苹果。'),
    'ch1_orchard_scent': ('johto_chinchou_aqua_ring', 'grass', 1.0, '果香', 'Orchard Scent',
                          '果香让附近队友慢慢恢复。'),
    'ch1_hat_snatch': ('johto_murkrow_sucker_punch', 'dark', 0.7, '抢帽', 'Hat Snatch',
                       '掠过对手头顶，顺手抢走点什么。'),
    'ch1_straw_flurry': ('johto_murkrow_air_cutter', 'flying', 0.65, '草屑乱舞', 'Straw Flurry',
                         '抖动披肩撒出一片稻草屑。'),
    'ch1_scarecrow_trick': ('johto_murkrow_night_shade', 'dark', 0.75, '稻草人把戏', 'Scarecrow Trick',
                            '假扮稻草人吓唬落点附近的对手。'),
    'ch1_cap_swipe': ('johto_murkrow_quash', 'dark', 1.0, '摘帽', 'Cap Swipe', '摘走对手的帽子，打乱它的节奏。'),
    'ch1_twig_toss': ('johto_hoppip_fairy_wind', 'normal', 0.9, '抛枝', 'Twig Toss', '从巢里抽出一根树枝扔过去。'),
    'ch1_cozy_down': ('johto_togepi_safeguard', 'normal', 1.0, '暖绒', 'Cozy Down',
                      '用绒毛护住附近队友，挡住要害。'),
    'ch1_homing_nest': ('johto_meganium_synthesis', 'normal', 1.0, '归巢', 'Homing Nest',
                        '张开翅膀护住队友，让大家恢复体力。'),
    'ch1_nest_guard': ('johto_marill_aqua_ring', 'normal', 1.0, '护巢', 'Nest Guard', '让在场队友慢慢恢复。'),
    'ch1_cap_bubble': ('johto_chinchou_water_gun', 'water', 1.0, '伞下水泡', 'Cap Bubble', '从伞下吐出水泡。'),
    'ch1_drowsy_spore': ('johto_slugma_yawn', 'grass', 1.0, '催眠孢子', 'Drowsy Spore',
                         '抖落孢子，让对手犯困睡着。'),
    'ch1_cap_shower': ('johto_azumarill_whirlpool', 'water', 1.0, '伞下骤雨', 'Cap Shower',
                       '蘑菇伞一抖，落点下起一阵急雨。'),
    'ch1_dewdrop': ('johto_marill_aqua_ring', 'water', 1.0, '雨露', 'Dewdrop', '伞上的雨露让在场队友慢慢恢复。'),
    'ch1_broad_swipe': ('johto_teddiursa_crunch', 'ground', 0.85, '宽爪扫', 'Broad Swipe',
                        '宽大的前爪横扫过去。'),
    'ch1_dirt_kick': ('johto_phanpy_mud_slap', 'ground', 1.0, '刨土', 'Dirt Kick', '刨起一把土甩向对手。'),
    'ch1_rubble_toss': ('johto_larvitar_rock_throw', 'rock', 1.1, '碎岩投', 'Rubble Toss',
                        '掀起树洞口的碎岩砸过去。'),
    'ch1_burrow_quake': ('johto_donphan_earthquake', 'ground', 0.75, '树洞震', 'Burrow Quake',
                         '猛拍地面，震动四周。'),
    'ch1_low_growl': ('johto_larvitar_screech', 'normal', 1.0, '低吼', 'Low Growl', '守洞的低吼让对手防御下降。'),
    'ch1_leaf_feint': ('johto_heracross_feint', 'normal', 1.25, '落叶佯攻', 'Leaf Feint',
                       '藏在落叶里，冷不防扑上去。'),
    'ch1_leaf_veil': ('johto_sneasel_snatch', 'normal', 1.0, '叶隐', 'Leaf Veil', '把自己藏进落叶，短暂加快脚步。'),
    'ch1_leafwhirl_dash': ('johto_yanma_u_turn', 'normal', 1.0, '叶旋突进', 'Leafwhirl Dash',
                           '卷着落叶直线冲过去。'),
    'ch1_forest_path': ('johto_girafarig_baton_pass', 'normal', 1.0, '林间小径', 'Forest Path',
                        '带着在场队友抄近路，短暂加快行动。'),
    'ch1_thorn_ram': ('johto_dunsparce_headbutt', 'bug', 0.8, '荆角冲', 'Thorn Ram', '用荆棘角顶撞对手。'),
    'ch1_bramble_volley': ('johto_pineco_pin_missile', 'grass', 1.0, '荆刺连射', 'Bramble Volley',
                           '连续射出背甲上的荆刺。'),
    'ch1_thicket_snare': ('johto_ariados_infestation', 'grass', 1.0, '荆棘丛', 'Thicket Snare',
                          '四周长出荆棘，缠住靠近的对手。'),
    'ch1_territory_call': ('johto_houndour_howl', 'bug', 1.0, '领地号令', 'Territory Call',
                           '宣示领地，提高附近队友的攻击。'),
    'ch1_mist_scales': ('johto_ledyba_silver_wind', 'bug', 0.75, '雾鳞粉', 'Mist Scales',
                        '扇出带着雾气的鳞粉。'),
    'ch1_dream_dust': ('johto_hoothoot_hypnosis', 'psychic', 1.0, '梦尘', 'Dream Dust',
                       '洒下梦尘，让对手短暂睡着。'),
    'ch1_moonveil': ('johto_xatu_future_sight', 'psychic', 1.0, '月雾幕', 'Moonveil',
                     '月光透过雾气落在预警的位置。'),
    'ch1_mist_ward': ('johto_unown_hidden_power_ward', 'psychic', 1.0, '雾障', 'Mist Ward',
                      '雾气护住在场队友的要害。'),
    'ch1_ember_hoof': ('johto_stantler_take_down', 'fire', 0.75, '余烬蹄', 'Ember Hoof', '踏着火星冲向对手。'),
    'ch1_maple_flare': ('johto_cyndaquil_ember', 'fire', 1.0, '枫火', 'Maple Flare', '角尖弹出一片燃烧的枫叶。'),
    'ch1_scarlet_leaves': ('johto_celebi_magical_leaf', 'grass', 1.0, '赤叶', 'Scarlet Leaves',
                           '一串赤红的枫叶追着对手飞去。'),
    'ch1_autumn_blaze': ('johto_typhlosion_eruption', 'fire', 1.0, '红叶燎原', 'Autumn Blaze',
                         '落点的落叶一齐燃起红焰。'),
    'ch1_crimson_glow': ('johto_tyrogue_focus_energy', 'fire', 1.0, '枫红', 'Crimson Glow',
                         '角枝的红光让在场队友更容易打中要害。'),
}

# Species: a list of forms in order of evolution. Original dex numbers start at 9001, outside the
# numbers of the series. / stats: max_hp, attack, defense, speed, tuned after existing species of
# a similar level (Sentret, Mareep, Spinarak).
SPECIES = [
    dict(family='mapleling', type='grass', second='', hp=184, atk=13, df=9, spd=84, role='melee',
         unite='speedster',
         stance='flanker', range=44, radius=14, scale=0.74, color='dfa968', partner='swift_assault',
         moves=['ch1_samara_spin', 'ch1_seed_flick'], sig='ch1_maple_whirl',
         skill='ch1_samara_relay',
         forms=[('mapleling', '枫铃鼠', 'Mapleling')]),
    dict(family='pinecurl', type='grass', second='steel', hp=205, atk=13, df=13, spd=56,
         role='tank', unite='defender',
         stance='bulwark', range=82, radius=15, scale=0.78, color='7a5a40', partner='stone_guard',
         moves=['ch1_cone_roll', 'ch1_scale_brace'], sig='ch1_scale_burst',
         skill='ch1_needle_shield',
         forms=[('pinecurl', '松壳刺猬', 'Pinecurl')]),
    dict(family='tapwren', type='normal', second='flying', hp=178, atk=13, df=9, spd=82,
         role='ranged', unite='attacker',
         stance='mobile_poke', range=100, radius=13, scale=0.74, color='9a6a44',
         partner='tailwind_cover',
         moves=['ch1_bark_chips', 'ch1_drum_peck'], sig='ch1_drumroll', skill='ch1_morning_call',
         forms=[('tapwren', '啄木小鹟', 'Tapwren')]),
    dict(family='orchardgrub', type='bug', second='', hp=208, atk=12, df=12, spd=60, role='ranged',
         unite='defender',
         stance='artillery', range=110, radius=15, scale=0.78, color='d8443a',
         partner='verdant_mend',
         moves=['ch1_pit_spit', 'ch1_sweet_juice'], sig='ch1_apple_drop', skill='ch1_orchard_scent',
         forms=[('orchardgrub', '蜜果虫', 'Orchardgrub')]),
    dict(family='strawcaw', type='dark', second='flying', hp=160, atk=12, df=9, spd=80,
         role='ranged', unite='speedster',
         stance='skirmisher', range=103, radius=14, scale=0.8, color='3a3546',
         partner='shadow_hunt',
         moves=['ch1_straw_flurry', 'ch1_hat_snatch'], sig='ch1_scarecrow_trick',
         skill='ch1_cap_swipe',
         forms=[('strawcaw', '稻草鸦', 'Strawcaw')]),
    dict(family='nestkeeper', type='normal', second='flying', hp=196, atk=12, df=11, spd=70,
         role='support', unite='supporter',
         stance='healer', range=135, radius=15, scale=0.8, color='a9c3d6', partner='safe_haven',
         moves=['ch1_twig_toss', 'ch1_cozy_down'], sig='ch1_homing_nest', skill='ch1_nest_guard',
         forms=[('nestkeeper', '孵巢鸟', 'Nestkeeper')]),
    dict(family='capfrog', type='grass', second='water', hp=204, atk=12, df=11, spd=60,
         role='ranged', unite='attacker',
         stance='artillery', range=130, radius=15, scale=0.8, color='5fae8a', partner='sleep_spore',
         moves=['ch1_cap_bubble', 'ch1_drowsy_spore'], sig='ch1_cap_shower', skill='ch1_dewdrop',
         forms=[('capfrog', '蘑伞蛙', 'Capfrog')]),
    dict(family='hollowbadger', type='ground', second='', hp=198, atk=14, df=12, spd=66,
         role='melee', unite='all_rounder',
         stance='bruiser', range=48, radius=16, scale=0.8, color='8d8a86', partner='rock_break',
         moves=['ch1_broad_swipe', 'ch1_dirt_kick'], sig='ch1_burrow_quake', skill='ch1_low_growl',
         forms=[('hollowbadger', '树洞獾', 'Hollowbadger'), ('cragbadger', '岩爪獾', 'Cragbadger')],
         stage2=dict(second='rock', hp=1.36, atk=1.3, df=1.3, spd=1.05, scale=1.04,
                     moves=['ch1_broad_swipe', 'ch1_rubble_toss'])),
    dict(family='russetail', type='normal', second='', hp=196, atk=16, df=10, spd=96, role='melee',
         unite='speedster',
         stance='flanker', range=50, radius=14, scale=0.8, color='c8642e', partner='wind_chase',
         moves=['ch1_leaf_feint', 'ch1_leaf_veil'], sig='ch1_leafwhirl_dash',
         skill='ch1_forest_path',
         forms=[('russetail', '落叶狐', 'Russetail')]),
    dict(family='thornbeetle', type='bug', second='grass', hp=192, atk=15, df=12, spd=70,
         role='melee', unite='all_rounder',
         stance='charger', range=50, radius=15, scale=0.82, color='3f7a3c', partner='root_trap',
         moves=['ch1_thorn_ram', 'ch1_bramble_volley'], sig='ch1_thicket_snare',
         skill='ch1_territory_call',
         forms=[('thornbeetle', '刺棘甲虫', 'Thornbeetle')]),
    dict(family='mistmoth', type='bug', second='psychic', hp=186, atk=14, df=10, spd=80,
         role='ranged', unite='attacker',
         stance='controller', range=140, radius=14, scale=0.82, color='bfe3f2',
         partner='dream_lock',
         moves=['ch1_mist_scales', 'ch1_dream_dust'], sig='ch1_moonveil', skill='ch1_mist_ward',
         forms=[('mistmoth', '雾翅蛾', 'Mistmoth')]),
    dict(family='crimsonhart', type='fire', second='grass', hp=196, atk=14, df=11, spd=84,
         role='ranged', unite='all_rounder',
         stance='mobile_poke', range=104, radius=16, scale=0.86, color='c26a3c',
         partner='flame_rally',
         moves=['ch1_maple_flare', 'ch1_ember_hoof'], sig='ch1_autumn_blaze',
         skill='ch1_crimson_glow',
         forms=[('crimsonhart', '红枫鹿', 'Crimsonhart'), ('emberstag', '炽枫鹿', 'Emberstag')],
         stage2=dict(second='grass', hp=1.33, atk=1.28, df=1.2, spd=1.1, scale=1.08,
                     moves=['ch1_maple_flare', 'ch1_scarlet_leaves'])),
]


# The main game needs every line to be obtainable, as a first partner or from an egg. Ranks go
# into the egg and NPC pools: 0-1 common, 2-3 uncommon, 4-5 rare.
EGG_TIERS = {
    'common': ['mapleling', 'pinecurl', 'tapwren', 'orchardgrub', 'strawcaw'],
    'uncommon': ['nestkeeper', 'capfrog', 'hollowbadger', 'russetail', 'thornbeetle'],
    'rare': ['mistmoth', 'crimsonhart'],
}


def template_profiles():
    """Mechanics of the template's ultimate (ultimate_profiles), reused by the new one."""
    out = {}
    for path in json.loads((ROOT / 'data/roster_expansions.json').read_text())['packs']:
        if '/chapter1/' not in path:
            out.update(
                json.loads((ROOT / path.removeprefix('res://')).read_text()).get(
                    'ultimate_profiles', {}))
    out.update(json.loads((ROOT / 'data/ultimate_profiles.json').read_text()).get('moves', {}))
    return out


def templates():
    out = {}
    for path in json.loads((ROOT / 'data/roster_expansions.json').read_text())['packs']:
        if '/chapter1/' in path:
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
    dex = 9001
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
    pack = dict(content_version='2026-12-17-chapter1-creatures', default_unlocks=[], forms=forms,
                creatures=creatures, moves=moves, loadouts=loadouts, partner_forms=partner_forms,
                egg_tiers=EGG_TIERS, pve_pools=EGG_TIERS, ultimate_profiles=ultimate,
                sources=dict(species='docs/content_expansion_plan.md §3 M1',
                             sprites='adventure/tools/art_gen/creatures.py'))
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
    return dict(family_id=sp['family'], role=sp['unite'], batch='chapter1', forms=forms)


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
