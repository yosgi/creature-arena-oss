"""生成第四章原创伙伴的战斗数据包 data/chapter4/creatures.json 和译文 data/i18n/chapter4.json。

结构照搬 chapter3_pack.py：招式全部是新 id（ch4_*），数值和机制从现有招式复制（TEMPLATE），
只改名字、属性和少量倍率，所以战斗核心不需要任何新机制。改完这里重新运行：
    python3 adventure/tools/art_gen/chapter4_pack.py
"""
import copy
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / 'data/chapter4/creatures.json'
I18N = ROOT / 'data/i18n/chapter4.json'
IDENTITY = ROOT / 'data/identity'
# 模板只从系列作品招式里取，不从原创章节包里取（避免模板链）。
ORIGINAL_PACKS = ('/chapter1/', '/chapter2/', '/chapter3/', '/chapter4/')

# 新招式：id → (模板招式, 属性, 威力倍率, 中文名, 英文名, 中文说明)
MOVES = {
    # 提灯魂 / 宫灯魂
    'ch4_lantern_ember': ('johto_houndour_ember', 'fire', 1.0, '灯芯火', 'Lantern Ember',
                          '从灯笼里弹出一点灯芯火。'),
    'ch4_flicker': ('johto_misdreavus_hex', 'ghost', 0.95, '忽明忽暗', 'Flicker', '灯火一明一暗，晃得对手发虚。'),
    'ch4_palace_flame': ('johto_typhlosion_lava_plume', 'fire', 0.72, '宫灯焰', 'Palace Flame',
                         '六角宫灯喷出一团明亮的火焰。'),
    'ch4_lantern_parade': ('johto_magcargo_fire_spin', 'fire', 1.0, '灯会游行', 'Lantern Parade',
                           '一串灯火绕着落点转圈，困住里面的对手。'),
    'ch4_guiding_light': ('johto_ledian_light_screen', 'fire', 1.0, '引路灯', 'Guiding Light',
                          '把灯举高，为附近队友挡下一部分伤害。'),
    # 旧伞妖
    'ch4_rain_flick': ('johto_murkrow_air_cutter', 'flying', 0.78, '甩雨', 'Rain Flick',
                       '转一下伞，把积水甩向对手。'),
    'ch4_umbrella_spin': ('johto_crobat_acrobatics', 'flying', 1.0, '旋伞', 'Umbrella Spin',
                          '撑开伞面旋转着撞过去。'),
    'ch4_downpour': ('johto_noctowl_hurricane', 'flying', 1.0, '倾盆', 'Downpour',
                     '伞一收一放，在落点卷起一阵带雨的风。'),
    'ch4_shelter': ('johto_hoppip_tailwind', 'flying', 1.0, '避雨', 'Shelter', '把队友让到伞下，大家一起跑得更快。'),
    # 钟摆猫 / 钟楼猫
    'ch4_pendulum_swipe': ('johto_girafarig_stomp', 'psychic', 0.9, '钟摆扫', 'Pendulum Swipe',
                           '用摆锤似的尾巴扫向对手。'),
    'ch4_tick_tock': ('johto_hoothoot_hypnosis', 'psychic', 1.0, '滴答', 'Tick Tock',
                      '摆锤滴答作响，让对手昏昏欲睡。'),
    'ch4_gear_pounce': ('hoenn_plate_backhand', 'steel', 1.0, '齿轮扑', 'Gear Pounce', '带着齿轮鬃毛扑向对手。'),
    'ch4_hour_strike': ('johto_stantler_extrasensory', 'psychic', 1.0, '整点钟鸣', 'Hour Strike',
                        '钟声在落点敲响，震开附近的对手。'),
    'ch4_rewind': ('johto_quagsire_amnesia', 'psychic', 1.0, '回拨', 'Rewind', '把自己的指针往回拨一点，稳住心神。'),
    # 碎镜蛾 / 万镜蛾
    'ch4_shard_dust': ('johto_ledyba_silver_wind', 'bug', 0.62, '碎镜粉', 'Shard Dust',
                       '扇下一阵闪着光的碎镜粉。'),
    'ch4_dazzle': ('johto_smoochum_confusion', 'psychic', 0.85, '镜光', 'Dazzle',
                   '用翅膀上的镜面把光反射到对手脸上。'),
    'ch4_prism_beam': ('johto_girafarig_psybeam', 'psychic', 0.7, '棱镜光', 'Prism Beam',
                       '棱镜片把光拆成三色射向对手。'),
    'ch4_shatter_flash': ('johto_ledian_bug_buzz', 'bug', 1.0, '碎镜闪', 'Shatter Flash',
                          '翅膀上的碎镜同时一闪，晃到附近的对手。'),
    'ch4_mirror_veil': ('johto_ledian_light_screen', 'psychic', 1.0, '镜幕', 'Mirror Veil',
                        '张开镜面翅膀，替附近队友挡下一部分伤害。'),
    # 雾面狐
    'ch4_haze_bolt': ('johto_togetic_fairy_wind', 'fairy', 0.88, '雾弹', 'Haze Bolt',
                      '把一小团雾凝成弹丸射出去。'),
    'ch4_fade_step': ('johto_murkrow_sucker_punch', 'ghost', 0.9, '隐步', 'Fade Step',
                      '一步踏进雾里，从对手身边钻出来。'),
    'ch4_mirage_fox': ('johto_misdreavus_shadow_ball', 'ghost', 1.0, '雾中狐影', 'Mirage Fox',
                       '雾里冒出好几只狐影，一起扑向落点。'),
    'ch4_fog_veil': ('johto_cyndaquil_smokescreen', 'ghost', 1.0, '雾帘', 'Fog Veil',
                     '放下一道雾帘，让对手看不清。'),
    # 纸灯鲤
    'ch4_paper_bubble': ('johto_marill_bubble_beam', 'water', 1.2, '纸泡', 'Paper Bubble',
                         '吐出一串被灯光照亮的水泡。'),
    'ch4_lamp_glow': ('johto_misdreavus_hex', 'ghost', 0.95, '鲤灯', 'Lamp Glow', '肚里的灯忽地一亮，烫到对手。'),
    'ch4_lantern_flood': ('johto_azumarill_whirlpool', 'water', 1.0, '放河灯', 'Lantern Flood',
                          '一圈河灯顺着漩涡在落点打转。'),
    'ch4_float_lamp': ('johto_chinchou_aqua_ring', 'water', 1.0, '浮灯', 'Float Lamp',
                       '让一盏小灯浮在身边，慢慢恢复体力。'),
    # 无名者
    'ch4_blank_gaze': ('johto_porygon2_shadow_ball', 'ghost', 1.15, '空白凝视', 'Blank Gaze',
                       '那张什么也没有的脸转向对手。'),
    'ch4_nameless_pulse': ('johto_xatu_psyshock', 'psychic', 1.0, '无名波', 'Nameless Pulse',
                           '一阵叫不出名字的波动掠过对手。'),
    'ch4_unwritten': ('johto_xatu_future_sight', 'psychic', 1.0, '空白名册', 'Unwritten',
                      '落点的雾里浮出一页空白的名册，稍后炸开。'),
    'ch4_forget': ('johto_stantler_imprison', 'psychic', 1.0, '遗忘', 'Forget', '让对手一时想不起自己刚才要出的招。'),
}

