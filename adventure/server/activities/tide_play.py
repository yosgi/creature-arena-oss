"""Small things to do in Tide Town that need more than one press or two people: paper boats in the
channel, painting a boat, hauling the crab pot, skipping stones, the market scale, the fog bell,
kites on the meadow and the doors of the homes.
Where they stand is in world/maps/tide_town.py, their drawing in web/maps/tide_town.js. As
everywhere in map_play they give nothing but the fun.
"""
from math import dist

from activities.map_play import HANDLERS, TICKS, VIEWS, SPOTS
from i18n import say
from stories.tide_folk import stall_open

# ---- Paper boats ----
# A boat takes this many seconds from the upper bridge to the fall, plus luck.
FLOAT_TIME, FLOAT_LUCK = 9, 3
TOGETHER = 4  # launched within so many seconds it is a race
TIE = .25
HOME_TIME = 7
# ---- The boat being painted ----
BOARDS = 8
PAINT_LINES = ('第一块板子。刷子一抹，木头就醒了。', '第二块。颜料滴到鞋上了，没关系。', '第三块，越刷越直。',
               '刷了一半了！', '第五块。老汀路过，点了点头。', '第六块。有点像一条真的船了。', '还差最后一块！', '刷完啦！等漆干透，明天就下水。')
# ---- The crab pot ----
PULLS = 6
SLIP = 1.6  # seconds the rope holds before it runs back by one pull
SHOW = 5
CATCH = ('三只大钳蟹，还有一只在跟你招手。', '一只旧靴子，里面住着一只小螃蟹。它不肯搬家。', '一颗海星，粘在笼子上当装饰。', '满满一笼海带。大钳蟹藏在最底下，以为你看不见。',
         '一只玻璃瓶，里面装着半瓶海。')
# ---- Kites ----
KITE_TIME = 45  # seconds in the air
MEADOW = (31, 0, 63, 16)  # cells; beyond them the kite comes down
# ---- Doors of the homes: by day in turn, and at night ----
DOORS = {
    'tide_home_farm': (('「来啦来啦——哎，锅要糊了，你等等！」', '「苹果还没熟透呢，过两天再来。」', '门后面一阵小跑。有人小声说：「是客人，快藏好！」'),
                       '「睡啦。明早鸡一叫就开门。」'),
    'tide_home_stairs': (('楼上有人喊：「谁呀——」等走到楼下，已经忘了要干什么。', '「楼梯刚拖过，别进来，滑！」', '窗户开了一条缝，飘出来一段走调的歌。'),
                         '「嘘。小的刚睡着。」'),
    'tide_home_balcony': (('「衣服晾在阳台上，要是掉你头上了，帮我扔回来！」', '「门没锁，门卡住了。往外拉，不对，往里……算了。」', '里面咚的一声，又一声。「没事！在挪柜子！」'),
                          '灯晃了一下。「风真大。……原来是敲门啊。」'),
    'tide_home_boat': (('「当心低头！我家的门，是按船舱的高度做的。」', '「下雨不漏，刮风会响。住惯了就当有人吹口哨。」', '「出海去了——」明明有人在里面说话。'),
                       '「涨潮了没有？没有？那我再睡会儿。」'),
    'tide_home_attic': (('「别动！我在数船。……你不是船。那你可以动了。」', '「今天看见三条船！你是第四个。」', '「等我数完这一片海鸥，十一，十二……哎呀，又飞了。」'),
                        '阁楼上还亮着。「有一颗星星动了。……哦，是渔船。」'),
    'tide_home_pink': (('「门口的花随便闻，别摘，它们认得我。」', '「汪！」……「不是狗，是我学的。像不像？」', '「正好！汤咸不咸？」……「算了，我自己尝。……咸。」'),
                       '「晚安——」屋里一共有三个声音。'),
}
# ---- Skipping stones ----
SKIP_TIME = 2.4
# ---- The scale ----
ON_PLATE = 5
WEIGHTS = ('{name}站上去，指针动都没动。旁边添上一条小鱼，平了。',
           '{name}加上你，正好等于一筐鱼、半筐虾，再搭一只靴子。',
           '{name}踩上去，指针转了一整圈，又回到零。秤吱了一声，像在叹气。')
