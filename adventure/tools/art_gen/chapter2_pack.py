"""Builds the battle data of chapter two's original creatures (data/chapter2/creatures.json) and
their texts (data/i18n/chapter2.json).

Works like chapter1_pack.py: every move has a new id (ch2_*) and copies numbers and mechanics from
an existing one (TEMPLATE), so the battle core needs nothing new. Run again after editing:

    python3 adventure/tools/art_gen/chapter2_pack.py
"""
import copy
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / 'data/chapter2/creatures.json'
I18N = ROOT / 'data/i18n/chapter2.json'
IDENTITY = ROOT / 'data/identity'

# New moves: id -> (template, type, power factor, Chinese name, English name, Chinese description)
MOVES = {
    # platform cat
    'ch2_whisker_swipe': ('johto_sentret_quick_attack', 'normal', 1.0, '胡须轻扫', 'Whisker Swipe',
                          '一溜小跑过去，用胡须和爪子轻轻一扫。'),
    'ch2_platform_dash': ('johto_aipom_u_turn', 'normal', 1.0, '月台小跑', 'Platform Dash',
                          '沿着月台边缘跑一圈，蹭一下就溜回来。'),
    'ch2_last_train_bell': ('johto_furret_hyper_voice', 'normal', 1.0, '末班车铃', 'Last Train Bell',
                            '学着末班车的铃声喵一嗓子，四周都听得见。'),
    'ch2_on_time': ('johto_sentret_baton_pass', 'normal', 1.0, '准点出发', 'Right on Time',
                    '催着在场队友准点出发，短暂提高它们的速度。'),
    # alley hound and its evolution
    'ch2_alley_bite': ('johto_houndour_bite', 'dark', 1.0, '巷口咬', 'Alley Bite', '从巷口窜出来咬上一口。'),
    'ch2_can_kick': ('johto_smeargle_sketch', 'normal', 0.8, '踢罐头', 'Can Kick', '把路边的空罐头踢向对手。'),
    'ch2_guard_rush': ('johto_heracross_arm_thrust', 'fighting', 0.75, '护巷猛扑', 'Guard Rush',
                       '挡在伙伴身前，连着几下扑向对手。'),
    'ch2_night_patrol': ('johto_umbreon_snarl', 'dark', 1.0, '夜巡低吠', 'Night Patrol',
                         '巡夜时的低吠压住四周对手的气势。'),
    'ch2_stand_guard': ('johto_ledyba_reflect', 'dark', 1.0, '守巷', 'Stand Guard',
                        '守在巷口，短暂提高附近队友的防御。'),
    # steam snail and its evolution
    'ch2_steam_puff': ('johto_slugma_flame_burst', 'fire', 1.0, '喷汽', 'Steam Puff',
                       '从小烟囱里喷出一团滚烫的蒸汽。'),
    'ch2_shell_tuck': ('johto_pineco_iron_defense', 'steel', 1.0, '缩壳', 'Shell Tuck',
                       '慢吞吞缩进铁壳，短暂提高防御。'),
    'ch2_piston_ram': ('johto_magby_flame_wheel', 'fire', 1.0, '活塞冲撞', 'Piston Ram',
                       '烟囱呜呜作响，带着热气向前冲撞。'),
    'ch2_full_steam': ('johto_steelix_heavy_slam', 'steel', 1.0, '全速前进', 'Full Steam Ahead',
                       '拉响汽笛，用整副铁壳压向落点。'),
    'ch2_warm_boiler': ('johto_chinchou_aqua_ring', 'fire', 1.0, '暖炉', 'Warm Boiler',
                        '壳里的炉火暖暖的，让附近队友慢慢恢复。'),
    # tin beetle
    'ch2_tin_ram': ('johto_dunsparce_headbutt', 'steel', 0.8, '铁皮顶', 'Tin Ram', '低头用铁皮角顶撞对手。'),
    'ch2_rivet_volley': ('johto_pineco_pin_missile', 'steel', 1.0, '铆钉连射', 'Rivet Volley',
                         '一颗接一颗弹出背甲上的铆钉。'),
    'ch2_switchback_crash': ('johto_heracross_megahorn', 'bug', 0.8, '道岔冲撞', 'Switchback Crash',
                             '像拐过道岔的车厢一样猛冲过去。'),
    'ch2_clang_call': ('johto_houndour_howl', 'bug', 1.0, '敲铁皮', 'Clang Call',
                       '咚咚敲响铁皮背甲，提高附近队友的攻击。'),
    # clock owl
    'ch2_hand_beam': ('johto_girafarig_psybeam', 'psychic', 0.8, '指针光', 'Clock Hand Beam',
                      '钟面上的指针一转，射出一道光。'),
    'ch2_hourly_chime': ('johto_hoothoot_hypnosis', 'psychic', 1.0, '整点钟声', 'Hourly Chime',
                         '轻轻敲响整点的钟声，让对手打起瞌睡。'),
    'ch2_midnight_strike': ('johto_xatu_future_sight', 'psychic', 1.0, '午夜钟响', 'Midnight Strike',
                            '钟声在预告的位置准时落下。'),
    'ch2_stop_the_clock': ('johto_murkrow_quash', 'psychic', 1.0, '停摆', 'Stop the Clock',
                           '让对手的时间慢半拍，打乱它的节奏。'),
    # paper crane
    'ch2_paper_edge': ('johto_hoothoot_air_cutter', 'flying', 1.0, '纸翼', 'Paper Edge',
                       '扇动折痕分明的翅膀，送出一道风刃。'),
    'ch2_fold_glide': ('johto_delibird_drill_peck', 'flying', 0.8, '折翼滑翔', 'Fold Glide',
                       '收起翅膀滑过去，轻轻啄一下。'),
    'ch2_thousand_cranes': ('johto_noctowl_hurricane', 'flying', 1.0, '千纸鹤', 'Thousand Cranes',
                            '一群小纸鹤绕着四周飞舞。'),
    'ch2_wish_fold': ('johto_togepi_safeguard', 'psychic', 1.0, '祈愿折纸', 'Wishing Fold',
                      '折一只许愿的纸鹤，护住附近队友的要害。'),
}

