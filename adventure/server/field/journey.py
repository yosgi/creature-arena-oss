"""Optional encounters and persistent decisions. Nothing here gates the starting routes."""
from math import dist, atan2
from stories import people
from stories.tide import STORY_SPOTS, DRAGON_SPOTS
from stories.lake import (LAKE, FIRST as LAKE_FIRST, NET as LAKE_NET, LAPRAS as LAKE_LAPRAS,
                          SHORE as LAKE_BANK, ISLAND as LAKE_DOCK, LEGEND as LAKE_LEGEND,
                          STORY as LAKE_STORY, DRAGON as LAKE_DRAGON, DRAGON_SPOT,
                          SITES as LAKE_SITES, RAIN as LAKE_RAIN)
from world.regions import LAKE_SHORE, LAKE_ISLAND
from stories import school as school_story
from stories.school import STORY as SCHOOL_STORY, SPOT_KEYS as SCHOOL_SPOTS
from stories.ranch import (RANCH, FRAUD, SHEEP, SHEEP_HOME, STORY as RANCH_STORY,
                           CHOICE as RANCH_CHOICE, EVIDENCE as RANCH_EVIDENCE,
                           HERDER_LOOK as RANCH_HERDER_LOOK)
from stories import fog as fog_story
from stories.fog import STORY as FOG_STORY, SPOT_KEYS as FOG_SPOTS
from stories import valley as valley_story
from stories.valley import STORY as VALLEY_STORY, SPOT_KEYS as VALLEY_SPOTS
from random import Random
from world.regions import (MAPS, OUTDOORS, ROOMS, center, cell, clear, route, NAMES, neighbours,
                           GYM_ROOMS, Z, STORM_ZONES, visible)
from creatures.field_data import LINES, FORMS, ROOT, CATALOG, ability, POOLS, partner_rarity
from battle.encounter import member, reward, capped, curve, gain
from creatures.growth import level_cap, legend_level, BENCH_SHARE, CHAMPION_CAP
import secrets
from battle.trials import Trial, difficulty, POWER, active_slots
from battle.formation import suggest, verdict, advice
from field.release import Release
from stories import chapter3
from stories.chapter3 import STORY as CH3_STORY
from stories import chapter4
from stories.chapter4 import ALL_MARKS, FACELESS, SWARM
CH4_LEFT = (*ALL_MARKS, *FACELESS, SWARM)
from stories.chapter4 import STORY as CH4_STORY, SEAT_SPOTS as CH4_SEAT_SPOTS, HELD_GAIN
from stories import bay as bay_story
from stories.bay import STORY as BAY_STORY, QUIET as BAY_QUIET
from stories import chapter5
from stories.chapter5 import STORY as CH5_STORY, VISIBLE as CH5_VISIBLE
from stories import north as north_story
from stories.north import STORY as NORTH_STORY, SPOT_KEYS as NORTH_SPOTS, ACT as NORTH_ACT

SPOTS = {}


def spot(key, z, x, y, name, kind='clue', form='', level=0, **extra):
    # Anchor interactions on reachable land, including those drawn over water.
    used = {(s['x'], s['y']) for s in SPOTS.values() if s['z'] == z}
    x, y = min(((a, b) for b, row in enumerate(MAPS[z]['rows']) for a, k in enumerate(row)
                if k in '.,=+' and (a, b) not in used),
               key=lambda q: dist(q, (x, y)))
    SPOTS[key] = dict(id=key, z=z, x=x, y=y, name=name, kind=kind, form=form, level=level, **extra)


bay_story.register(spot)
spot('road', Z('windmill_meadow'), 59, 24, '山路上的鼾声', 'boss', 'snorlax', 5, terrain='grass',
     ally='teddiursa', power=1.4)
spot('tide', Z('room.tide_gym'), *GYM_ROOMS['room.tide_gym']['stage'], '潮汐道馆', 'gym', 'wartortle',
     5, terrain='water', ally='marill', bench=['psyduck'], bench_level=3, power=1.1, badge='浪花徽章')
spot('wind', Z('room.wind_gym'), *GYM_ROOMS['room.wind_gym']['stage'], '牧风道馆', 'gym', 'ampharos', 9,
     terrain='electric', ally='raichu', bench=['flaaffy', 'jolteon'], power=1.0, badge='风铃徽章')
spot(FRAUD, RANCH, 33, 29, '阿响', 'gym_staff', 'zubat', 6, prize=0)
spot(SHEEP, RANCH, 33, 32, '小卷', 'clue', 'mareep')
spot(LAKE_FIRST, LAKE, 7, 23, '水君', 'boss', 'suicune', 10, terrain='water', stand=('ampharos', 14),
     prize=0)
spot(LAKE_NET, LAKE, 31, 32, '被网缠住的拉普拉斯', 'gym_staff', 'murkrow', 7, prize=0)
spot(LAKE_BANK, LAKE, *LAKE_SHORE, '拉普拉斯渡口', 'story', 'lapras')
spot(LAKE_DOCK, LAKE, *LAKE_ISLAND, '返回湖岸', 'story', 'lapras')
# Keep the old place id so that trail progress and results load from existing saves.
z = Z('tide_town')
spot('elite9', z, 23, 32, '隐秘足迹', 'elite', 'persian', 3, terrain='grass', ally=POOLS[z][1],
     hint='一串湿脚印绕到了灯塔后面。', power=.6)
# The lighthouse Ampharos from the prologue. It watches the sea at dusk; reading enough old
# keepsakes explains what it waits for.
spot('lamplight', Z('tide_town'), 31, 34, '灯塔下的电龙', 'story', 'ampharos')
spot('old_photo', Z('room.lighthouse'), 9, 6, '小桌上的旧照片', 'story')
# Keepsakes to read for the lighthouse Ampharos: the lighthouse first, then the photo studio and
# the wreck hold (LAMP_KEY), four rooms in total.
LAMP_KEY = {Z('room.lighthouse'), Z('room.photo_studio'), Z('room.wreck_hold')}
LAMP_ROOMS = LAMP_KEY|{Z('room.windmill'), Z('room.bakery'), Z('room.miner_shelter')}
LAMP = ('年迈的电龙坐在灯塔台阶上，望着沉船湾的方向。尾巴尖的灯一下一下地亮着。',
        '你说起灯塔里的救援日志。电龙转过头，用鼻子碰了碰你的口袋，又回去看海。',
        '它一直盯着太阳，好像在等天黑。',
        '太阳沉进海里。电龙站起来，尾巴上的灯对准了沉船湾：三短，三长，再三短。',
        '电龙靠着你坐下，尾巴上的灯慢慢暗了。它好像没那么着急了。')
LAMP_END = ('远处的海面上，好像有一点光回应了一下。也许只是浪花。'
            '电龙把一枚褪色的救援队徽章放进你手心。背面刻着两个字：白川。')
# Where Snorlax moves once awake, and where Raikou lands in the other storm zones. Used by
# locations() and spacing.battle_cells.
ROAD_AWAKE = (58, 27)
ROAD_WALK_TIME = 2.4
STORM_SPOT = (32, 24)
for row in [
    ('flute', 'windmill_meadow', 33, 19, '磨坊外的竹笛'), ('nest', 'evergreen_wood', 38, 21, '嗡嗡作响的蜂巢'),
    ('spring', 'starfall_lake', 32, 31, '发黑的泉眼'), ('reed', 'tide_town', 30, 26, '芦苇中的小包'),
    ('rock', 'rocky_shore', 30, 24, '松动的岩壁'), ('lamp', 'moonview_cave', 34, 26, '熄灭的矿灯'),
    ('ford', 'starfall_lake', 33, 27, '漂浮的木桶')]:
    key, zid, *rest = row
    spot(key, Z(zid), *rest)
LEGENDS = {
    'raikou': ('雷云下的影子', '雷声刚落，它已经站在了高处。身上的电光把雨丝照得发白。'),
    'entei': ('热浪里的影子', '地面烫得冒烟。炎帝低吼一声，火山灰从它脚边腾了起来。'),
    'suicune': ('泉边的影子', '雨点落在清澈的泉面上。水君踏着水走过来，没有激起一点波纹。'),
    'mew': ('林间的粉色光点', '一团粉色的光绕着你转了一圈。梦幻歪着头，好像在等你说点什么。'),
    'ho-oh': ('晨光里的彩虹', '天边划过一道彩虹。凤王落在灯塔旁，羽毛把晨光染成了金色。'),
}
# A legend's level follows the badge tiers in progression.json (growth.legend_level). Below two
# badges every legend is level 10; from two badges Mew is 14 and Ho-Oh 13, because a level 14
# Ho-Oh left solo players a 33% win rate.
for key, zid, x, y, land in [('raikou', 'windmill_meadow', 26, 26, 'electric'),
                             ('entei', 'red_rock_valley', 52, 19, 'lava'),
                             ('suicune', 'starfall_lake', 26, 35, 'water'),
                             ('mew', 'mist_pines', 29, 27, 'grass'),
                             ('ho-oh', 'tide_town', 26, 29, 'lava')]:
    spot(key, Z(zid), *((42, 29) if key == LAKE_LEGEND else (x, y)), LEGENDS[key][0], 'legend', key,
         10, terrain=land, ally='absol',
         **({'power': {'entei': 2.8, 'mew': 1.6}[key]} if key in ('entei', 'mew') else {}))

# The twin gym that closes chapter one. Suihe leads with Emberstag (Lv 12), Amai takes the second
# seat with a Maplebell. It is always a two-seat battle: in solo play the AI companion fills the
# second seat, as in any cooperative Trial.
# The boost comes from tools/balance_report.py --battles --only=maple: at 3.5 the win rate is
# about 88% solo and 92% together. The two rates move together, so the value protects the
# cooperative floor.
MAPLE_GYM = dict(name='枫桥双人道馆', kind='gym', form='emberstag', level=12, terrain='grass',
                 bench=['nestkeeper', 'tapwren'], bench_level=10, ally='mapleling', ally_level=10,
                 ally_power=1.0, power=3.5, badge='枫叶徽章', duo=True, trainers=(7, 11))
MAPLE_PLACES = {'maple': ('room.maple_gym', *GYM_ROOMS['room.maple_gym']['stage'])}


def install_maple(places=None):
    """Register the twin gym in SPOTS, skipping regions that do not exist. Return the keys added."""
    from world.regions import REGION_INDEX
    done = []
    for key, (rid, x, y) in (places or MAPLE_PLACES).items():
        if rid not in REGION_INDEX:
            continue
        content = dict(MAPLE_GYM)
        name, kind, form = content.pop('name'), content.pop('kind'), content.pop('form')
        level = content.pop('level', 0)
        spot(key, Z(rid), x, y, name, kind, form, level, **content)
        done.append(key)
    return done


install_maple()
# An elite never stands on its first footprint: two more tracks lead to its den, and it must
# appear before it can be challenged. The texts are the second track, the third track, the den,
# the appearance, and the hint shown while the condition for appearing is not met.
TRAIL_TEXT = {
    'elite9': ('脚印在鱼篓旁边转了一圈，篓里少了一条小鱼。', '屋檐上传来轻轻的铃铛声，一闪就不见了。',
               '两个木箱之间的缝隙里，有一条尾巴在慢慢地摇。', '猫老大从箱子后面踱出来，叼着的小鱼掉在了地上。', ''),
}
TRAIL_STAY = (7, 3.5)
TRAIL_COVER = {'elite9': 'TF'}
COMPASS = ['东', '东南', '南', '西南', '西', '西北', '北', '东北']
CH2_STORY = set()
CH2_VISIBLE = set()
FARM_STORY = set()
TOWN_SPOTS = set()


def place_name(z):
    """Name of an outdoor zone or a room; story places can be indoors."""
    return NAMES[z] if 0 <= z < OUTDOORS else ROOMS[z-OUTDOORS][4]


def heading(a, b):
    from math import atan2, pi
    return COMPASS[round(atan2(b[1]-a[1], b[0]-a[0])/(pi/4))%8]