# The same while the fishmonger is at her stall next to it (stories/tide_folk.py).
WATCHED = ('{name}站上去，指针动都没动。石花往旁边添了条小鱼，平了。', WEIGHTS[1],
           '{name}踩上去，指针转了一整圈，又回到零。石花拍拍秤，说它尽力了。')
HEAVY = {'snorlax', 'onix', 'steelix', 'golem', 'graveler', 'lapras', 'gyarados', 'rhydon', 'rhyhorn', 'tyranitar',
         'dragonite', 'aggron', 'metagross', 'entei', 'raikou', 'suicune', 'venusaur', 'blastoise', 'mantine',
         'kangaskhan', 'ursaring', 'arcanine', 'charizard', 'salamence', 'swampert', 'machamp'}
LIGHT = {'pichu', 'igglybuff', 'togepi', 'hoppip', 'skiploom', 'jumpluff', 'gastly', 'haunter', 'natu', 'caterpie', 'weedle',
         'ledyba', 'pidgey', 'spearow', 'zubat', 'oddish', 'swablu', 'shuppet', 'misdreavus', 'butterfree', 'diglett',
         'pikachu', 'eevee', 'mew', 'marill', 'mawile', 'nidoran-m', 'shroomish', 'ralts', 'flaaffy', 'mareep'}


def mate_near(f, i, s, reach=140):
    """In solo play the companion joins in when she is close by, and is seen at work too."""
    a, b = f.players
    near = f.solo and i == 0 and b['region'] == s['z'] and dist(a['pos'], b['pos']) < reach
    if near and 'stand' in s:
        f.hands[1] = s['id'], f.now
    return near


def launch(f, i, s):
    boats = f.toys.setdefault(s['id'], [])
    if any(q['who'] == i for q in boats):
        return f.notice(i, '你的纸船还在路上呢，跟着它跑！')
    f.play_at[s['id']] = f.now
    for n in (i, 1) if mate_near(f, i, s) and not any(q['who'] == 1 for q in boats) else (i,):
        boats.append(dict(who=n, at=f.now, time=FLOAT_TIME+f.rng.random()*FLOAT_LUCK))
    race = [q for q in boats if f.now-q['at'] < TOGETHER]
    f.share(i, '两只纸船都下水了。看谁先冲到海里！' if len(race) == 2 else '纸船晃了一下，站稳了。跟上它！')


def sail(f):
    for key in ('tide_float',):
        boats = f.toys.get(key, [])
        home = [q for q in boats if f.now >= q['at']+q['time']]
        for q in home:
            boats.remove(q)
            f.toys.setdefault('tide_home', []).append(q)
            q['landed'] = f.now
            i, rival = q['who'], q.get('beaten')
            other = next((o for o in boats if abs(o['at']-q['at']) < TOGETHER), None)
            if f.players[i]['region'] != SPOTS[key]['z']:
                continue
            if other and abs(other['at']+other['time']-q['at']-q['time']) < TIE:
                other['beaten'] = q['place'] = 'tie'
                for n in (i, other['who']):
                    if f.players[n]['region'] == SPOTS[key]['z']:
                        f.notice(n, '两只一起冲下去的！谁也没输。')
            elif other:
                other['beaten'] = 'lost'
                q['place'] = 1
                f.notice(i, '你的纸船先到海里！')
            elif rival == 'lost':
                q['place'] = 2
                f.notice(i, '你的纸船也到海里了，就慢了一点点。')
            elif rival == 'tie':
                q['place'] = 'tie'
            else:
                f.notice(i, '纸船冲下水坝，漂进海里了。')


