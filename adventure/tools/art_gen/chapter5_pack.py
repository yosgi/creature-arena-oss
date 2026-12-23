"""Builds the battle data of chapter five's original creatures (data/chapter5/creatures.json) and
their texts (data/i18n/chapter5.json).

Works like chapter3_pack.py: every move has a new id (ch5_*) and copies numbers and mechanics from
an existing one (TEMPLATE), so the battle core needs nothing new. Run again after editing:

    python3 adventure/tools/art_gen/chapter5_pack.py
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import chapter3_pack as base  # noqa: E402

ROOT = base.ROOT
OUT = ROOT / 'data/chapter5/creatures.json'
I18N = ROOT / 'data/i18n/chapter5.json'
IDENTITY = ROOT / 'data/identity'
# Templates only come from moves of the series, never from any original pack, which would chain
# templates.
base.ORIGINAL_PACKS = ('/chapter1/', '/chapter2/', '/chapter3/', '/chapter5/')

# New moves: id -> (template, type, power factor, Chinese name, English name, Chinese description)
MOVES = {
    # circuit mouse and evolution (number 07)
    'ch5_spark_pellet': ('johto_pichu_thunder_shock', 'electric', 1.0, '电珠', 'Spark Pellet',
                         '从尾尖弹出一颗小电珠。'),
    'ch5_scurry': ('johto_elekid_quick_attack', 'electric', 0.95, '窜跑', 'Scurry', '贴着地面窜到对手身边撞一下。'),
    'ch5_surge_bolt': ('johto_raikou_volt_switch', 'electric', 0.95, '涌雷弹', 'Surge Bolt',
                       '把蓄满的电一口气射出去。'),
    'ch5_overcharge': ('johto_lanturn_discharge', 'electric', 1.0, '过载放电', 'Overcharge',
                       '身上的电纹全部亮起，向四周放电。'),
    'ch5_ground_wire': ('johto_elekid_charge', 'electric', 1.0, '接地', 'Ground Wire',
                        '尾巴扎进地里蓄电，下一招更有力。'),
    # spark bird and evolution
    'ch5_volt_feather': ('johto_hoothoot_air_cutter', 'electric', 1.0, '电羽', 'Volt Feather',
                         '甩出一根带电的羽毛。'),
    'ch5_wing_flick': ('johto_natu_peck', 'flying', 1.0, '振翅啄', 'Wing Flick', '扑着翅膀啄向对手。'),
    'ch5_crest_dive': ('johto_crobat_acrobatics', 'flying', 1.0, '冠羽俯冲', 'Crest Dive',
                       '竖起冠羽，从高处俯冲下来。'),
    'ch5_thunder_dive': ('johto_jumpluff_bounce', 'electric', 1.0, '雷落', 'Thunder Dive',
                         '飞进云里蓄电，带着雷光落到落点。'),
    'ch5_tailwind_chirp': ('johto_natu_tailwind', 'flying', 1.0, '顺风啼', 'Tailwind Chirp',
                           '一声长啼唤来顺风，队友跑得更快。'),
    # cloud ray and evolution
    'ch5_cloud_pulse': ('johto_mantine_air_slash', 'flying', 0.8, '云波', 'Cloud Pulse',
                        '扇动鳍翼，送出一团压缩的云气。'),
    'ch5_static_mist': ('johto_hoothoot_feather_dance', 'electric', 1.0, '静电雾', 'Static Mist',
                        '洒下带静电的雾，对手出手变弱。'),
    'ch5_storm_bolt': ('johto_ampharos_charge_beam', 'electric', 0.95, '云中电', 'Storm Bolt',
                       '从身下的云里射出一道电光。'),
    'ch5_thundercloud': ('johto_noctowl_hurricane', 'electric', 1.0, '雷云', 'Thundercloud',
                         '在落点压下一片雷云，持续落电。'),
    'ch5_cloud_cover': ('johto_ledian_light_screen', 'flying', 1.0, '云幕', 'Cloud Cover',
                        '用云遮住附近队友，减轻受到的伤害。'),
    # cable snake
    'ch5_cable_bite': ('johto_houndour_bite', 'electric', 0.95, '缆线咬', 'Cable Bite', '带电的毒牙咬住对手。'),
    'ch5_coil_lash': ('johto_flaaffy_thunder_punch', 'steel', 1.0, '盘缆抽', 'Coil Lash',
                      '盘紧的身体弹开，像钢缆一样抽过去。'),
    'ch5_live_wire': ('johto_steelix_heavy_slam', 'electric', 0.95, '火线', 'Live Wire',
                      '整条身体通上电，横扫一条直线。'),
    'ch5_insulate': ('johto_pineco_iron_defense', 'steel', 1.0, '绝缘层', 'Insulate', '收紧外皮，短暂提高防御。'),
    # thunder wolf and evolution
    'ch5_spark_fang': ('johto_houndour_bite', 'electric', 1.0, '电牙', 'Spark Fang', '带着电光咬向对手。'),
    'ch5_storm_rush': ('johto_raikou_extreme_speed', 'electric', 0.95, '暴雨冲', 'Storm Rush',
                       '像一道闪电一样冲过去。'),
    'ch5_thunder_fang': ('johto_granbull_crunch', 'electric', 0.9, '雷牙', 'Thunder Fang',
                         '雷光缠绕的獠牙狠狠咬下。'),
    'ch5_thunder_howl': ('johto_raikou_thunder', 'electric', 0.8, '雷嚎', 'Thunder Howl',
                         '仰天长嚎，在落点招来落雷。'),
    'ch5_pack_howl': ('johto_houndour_howl', 'normal', 1.0, '集群嚎', 'Pack Howl', '一声嚎叫，鼓舞自己和队友。'),
    # noise spirit
    'ch5_glitch_bolt': ('johto_porygon2_tri_attack', 'electric', 1.0, '噪点弹', 'Glitch Bolt',
                        '射出一团闪烁的噪点。'),
    'ch5_blink_step': ('johto_murkrow_sucker_punch', 'normal', 0.95, '闪跳', 'Blink Step',
                       '画面一跳，人已经在对手身边。'),
    'ch5_static_storm': ('johto_porygon2_zap_cannon', 'electric', 1.0, '雪花屏', 'Static Storm',
                         '落点满是雪花噪点，打中的对手会麻痹。'),
    'ch5_error_screen': ('johto_cyndaquil_smokescreen', 'normal', 1.0, '错误画面', 'Error Screen',
                         '闪出一片错误画面，挡住对手的视线。'),
    # Thundrel (legend)
    'ch5_thunder_lance': ('johto_raikou_volt_switch', 'electric', 1.0, '雷枪', 'Thunder Lance',
                          '把雷光收成一支长枪掷出去。'),
    'ch5_gale_strike': ('johto_delibird_drill_peck', 'flying', 0.85, '疾风击', 'Gale Strike',
                        '乘着峡谷的风猛冲过去。'),
    'ch5_roaring_thunder': ('johto_raikou_thunder', 'electric', 0.95, '鸣霆', 'Roaring Thunder',
                            '一声雷鸣，峡谷上空的雷同时落下。'),
    'ch5_storm_mantle': ('johto_hoppip_tailwind', 'flying', 1.0, '风暴披风', 'Storm Mantle',
                         '卷起风暴披在队友身上，让大家跑得更快。'),
}

# Species: a list of forms in order of evolution. Original dex numbers of chapter five start at
# 9501. / stats: max_hp, attack, defense, speed; the same class as chapter three. The higher wild
# levels (17 to 21) come from the level factor and not from the base.
SPECIES = [
    dict(family='labmouse', type='electric', second='', hp=178, atk=13, df=10, spd=88,
         role='ranged', unite='attacker',
         stance='mobile_poke', range=130, radius=13, scale=0.7, color='c8d0d8',
         partner='static_net',
         moves=['ch5_spark_pellet', 'ch5_scurry'], sig='ch5_overcharge', skill='ch5_ground_wire',
         forms=[('labmouse', '电纹鼠', 'Labmouse'), ('surgemouse', '涌雷鼠', 'Surgemouse')],
         stage2=dict(second='', hp=1.32, atk=1.3, df=1.22, spd=1.06, scale=0.94,
                     moves=['ch5_surge_bolt', 'ch5_scurry'])),
    dict(family='voltfinch', type='electric', second='flying', hp=176, atk=13, df=9, spd=92,
         role='ranged', unite='attacker',
         stance='mobile_poke', range=135, radius=12, scale=0.66, color='f2d04a',
         partner='storm_haste',
         moves=['ch5_volt_feather', 'ch5_wing_flick'], sig='ch5_thunder_dive',
         skill='ch5_tailwind_chirp',
         forms=[('voltfinch', '电羽雀', 'Voltfinch'), ('stormcrest', '雷冠雀', 'Stormcrest')],
         stage2=dict(second='flying', hp=1.3, atk=1.28, df=1.2, spd=1.08, scale=0.96,
                     moves=['ch5_volt_feather', 'ch5_crest_dive'])),
    dict(family='nimbray', type='electric', second='flying', hp=196, atk=12, df=12, spd=70,
         role='support', unite='supporter',
         stance='controller', range=140, radius=15, scale=0.78, color='b8c8e8',
         partner='light_screen',
         moves=['ch5_cloud_pulse', 'ch5_static_mist'], sig='ch5_thundercloud',
         skill='ch5_cloud_cover',
         forms=[('nimbray', '云鳐', 'Nimbray'), ('stormray', '雷云鳐', 'Stormray')],
         stage2=dict(second='flying', hp=1.32, atk=1.26, df=1.26, spd=1.04, scale=1.08,
                     # Elites and the gym rely on its damage, so both moves of the final form deal
                     # some: with only control moves the opponent hardly loses health in a duel.
                     moves=['ch5_storm_bolt', 'ch5_cloud_pulse'])),
    dict(family='cablesnake', type='electric', second='steel', hp=192, atk=14, df=12, spd=74,
         role='melee', unite='all_rounder',
         stance='charger', range=52, radius=14, scale=0.8, color='3a3a44', partner='static_net',
         moves=['ch5_cable_bite', 'ch5_coil_lash'], sig='ch5_live_wire', skill='ch5_insulate',
         forms=[('cablesnake', '缆线蛇', 'Cablesnake')]),
    dict(family='stormwolf', type='electric', second='', hp=196, atk=15, df=11, spd=86,
         role='melee', unite='all_rounder',
         stance='bruiser', range=50, radius=15, scale=0.8, color='5a6a8a', partner='battle_focus',
         moves=['ch5_spark_fang', 'ch5_storm_rush'], sig='ch5_thunder_howl', skill='ch5_pack_howl',
         forms=[('stormwolf', '雷鬃狼', 'Stormwolf'), ('stormfang', '雷暴狼', 'Stormfang')],
         stage2=dict(second='dark', hp=1.34, atk=1.32, df=1.24, spd=1.06, scale=1.1,
                     moves=['ch5_thunder_fang', 'ch5_storm_rush'])),
    dict(family='glitchling', type='electric', second='normal', hp=176, atk=15, df=9, spd=90,
         role='ranged', unite='attacker',
         stance='skirmisher', range=135, radius=12, scale=0.66, color='9ae8f0', partner='mind_bind',
         moves=['ch5_glitch_bolt', 'ch5_blink_step'], sig='ch5_static_storm',
         skill='ch5_error_screen',
         forms=[('glitchling', '噪点灵', 'Glitchling')]),
    # Legend: the same class as Elderheart (hp 240, atk 15), faster and more fragile, with attack
    # still well below the strongest legends.
    dict(family='thundrel', type='electric', second='flying', hp=232, atk=16, df=12, spd=96,
         role='ranged', unite='attacker',
         stance='mobile_poke', range=140, radius=18, scale=1.18, color='f0e070',
         partner='storm_haste',
         moves=['ch5_thunder_lance', 'ch5_gale_strike'], sig='ch5_roaring_thunder',
         skill='ch5_storm_mantle',
         forms=[('thundrel', '鸣霆', 'Thundrel')]),
]

# The main game needs every line to be obtainable, as a first partner or from an egg. The legend
# goes into the legendary pool, and original species also join the NPC pools (pve_pools).
EGG_TIERS = {
    'common': ['labmouse', 'voltfinch'],
    'uncommon': ['cablesnake', 'stormwolf'],
    'rare': ['nimbray', 'glitchling'],
    'legendary': ['thundrel'],
}


def build():
    base.MOVES, base.SPECIES, base.EGG_TIERS = MOVES, SPECIES, EGG_TIERS
    pack = base.build()
    # Numbers start at 9501 (chapter3_pack fixes 9301).
    for n, f in enumerate(pack['forms']):
        f['dex'] = 9501 + n
    pack['content_version'] = '2026-12-17-chapter5-creatures'
    pack['sources'] = dict(species='docs/content_expansion_plan.md §3 M5',
                           sprites='adventure/tools/art_gen/chapter5.py')
    return pack


def i18n():
    base.MOVES, base.SPECIES = MOVES, SPECIES
    return base.i18n()


def identity(sp):
    out = base.identity(sp)
    out['batch'] = 'chapter5'
    return out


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