def plan_trail(key):
    """A second mark and then the den, each 8-13 tiles on, off the road and beside cover."""
    from math import atan2, pi
    s = SPOTS[key]
    z = s['z']
    rows = MAPS[z]['rows']
    rng = Random(key)
    avoid = [(t['x'], t['y']) for t in SPOTS.values() if t['z'] == z and t['id'] != key]
    avoid += [(g['x'], g['y'])
              for g in MAPS[z]['gates']]+[(x, y) for x, y, _ in MAPS[z]['buildings']]
    near = TRAIL_COVER.get(key, 'TR')
    def cover(x, y):
        return sum((rows[y+dy][x+dx] in 'TR~')+2*(rows[y+dy][x+dx] in near) for dx in (-1, 0, 1)
                   for dy in (-1, 0, 1))
    points = [(s['x'], s['y'])]
    bearing = rng.uniform(-pi, pi)
    for _ in range(2):
        px, py = points[-1]
        best = None
        for y in range(3, len(rows)-3):
            for x in range(3, len(rows[0])-3):
                d = dist((x, y), (px, py))
                if rows[y][x] not in '.,' or not 8 <= d <= 13 or cover(x, y) < 3:
                    continue
                if min(dist((x, y), q) for q in avoid+points) < 5:
                    continue
                walk = route(center(px, py), center(x, y), z, True)
                if not walk or len(walk) > 2.2*d+4:
                    continue
                turn = abs((atan2(y-py, x-px)-bearing+pi)%(2*pi)-pi)
                score = cover(x, y)-2.2*turn+rng.random()
                if not best or score > best[0]:
                    best = (score, (x, y))
        points.append(best[1])
        bearing = atan2(best[1][1]-py, best[1][0]-px)
    return points


# Leftovers of an earlier chapter four in the misty woods. They stay hidden until that chapter is
# rebuilt.
LEFTOVERS = {'gear1', *CH4_LEFT}

TRACKS = [[key, name, Z(a), Z(b)] for key, name, a, b in [
    ['bay', '潮汐暗道', 'shipwreck_bay', 'starfall_lake'],
    ['bridge', '山脊石桥', 'north_wind', 'red_rock_valley'],
    ['road', '牧场山径', 'windmill_meadow', 'ranch'],
    ['village', '褪色的古道', 'red_rock_valley', 'mist_pines'],
    ['school', '放学小路', 'mist_pines', 'windmill_meadow'],
    ['rock', '穿岩隧道', 'rocky_shore', 'moonview_cave'],
    ['lamp', '矿灯小径', 'moonview_cave', 'north_wind'],
    ['ford', '浅水航道', 'starfall_lake', 'white_sand']]]

SHARE_WORD = {0.5: '一半'}


def share_rule():
    """The rule printed under the battle result."""
    if not BENCH_SHARE:
        return '只有上场的伙伴拿经验，没上场的不加。'
    part = SHARE_WORD.get(BENCH_SHARE, '%d%%'%round(BENCH_SHARE*100))
    return '上场的伙伴拿全额经验，队伍里没上场的拿'+part+'「跟队经验」。'


# Each loss against a story boss or gym leader lowers its own health a little, so repeated
# attempts get through. A win resets the count, which is not saved. Skarmory has its own version
# (north_site).
EASE, EASE_FLOOR = .88, .55
EASE_LINE = '对方也累了，再来一次会容易一点。'

NO_XP = {'loss': '没有打赢，这场不加经验。', 'draw': '平手，这场不加经验。', 'error': '连接中断，这场不算。',
         'repelled': '水君自己退走了，没有分出胜负，这场不加经验。',
         'duel': '劲敌对战是切磋，不加经验。', 'rematch': '先赢下原道馆，这场复赛才算数，不加经验。'}


def growth_row(n, before, after, fought, lead):
    """What one battle did to a partner. bar = [exp, level start, level need] before and after;
    the client draws the experience bar from it.
    """
    def mark(m):
        return [m.get('xp', 0), m.get('floor', m.get('xp', 0)), m.get('next')]
    return dict(slot=n, key=after.get('key'), old=before['form'], form=after['form'],
                prior=before['level'], level=after['level'], gained=after['xp']-before['xp'],
                fought=fought, lead=lead, levelled=after['level'] > before['level'],
                evolved=after['form'] != before['form'], capped=after.get('next') is None,
                shiny=bool(after.get('shiny')), bar=mark(before)+mark(after))


def cap_hint(rows, cap):
    """A note shown when a partner is held back by the level cap."""
    if not any(r['capped'] for r in rows):
        return ''
    if cap >= CHAMPION_CAP:
        return '已到最高等级 Lv.%d。'%cap
    return '已到等级上限 Lv.%d：再拿一枚徽章（或通过四天王）才能继续升级。'%cap


def result_id():
    """Result id. The client plays each evolution ceremony once per id, even after a reconnect. It
    never touches the random stream used by battles.
    """
    return secrets.token_hex(6)


DUEL = dict(id='duel', kind='duel', name='劲敌对战')
DUELS = {'duel': DUEL}
DUEL_COOLDOWN = 30


def plain_duel(invite):
    # A casual rival duel in the field, not one of the story duels at the root bridge or the iron
    # bridge.
    return invite['id'] == 'duel' and not invite.get('rival2') and not invite.get('rival3')


SKILLS = {'rock': '碎岩', 'lamp': '照明', 'ford': '渡水', 'reed': '寻物'}
TRAILS = {k: plan_trail(k) for k, v in SPOTS.items() if v['kind'] == 'elite'}
CLUES = {
    'flute': '吹一下，山路那边的鼾声就停一阵。',
    'nest': '蜂巢里挤满了幼虫。树下的蜂群朝这边飞了过来。',
    'spring': '捞起泉眼里的废网。水底有一枚浅蓝色的脚印。',
}
STEPS = {'bay': list(bay_story.SITES), 'school': [], 'bridge': ['north_rope', 'stone', 'timber'],
         'village': [], 'road': ['flute']}
DETAIL = {
    'road': '它在山口睡熟了。磨坊方向传来一声短笛。',
    'tide': '馆主海音合上潮汐表。「先别急着出招。听，潮水在往回涨。」',
    'wind': '风铃一下子全响了。馆主铃野从草垛上跳下来。「牧场的风不会停。三只轮流上，你接得住吗？」',
    'maple': '便当的香味一直飘到道馆门口。双胞胎馆主一人捧着一只饭盒走出来。'
            '「两个人吃饭才香。」姐姐阿穗说。「所以我们只收两个人一起来的挑战者。」弟弟阿麦接上。',
}
GYM_DIALOGUE = {
    'tide': [('海音', '我小时候在码头替船家看潮。有人听见浪大就慌，我反倒怕它突然安静。'),
             ('海音', '我想让镇上的孩子都学会看水，也学会等伙伴准备好。来，听听这场对战的潮声。')],
    'wind': [('铃野', '我拿过一回牧场接力第一。奖杯呢？拿去垫歪草垛了，正合适。'),
             ('铃野', '我更想看看，风都变了，你们还能不能接住彼此的步子。')],
    'maple': [('阿穗', '小时候店里再忙，阿麦也会把最好吃的那口留给我。我就想，打双打也该这样。'),
              ('阿麦', '她是说，我以前总抢先上场。今天我们带了两份便当，也留了两个挑战席。')],
    'sandstone': [('宿岩', '年轻时我打碎过馆里最大的一块试石，得意了整整一年。后来才看懂，裂纹早就在那儿。'),
                  ('宿岩', '我现在教的是先看清，再出手。别急着证明你有多大力气。')],
    'deepwood': [('苔衣', '我把第一枚徽章挂在苗圃里了。刚来的伙伴听见金属响会害怕，后来倒常趴在它下面睡觉。'),
                 ('苔衣', '我希望来到这儿的伙伴，连说“今天不想打”也可以。你和伙伴都准备好了，再来吧。')],
    'fog_gym': [('雾见', '小时候我以为钟走得准，就能让该回来的人都赶上最后一班船。后来修了半辈子钟，才知道有些等待没法催。'),
                ('雾见', '这里的伙伴都是自己走进来的。我想让它们随时也能自己走出去。对战时，你会替谁做决定？')],
    'canyon_gym': [('岚', '我曾经为了追一道闪电，把观测本落在崖顶。回来一看，搭档还在原地替我压着纸。'),
                   ('岚', '我要把峡谷里每条安全的路都记下来。今天先看看雷声响起来时，你会不会留心身边的伙伴。')],
    'tide_rematch': [('海音', '你上回赢了以后，我把那天的潮位圈了起来。'),
                     ('海音', '今天是另一种潮。这回不发徽章，试试看你能听出多少不同。')],
    'wind_rematch': [('铃野', '我把风铃挂高了一格，旧节拍已经不管用了。'),
                     ('铃野', '上次是你跟着风跑。这回来试试让风跟着你。')],
}

ROAD_TRAINERS = {
    'road_trainer_xiaoshu': ('windmill_meadow', 36, 30, '小树', 6, '我跟风车比谁先转晕。输了三次，还是没学会它那招。'),
    'road_trainer_ayan': ('rocky_shore', 27, 24, '阿砚', 9, '我把石头排成一条路，回头一看，我的伙伴全给搬回去了。'),
    'road_trainer_luxi': ('white_sand', 30, 24, '鹭汐', 8, '朋友都在练第一招。我先练收招，省得一兴奋又打翻自己的水壶。'),
}
for key, (zone, x, y, name, look, line) in ROAD_TRAINERS.items():
    spot(key, Z(zone), x, y, name, 'story', trainer=look)
    DETAIL[key] = line

# Keepsakes are kept per trainer, unique by id, and saved in data.keepsakes.
KEEPSAKE_LIMIT = 40

# The journal line written after the first win. Elites, gyms and legends each get their own.
AFTER = {
    'tide': '海音把浪花徽章放进你手心。「下回涨潮的时候，再来听听。」',
    'wind': '铃野摘下一枚风铃徽章。「风会记住你的。下次换我去找你。」',
    'maple': '阿穗和阿麦一人一边，把枫叶徽章放进你们手心。「第一枚双人徽章，要两个人一起收好。」'
            '「饭凉了就不香了，记得常回来。」',
    'raikou': '雷公仰头长啸，雷光一闪，它已经站在了远处的山脊上。',
    'entei': '炎帝看了你很久，地面的热气渐渐散了。',
    'suicune': '水君轻轻点了点泉面，泉水比刚才更清了。',
    'mew': '梦幻咯咯笑着绕你转了一圈，像是玩得很开心。',
    'ho-oh': '凤王展开双翼，一根闪着虹光的羽毛飘落下来。',
}
import sys as _sys
chapter3.register(_sys.modules[__name__])
chapter4.register(_sys.modules[__name__])
chapter5.register(_sys.modules[__name__])
fog_story.register(_sys.modules[__name__])
school_story.register(_sys.modules[__name__])
north_story.register(_sys.modules[__name__])
valley_story.register(_sys.modules[__name__])
SKY = ['晴', '薄雾', '晴', '小雨', '晴', '雷雨']
# Real seconds of each weather. One cycle lasts 45 minutes and is mostly clear; mist, light rain
# and thunderstorms get five minutes each, and light rain only falls in every other cycle
# (RAIN_TURN).
SKY_SPAN = [600, 300, 600, 300, 600, 300]
# What the light-rain slot becomes over four cycles. The heavier shower follows the same rules as
# light rain.
RAIN_TURN = ['小雨', '晴', '阵雨', '晴']


def weather_at(seconds):
    """Position in the weather cycle -> (cycle, slot, weather)."""
    cycle, left = divmod(seconds, sum(SKY_SPAN))
    k = 0
    while left >= SKY_SPAN[k]:
        left -= SKY_SPAN[k]
        k += 1
    return int(cycle), k, RAIN_TURN[int(cycle)%4] if SKY[k] == '小雨' else SKY[k]