# 物种：形态列表（同一家族按进化顺序）。dex 用 9401 起的原创编号（第四章），避开系列作品和前三章编号。
# stats: max_hp, attack, defense, speed；按同定位的现有物种（梦妖、毽子草、六尾、芭瓢虫、角金鱼等）调。
# stance 必须配得上招式：远程 / 辅助类姿态（mobile_poke、skirmisher、artillery、controller）都带一招有伤害的
# 飞行道具招（projectile / volley），近身的钟摆猫用 flanker（见 test_identity_e2 和 battle_config 的回退）。
SPECIES = [
    dict(family='lanternwisp', type='ghost', second='fire', hp=176, atk=13, df=10, spd=74,
         role='ranged', unite='attacker',
         stance='mobile_poke', range=140, radius=13, scale=0.72, color='f4b46a',
         partner='flame_rally',
         moves=['ch4_lantern_ember', 'ch4_flicker'], sig='ch4_lantern_parade',
         skill='ch4_guiding_light',
         forms=[('lanternwisp', '提灯魂', 'Lanternwisp'), ('lanternshade', '宫灯魂', 'Lanternshade')],
         stage2=dict(second='fire', hp=1.3, atk=1.3, df=1.2, spd=1.06, scale=0.96,
                     moves=['ch4_palace_flame', 'ch4_flicker'])),
    dict(family='umbrellow', type='ghost', second='flying', hp=184, atk=13, df=11, spd=82,
         role='ranged', unite='speedster',
         stance='skirmisher', range=130, radius=14, scale=0.76, color='8a5ab0',
         partner='tailwind_cover',
         moves=['ch4_rain_flick', 'ch4_umbrella_spin'], sig='ch4_downpour', skill='ch4_shelter',
         forms=[('umbrellow', '旧伞妖', 'Umbrellow')]),
    dict(family='pendulyn', type='psychic', second='', hp=184, atk=14, df=11, spd=84, role='melee',
         unite='speedster',
         stance='flanker', range=50, radius=14, scale=0.74, color='7e8ab0', partner='swift_assault',
         moves=['ch4_pendulum_swipe', 'ch4_tick_tock'], sig='ch4_hour_strike', skill='ch4_rewind',
         forms=[('pendulyn', '钟摆猫', 'Pendulyn'), ('horolynx', '钟楼猫', 'Horolynx')],
         stage2=dict(second='steel', hp=1.32, atk=1.32, df=1.24, spd=1.06, scale=1.02,
                     moves=['ch4_gear_pounce', 'ch4_pendulum_swipe'])),
    dict(family='mirrormoth', type='bug', second='psychic', hp=178, atk=12, df=11, spd=76,
         role='support', unite='supporter',
         stance='controller', range=140, radius=13, scale=0.74, color='c8dceb',
         partner='light_screen',
         moves=['ch4_shard_dust', 'ch4_dazzle'], sig='ch4_shatter_flash', skill='ch4_mirror_veil',
         forms=[('mirrormoth', '碎镜蛾', 'Mirrormoth'), ('kaleidomoth', '万镜蛾', 'Kaleidomoth')],
         stage2=dict(second='psychic', hp=1.3, atk=1.28, df=1.22, spd=1.06, scale=0.98,
                     moves=['ch4_prism_beam', 'ch4_shard_dust'])),
    dict(family='hazefox', type='ghost', second='fairy', hp=182, atk=14, df=10, spd=86,
         role='ranged', unite='attacker',
         stance='mobile_poke', range=140, radius=14, scale=0.78, color='b8a8d0',
         partner='shadow_hunt',
         moves=['ch4_haze_bolt', 'ch4_fade_step'], sig='ch4_mirage_fox', skill='ch4_fog_veil',
         forms=[('hazefox', '雾面狐', 'Hazefox')]),
    dict(family='paperkoi', type='water', second='ghost', hp=188, atk=13, df=11, spd=70,
         role='ranged', unite='attacker',
         stance='artillery', range=150, radius=14, scale=0.76, color='fbf2e2',
         partner='rain_stride',
         moves=['ch4_paper_bubble', 'ch4_lamp_glow'], sig='ch4_lantern_flood',
         skill='ch4_float_lamp',
         forms=[('paperkoi', '纸灯鲤', 'Paperkoi')]),
    # 幻之级：只在雾里远远看见，不在野外出现；蛋池放 legendary 档，和雪拉比、千年心木一样。
    dict(family='faceless', type='ghost', second='psychic', hp=236, atk=15, df=13, spd=84,
         role='support', unite='supporter',
         stance='controller', range=150, radius=14, scale=0.9, color='8a90a0', partner='mind_bind',
         moves=['ch4_blank_gaze', 'ch4_nameless_pulse'], sig='ch4_unwritten', skill='ch4_forget',
         forms=[('faceless', '无名者', 'Faceless')]),
]


# 主游戏要求每条进化线都能获得（初始伙伴或蛋池）。幻之级无名者放 legendary 档。
EGG_TIERS = {
    'common': ['lanternwisp', 'umbrellow'],
    'uncommon': ['pendulyn', 'mirrormoth'],
    'rare': ['hazefox', 'paperkoi'],
    'legendary': ['faceless'],
}


def original(path):
    return any(tag in path for tag in ORIGINAL_PACKS)


def template_profiles():
    """模板绝招的大招机制（ultimate_profiles），新绝招照搬。"""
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
    dex = 9401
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
    pack = dict(content_version='2026-12-17-chapter4-creatures', default_unlocks=[], forms=forms,
                creatures=creatures, moves=moves, loadouts=loadouts, partner_forms=partner_forms,
                egg_tiers=EGG_TIERS, pve_pools=EGG_TIERS, ultimate_profiles=ultimate,
                sources=dict(species='docs/content_expansion_plan.md §3 M4',
                             sprites='adventure/tools/art_gen/chapter4.py'))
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
    return dict(family_id=sp['family'], role=sp['unite'], batch='chapter4', forms=forms)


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
