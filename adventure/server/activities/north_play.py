"""Things to do on North Wind Mountain that need more than one press (see map_play.py): the sledge run, the stones
that answer across the gorge, the cart of the mine, and what the northern side says to a snowman on the southern one.

Whoever rides a sledge walks a path that this module lays, only faster, so nothing holds them: a push on the stick and
they stand in the snow again. The drawing is in web/maps/north_wind_live.js.
"""
from math import dist

from activities.map_play import HANDLERS, SPOTS, TICKS, VIEWS
from world.maps.north_wind import GROUND_PLAN
from world.regions import center

SLED, CART, MAN = 'north_sled', 'north_cart', 'north_man'
RUN_TIME = 9  # seconds after which a ride is over in any case
SPRINT = 5
ROLL = 6.5  # seconds until the cart is back at the top
# At the door of the barn: at night she is inside, by day everybody can see her and the sheep in the yard.
INSIDE = '「羊都数过了，三只。明天再来吧。」秋嫂在里头小声应了一句。'
YARD = ('敲了三下，没人应。秋嫂在外头呢。', '门没锁。里面只有干草，暖烘烘的，闻着像太阳。', '你敲一下，屋檐上的雪掉一块。再敲，又掉一块。')
CALLS = {
    'day': ('「喂——」……喂——喂——。山谷替你喊了三遍。', '「有人吗——」……有人吗——。它问回来了。', '你喊了自己的名字。山谷喊得比你还大声。'),
    'night': ('「晚安——」……安——安——。对岸的一扇窗亮了一下。', '你只小声喊了一句。山谷也小声地回了一句。'),
}
DOWN = ('呼——到底了！帽子歪了，雪全灌进了脖子。', '到底啦！这一趟，拐弯的时候差点飞出去。', '刹住了，离彩旗就差一步。')


def knock(f, i, s):
    n = f.toys[s['id']] = f.toys.get(s['id'], -1)+1
    f.play_at[s['id']] = f.now
    f.share(i, YARD[n % len(YARD)] if f.north_outside('north_rope') else INSIDE)


def track():
    """The middle of the run, from the start to the finish."""
    out = [center(*SPOTS[SLED]['at'])]
    for y, row in enumerate(GROUND_PLAN):
        xs = [x for x, letter in enumerate(row) if letter == 's']
        if xs and y > SPOTS[SLED]['at'][1]:
            out.append([(xs[0]+xs[-1]+1)*12, y*24+12])
    return [*out, center(36, 41)]


def ride(f, i, s):
    rides = f.toys.setdefault(SLED, {})
    if i in rides:
        return
    f.play_at[SLED] = f.now
    j = 1-i
    # A friend who stands beside the sledges comes along right behind; the solo companion always does.
    both = not f.offline[j] and f.players[j]['region'] == s['z'] and j not in rides \
        and (f.solo and not f.fights[j] and not f.paths[j] or not f.busy(j, False)) \
        and dist(f.players[i]['pos'], f.players[j]['pos']) < (150 if f.solo else 60)
    for n in (i, j) if both else (i,):
        way = track()
        f.stop(n)
        f.paths[n] = way[::-1]
        f.dash[n], f.life.sprint[n] = True, f.now+SPRINT
        rides[n] = f.now
    f.share(i, '一前一后，走咯——！' if both else '坐稳了，走咯——！')


def slide(f):
    rides = f.toys.get(SLED)
    if not rides:
        return
    z, (x, y) = SPOTS[SLED]['z'], track()[-1]
    for i, since in list(rides.items()):
        p = f.players[i]
        there = p['region'] == z and dist(p['pos'], (x, y)) < 20
        # The solo companion follows the player again as soon as the ride is over.
        if there or not f.paths[i] or p['region'] != z or f.now-since > RUN_TIME:
            del rides[i]
            f.dash[i], f.life.sprint[i] = False, 0
            if there and not (f.solo and i):
                n = f.toys['north_down'] = f.toys.get('north_down', -1)+1
                f.notice(i, DOWN[n % len(DOWN)])


def view_sled(f, row, s):
    row['riders'] = [[i, round(f.now-since, 2)] for i, since in f.toys.get(SLED, {}).items()]


def shout(f, i, s):
    f.play_at[s['id']] = f.now
    n = f.toys[s['id']] = f.toys.get(s['id'], -1)+1
    lines = CALLS['night' if f.life.night(f.now) else 'day']
    f.share(i, lines[n % len(lines)])
    # A friend on the other side hears it, wherever they stand there.
    me, other = f.players[i], f.players[1-i]
    if not f.offline[1-i] and other['region'] == s['z'] and (me['pos'][1]-276)*(other['pos'][1]-276) < 0:
        f.notice(1-i, '对岸有人喊：「喂——听得见吗——」石头那儿可以喊回去。')


def push(f, i, s):
    cart = f.toys.setdefault(CART, dict(at=-99, n=-1))
    if f.now-cart['at'] < ROLL:
        return f.notice(i, '矿车正慢慢地自己往回溜。等它一下。')
    cart.update(at=f.now, n=cart['n']+1)
    f.play_at[CART] = f.now
    f.share(i, ('骨碌碌——咣！撞上木头，蹦出来一块矿石。', '骨碌碌碌——咣！铁叔在那边喊：「慢点推！」', '骨碌碌——咣！矿石底下压着一把啃了一半的勺子。')[cart['n'] % 3])


def man(f):
    """Tang sees every snowman that is finished on the southern side."""
    day = f.life.day(f.now)
    if f.play_built(MAN) >= SPOTS[MAN]['top'] and f.toys.get('north_man_seen') != day:
        f.toys['north_man_seen'] = day
        if f.north_outside('north_tang'):
            f.n_cries.append(MAN)


HANDLERS.update(barn=knock, sled=ride, echo=shout, cart=push)
VIEWS.update(barn=lambda f, row, s: row.update(door=1), sled=view_sled)
TICKS.extend((slide, man))
