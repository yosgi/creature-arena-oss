"""The first three gyms: Tide, Wind and the twin gym of Maple Bridge."""
from math import dist

from stories.episode import Episode, Once
from stories.ranch_stage import staged_panel
from world.regions import GYM_ROOMS, REGION_INDEX, TILE, Z, center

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


def install_maple(places, rooms=None):
    """Register the twin gym in SPOTS, skipping regions that do not exist. Return the keys added."""
    done = []
    for key, (rid, x, y) in (rooms or MAPLE_PLACES).items():
        if rid not in REGION_INDEX:
            continue
        content = dict(MAPLE_GYM)
        name, kind, form = content.pop('name'), content.pop('kind'), content.pop('form')
        level = content.pop('level', 0)
        places.spot(key, Z(rid), x, y, name, kind, form, level, **content)
        done.append(key)
    return done


def register(places):
    places.spot('tide', Z('room.tide_gym'), *GYM_ROOMS['room.tide_gym']['stage'], '潮汐道馆', 'gym',
                'wartortle', 5, terrain='water', ally='marill', bench=['psyduck'], bench_level=3,
                power=1.1, badge='浪花徽章')
    places.spot('wind', Z('room.wind_gym'), *GYM_ROOMS['room.wind_gym']['stage'], '牧风道馆', 'gym',
                'ampharos', 9, terrain='electric', ally='raichu', bench=['flaaffy', 'jolteon'],
                power=1.0, badge='风铃徽章')
    install_maple(places)
    places.DETAIL.update({
        'tide': '馆主海音合上潮汐表。「先别急着出招。听，潮水在往回涨。」',
        'wind': '风铃一下子全响了。馆主铃野从草垛上跳下来。「牧场的风不会停。三只轮流上，你接得住吗？」',
        'maple': '便当的香味一直飘到道馆门口。双胞胎馆主一人捧着一只饭盒走出来。'
            '「两个人吃饭才香。」姐姐阿穗说。「所以我们只收两个人一起来的挑战者。」弟弟阿麦接上。',
    })
    places.GYM_DIALOGUE.update({
        'tide': [('海音', '我小时候在码头替船家看潮。有人听见浪大就慌，我反倒怕它突然安静。'),
             ('海音', '我想让镇上的孩子都学会看水，也学会等伙伴准备好。来，听听这场对战的潮声。')],
        'wind': [('铃野', '我拿过一回牧场接力第一。奖杯呢？拿去垫歪草垛了，正合适。'),
             ('铃野', '我更想看看，风都变了，你们还能不能接住彼此的步子。')],
        'maple': [('阿穗', '小时候店里再忙，阿麦也会把最好吃的那口留给我。我就想，打双打也该这样。'),
              ('阿麦', '她是说，我以前总抢先上场。今天我们带了两份便当，也留了两个挑战席。')],
    })
    places.GYM_AGAIN.update({
        'tide': ('海音', '又来啦？水刚退下去，正好。'),
        'wind': ('铃野', '回来啦？风也正好转回来了。'),
        'maple': ('阿穗', '饭还热着呢。再来一场？'),
    })
    places.GYM_ASKED.update({
        'tide': ('海音', '水正好。想好了，就下场吧。'),
        'wind': ('铃野', '风等着呢。你想好了就来。'),
        'maple': ('阿穗', '饭还热着。想好了，就开始吧。'),
    })
    places.AFTER.update({
        'tide': '海音把浪花徽章放进你手心。「下回涨潮的时候，再来听听。」',
        'wind': '铃野摘下一枚风铃徽章。「风会记住你的。下次换我去找你。」',
        'maple': '阿穗和阿麦一人一边，把枫叶徽章放进你们手心。「第一枚双人徽章，要两个人一起收好。」'
            '「饭凉了就不香了，记得常回来。」',
    })
    places.gym_staff('tide', 'room.tide_gym', 'water', [
         ('汐汐', 'krabby', 4,
          '别急着往水里冲。先看钟，再听铃，水会告诉你走哪边。')])
    places.gym_staff('wind', 'room.wind_gym', 'electric', [
         ('禾声', 'mareep', 7,
          '我的羊听得出哪只风铃松了。你可别让它听出你在紧张。'),
         ('小蓬', 'flaaffy', 8,
          '我今天练的是先笑再出招。好了，现在少出一招也值了！')], looks=(7, 21))
    places.gym_staff('maple', 'room.maple_gym', 'grass', [
         ('米栗', 'tapwren', 9,
          '便当剩最后一盒，别争。赢了我，你们一人一半。'),
         ('栖舟', 'nestkeeper', 11,
          '我有个坏习惯，搭档说等一等，我就想抢先。今天改给你看。')],
        looks=((3, 'maple_mili'), (2, 'maple_qizhou')))


# After the badge Lingye mentions the wind from the lake: the way on, and a first hint of the smell.
# Told once to every trainer with the badge, as soon as they are free in the gym or pass its door, so
# that neither a restart nor an absent friend loses it (seen[i][WIND_AFTER]).
WIND_AFTER = 'wind_after'
WIND_GYM = Z('room.wind_gym')
RANCH, DOOR, CALLS = Z('ranch'), (23, 11), 6*TILE
# While she waits in the yard for whoever still has to learn riding, the wind carries her voice.
WIND_FAR = ('旁白', '铃野在山坡下的马场，把手拢在嘴边。喊声顺着风飘了过来。')
WIND_OUT = ('旁白', '大谷仓的门开着一条缝，铃野的声音从里头追了出来。')
WIND_ROWS = (
    ('铃野', '对了，这两天从湖那边吹来的风，味道不对。我的羊都不肯往东走。'),
    ('B', '芦苇径那头？'))
WIND_GO = ('A', '走走走，去看看！')
WIND_LATER = ('A', '先弄清楚南边草地上那只小羊是怎么回事，再去湖边看看！')


def wind_owed(field, i):
    seen = field.seen[i]
    return seen.get('wind') == '胜利' and WIND_AFTER not in seen and 'lake_net' not in field.flags


def wind_due(field, i):
    p = field.players[i]
    if not wind_owed(field, i) or field.suzuno_way:
        return False
    return (field.suzuno_inside() if p['region'] == WIND_GYM else
            p['region'] == RANCH and dist(p['pos'], center(*DOOR)) < CALLS)


def tick(field, dt):
    for i in ([0] if field.solo else [0, 1]):
        if not wind_due(field, i) or not field.bond_free(i):
            continue
        # The friend hears it in the same talk (field/dialogue.py).
        for seat in [i]+[j for j in field.team(i)[1:] if wind_due(field, j) and field.can_listen(j, i)]:
            field.seen[seat][WIND_AFTER] = 1
            field.record(seat, '铃野说，从湖那边吹来的风味道不对，羊都不肯往东走。')
        field.want_save = True
        field.stop(i)
        field.tide_open(i, WIND_AFTER)


def panel(field, i, key, ticket):
    rows = WIND_ROWS+(WIND_GO if 'ranch_fraud' in field.flags else WIND_LATER,)
    if field.players[i]['region'] != WIND_GYM:
        rows = (WIND_OUT if field.suzuno_inside() else WIND_FAR,)+rows
    return staged_panel(field, i, dict(ticket=ticket, id=key, title='铃野', buttons=[], form='', level=0),
                        rows)


EPISODE = Episode(
    'home_gyms',
    register=register,
    talks=frozenset({WIND_AFTER}),
    panels={WIND_AFTER: WIND_GYM},
    once={WIND_AFTER: Once(still=lambda f, i: 'lake_net' not in f.flags)},
    panel=panel,
    tick=tick)