# Species: a list of forms in order of evolution. Original dex numbers start at 9101, after
# 9001-9014 of chapter one. / stats: max_hp, attack, defense, speed; the same class as chapter one
# (wild levels 8 to 12).
SPECIES = [
    dict(family='platcat', type='normal', second='', hp=182, atk=13, df=9, spd=90, role='melee',
         unite='speedster',
         stance='flanker', range=46, radius=14, scale=0.74, color='e8c48a',
         partner='tailwind_cover',
         moves=['ch2_whisker_swipe', 'ch2_platform_dash'], sig='ch2_last_train_bell',
         skill='ch2_on_time',
         forms=[('platcat', '站台猫', 'Platcat')]),
    dict(family='alleyhound', type='dark', second='', hp=194, atk=14, df=10, spd=80, role='melee',
         unite='all_rounder',
         stance='bruiser', range=48, radius=15, scale=0.8, color='5b4a42', partner='shadow_hunt',
         moves=['ch2_alley_bite', 'ch2_can_kick'], sig='ch2_night_patrol', skill='ch2_stand_guard',
         forms=[('alleyhound', '巷尾犬', 'Alleyhound'), ('lanewarden', '护巷犬', 'Lanewarden')],
         stage2=dict(second='fighting', hp=1.36, atk=1.3, df=1.3, spd=1.05, scale=1.06,
                     moves=['ch2_alley_bite', 'ch2_guard_rush'])),
    dict(family='steamsnail', type='fire', second='steel', hp=212, atk=12, df=14, spd=44,
         role='tank', unite='defender',
         stance='bulwark', range=84, radius=16, scale=0.78, color='8a6a52', partner='stone_guard',
         moves=['ch2_steam_puff', 'ch2_shell_tuck'], sig='ch2_full_steam', skill='ch2_warm_boiler',
         forms=[('steamsnail', '蒸汽蜗', 'Steamsnail'), ('locoshell', '机车螺', 'Locoshell')],
         stage2=dict(second='steel', hp=1.32, atk=1.3, df=1.25, spd=1.1, scale=1.08,
                     moves=['ch2_piston_ram', 'ch2_shell_tuck'])),
    dict(family='tinbeetle', type='bug', second='steel', hp=190, atk=15, df=13, spd=66,
         role='melee', unite='all_rounder',
         stance='charger', range=50, radius=15, scale=0.8, color='9aa3ab', partner='rock_break',
         moves=['ch2_tin_ram', 'ch2_rivet_volley'], sig='ch2_switchback_crash',
         skill='ch2_clang_call',
         forms=[('tinbeetle', '铁皮甲虫', 'Tinbeetle')]),
    dict(family='clockowl', type='psychic', second='flying', hp=184, atk=14, df=10, spd=76,
         role='ranged', unite='attacker',
         stance='controller', range=140, radius=15, scale=0.84, color='c9a24a',
         partner='dream_lock',
         moves=['ch2_hand_beam', 'ch2_hourly_chime'], sig='ch2_midnight_strike',
         skill='ch2_stop_the_clock',
         forms=[('clockowl', '钟表鸮', 'Clockowl')]),
    dict(family='origrane', type='psychic', second='flying', hp=176, atk=15, df=9, spd=92,
         role='ranged', unite='speedster',
         stance='mobile_poke', range=110, radius=14, scale=0.82, color='f2ece0',
         partner='wind_chase',
         moves=['ch2_paper_edge', 'ch2_fold_glide'], sig='ch2_thousand_cranes',
         skill='ch2_wish_fold',
         forms=[('origrane', '纸鹤灵', 'Origrane')]),
]


# The main game needs every line to be obtainable, as a first partner or from an egg. Ranks of
# field_data.CHAPTER2_SPECIES go into the egg and NPC pools: 0-1 common, 2-3 uncommon, 4 and up
# rare.
EGG_TIERS = {
    'common': ['platcat'],
    'uncommon': ['alleyhound', 'steamsnail'],
    'rare': ['tinbeetle', 'clockowl', 'origrane'],
}


def template_profiles():
    """Mechanics of the template's ultimate (ultimate_profiles), reused by the new one."""
    out = {}
    for path in json.loads((ROOT / 'data/roster_expansions.json').read_text())['packs']:
        if '/chapter' not in path:
            out.update(
                json.loads((ROOT / path.removeprefix('res://')).read_text()).get(
                    'ultimate_profiles', {}))
    out.update(json.loads((ROOT / 'data/ultimate_profiles.json').read_text()).get('moves', {}))
    return out


def templates():
    out = {}
    for path in json.loads((ROOT / 'data/roster_expansions.json').read_text())['packs']:
        if '/chapter' in path:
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
    dex = 9101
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
    pack = dict(content_version='2026-12-17-chapter2-creatures', default_unlocks=[], forms=forms,
                creatures=creatures, moves=moves, loadouts=loadouts, partner_forms=partner_forms,
                egg_tiers=EGG_TIERS, pve_pools=EGG_TIERS, ultimate_profiles=ultimate,
                sources=dict(species='docs/content_expansion_plan.md §3 M2',
                             sprites='adventure/tools/art_gen/chapter2.py'))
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
    return dict(family_id=sp['family'], role=sp['unite'], batch='chapter2', forms=forms)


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