# Raikou only comes during a thunderstorm, and each storm has a 20% chance.
RAIKOU_CHANCE = .2
STORM_ROLL = 'storm-roll'
ENTEI_CHANCE = .2  # Entei: rolled once per clear spell, after the village story is finished
SUN_ROLL = 'sun-roll'
SKY_START = 160  # A new save starts at 08:00, right at the start of the first clear spell
TEMPER = ['好奇', '谨慎', '悠闲', '活泼']


def traits(m):
    return {k: m[k] for k in ('size', 'nature', 'shiny') if k in m}


# Result rule for the battle that only the starter fights (chapter four).
STARTER_ONLY_RULE = '这一战只有初始伙伴上场，经验只给它。'

# Staff battle records use the same per-player diary as leaders, without adding story goals.
GYM_STAFF = {}
for leader, room, terrain, crew in (
    ('tide', 'room.tide_gym', 'water', [('汐汐', 'krabby', 4, '别急着往水里冲。先看钟，再听铃，水会告诉你走哪边。')]),
    ('wind', 'room.wind_gym', 'electric', [('禾声', 'mareep', 7, '我的羊听得出哪只风铃松了。你可别让它听出你在紧张。'),
                                      ('小蓬', 'flaaffy', 8, '我今天练的是先笑再出招。好了，现在少出一招也值了！')]),
    ('maple', 'room.maple_gym', 'grass', [('米栗', 'tapwren', 9, '便当剩最后一盒，别争。赢了我，你们一人一半。'),
                                    ('栖舟', 'nestkeeper', 11, '我有个坏习惯，搭档说等一等，我就想抢先。今天改给你看。')]),
    ('sandstone', 'room.sandstone_gym', 'sand',
     [('砾青', 'dunemole', 12, '踩过石板的声音很诚实。你重心在哪儿，我一听就知道。'),
                                            ('岑石', 'dunedelver', 14, '馆主说我太急。你数到三我再出手……一、二，三！')]),
    ('deepwood', 'room.deepwood_gym', 'grass',
     [('苔米', 'skiploom', 12, '别踩我刚补好的小苗。对战输了可以再来，小苗可没有第二条命。'),
                                          ('柚枝', 'barkling', 14, '我每天记下伙伴肯不肯上场。今天它在本子上盖了三个爪印。')]),
    ('fog_gym', 'room.fog_gym', '', [('乌白', 'xatu', 16, '我守门也修钟。今天钟慢两分，但我出手可没跟着慢。'),
                                ('阿檐', 'lanternshade', 18, '钟台陪练阿檐。要是听见铃响了，就当是我给你加油。')]),
    ('canyon_gym', 'room.gorge_gym', 'electric',
     [('岳听', 'electrode', 19, '雷到之前会先起风。对战也一样，总有人先露出一点破绽。'),
                                             ('飞砾', 'dodrio', 21, '我的嘟嘟利有三个主意。要不你来看看，今天是谁说了算？')]),
):
    for n, ((name, form, level, line), (x, y)) in enumerate(
            zip(crew, GYM_ROOMS[room]['checkpoints'])):
        key = f'gym_staff:{leader}:{n}'
        GYM_STAFF[key] = dict(id=key, z=Z(room), name=name, line=line, form=form, level=level,
                              kind='gym_staff', leader=leader, x=x, y=y-1, look=[7, 9][n],
                              terrain=terrain, prize=8)