def view_boats(f, row, s):
    row['boats'] = [[q['who'], round(f.now-q['at'], 2), round(q['time'], 2)]
                    for q in f.toys.get(s['id'], ())]
    # Boats that have arrived bob in the sea for a while; the one who sent it sees how it went.
    row['home'] = [[q['who'], round(f.now-q['landed'], 2), q.get('place', 0)]
                   for q in f.toys.get('tide_home', ()) if f.now-q['landed'] < HOME_TIME]


def coats(f):
    """(boards painted so far, the finished boat that was launched), one digit per board for the
    player who painted it. A finished boat goes into the water the day after."""
    day, _, done = str(f.flags.get('tide_paint', '')).partition(':')
    fleet = str(f.flags.get('tide_fleet', ''))
    if len(done) >= BOARDS and day != str(f.life.day(f.now)):
        return '', done[:BOARDS]
    return done[:BOARDS], fleet[:BOARDS]


def paint(f, i, s):
    done, fleet = coats(f)
    if len(done) >= BOARDS:
        return f.notice(i, '漆还没干，手别乱摸。明天就下水了。')
    f.play_at[s['id']] = f.now
    fresh = str(i)
    if mate_near(f, i, s) and len(done) < BOARDS-1:
        fresh += '1'
    done += fresh
    f.flags.update(tide_paint=f'{f.life.day(f.now)}:{done}', tide_fleet=fleet)
    f.want_save = True
    line = PAINT_LINES[len(done)-1]
    # Laoting walks by only while he is out in the town.
    if len(done) == 5 and next(r for r in f.life.residents if r.n == 2).z != s['z']:
        line = '第五块。刷子快秃了，还能撑。'
    f.share(i, line)


def code(boards):
    """The variant of the painted sprite: a digit per board to base three, 2 for bare wood."""
    return sum((int(boards[k]) if k < len(boards) and boards[k] in '01' else 2)*3**k
               for k in range(BOARDS))


def view_paint(f, row, s):
    done, fleet = coats(f)
    row['n'] = code(done)
    if fleet:
        row['fleet'] = code(fleet)


def pulled(f, pot):
    """How far up the pot is now: the rope runs back when nobody pulls."""
    return max(0, pot['n']-int(max(0, f.now-pot['at']-SLIP)/.7))


def haul(f, i, s):
    pot = f.toys.setdefault(s['id'], dict(n=0, at=-99, up=-99, got=0, last=-1))
    if f.now-pot['up'] < SHOW:
        return f.notice(i, CATCH[pot['got']])
    n = pulled(f, pot)
    # Two at the crank get it up in half the time.
    pair = pot['last'] == 1-i and f.now-pot['at'] < 1.2 or mate_near(f, i, s)
    pot.update(n=min(PULLS, n+(2 if pair else 1)), at=f.now, last=i)
    f.play_at[s['id']] = f.now
    if pot['n'] < PULLS:
        return f.notice(i, '两个人一起，轻多了！' if pair else '嘿——咻！别停，绳子会滑回去。')
    pot.update(n=0, up=f.now, got=f.rng.randrange(len(CATCH)))
    f.share(i, CATCH[pot['got']])


def view_pot(f, row, s):
    pot = f.toys.get(s['id'])
    if pot and f.now-pot['up'] < SHOW:
        row.update(n=PULLS, got=pot['got'])
    else:
        row['n'] = pulled(f, pot) if pot else 0


