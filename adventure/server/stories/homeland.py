"""Things to find on the first maps: field clues, shortcuts for field skills, five legends and
travellers who only talk.
"""
from i18n import say
from stories.chapter4 import HELD_GAIN
from stories.episode import Episode
from world.regions import Z
from world.sky import RAIN

# Where Raikou lands in the storm zones other than its own.
STORM_SPOT = (32, 24)
CLUE_SPOTS = (
    ('nest', 'evergreen_wood', 38, 21, '嗡嗡作响的蜂巢'), ('spring', 'starfall_lake', 20, 35, '发黑的泉眼'),
    ('reed', 'tide_town', 13, 34, '芦苇中的小包'), ('rock', 'rocky_shore', 30, 24, '松动的岩壁'),
    ('lamp', 'moonview_cave', 34, 26, '熄灭的矿灯'), ('ford', 'starfall_lake', 43, 34, '漂浮的木桶'))
LEGENDS = {
    'raikou': ('雷云下的影子', '雷声刚落，它已经站在了高处。身上的电光把雨丝照得发白。'),
    'entei': ('热浪里的影子', '地面烫得冒烟。炎帝低吼一声，火山灰从它脚边腾了起来。'),
    'suicune': ('泉边的影子', '雨点落在清澈的泉面上。水君踏着水走过来，没有激起一点波纹。'),
    'mew': ('林间的粉色光点', '一团粉色的光绕着你转了一圈。梦幻歪着头，好像在等你说点什么。'),
    'ho-oh': ('晨光里的彩虹', '天边划过一道彩虹。凤王落在东边的沙滩上，羽毛把晨光染成了金色。'),
}
# A legend's level follows the badge tiers in progression.json (growth.legend_level). Below two
# badges every legend is level 10; from two badges Mew is 14 and Ho-Oh 13, because a level 14
# Ho-Oh left solo players a 33% win rate.
LEGEND_SPOTS = (('raikou', 'windmill_meadow', 26, 26, 'electric'),
                ('entei', 'red_rock_valley', 52, 19, 'lava'),
                ('suicune', 'starfall_lake', 33, 13, 'water'),
                ('mew', 'mist_pines', 29, 27, 'grass'), ('ho-oh', 'tide_town', 57, 35, 'lava'))
LEGEND_POWER = {'entei': 2.8, 'mew': 1.6}
ROAD_TRAINERS = {
    'road_trainer_ayan': ('rocky_shore', 27, 24, '阿砚', 9, '我把石头排成一条路，回头一看，我的伙伴全给搬回去了。'),
    'road_trainer_luxi': ('white_sand', 30, 24, '鹭汐', 8, '朋友都在练第一招。我先练收招，省得一兴奋又打翻自己的水壶。'),
}
# How long the swarm chases after the nest was touched, in seconds.
SWARM = 14


def register(places):
    for key, zone, x, y, name in CLUE_SPOTS:
        places.spot(key, Z(zone), x, y, name)
    places.LEGENDS.update(LEGENDS)
    for key, zone, x, y, land in LEGEND_SPOTS:
        power = {'power': LEGEND_POWER[key]} if key in LEGEND_POWER else {}
        places.spot(key, Z(zone), x, y, LEGENDS[key][0], 'legend', key, 10, terrain=land,
                    ally='absol', **power)
    for key, (zone, x, y, name, look, line) in ROAD_TRAINERS.items():
        places.spot(key, Z(zone), x, y, name, 'story', trainer=look)
        places.DETAIL[key] = line
    places.CLUES.update({
        'nest': '蜂巢里挤满了幼虫。树下的蜂群朝这边飞了过来。',
        'ford': '一串空木桶用绳子连着，把一条浅水道拦住了。桶里什么也没有。',
        'spring': '捞起泉眼里的废网。水底有一枚浅蓝色的脚印。',
    })
    places.SETTLED.update({
        'nest': '蜂群追来了！快离开巢穴。',
        'ford': '木桶都推到一边了，浅水道又露出来了。',
        'spring': '泉水清了，雨天再来吧。',
    })
    places.VERBS['spring'] = '清理泉眼'
    places.AFTER.update({
        'raikou': '雷公仰头长啸，雷光一闪，它已经站在了远处的山脊上。',
        'entei': '炎帝看了你很久，地面的热气渐渐散了。',
        'suicune': '水君轻轻点了点泉面，泉水比刚才更清了。',
        'mew': '梦幻咯咯笑着绕你转了一圈，像是玩得很开心。',
        'ho-oh': '凤王展开双翼，一根闪着虹光的羽毛飘落下来。',
    })


def point(field, point):
    key = point['id']
    if key == 'raikou' and field.storm_zone != point['z']:
        point.update(x=STORM_SPOT[0], y=STORM_SPOT[1], z=field.storm_zone)
    if key == 'reed' and key in field.flags:
        point.update(name='芦苇丛')  # the bag is gone (web/life.js)
    # A nest that was touched stays in sight while its swarm is out.
    swarm = key == 'nest' and field.ambush.get(point['z'], 0) > field.now
    return None if field.settled(point) and not swarm else point


def solve(field, i, key, command):
    if key == 'nest':
        field.ambush[Z('evergreen_wood')] = field.now+SWARM
        return False
    if key in field.flags:
        return True
    # Three balls for each trainer.
    notes = {}
    for seat in field.team(i):
        bag = field.life.bags[seat]
        # Balls found on a held day go to the homing society first and come back together.
        if field.ch4_gain_balls(seat, 3):
            notes[seat] = '芦苇里捡到 3 个精灵球。'+say(HELD_GAIN, n=3)
        elif bag['balls'] < 30:
            found = min(30-bag['balls'], 3)
            bag['balls'] += found
            notes[seat] = say('芦苇里捡到 {found} 个精灵球。', found=found)
    if not notes:
        field.notice(i, '背包已经装满了。')
        return True
    field.flags[key] = notes.get(i) or next(iter(notes.values()))
    for seat, note in notes.items():
        field.record(seat, note)
        field.notice(seat, note)
    field.want_save = True
    return True


EPISODE = Episode(
    'homeland',
    register=register,
    places=frozenset({'raikou', 'nest', 'reed'}),
    point=point,
    solve=solve,
    legends={
        'raikou': lambda f: f.sky == '雷雨',
        'entei': lambda f: f.entei_near and not f.life.night(f.now),
        'suicune': lambda f: 'spring' in f.flags and f.sky in RAIN,
        'mew': lambda f: f.life.night(f.now) and 'school' in f.flags,
        'ho-oh': lambda f: ('bay' in f.flags and 'road' in f.flags
                            and 6 <= f.life.hour(f.now) < 12),
    })