class Expedition(Release):
    def init_journey(self, seed):
        self.eco = Random(seed)
        self.party = [[0], [0]]
        for p in self.players:
            p.update(shiny=False, scale=1)
        self.flags = {}
        self.seen = [{}, {}]
        self.log = [['在潮汐镇领到了'+FORMS[b[0]['key']]+'。'] for b in self.books]
        self.stats = [dict(wins=0, losses=0, duels=0, coops=0, rescues=0, battles=0)
                      for _ in range(2)]
        self.panel = [None, None]
        self.offline = [False, False]
        self.invite = None
        # After a rival invitation is declined or expires, a new one waits 30 seconds. The client
        # hides the action button by the same value (duelWait).
        self.duel_cool = 0
        self.markers = [None, None]
        self.next_ai = 48
        self.sky_step = -1
        self.storm_rng = Random(seed)
        self.entei_near = False
        self.sky = '晴'
        self.tide = False
        self.visited = [[9], [9]]
        self.busy_sites = set()
        self.tries = {}  # Place -> consecutive losses
        self.ticket = 0
        self.ambush = {}
        # Only read from old saves: when the bridge would have been finished (north_load)
        self.build_at = 0
        self.road_move = None
        self.next_search = [0, 0]
        self.lurk = [None, None]
        self.staff_approach = [None, None]
        self.staff_retry = [{}, {}]
        self.keepsakes = [[], []]
        self.init_release()
        self.start_weather()
        for m in self.wild.values():
            self.give_traits(m)

    def give_traits(self, m):
        m.update(size=self.eco.choice([.82, .94, 1, 1, 1, 1.12, 1.22]),
                 nature=self.eco.choice(TEMPER), shiny=self.eco.randrange(128) == 0)

    def record(self, i, line):
        self.log[i].append(line)
        self.log[i] = self.log[i][-100:]

    def keep(self, i, key, title, text, **extra):
        """Write a keepsake page. The same id keeps its position and is overwritten. Return the
        page.
        """
        book = self.keepsakes[i]
        page = dict(id=key, title=title, text=text, at=round(self.now, 1), **extra)
        for n, old in enumerate(book):
            if old.get('id') == key:
                book[n] = page
                return page
        book.append(page)
        del book[:-KEEPSAKE_LIMIT]
        return page

    def keepsake(self, i, key):
        return next((p for p in self.keepsakes[i] if p.get('id') == key), None)

    def partner_name(self, i):
        return self.players[1-i].get('name') or ('同伴' if self.solo else '好友')

    def badge_count(self, i):
        """Badges held: every place with a badge that `seen` records as won."""
        return sum(1 for k, s in SPOTS.items() if s.get('badge') and self.seen[i].get(k) == '胜利')

    def level_cap(self, i):
        return level_cap(self.badge_count(i), bool(self.seen[i].get('champion')))

    def refresh_caps(self, i):
        """A new badge can raise the level cap, so recompute the experience each partner needs
        next.
        """
        cap = self.level_cap(i)
        self.books[i] = [capped(m, cap) for m in self.books[i]]

    def spot_level(self, i, s):
        """Level of a place. Legends follow the trainer's badge tier (growth.legend_level)."""
        if s.get('kind') == 'legend':
            return legend_level(s['id'], s['level'], self.badge_count(i))
        return s['level']

    def story_claimed(self, i, key):
        return 'caught:'+key in self.seen[i] or any(m.get('bond') == key for m in self.books[i])

    def shared_story_claimed(self, key):
        if key == LAKE_LAPRAS and key in self.flags:
            return True
        if key == bay_story.GYARADOS and bay_story.JOINED in self.flags:
            return True
        return any(self.story_claimed(i, key) for i in range(len(self.books)))

    def add_mon(self, i, m, source='gift', rare=False):
        """Add a partner to the book. source is throw, fish, befriend or gift. Everything except a
        throw, whose ball animation shows its own reward, also goes into `gains` so that the
        client opens the same reward dialog.
        """
        m = capped(m, self.level_cap(i))
        self.books[i].append(m)
        n = len(self.books[i])-1
        if len(self.party[i]) < 6:
            self.party[i].append(n)
        self.record(i, ('异色 · ' if m.get('shiny')
                        else '')+FORMS[m['form']]+('加入队伍' if n in self.party[i] else '传送到电脑箱'))
        if source != 'throw' and hasattr(self, 'gains'):
            self.gain_serial += 1
            book = self.books[i]
            # [serial, time, form, level, shiny, new species, sent to the box, book size, source,
            # rare]
            self.gains[i] = [self.gain_serial, self.now, m['form'], m['level'],
                             bool(m.get('shiny')), sum(b['key'] == m['key'] for b in book) == 1,
                             n not in self.party[i], len(book), source, bool(rare),
                             partner_rarity(m['form'], 5 if rare else None)]

    # How many partner indexes each operation takes: [op, n], or [op, a, b] for a swap or a
    # replacement.
    TEAM_ARGS = {'auto': 0, 'box': 1, 'up': 1, 'down': 1, 'in': 1, 'lead': 1, 'swap': 2,
                 'replace': 2}

    def manage(self, i, v):
        """Arrange the team. v is [op, index..., (team as the client saw it)], or ['auto'] /
        ['auto', team].
        The optional last item is the order on screen when the player acted. If it no longer
        matches, the whole request is dropped, so a double tap, a resend or a stale panel takes
        effect only once.
        The team always keeps 1 to 6 distinct partners, and the one that follows the trainer
        (slot) is always the first.
        """
        if not isinstance(v, list) or not v:
            return
        # Release operations carry a list of indexes; see release.py.
        if v[0] in ('release', 'quote'):
            return self.release(i, v)
        team = self.party[i]
        book = self.books[i]
        op = v[0]
        size = self.TEAM_ARGS.get(op) if isinstance(op, str) else None
        if size is None or len(v) not in (size+1, size+2):
            return
        ids = v[1:size+1]
        if not all(type(n) is int and 0 <= n < len(book) for n in ids):
            return
        # A released partner is no longer in the book, so nothing may touch it.
        if any(book[n].get('released') for n in ids):
            return
        if len(v) == size+2 and v[-1] != team:
            return
        if op == 'auto':
            ordered = sorted(self.kept(i),
                             key=lambda n: (book[n]['level'], sum(CATALOG[book[n]['form']][3:6])),
                             reverse=True)
            team[:] = ordered[:6]
        else:
            n = ids[0]
            if op == 'box' and n in team and len(team) > 1:
                team.remove(n)
            elif op == 'up' and n in team and team.index(n):
                # Swap with the partner in front.
                j = team.index(n)
                team[j-1], team[j] = team[j], team[j-1]
            elif op == 'down' and n in team and team.index(n) < len(team)-1:
                j = team.index(n)
                team[j], team[j+1] = team[j+1], team[j]
            elif op == 'in' and n not in team:
                if len(team) >= 6:
                    return self.notice(i, '队伍已满，先选一只换下来。')
                team.append(n)
            elif op == 'lead' and n in team:
                team.remove(n)
                team.insert(0, n)
            elif op == 'swap' and n in team and ids[1] in team and n != ids[1]:
                a, b = team.index(n), team.index(ids[1])
                team[a], team[b] = team[b], team[a]
            elif op == 'replace' and n not in team and ids[1] in team:
                # Box partner n takes the exact position of ids[1], which goes to the box.
                team[team.index(ids[1])] = n
            else:
                return
        self.sync_lead(i)

    def sync_lead(self, i):
        """The first partner in the team is the one that walks along and opens a battle; both read
        `slot`.
        """
        team = self.party[i]
        mon = self.books[i][team[0]]
        self.players[i].update(slot=team[0], lead=mon['form'], shiny=mon.get('shiny', False),
                               scale=mon.get('size', 1))

    def clean_party(self):
        """Repair the team after loading: drop duplicates and invalid indexes, fall back to the
        starter when it is empty, and point the follower at the first partner again.
        """
        self.migrate_lake_claims()
        self.migrate_bay()
        self.clean_release()
        for i in range(2):
            book = self.books[i]
            seen = []
            for n in self.party[i] if isinstance(self.party[i], list) else []:
                # A released partner cannot stay in the team. The starter cannot be released, so
                # the [0] fallback is always valid.
                if (type(n) is int and 0 <= n < len(book) and n not in seen
                    and not book[n].get('released')):
                    seen.append(n)
            self.party[i] = seen[:6] or [0]
            if (self.players[i].get('slot') != self.party[i][0]
                or self.players[i].get('lead') != book[self.party[i][0]]['form']):
                self.sync_lead(i)

    def suggested(self, i, key):
        s = SPOTS[key]
        return suggest(self.books[i], [s['form']]+s.get('bench', []), pool=self.kept(i))

    def eases(self, site):
        return (site.get('kind') in ('boss', 'gym', 'gym_staff') and not site.get('stand')
                and site.get('id') != 'north_bird')

    def eased(self, site):
        n = self.tries.get(site.get('id'), 0)
        if not n or not self.eases(site):
            return site
        return dict(
            site, power=round(site.get('power', POWER[site['kind']])*max(EASE_FLOOR, EASE**n), 3))

    def helped(self, key):
        return key in self.flags or (key == 'bay' and any(n in self.flags for n in STEPS['bay']))

    def road_ready(self):
        return 'road' in self.flags and self.road_move is None

    def start_road_move(self, i=None, wait_for_result=False):
        if self.road_move is None:
            self.road_move = dict(start=None if wait_for_result else self.now,
                                  deadline=self.now+10, seats=[])
        move = self.road_move
        if i is not None and i not in move['seats']:
            move['seats'].append(i)
        if move['start'] is None and not wait_for_result:
            move['start'] = self.now

    def close_road_result(self, i):
        if self.road_move is None:
            self.tide_open(i, 'meadow_result')
        else:
            self.start_road_move(i)

    def tick_road_move(self):
        move = self.road_move
        if move is None:
            return
        if move['start'] is None:
            if self.now >= move['deadline']:
                move['start'] = self.now
            return
        if self.now-move['start'] < ROAD_WALK_TIME:
            return
        self.road_move = None
        self.flags['road'] = '卡比兽走到路边睡着了。'
        self.want_save = True
        self.announce('卡比兽在路边睡着了，通往牧场的道路开放了。')
        for i in move['seats']:
            if (self.players[i]['region'] == Z('windmill_meadow') and not self.fights[i]
                and not self.results[i]):
                self.tide_open(i, 'meadow_result')

    def open_track(self, key):
        if key == 'road' and self.tide_story['active']:
            return self.road_ready()
        return key in self.flags

    def start_weather(self):
        h = self.life.hour(self.now)
        self.tide = int(h)%6 < 3
        cycle, k, sky = weather_at(self.life.offset+self.now-SKY_START)
        # Suicune only appears in rain. Once Lapras is safe, walking near the dock or the island
        # brings rain, so nobody waits for the weather (see lake_waiting).
        wet = self.lake_waiting()
        step = (cycle*len(SKY)+k, wet)
        if step == self.sky_step:
            return
        self.sky_step = step
        self.sky = '小雨' if wet and sky not in LAKE_RAIN else sky
        if self.sky == '雷雨' and self.raikou_comes(cycle):
            self.storm_zone = STORM_ZONES[cycle%len(STORM_ZONES)]
        else:
            self.storm_zone = -1
        # Entei stays away until the village story is over, so that it does not stand in the
        # middle of it.
        self.entei_near = (self.sky == '晴' and 'village' in self.flags
                           and self.legend_comes(SUN_ROLL, step[0], ENTEI_CHANCE))

    def raikou_comes(self, cycle):
        return self.legend_comes(STORM_ROLL, cycle, RAIKOU_CHANCE)

    def legend_comes(self, roll, span, chance):
        """Whether a legend comes in this weather slot. Rolled once per slot and saved, so
        restarting the game does not roll again.
        """
        last, _, came = str(self.flags.get(roll, '')).partition(':')
        if last != str(span):
            came = '1' if self.storm_rng.random() < chance else '0'
            self.flags[roll] = str(span)+':'+came
            self.want_save = True
        return came == '1'

    def visible_spot(self, s):
        k = s['id']
        if self.roadworks and k in LEFTOVERS:
            return False
        if k in CH2_VISIBLE:
            return self.ch2_visible(k)
        if k in FARM_STORY:
            return self.farm_visible(k)
        if k in VALLEY_SPOTS:
            return self.valley_visible(k)
        if k in TOWN_SPOTS:
            return self.town_visible(k)
        if k in CH3_STORY:
            return self.ch3_visible(k)
        if k in CH4_STORY:
            return self.ch4_visible(k)
        if k in FOG_SPOTS:
            return self.fog_visible(k)
        if k in CH5_STORY or k in CH5_VISIBLE:
            return self.ch5_visible(k)
        if k in SCHOOL_SPOTS:
            return self.school_visible(k)
        if k in NORTH_SPOTS:
            return self.north_visible(k)
        if k in LAKE_SITES or k == LAKE_LEGEND and self.tide_story['active']:
            return self.tide_story['active'] and self.lake_visible(k)
        if k == 'old_photo':
            return self.tide_story['active']
        if k == 'lamplight' and self.lake_dragon_here():
            return False
        if k in BAY_STORY:
            return self.bay_visible(k)
        if k == 'lamplight':
            return self.tide_story['active'] or 15 <= self.life.hour(self.now) < 21
        if s['kind'] == 'legend':
            return {'raikou': self.sky == '雷雨', 'entei': self.entei_near
                    and not self.life.night(self.now),
                    'suicune': 'spring' in self.flags and self.sky in ('小雨', '阵雨', '雷雨'),
                    'mew': self.life.night(self.now) and 'school' in self.flags,
                    'ho-oh': 'bay' in self.flags and 'road' in self.flags
                    and 6 <= self.life.hour(self.now) < 12, 'elderheart': self.ch3_legend_ready(),
                    'thundrel': self.ch5_legend_ready()}[k]
        return True

    def locations(self, z):
        out = []
        for s in SPOTS.values():
            k = s['id']
            if (self.storm_zone if k == 'raikou' else s['z']) != z or not self.visible_spot(s):
                continue
            point = dict(s)
            if k in FARM_STORY:
                out.append(self.farm_point(point))
                continue
            if k in FOG_SPOTS:
                out.append(self.fog_spot(point))
                continue
            if k == 'hall_keeper':
                point.update(self.ch4_host())
            if k in SCHOOL_SPOTS:
                out.append(self.school_spot(point))
                continue
            if k in BAY_STORY:
                out.append(self.bay_point(point))
                continue
            if k in NORTH_SPOTS:
                out.append(self.north_point(point))
                continue
            if k in VALLEY_SPOTS:
                out.append(self.valley_spot(point))
                continue
            if k == LAKE_NET:
                point.update(kind='story', form='lapras', label='废网')
            if k == LAKE_FIRST:
                point.update(kind='story')
            if k == LAKE_BANK:
                point['rainbow'] = self.lake_bow()
            if (k in (FRAUD, SHEEP) and not self.ranch_visible(k)
                and not (k == FRAUD and self.ranch_run)):
                continue
            if k == FRAUD:
                # call: an exclamation mark over his head while he has something to say.
                point.update(kind='story', form='', trainer=8,
                             call=FRAUD not in self.flags and
                             (RANCH_CHOICE not in self.flags or RANCH_EVIDENCE in self.flags))
                flee = self.ranch_running()
                if flee:
                    point['flee'] = flee
            if k == SHEEP and FRAUD in self.flags and not self.ranch_stay:
                point.update(x=SHEEP_HOME[0], y=SHEEP_HOME[1])
            if k == 'raikou' and z != s['z']:
                point.update(x=STORM_SPOT[0], y=STORM_SPOT[1], z=z)
            if k == 'road' and k in self.flags:
                if self.road_move is not None:
                    start = self.road_move['start']
                    progress = 0 if start is None else min(1, (self.now-start)/ROAD_WALK_TIME)
                    point.update(x=s['x']+(ROAD_AWAKE[0]-s['x'])*progress,
                                 y=s['y']+(ROAD_AWAKE[1]-s['y'])*progress,
                                 roadMoving=True, roadWalking=start is not None)
                else:
                    point.update(x=ROAD_AWAKE[0], y=ROAD_AWAKE[1])
            if k == 'spring' and self.tide_story['active']:
                point['lakeSpring'] = 'clear' if LAKE_NET in self.flags else 'dark'
                out.append(point)
                continue
            if k in self.flags and s['kind'] == 'clue' and k not in SKILLS:
                if k != 'nest' or self.ambush.get(z, 0) <= self.now:
                    continue
            out.append(point)
        if z == LAKE and self.lake_dragon_here():
            out.append(dict(id=LAKE_DRAGON, name='电龙', label='电龙', kind='story', form='ampharos',
                            z=z, level=0, x=DRAGON_SPOT[0], y=DRAGON_SPOT[1]))
        return out

    def elite_week(self):
        return self.life.day(self.now) // 7

    def elite_captured_this_week(self, key):
        return self.flags.get('elite-week:'+key) == self.elite_week()

    def trail_stage(self, i, key):
        """0 first footprint, 1-2 following, 3 den found, 4 revealed. Older saves reveal what was
        seen.
        Footprints belong to the map, so both trainers share the furthest progress; otherwise the
        two halves of a merged couch screen would disagree. Older saves whose progress had split
        line up here as well. Catching the creature clears both sides (see finish_trial).
        """
        def stage(seen):
            if 'trail:'+key in seen:
                return seen['trail:'+key]
            return 4 if key in seen else 0
        return max(stage(seen) for seen in self.seen)

    def spots_for(self, i, z):
        out = []
        for s in self.locations(z):
            # A gym and its rematch share one arena; each trainer sees the one their own results
            # call for.
            gym = s['id'].removesuffix('_rematch')
            if gym in ('tide', 'wind') and (s['id'] == gym) == (self.seen[i].get(gym) == '胜利'):
                continue
            # Some marks and the faceless figures are visible to one trainer only.
            if s['id'] in CH4_SEAT_SPOTS and not self.ch4_seat_visible(i, s['id']):
                continue
            # While the pair is separated in the misty woods, each trainer can reach only one
            # meeting.
            if s['id'] in FOG_SPOTS and not self.fog_seat_visible(i, s['id']):
                continue
            if s['kind'] == 'elite':
                k = s['id']
                if self.elite_captured_this_week(k):
                    continue
                n = self.trail_stage(i, k)
                x, y = TRAILS[k][min(n, 2)]
                s = dict(s, x=x, y=y, stage=n)
                if n < 4:
                    s.update(form='', level=0)
                    for f in ('power', 'ally', 'terrain', 'bench', 'bench_level'):
                        s.pop(f, None)
                # Footprints stay off the journal list. The trainer finds them on the ground.
                s['hidden'] = n < 4
            elif s['kind'] == 'legend':
                s = dict(s, hidden=s['id'] not in self.seen[i], level=self.spot_level(i, s))
            out.append(s)
        out.extend(self.north_acts(i, z))
        return out

    def nearest(self, i, key):
        p = self.players[i]
        return next((s for s in self.spots_for(i, p['region']) if s['id'] == key), None)

    def visit(self, i, key):
        s = self.nearest(i, key)
        # The mountain action button works underfoot and at once, without stopping the walk.
        if key == NORTH_ACT:
            return self.north_touch(i, key)
        if not s:
            return self.notice(i, '刚才的动静消失了。')
        if s.get('roadMoving'):
            return self.notice(i, '卡比兽正在让开道路。')
        if key == FRAUD and FRAUD in self.flags:
            return self.notice(i, '阿响和小芒头也不回地跑了。')
        p = self.players[i]
        dest = center(s['x'], s['y'])
        if s['kind'] == 'elite' and s['stage'] < 4 and dist(p['pos'], dest) > 120:
            bearing = heading(p['pos'], dest)
            return self.notice(i, '痕迹在你的'+bearing+'边，走到附近后自己找。')
        self.stop(i)
        # reach: a partner in the water can be reached from more than two cells away (see
        # bay_point).
        if dist(p['pos'], dest) <= s.get('reach', 46)-4:
            return self.inspect(i, key)
        # Stand beside the discovery, leaving its sprite and the trainer visible.
        choices = [center(x, y) for x, y in neighbours(s['x'], s['y'])
                   if clear(center(x, y), p['region'], self.walls(i, p['region']))
                   and (x == s['x'] or y == s['y'])]
        if not choices and s.get('reach'):
            choices = [q for q in (center(x, y) for x in range(s['x']-2, s['x']+3)
                                   for y in range(s['y']-2, s['y']+3))
                       if dist(q, dest) <= s['reach']-6
                       and clear(q, p['region'], self.walls(i, p['region']))]
        if choices:
            dest = min(choices, key=lambda q: dist(q, p['pos'])-15*(q[1] > dest[1]))
        self.paths[i] = route(p['pos'], dest, p['region'], travel=True,
                              blocked=self.walls(i, p['region']))
        if self.paths[i]:
            self.walk_to[i] = (dest, ('spot', key))

    def inspect(self, i, key):
        s = self.nearest(i, key)
        if not s or dist(self.players[i]['pos'], center(s['x'], s['y'])) > s.get('reach', 46):
            return self.notice(i, '这里已经没有动静了。')
        if key in BAY_QUIET:
            return self.bay_inspect(i, key)
        if key in NORTH_SPOTS and self.north_touch(i, key):
            return
        if key in TOWN_SPOTS:
            return self.town_touch(i, key)
        if key == 'road' and self.tide_story['active'] and 'meadow_met' not in self.flags:
            self.flags['meadow_met'] = '发现卡比兽挡住去牧场的路。'
            self.want_save = True
        # Desks, the swing and the bell in the old school react on the spot, without a dialogue.
        if key in SCHOOL_SPOTS and self.school_touch(i, key):
            return
        if key not in self.seen[i]:
            self.seen[i][key] = s['name']
            self.record(
                i, '在'+place_name(self.players[i]['region'])+'发现了'+(
                    s['hint'] if s['kind'] == 'elite' else s['name']))
        if s['kind'] == 'elite' and s['stage'] < 4:
            # Each mark points to the next one. The trainer still has to walk there and look.
            # The den (3) writes progress too. Progress is shared, so the friend may walk straight
            # to the den; with seen[key] but no trail key, trail_stage would read it as an old
            # save and skip the wait.
            self.seen[i]['trail:'+key] = s['stage']+(s['stage'] < 3)
        if key in BAY_STORY:
            return self.bay_inspect(i, key)
        self.ticket += 1
        self.panel[i] = (key, self.ticket)
        if key in FARM_STORY:
            self.farm_met(i, key)
        if key in FOG_SPOTS:
            self.fog_inspected(i, key)
        if key in NORTH_SPOTS:
            self.north_inspected(i, key)
        if key in VALLEY_SPOTS:
            self.valley_inspected(i, key)

    def actions(self, i):
        key, ticket = self.panel[i]
        if key in LAKE_STORY and self.tide_story['active']:
            return self.lake_point(i, key, ticket)
        if key in RANCH_STORY:
            return self.ranch_point(i, key, ticket)
        if key in FOG_STORY:
            return self.fog_point(i, key, ticket)
        if key in SCHOOL_STORY:
            return self.school_point(i, key, ticket)
        if key in FARM_STORY:
            return self.farm_panel(i, key, ticket)
        if key in TOWN_SPOTS or key == 'sprout_band':
            return self.town_panel(i, key, ticket)
        if key in VALLEY_STORY:
            return self.valley_point(i, key, ticket)
        if key in NORTH_STORY:
            return self.north_panel(i, key, ticket)
        if key in BAY_STORY:
            return self.bay_panel(i, key, ticket)
        if self.tide_story['active'] and (key in STORY_SPOTS or key in DRAGON_SPOTS):
            point = self.tide_point(i, key, ticket)
            return self.bay_lamp_button(point) if key == 'lamplight' else point
        s = SPOTS[key]
        kind = s['kind']
        text = DETAIL.get(key, s.get('hint', CLUES.get(key, '')))
        buttons = []
        add = lambda cmd, label: buttons.append([cmd, label])
        stage = self.trail_stage(i, key) if kind == 'elite' else 4
        if key in CH2_STORY:
            return self.ch2_panel(i, key, ticket)
        if s.get('after') and self.seen[i].get(s['after']) != '胜利':
            # A rematch needs an earlier win at the original gym.
            return dict(ticket=ticket, id=key, title=s['name'],
                        text='先赢下'+SPOTS[s['after']]['name']+'，再来复赛吧。', buttons=[], form=s['form'],
                        level=s['level'])
        if key in CH3_STORY:
            return self.ch3_panel(i, key, ticket)
        if key in CH4_STORY:
            return self.ch4_panel(i, key, ticket)
        if s.get('code') and not self.ch4_code_ok(i):
            return self.ch4_code_panel(i, key, ticket)
        if key in CH5_STORY:
            return self.ch5_panel(i, key, ticket)
        if (self.tide_story['active'] and key in ('tide', 'tide_rematch')
            and self.tide_story['met'] and not self.tide_story['heard'] and self.tide_seen_gym()):
            return dict(ticket=ticket, id=key, title='馆主海音', text='「你们想问灯塔下的电龙吧？」',
                        buttons=[['ask_dragon', '打听电龙的事情']], form='', level=0)
        if self.gym_staff_remaining(i, key):
            return dict(ticket=ticket, id=key, title=s['name'], text=self.gym_staff_notice(i, key),
                        buttons=[], form=s['form'], level=s['level'])
        gated = self.ch5_gate(i, key, ticket)
        if gated:
            return gated
        if key == 'elderheart' and not self.ch3_both(i):
            # Elderheart is checked per trainer: it needs both chapter-three gyms, even if the
            # friend already has them.
            return dict(ticket=ticket, id=key, title=s['name'], text=chapter3.LEGEND_WAIT,
                        buttons=[], form=s['form'], level=self.spot_level(i, s))
        if key == 'lamplight' and self.nearest(i, key):
            read = len(LAMP_ROOMS & self.finds[i])
            if self.seen[i].get('lamplight') == 'done':
                text = LAMP[4]
            elif read < 2 or Z('room.lighthouse') not in self.finds[i]:
                text = LAMP[0]
            elif read < 4 or not LAMP_KEY <= self.finds[i]:
                text = LAMP[1]+'\n（灯塔、照相馆和沉船里的旧物，也许能说明它在等谁。）'
            elif not self.life.night(self.now):
                text = LAMP[2]
            else:
                text = LAMP[3]
                add('stay', '陪它坐一会儿')
            return self.bay_lamp_button(dict(ticket=ticket, id=key, title='电龙', text=text,
                                             buttons=buttons, form='ampharos', level=0))
        if not self.nearest(i, key):
            text = '动静消失了。'
        elif stage < 4:
            lines = TRAIL_TEXT[key]
            pts = TRAILS[key]
            if stage < 3:
                # The panel opens after inspect() has already advanced the trail.
                text = [s['hint'],
                        lines[0]+lines[1]][stage-1]+'　痕迹往'+heading(pts[stage-1], pts[stage])+'去了。'
            elif self.lurk[i] and self.lurk[i][0] == key:
                text = lines[2]+'　你屏住呼吸，一动不动。'
            else:
                text = lines[2]+'　它就在附近。别出声，等它出来。'
                add('wait', '屏息等待')
            return dict(ticket=ticket, id=key, title='追踪足迹' if stage < 3 else '藏身处', text=text,
                        buttons=buttons, form='', level=0, stage=stage)
        elif key == 'nest' and key in self.flags:
            text = '蜂群追来了！快离开巢穴。'
        elif kind == 'clue':
            if key in SKILLS:
                tag = SKILLS[key]
                text = '这里能用上「'+tag+'」。随行伙伴擅长'+ability(self.players[i]['lead'])+'。'
                if key in self.flags:
                    text = '路已经通了。' if key != 'reed' else '只剩几根芦苇。'
                elif tag == ability(self.players[i]['lead']):
                    add('help', tag)
            else:
                add('help', {'spring': '清理泉眼', 'stone': '搬石料', 'timber': '收集木料', 'flute': '拾起竹笛',
                             'glyph0': '拓下碑文', 'glyph1': '拓下碑文', 'glyph2': '拓下碑文',
                             'gear0': '捡起齿轮', 'gear1': '捡起齿轮'}.get(key, '仔细查看'))
        else:
            if kind == 'legend':
                text = LEGENDS[key][1]
            if key in STEPS:
                steps = STEPS[key]
                score = sum(n in self.flags for n in steps)
                if key in self.flags:
                    text = self.flags[key]
                elif key == 'road':
                    if self.life.bags[i]['bread'] >= 1:
                        add('snack', '引开它 · 蜂蜜面包 ×1')
                    if score:
                        add('help', '吹响竹笛')
                elif key == 'stele':
                    # The inscription needs all three rubbings, but the battle is always available
                    # (harder in the sandstorm).
                    if score == len(steps):
                        add('help', '念出三段碑文')
                    elif score:
                        text += '　碑文 '+str(score)+' / '+str(len(steps))
                    else:
                        text += '\n石台边缘刻着一行小字：「碑文在风里。」也许和地面上的石阵有关。'
                elif key == 'clocktower':
                    # The clock hand needs both gears and the repaired keeper, but the battle is
                    # always available.
                    if score == len(steps):
                        add('help', '把指针往回拨一格')
                    elif all(g in self.flags for g in chapter4.GEARS):
                        text += '\n两枚旧齿轮都找到了。修船坊的阿岸也许修得好。'
                    elif score:
                        text += '　齿轮 '+str(score)+' / 2'
                    else:
                        text += '\n钟面后面少了两枚齿轮。听说一枚掉进了运河，一枚被雾林里的伙伴叼走了。'
                elif score:
                    text += '　已找到 '+str(score)+' / '+str(len(steps))
            if s['form']:
                lead = self.players[i]['lead']
                text += '\n首发'+FORMS[lead]+'对它'+verdict(lead, s['form'])+'：'+advice(
                    lead, s['form'])+'。'
            if not s['form']:
                pass  # Travellers who only talk: no battle and no team advice
            elif key not in self.busy_sites:
                if len(self.kept(i)) > 1 and self.party[i] != self.suggested(i, key):
                    add('recommend', '推荐编队')
                if s.get('duo'):
                    # The twin gym has no solo option: the AI companion fills the second seat when
                    # the friend is away.
                    add('coop', '和 AI 同伴一起挑战' if self.solo or self.offline[1-i] else '邀请好友一起挑战')
                else:
                    # A cooperative-only battle can only invite; in solo play the AI companion
                    # fills the second seat.
                    if not s.get('coop_only'):
                        add('fight', '独自挑战')
                    # No invitation while the friend has not finished trail A for Thundrel, nor
                    # for elites, whose balance was never tuned for two.
                    if s['kind'] != 'elite' and not self.ch5_partner_blocked(i, key):
                        add('coop', '邀请同伴' if self.solo or self.offline[1-i] else '邀请好友')
                if s.get('feed') and key not in self.flags and self.life.bags[i]['bread'] >= 1:
                    add('feed', s['feed'])
            else:
                text = '这里已经有人在挑战了。'
            if key in self.seen[i] and self.seen[i][key] == '胜利':
                text += '　已战胜'
            if kind in ('legend', 'boss') and self.shared_story_claimed(key):
                text += '　已经加入了队伍。'
            if (kind in ('legend', 'boss') and self.seen[i].get(key) == '胜利'
                and not self.shared_story_claimed(key) and key not in self.busy_sites
                and not s.get('no_catch') and not self.ch4_holding(i)):
                add('befriend', '邀请同行 · 1 球')
        point = dict(ticket=ticket, id=key, title=s['name'], text=text, buttons=buttons,
                     form=s['form'], level=self.spot_level(i, s))
        if self.tide_story['active'] and key == 'road' and key not in self.flags:
            rows = (('A', '穿过这片草原，应该就能到下一座道馆了。'), ('B', '等等，前面好像有什么东西。'),
                    ('旁白', '一只卡比兽躺在麦田小径的入口，呼呼大睡。'), ('A', '这么大一只宝可梦？正好检验一下我们最近的训练成果！'),
                    ('B', '可它又没有攻击我们。能不能想办法叫醒它？'))
            point['text'] = self.tide_lines(rows)+'\n'+text
            return self.story_panel(point)
        if self.tide_story['active'] and key == 'flute':
            point['text'] = CLUES['flute']
            return self.story_panel(point)
        return point

    def resolve(self, i, value):
        if not self.panel[i] or not isinstance(value, list) or len(value) != 2:
            return
        key, ticket = self.panel[i]
        if value[0] != ticket or not any(a == value[1] for a, b in self.actions(i)['buttons']):
            return
        cmd = value[1]
        self.panel[i] = None
        if key in LAKE_STORY and cmd != 'befriend' and self.tide_story['active']:
            return self.lake_resolve(i, key, cmd)
        if key in RANCH_STORY:
            return self.ranch_resolve(i, key, cmd)
        if key in FOG_STORY:
            return self.fog_resolve(i, key, cmd)
        if key in SCHOOL_STORY:
            return self.school_resolve(i, key, cmd)
        if key in FARM_STORY:
            return self.farm_resolve(i, key, cmd)
        if key in TOWN_SPOTS or key == 'sprout_band':
            return self.town_resolve(i, key, cmd)
        if key in VALLEY_STORY:
            return self.valley_resolve(i, key, cmd)
        if key in NORTH_STORY:
            return self.north_resolve(i, key, cmd)
        if key == 'lamplight' and cmd == 'give_photo':
            return self.bay_give_photo(i) if self.nearest(i, key) else None
        if key in BAY_STORY:
            return self.bay_resolve(i, key, cmd)
        if (self.tide_story['active']
            and (key in STORY_SPOTS or key in DRAGON_SPOTS and cmd != 'stay')):
            return self.tide_resolve(i, key, cmd)
        s = self.nearest(i, key)
        if (not s or s.get('roadMoving')
            or dist(center(s['x'], s['y']), self.players[i]['pos']) > 46):
            return
        if cmd == 'ask_dragon' and self.tide_story['active'] and self.tide_seen_gym():
            return self.tide_reveal(i)
        if key in CH2_STORY:
            return self.ch2_resolve(i, key, cmd)
        if cmd == 'feed':
            return self.ch2_feed(i, key)
        if key in CH3_STORY:
            return self.ch3_resolve(i, key, cmd)
        if key in CH4_STORY or cmd == 'code':
            return self.ch4_resolve(i, key, cmd)
        if key in CH5_STORY:
            return self.ch5_resolve(i, key, cmd)
        if cmd == 'stay':
            self.seen[i]['lamplight'] = 'done'
            bag = self.life.bags[i]
            # Balls received on a held day go to the homing society first and come back together.
            if not self.ch4_gain_balls(i, 3):
                bag['balls'] = min(30, bag['balls']+3)
            self.life.coins[i] += 20
            self.record(i, '灯塔的约定 · '+LAMP_END)
            self.notice(i, LAMP_END+'\n精灵球 +3　金币 +20')
            return self.inspect(i, key)
        if cmd == 'wait':
            stay = TRAIL_STAY[bool(self.players[i]['sneak'])]
            self.lurk[i] = (key, self.now+stay, list(self.players[i]['pos']))
            return self.notice(i, '你屏住呼吸，等它出来……' if not self.players[i]['sneak']
                               else '你压低身子，悄悄等着……')
        if cmd in ('fight', 'coop'):
            return self.request(i, key, cmd == 'coop')
        if cmd == 'recommend':
            team = self.suggested(i, key)
            self.party[i][:] = team
            self.manage(i, ['lead', team[0]])
            self.notice(i, '已调整编队，首发'+FORMS[self.players[i]['lead']]+'。')
            return self.inspect(i, key)
        if cmd == 'befriend':
            if self.shared_story_claimed(key):
                return
            # The ball-free gym and the starter's own battle cannot be answered with a befriend
            # offer; on a held day the balls are not at hand.
            if s.get('no_catch'):
                return self.notice(i, chapter4.NO_CATCH)
            if self.ch4_holding(i):
                return self.notice(i, chapter4.HOLDING)
            bag = self.life.bags[i]
            if not bag['balls']:
                return self.notice(i, '还差一个精灵球。')
            bag['balls'] -= 1
            self.seen[i]['caught:'+key] = True
            self.want_save = True
            # Join at the level that was fought. bond: a boss or legend that chose to come along
            # cannot be released.
            self.add_mon(i, dict(member(ROOT[s['form']], self.spot_level(i, s), s['z']),
                                 form=s['form'], bond=key), source='befriend', rare=True)
            return self.notice(i, FORMS[s['form']]+'愿意同行了。')
        if key in self.flags or key in self.busy_sites:
            return
        if cmd == 'snack':
            if self.life.bags[i]['bread'] < 1:
                return
            self.life.bags[i]['bread'] -= 1
        note = {'road': '它翻了个身，挪到路边睡着了。', 'reed': '芦苇里捡到 3 个精灵球。', 'spring': '泉水清了，雨天再来吧。',
                'glyph0': '拓下了北边石环的碑文。', 'glyph1': '拓下了东南石环的碑文。', 'glyph2': '拓下了西南石环的碑文。',
                'stele': '三段碑文念完，回廊里的沙暴停了。阳光从顶上的裂缝照了进来，碑王蛇慢慢睁开了眼睛。', **chapter4.GEAR_NOTE,
                'clocktower': chapter4.CLOCK_NOTE}.get(key, s['name']+' · 已调查')
        if key == 'reed':
            bag = self.life.bags[i]
            if self.ch4_gain_balls(i, 3):
                note = '芦苇里捡到 3 个精灵球。'+HELD_GAIN.format(n=3)
            else:
                n = min(30-bag['balls'], 3)
                if not n:
                    return self.notice(i, '背包已经装满了。')
                bag['balls'] += n
                note = '芦苇里捡到 %d 个精灵球。'%n
        if key == 'nest':
            self.ambush[s['z']] = self.now+14
            note = '蜂群追来了！快离开巢穴。'
        if key == 'road' and self.tide_story['active']:
            note = '卡比兽慢慢站起身，开始往路边走。'
        self.flags[key] = note
        if key == 'road' and self.tide_story['active']:
            self.flags['road_method'] = 'bread' if cmd == 'snack' else 'flute'
            self.want_save = True
            self.start_road_move(i)
        self.record(i, note)
        self.announce(note)

    def announce(self, note):
        for i in range(2):
            self.notice(i, note)

    def travel_track(self, i, k):
        if type(k) != int or not 0 <= k < len(TRACKS):
            return
        key, _, a, b = TRACKS[k]
        z = self.players[i]['region']
        if not self.open_track(key) or z not in (a, b):
            return
        self.cross(i, dict(to=b if z == a else a, landing=(32, 24)))

    def request(self, i, key, team=True, rival2=False, rival3=False):
        # rival2 and rival3 mark the story duels started at the root bridge and the iron bridge.
        # The mark travels with the invitation into the Trial; only a marked duel counts as a
        # story duel.
        duel = key in DUELS
        rival2 = rival2 and key == 'duel'
        rival3 = rival3 and key == 'duel'
        if SPOTS.get(key, {}).get('duo'):
            team = True
        if self.fights[i] or self.results[i] or key in self.busy_sites:
            return
        # Nobody can invite a partner while the pair is separated in the misty woods.
        if (team or duel) and self.fog_apart():
            return self.notice(i, fog_story.FAR)
        if self.gym_staff_remaining(i, key):
            return self.notice(i, self.gym_staff_notice(i, key))
        # Elites are solo only. A forged request is refused rather than turned into a solo battle.
        if team and SPOTS.get(key, {}).get('kind') == 'elite':
            return self.notice(i, '这只精英只能独自挑战。')
        j = 1-i
        if duel and self.ch3_rival_away():
            return self.notice(i, '劲敌去峡谷练习了，过一阵才回来。')
        # Mist Harbour's gym asks for its rules first, and the starter's battle needs the trainer
        # who handed over the balls and found every mark.
        if not duel and not self.ch4_request_ok(i, key):
            return
        # For a shared challenge the friend must have accepted the harbour rules too; the AI
        # companion is exempt.
        if not duel and team and not self.ch4_team_ok(i, key, j):
            return
        if team and (self.fights[j] or self.results[j] and not self.offline[j]):
            return self.notice(i, '同伴还没结束对战。')
        if self.results[j] and team:
            return self.notice(i, '等同伴看完上场战果吧。')
        # Thundrel is checked per trainer: a friend who has not finished trail A cannot be
        # invited. When offline, begin_trial makes it a solo battle.
        if team and not self.offline[j] and self.ch5_partner_blocked(i, key):
            return self.notice(i, chapter5.PARTNER_WAIT)
        if not team or self.solo or self.offline[j]:
            if duel and self.offline[j] and not self.solo:
                return self.notice(i, '等好友回来再约战吧。')
            return self.begin_trial(i, key, team, rival2, rival3)
        v = self.invite
        if v and v['until'] > self.now:
            # Both want the same battle, so nobody has to wait for an answer.
            if v['host'] != i and v['id'] == key:
                return self.reply(i, [v['ticket'], True])
            return self.notice(i, '还有邀请在等待回应。')
        self.ticket += 1
        self.invite = dict(host=i, id=key, ticket=self.ticket, until=self.now+35, rival2=rival2,
                           rival3=rival3, name=DUELS[key]['name'] if duel
                           else '共同挑战 · '+SPOTS[key]['name'])
        self.notice(i, '邀请已送到。')
        # An open dialogue hides the invitation bar. Close it when the friend is talking to the
        # same person; otherwise send a notice.
        if self.panel[j]:
            if self.panel[j][0] == key:
                self.panel[j] = None
                self.changes[j] += 1
            else:
                self.notice(j, '同伴邀请你：'+self.invite['name']+'。说完话就能回应。')
        elif self.town_play[j]:
            # A town game covers the invitation bar, so say it in a notice. The client swaps in
            # the button name of that player's device.
            self.notice(j, '同伴邀请你：'+self.invite['name']+'。按 Y 接受。')

    def reply(self, i, value):
        v = self.invite
        if (not v or not isinstance(value, list) or len(value) != 2 or v['ticket'] != value[0]
                or type(value[1]) != bool or v['until'] <= self.now):
            return
        if value[1] and v['host'] == i:
            return
        self.invite = None
        if not value[1]:
            if plain_duel(v):
                self.duel_cool = self.now+DUEL_COOLDOWN
            return self.announce('邀请已取消。')
        if any(self.fights) or any(self.results) or v['id'] in self.busy_sites:
            return
        if self.gym_staff_remaining(v['host'], v['id']):
            return self.notice(v['host'], self.gym_staff_notice(v['host'], v['id']))
        # Check again on acceptance: the host's held day may be over, or the friend may not have
        # accepted the harbour rules.
        if v['id'] not in DUELS and not self.ch4_team_ok(v['host'], v['id'], i):
            return self.announce('这次共同挑战已经开不了了。')
        # Check per trainer again: conditions may have changed since the invitation, or it came
        # from an older version.
        if self.ch5_partner_blocked(v['host'], v['id']):
            return self.announce(chapter5.PARTNER_WAIT)
        if v['id'] not in DUELS:
            s = self.nearest(v['host'], v['id'])
            if not s or dist(center(s['x'], s['y']), self.players[v['host']]['pos']) > 46:
                return self.announce('发起人离开了挑战地点。')
        self.begin_trial(v['host'], v['id'], True, v.get('rival2', False), v.get('rival3', False))

    def begin_trial(self, i, key, team, rival2=False, rival3=False):
        if SPOTS.get(key, {}).get('kind') == 'elite' and self.elite_captured_this_week(key):
            return
        if key == 'road' and self.road_move is not None:
            return
        if (key == LAKE_LEGEND and self.tide_story['active']
            and (not self.lake_visible(LAKE_LEGEND) or self.shared_story_claimed(key))):
            return
        site = DUELS.get(key) or GYM_STAFF.get(key) or SPOTS[key]
        # Last safeguard: if the second seat has not finished trail A, only the host counts, so
        # the other gets no win, coins, experience or bond.
        if team and self.ch5_partner_blocked(i, key):
            team = False
        if site.get('kind') == 'legend':
            # A legend's level follows the host's badges.
            site = dict(site, level=self.spot_level(i, site))
        site = self.north_site(self.eased(site))
        # The starter-only battle has its own rules (Trial.member) and leaves the friend's book
        # alone.
        if team and not site.get('starter_only'):
            self.mate_keeps_pace()
        trial = Trial(self, i, site, team)
        trial.rival2 = bool(rival2)
        trial.rival3 = bool(rival3)
        # In the third solo rival duel she brings the team she trained in the canyon
        # (chapter5.RIVAL_TEAM).
        if trial.rival3 and self.solo:
            self.ch5_rival_team(trial)
        self.invite = None
        self.busy_sites.add(key)
        for n in trial.seats:
            self.notices[n] = None
        for n in trial.seats:
            self.stop(n)
            self.fights[n] = trial
            self.players[n]['battling'] = True
            self.changes[n] += 1
        self.set_presence(self.offline)

    def set_presence(self, offline):
        self.offline = offline[:]
        for i, f in enumerate(self.fights):
            if (not f or getattr(f, 'duel', False)
                or (not isinstance(f, Trial) and len(f.seats) < 2)):
                continue
            side = f.seats.index(i)
            was = f.game.assist[side]
            ai = offline[i] or self.solo and i == 1
            if ai or was:
                for k in ('mounted', 'loaded'):
                    f.game.meta[k][side] = ai
            f.game.assist[side] = ai

    def finish_trial(self, trial, outcome):
        trial.game.close()
        site = trial.site
        k = site['id']
        elite = site['kind'] == 'elite'
        first_road = k == 'road' and 'road' not in self.flags and self.tide_story['active']
        self.busy_sites.discard(k)
        if self.eases(site):
            if outcome == 'A':
                self.tries.pop(k, None)
            elif outcome not in ('retreat', 'error'):
                self.tries[k] = self.tries.get(k, 0)+1
        for i in trial.seats:
            self.players[i]['battling'] = False
            self.changes[i] += 1
            self.fights[i] = None
            if site['kind'] == 'gym_staff' and outcome != 'A':
                self.staff_retry[i][k] = self.now+10
            if outcome == 'retreat':
                self.notice(i, '对战已结束，双方回到原处。')
                continue
            won = outcome == ('B' if trial.duel and i != trial.host else 'A')
            result = outcome if outcome in ('draw', 'error') else 'victory' if won else 'loss'
            if won and site.get('stand'):
                # The opponent was driven off: no win, coins or experience.
                won, result = False, 'repelled'
            badge = None
            captured = None
            book = self.books[i]
            # The first partner sent out. In the starter-only battle that is index 0 of the book.
            n = trial.slots[i][0]
            before = book[n]
            prize = lost = 0
            if result == 'loss' and trial.locked_gym and not (self.solo and i == 1):
                lost = self.life.coins[i]//2
                self.life.coins[i] -= lost
                self.want_save = True
            teammates = []
            growth = []
            rule = NO_XP['duel'] if trial.duel else NO_XP.get(result, '')
            if result == 'loss' and not trial.duel and self.eases(site):
                rule += EASE_LINE
            title = FORMS[site['form']] if site.get('kind') in ('elite', 'legend') else site['name']
            line = title+' · '+{'draw': '平手', 'error': '连接中断', 'victory': '胜利', 'loss': '落败',
                                'repelled': '击退'}[result]
            if result != 'error':
                self.stats[i]['battles'] += 1
                if trial.duel:
                    self.stats[i]['duels'] += 1
                    if result != 'draw':
                        self.stats[i]['wins' if won else 'losses'] += 1
                    if 'firstDuel' not in self.seen[i]:
                        self.seen[i]['firstDuel'] = line
                if trial.coop:
                    self.stats[i]['coops'] += 1
            need = site.get('after')
            if (won and not trial.duel and need and self.seen[i].get(need) != '胜利'
                and not (self.solo and i == 1)):
                # A rematch only counts for trainers who beat the original gym. An invited friend
                # still plays it, without a win or coins.
                line += ' · 先赢下'+SPOTS[need]['name']+'，复赛才算数'
                rule = NO_XP['rematch']
            elif won and not trial.duel:
                fresh = self.seen[i].get(k) != '胜利'
                self.seen[i][k] = '胜利'
                if site['kind'] == 'gym_staff':
                    self.want_save = True
                # In solo play the second seat is the AI rival. Its wins count for badges and
                # caps, but it writes no keepsakes and refreshes no level display.
                bot = self.solo and i == 1
                if site.get('badge') and fresh and not bot:
                    badge = site['badge']
                    line += ' · 获得'+badge
                    self.refresh_caps(i)
                    # A seat played by the AI for an absent friend writes no keepsake; that waits
                    # until they win together.
                    if site.get('duo') and not self.offline[i]:
                        # In solo play this is the rival, by name. When the AI stands in for an
                        # absent friend, do not use the friend's name.
                        mate = ('AI 同伴' if not self.solo and self.offline[1-i]
                                else self.partner_name(i))
                        self.keep(i, 'maple_badge', '第一枚双人徽章',
                                  site['badge']+' · 和'+mate+'一起在'+site['name']+'拿到。')
                    self.want_save = True
                if fresh and k in AFTER:
                    self.record(i, AFTER[k])
                prize = site.get('prize', 18) if fresh else 4
                self.life.coins[i] += prize
                # Only the starter fought, so partners at home get no share of the experience.
                alone = bool(trial.site.get('starter_only'))
                teammates, growth = self.grow_team(i, trial.used[i], trial.foe, n, bench=not alone)
                rule = STARTER_ONLY_RULE if alone else share_rule()
                if k == 'road' and k not in self.flags:
                    self.flags[k] = '山路已经让开了。'
                    if self.tide_story['active']:
                        self.flags['road_method'] = 'fight'
                        self.want_save = True
                self.ch2_won(i, k)
                if elite and i == trial.host and not self.elite_captured_this_week(k):
                    form = site['form']
                    self.flags['elite-week:'+k] = self.elite_week()
                    self.add_mon(i, dict(member(ROOT[form], trial.foe['level'], site['z']),
                                         form=form, bond=k), source='throw')
                    captured = dict(level=trial.foe['level'],
                                    boxed=len(book)-1 not in self.party[i])
                    self.want_save = True
                    for seat in range(len(self.players)):
                        self.seen[seat]['trail:'+k] = 0
                        if self.panel[seat] and self.panel[seat][0] == k:
                            self.panel[seat] = None
                        if self.lurk[seat] and self.lurk[seat][0] == k:
                            self.lurk[seat] = None
            self.record(i, line)
            after = book[n]
            if self.solo and i == 1:
                continue
            self.results[i] = dict(kind='wildResult', result=result, trial=line,
                                   key=trial.foe['form'], before=before, after=after,
                                   gained=after['xp']-before['xp'], coins=prize,
                                   coinsLost=lost if result == 'loss' and trial.locked_gym
                                   else None, teammates=teammates, badge=badge,
                                   **self.growth_result(i, growth, rule))
            if captured:
                self.results[i]['eliteCapture'] = captured
        if k in (LAKE_FIRST, LAKE_NET, LAKE_LEGEND):
            self.lake_trial_result(trial.host, k, outcome)
        if k == FRAUD and outcome == 'A':
            self.ranch_won(trial.host)
        if k in BAY_STORY:
            self.bay_trial_result(trial, k, outcome)
        if first_road and outcome == 'A':
            self.start_road_move(wait_for_result=True)
            for seat in trial.seats:
                if self.results[seat]:
                    self.results[seat]['meadowStory'] = True
        if (self.tide_story['active'] and k == 'tide' and outcome == 'A' and self.tide_story['met']
            and not self.tide_story['heard']):
            self.tide_story['heard'] = True
            for seat in ([0] if self.solo else [0, 1]):
                self.record(seat, '海音说：电龙的训练家一周前出海，至今没有回来。')
            for seat in trial.seats:
                if self.results[seat]:
                    self.results[seat]['tideStory'] = True
            self.want_save = True
        self.ch3_after_trial(trial, outcome)
        self.ch4_after_trial(trial, outcome)
        self.fog_after_trial(trial, outcome)
        self.ch5_after_trial(trial, outcome)
        self.school_after_trial(trial, outcome)
        self.north_after_trial(trial, outcome)
        self.valley_after_trial(trial, outcome)

    def grow_team(self, i, used, target, lead=None, bench=True):
        """Give the team its experience after a win. Partners that fought (used) get all of it;
        the rest of the team gets BENCH_SHARE.
        lead defaults to the partner that walks along; the starter-only battle passes the starter,
        which may not be in the team.
        Return (teammates, growth): teammates is the old format with the other fighters only,
        growth lists every partner with the lead first.
        """
        rows = []
        growth = []
        lead = self.players[i]['slot'] if lead is None else lead
        party = self.party[i]
        for n in sorted(set(party)|set(used),
                        key=lambda n: (n != lead, n not in party,
                                       party.index(n) if n in party else n)):
            fought = n in used
            if not fought and not bench:
                continue
            before = self.books[i][n]
            after = self.grow(i, n, target, 1 if fought else BENCH_SHARE)
            growth.append(growth_row(n, before, after, fought, n == lead))
            if fought and n != lead:
                rows.append(dict(form=after['form'], old=before['form'], level=after['level'],
                                 prior=before['level'], gained=after['xp']-before['xp']))
        return rows, growth

    def growth_result(self, i, growth, rule):
        """Growth fields of a battle result. Without a win `growth` is empty and `rule` explains
        why.
        """
        cap = self.level_cap(i)
        return dict(id=result_id(), growth=growth, rule=rule, cap=cap,
                    capHint=cap_hint(growth, cap))

    def mate_keeps_pace(self):
        """In solo play the AI companion grows with the player: the partners she sends out are at
        least your team's average level minus one, and evolve when due. Her own practice is too
        slow, and she would make cooperative battles harder.
        """
        if not self.solo or not self.books[0] or not self.books[1] or self.ch3_rival_away():
            return
        mine = [self.books[0][n]['level'] for n in active_slots(self, 0)]
        level = min(self.level_cap(0), sum(mine)//len(mine)-1)
        for n in active_slots(self, 1):
            before = self.books[1][n]
            if before['level'] >= level:
                continue
            need = curve(before['key'])[level-1]-before['xp']
            self.settle_growth(1, n, before,
                               gain(before, need, LINES[before['key']], self.level_cap(0),
                                    one_level=False))

    def grow(self, i, n, target, share=1):
        if share <= 0:
            return self.books[i][n]
        before = self.books[i][n]
        after = reward(before, target, LINES[before['key']], self.level_cap(i), share)
        return self.settle_growth(i, n, before, after)

    def settle_growth(self, i, n, before, after):
        """Store a partner after it grew. The follower's form changes with it and an evolution
        goes into the journal. Shared by battle wins and release.py.
        """
        self.books[i][n] = after
        if self.players[i]['slot'] == n:
            self.players[i]['lead'] = after['form']
        if before['form'] != after['form']:
            line = FORMS[before['form']]+'进化成了'+FORMS[after['form']]+'！'
            self.seen[i].setdefault('evolution', line)
            self.record(i, line)
        return after

    def gym_staff_remaining(self, i, key):
        if self.seen[i].get(key) == '胜利':
            return []
        return [s['name'] for n, s in GYM_STAFF.items() if s['leader'] == key
                and self.seen[i].get(n) != '胜利']

    def gym_staff_notice(self, i, key):
        names = self.gym_staff_remaining(i, key)
        return '挑战馆主前，请先战胜馆员：'+'、'.join(names)+'。靠近馆员就能开始。'

    def gym_greeting(self, i):
        pending = self.staff_approach[i]
        if pending:
            key, started = pending
            staff = GYM_STAFF[key]
            return dict(id=key, started=started, name=staff['name'], text=staff['line'])
        return None

    def start_gym_staff(self, i, key):
        pending = self.staff_approach[i]
        if not pending or key != pending[0]:
            return
        self.staff_approach[i] = None
        if key not in self.busy_sites and not self.busy(i, include_walk=False):
            self.begin_trial(i, key, False)

    def gym_staff(self, i):
        z = self.players[i]['region']
        pending = self.staff_approach[i]
        for key, s in GYM_STAFF.items():
            if s['z'] != z:
                continue
            cleared = self.seen[i].get(key) == '胜利' or self.seen[i].get(s['leader']) == '胜利'
            pos = center(s['x'], s['y'])
            approach = bool(pending and pending[0] == key)
            if approach:
                target = self.players[i]['pos']
                progress = min(1, max(0, (self.now-pending[1])/.52))
                fraction = progress*max(0, 1-22/max(22, dist(pos, target)))
                pos = [a+(b-a)*fraction for a, b in zip(pos, target)]
            yield dict(id=key, name=s['name'], pos=pos, look=s['look'], approach=approach,
                       cleared=cleared)

    def tick_gym_staff(self, i, p):
        pending = self.staff_approach[i]
        if self.busy(i, include_walk=False):
            self.staff_approach[i] = None
            return
        for npc in self.gym_staff(i):
            key = npc['id']
            if (npc['cleared'] or key in self.busy_sites
                or self.now < self.staff_retry[i].get(key, 0)):
                continue
            s = GYM_STAFF[key]
            pos = center(s['x'], s['y'])
            if dist(p['pos'], pos) > 46 or not visible(p['pos'], pos, p['region']):
                continue
            if not pending or pending[0] != key:
                self.stop(i)
                self.staff_approach[i] = (key, self.now)
            elif self.now >= pending[1]+15:
                self.start_gym_staff(i, key)
            return
        self.staff_approach[i] = None

    def tick_trip(self):
        self.start_weather()
        self.tick_road_move()
        self.tick_ranch()
        self.tick_dragon()
        if self.invite and self.invite['until'] <= self.now:
            if plain_duel(self.invite):
                self.duel_cool = self.now+DUEL_COOLDOWN
            self.invite = None
        for i, wait in enumerate(self.lurk):
            if not wait:
                continue
            key, until, spot = wait
            p = self.players[i]
            if self.fights[i] or p['region'] != SPOTS[key]['z'] or dist(p['pos'], spot) > 30:
                self.lurk[i] = None
                self.notice(i, '脚步声惊动了它。再回去等一等吧。')
            elif self.now >= until:
                self.lurk[i] = None
                self.seen[i]['trail:'+key] = 4
                self.record(i, TRAIL_TEXT[key][3])
                self.notice(i, TRAIL_TEXT[key][3])
                if dist(p['pos'], center(*TRAILS[key][2])) <= 46:
                    self.inspect(i, key)
        for i, p in enumerate(self.players):
            if self.offline[i] and self.results[i]:
                self.close_result(i)
            if p['region'] not in self.visited[i]:
                self.visited[i].append(p['region'])
            self.tick_title(i)
            self.tick_gym_staff(i, p)
        # While the rival is away in chapter three she does not catch or train beside you.
        if (self.solo and self.now >= self.next_ai and not self.fights[1]
            and not self.ch3_rival_away()):
            self.next_ai = self.now+60
            z = self.players[0]['region']
            if z >= OUTDOORS:
                return
            book = self.books[1]
            if len(book) < 6:
                key = self.eco.choice(POOLS[z][:5])
                self.add_mon(1, member(key, min(5, 1+len(book)), z))
                self.notice(0, '同行的劲敌收服了'+FORMS[key]+'。')
            self.grow(1, self.players[1]['slot'], dict(key=POOLS[z][0], rank=1, level=4))
            self.mate_keeps_pace()

    def trip_action(self, i, action, value):
        if action in ('mark', 'meet', 'share') and self.fog_apart():
            return self.notice(i, fog_story.FAR)
        if action == 'team':
            self.manage(i, value)
        elif (action == 'site' and isinstance(value, str)
              and (value in SPOTS or value == LAKE_DRAGON)):
            self.visit(i, value)
        elif action == 'resolve':
            self.resolve(i, value)
        elif action == 'dismiss':
            self.tide_dismiss(i)
            self.bay_dismiss(i)
            self.panel[i] = None
        elif action == 'shortcut':
            self.travel_track(i, value)
        elif action == 'duel':
            # A casual rival duel waits 30 seconds after a refusal or a timeout; story duels do
            # not.
            if self.now < getattr(self, 'duel_cool', 0):
                return self.notice(i, '刚约过劲敌战，过一会儿再邀请吧。')
            self.request(i, 'duel')
        elif action == 'reply':
            self.reply(i, value)
        elif action == 'mark':
            p = self.players[i]
            self.markers[i] = [p['region'], *cell(p['pos'])]
            self.notice(1-i, '好友标记了一处位置。')
            self.notice(i, '当前位置已标记。')
        elif action == 'meet':
            mark = self.markers[1-i]
            p = self.players[i]
            if mark and mark[0] == p['region']:
                self.stop(i)
                self.paths[i] = route(p['pos'], center(*mark[1:]), mark[0], travel=True,
                                      blocked=self.walls(i, mark[0]))
        elif action == 'share':
            note = self.last_clue(i)
            if note:
                self.seen[1-i]['shared'] = note
                self.notice(1-i, '好友传来线索 · '+note)
                self.record(1-i, '好友传来 · '+note)
                self.notice(i, '线索已分享。')
        elif action == 'search':
            if self.now < self.next_search[i]:
                return
            self.next_search[i] = self.now+5
            p = self.players[i]
            if p['region'] >= OUTDOORS:
                return
            spots = self.spots_for(i, p['region'])
            targets = [s for s in spots if not s.get('quiet')
                       and (s['id'] not in self.seen[i] or s.get('stage') in (1, 2, 3))]
            if targets:
                s = min(targets, key=lambda s: dist(p['pos'], center(s['x'], s['y'])))
                there = center(s['x'], s['y'])
                if not s.get('hidden'):
                    self.notice(i, '附近有动静 · '+s['name'])
                    return self.visit(i, s['id'])
                # Hidden trails and sightings only give a bearing. Finding them is the player's job.
                far = dist(p['pos'], there)
                where = ('就在附近' if far < 120
                         else '在'+heading(cell(p['pos']),
                                          (s['x'], s['y']))+'边'+('不远处' if far < 360 else ''))
                self.notice(i, ('隐约有新的痕迹，' if s.get('stage') else '有什么东西留下了足迹，')+where+'。')
            else:
                self.notice(i, '这附近的足迹都看过了。')

    def last_clue(self, i):
        # Only the evidence: entries in `seen` (chapter two). Chapter five keeps its two trails in
        # its own state because they must not be shared through the journal before a later chapter
        # joins them.
        clues = [v for k, v in self.seen[i].items() if k.startswith('evidence:')]
        return clues[-1] if clues else ''

    def trip_view(self, i):
        z = self.players[i]['region']
        spots = [dict(s) for s in self.spots_for(i, z)]
        for s in spots:
            k = s['id']
            s['done'] = k in self.flags or self.seen[i].get(k) in ('胜利', 'done')
            if self.tide_story['active'] and k == 'lamplight':
                s['done'] = bool(self.tide_story['choice'][i])
                s['fed'] = 'give' in self.tide_story['choice']
                s['act'] = self.dragon_moment()
            if k in DRAGON_SPOTS:
                s['photo'] = bool(self.dragon_photo())
            if s['kind'] == 'elite':
                n = s['stage']
                s['name'] = [s['hint'], '新的足迹', '新的足迹', '可疑的动静',
                             FORMS[s['form']] if s['form'] else ''][n]
                s['label'] = ['查看足迹', '查看足迹', '查看足迹', '查看动静', '查看'+s['name']][n]
                if n in (1, 2):
                    s['trace'] = '痕迹往'+heading(TRAILS[k][n-1], TRAILS[k][n])+'去了'
                if n < 3:
                    # Prints point toward the next mark, so a careful look already hints the way.
                    (x0, y0), (x1, y1) = TRAILS[k][min(n, 1)], TRAILS[k][min(n, 1)+1]
                    s['angle'] = round(atan2(y1-y0, x1-x0), 2)
                s.pop('hint', None)
        self.ch2_decorate(i, spots)
        self.ch3_decorate(i, spots)
        self.ch4_decorate(i, spots)
        self.ch5_decorate(i, spots)
        self.fog_decorate(i, spots)
        self.school_decorate(i, spots)
        self.north_decorate(i, spots)
        self.valley_decorate(i, spots)
        for s in spots:
            if s['kind'] in POWER and s.get('form') and s.get('level') and not s.get('hidden'):
                foe = self.eased(s)
                s['difficulty'] = difficulty(self, i, s['form'], s['level'], site=foe,
                                             coop=bool(s.get('duo') or s.get('coop_only')))
                if s['kind'] != 'elite':
                    s['coopDifficulty'] = difficulty(self, i, s['form'], s['level'], site=foe,
                                                     coop=True)
        invitation = self.invite
        if invitation:
            invitation = dict(invitation, left=max(0, round(invitation['until']-self.now)))
        point = self.actions(i) if self.panel[i] else None
        if (point and point['id'] in GYM_DIALOGUE
            and any(cmd in ('fight', 'coop') for cmd, _ in point['buttons'])):
            point['speech'] = GYM_DIALOGUE[point['id']]
        return dict(party=self.party[i].copy(), sky=self.bay_sky(z) or self.sky,
                    lakeRain=self.lake_wet, low=self.tide, spots=spots, point=point,
                    roads=[n for n, (key, *_) in enumerate(TRACKS) if self.open_track(key)],
                    swarm=self.ambush.get(z, 0) > self.now, stats=self.stats[i].copy(),
                    log=self.log[i][-30:], marks=self.markers,
                    badges=[s['badge'] for k, s in SPOTS.items() if s.get('badge')
                            and self.seen[i].get(k) == '胜利'],
                    dragonPhoto=self.dragon_photo(), bayPhoto='bay_photo' in self.flags,
                    people=people.met(self, i),
                    invited=invitation,
                    duelWait=max(0, round(getattr(self, 'duel_cool', 0)-self.now)),
                    clue=self.last_clue(i), visited=self.visited[i], title=self.title_view(i),
                    **self.lake_view(z), **self.bay_view(i, z), **self.mount_view(i),
                    **self.valley_view(i), town=self.town_view(i),
                    story={k: self.flags[k] for k in STEPS if k in self.flags},
                    first=self.seen[i].get('firstDuel'),
                    evolution=self.seen[i].get('evolution'), observer=self.seen[i].get('shared'),
                    bot=self.offline[1-i] or self.solo,
                    keepsakes=[dict(p) for p in self.keepsakes[i]], **self.trip_story(i),
                    **self.fog_view(i), **self.release_view(i), **self.ch3_view(i),
                    **self.ch4_view(i), **self.ch5_view(i), **self.school_view(i),
                    north_scarf=self.north_scarf(), **self.north_view(i))

    def trip_story(self, i):
        """Fields for the partner walking beside a trainer.
        escort is the older single slot, kept for the platform cat of old saves; escorts gives
        each trainer at most one.
        """
        out = dict(escort=None, **self.ch2_view(i))
        # A person following you is written as '@look number', and comes before any creature.
        herder = self.ranch_follow()
        aron = self.north_follow()
        fox = self.fog_follow()
        escorts = [e for e in (herder is not None and ['@'+str(RANCH_HERDER_LOOK), herder],
                               fox is not None and ['hazefox', fox],
                               aron is not None and ['aron', aron],
                               out.get('follower')) if e]
        out['escorts'] = [e for n, e in enumerate(escorts)
                          if all(e[1] != x[1] for x in escorts[:n])]
        if not out.get('escort') and out.get('follower'):
            out['escort'] = out['follower']
        return out


# Chapter two registers itself on import; it needs spot() and plan_trail() from above.
from stories import chapter2  # noqa: E402,F401