def skip(f, i, s):
    toy = f.toys.setdefault(s['id'], dict(best=0, day=None, stones=[]))
    toy['stones'] = [q for q in toy['stones'] if f.now-q[1] < SKIP_TIME]
    if any(q[0] == i for q in toy['stones']):
        return f.notice(i, '石头还在跳，先数着。')
    f.play_at[s['id']] = f.now
    if toy['day'] != f.life.day(f.now):
        toy.update(day=f.life.day(f.now), best=0)
    hops = f.rng.choices(range(1, 10), (2, 3, 4, 4, 3, 2, 2, 1, 1))[0]
    toy['stones'].append([i, f.now, hops])
    if hops == 1:
        return f.share(i, '扑通。……这颗太圆了。')
    if hops > toy['best']:
        toy['best'] = hops
        return f.share(i, say('跳了{n}下！今天最远的一颗。', n=hops))
    f.share(i, say('跳了{n}下。今天最多的是{best}下。', n=hops, best=toy['best']))


def view_skip(f, row, s):
    toy = f.toys.get(s['id'])
    row['stones'] = [[i, round(f.now-at, 2), n] for i, at, n in toy['stones']
                     if f.now-at < SKIP_TIME] if toy else []


def weigh(f, i, s):
    f.play_at[s['id']] = f.now
    form, name = f.players[i].get('lead'), f.treat_name(i)
    size = 2 if form in HEAVY else 0 if form in LIGHT else 1
    f.toys[s['id']] = dict(size=size, form=form, who=i)
    f.share(i, say((WATCHED if stall_open(f) else WEIGHTS)[size], name=name))


def view_scale(f, row, s):
    on = f.toys.get(s['id'])
    row['n'] = on['size'] if on else 0
    # The partner stands on the plate meanwhile, and does not follow anybody.
    if on and on['form'] and f.now-f.play_at.get(s['id'], -99) < ON_PLATE:
        row['on'] = [on['who'], on['form']]


def bell(f, i, s):
    f.play_at[s['id']] = f.now
    night = f.life.night(f.now)
    f.share(i, '当——。海上亮起一盏灯，闪了两下。有船听见了。' if night
            else '当——。码头的船都回了一声：嘟——。')


def kite(f, i, s):
    up = f.toys.setdefault(s['id'], {})
    if i in up:
        del up[i]
        return f.notice(i, '线收回来了。风筝拍了拍灰，挂回架子上。')
    f.play_at[s['id']] = f.now
    up[i] = f.now
    if mate_near(f, i, s):
        up[1] = f.now
    f.share(i, '两只风筝都上去了！跑起来，看谁的高。' if len(up) == 2 else '风一托，风筝就上去了。跑起来，它会飞得更高。')


def wind(f):
    """A kite comes down after a while, or when the one who holds it leaves the meadow."""
    up, (x0, y0, x1, y1) = f.toys.get('tide_kite', {}), MEADOW
    for i, since in list(up.items()):
        p, z = f.players[i], SPOTS['tide_kite']['z']
        x, y = p['pos'][0]//24, p['pos'][1]//24
        if f.now-since > KITE_TIME or p['region'] != z or p.get('ride') or not (x0 <= x <= x1 and y0 <= y <= y1):
            del up[i]
            if p['region'] == z and not (f.solo and i):
                f.notice(i, '风歇了，风筝晃晃悠悠地落下来，自己挂回了架子上。')


def view_kites(f, row, s):
    up = f.toys.get(s['id'], {})
    row['kites'] = [[i, round(f.now-since, 2)] for i, since in up.items()]


def knock(f, i, s):
    day, night = DOORS[s['id']]
    n = f.toys[s['id']] = f.toys.get(s['id'], -1)+1
    f.play_at[s['id']] = f.now
    f.share(i, night if f.life.night(f.now) else day[n % len(day)])


def view_door(f, row, s):
    row['n'] = f.toys.get(s['id'], 0) % 3
    row['door'] = 1  # somebody comes to the window: no hint over them meanwhile (web/world.js)


HANDLERS.update(float=launch, paint=paint, pot=haul, skip=skip, weigh=weigh, bell=bell, kite=kite, knock=knock)
VIEWS.update(float=view_boats, paint=view_paint, pot=view_pot, skip=view_skip, weigh=view_scale, kite=view_kites, knock=view_door)
TICKS.extend((sail, wind))
