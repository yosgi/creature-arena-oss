"""The five residents of Tide town: where they are over the day, what their hands do, what they say.

They know each other. Laoting and Uncle Qiao have been playing the same board game for years, Acheng
owes Maizi for buns, Yayoi sees everything as a picture, and Haiyin learned the sea from Laoting.
Each says the most fitting line first and goes on to the next when asked again. web/tide.js draws the
gestures named here.
"""
from world.regions import OUTDOORS, TOWN, Z

ACHENG, YAYOI, LAOTING, MAIZI, QIAO = range(5)
NAMES = ('阿澄', '弥生', '老汀', '麦子', '乔叔')
EVENING = 16  # the last two hours of the working day, before everybody goes home
BOARD = 12  # from noon on the two old men play: six hours are two minutes
STAY = 24  # seconds at one place, so that one can see what they are doing
# Evening places as (cell, or an offset from the post of another resident).
LATE = {LAOTING: (20, 35), QIAO: (18, 35), ACHENG: (MAIZI, 1, 1)}  # a cell, or cells from somebody's place
# Gestures: at the post, at the other end of the stroll, in the evening, at home.
ACTS = {
    ACHENG: ('notes', 'measure', 'bun', 'notes'),
    YAYOI: ('camera', 'frame', 'camera', 'hang'),
    LAOTING: ('net', 'rod', 'chess', 'net'),
    MAIZI: ('tray', 'sweep', 'tray', 'knead'),
    QIAO: ('watch', 'sweep', 'chess', 'polish'),
}
# Which way they face while standing: 0 the sea, 2 west, 4 north, 6 east.
CHESS = {LAOTING: 2, QIAO: 6}

# (condition, line), the most fitting first. Conditions are names in facts(); '' is always true.
LINES = {
    ACHENG: (
        ('evening', '我来还麦子面包钱。……钱包落在研究所了。'),
        ('rain', '雨量筒满了！等等，这是我的茶杯。'),
        ('photo', '弥生给我看了你们的合照。电龙坐得比我的尺子还直。'),
        ('heard', '电龙尾巴上的灯，每晚都亮一样久。我掐过表，一分钟都不差。'),
        ('', None),
        ('day', '今天风力三级，昨天也是三级。我怀疑风在抄作业。'),
        ('day', '麦子说我欠她十一个小面包。我量过了，没错，是十一个。'),
        ('night', '仪器都睡了，就我没睡。你们也早点睡。'),
    ),
    YAYOI: (
        ('evening', '灯塔、落日、电龙。这个角度，我拍了好几天了。'),
        ('rain', '下雨好。人都躲起来了，街上干干净净的。'),
        ('photo', '你们那张合照是我洗的。三个里头，电龙最会看镜头。'),
        ('', None),
        ('day', '别动。……好了，动吧。刚才那道光正好。'),
        ('day', '老汀不让我拍他。说是鱼看了照片，会认出他来。'),
        ('night', '红灯亮着别开门。上回阿澄一推门，一整卷都白了。'),
    ),
    LAOTING: (
        ('board', '嘘，老乔要悔棋了。……你看，来了。'),
        ('rain', '下雨了鱼才肯靠边。人倒是跑光了。'),
        ('give', '它肯吃了？好。今天最大的那条，给它留着。'),
        ('badge', '赢了海音？那丫头嘴上不说，今天多看了两回潮。'),
        ('heard', '那条船出海那天，是我给解的缆绳。……风平浪静的。'),
        ('', None),
        ('day', '海音小时候天天蹲我边上，问水怎么会自己动。现在换我问她了。'),
        ('day', '我跟老乔下棋，赢了三百一十二盘。他说他也是。'),
        ('night', '网破了不怕，怕的是破了没人补。递我一下那个梭子。'),
    ),
    MAIZI: (
        ('evening', '收摊啦。剩下这几个长歪的，不卖，拿着吃。'),
        ('give', '三份都吃完了？渣都没剩？……哎呀，那我明天多烤一炉。'),
        ('keep', '你们陪它坐了会儿呀？那可比面包顶饱。'),
        ('rain', '下雨天，面发得慢。我也一样。'),
        ('', None),
        ('day', '阿澄的账又记上啦。他说下个月还，没说是哪年。'),
        ('day', '面包跟人一样，急着揭盖子，就塌了。'),
        ('night', '那边那个小的别碰，是留给明天的头一位客人的。'),
    ),
    QIAO: (
        ('home', '走那么远，还记得回来看看。快坐，汤一直热着呢。'),
        ('board', '来得正好，替我看着老汀，他趁我倒茶挪了个子儿。'),
        ('rain', '我这膝盖比天气预报还准。昨晚就说要下雨。'),
        ('letters', '信在饼干盒里，我没偷看。……就数了数，还是两张。'),
        ('give', '它昨晚坐着就睡着了，头一点一点的。好几天没见它睡啦。'),
        ('keep', '又来看它啦？你们一来，它坐得都直一点。'),
        ('idle', None),
        ('', '灯我天天擦。擦亮一点，船上的人就早看见一点。'),
        ('', '老汀说他赢了三百多盘？那是他把悔的棋也算上了。'),
    ),
}
BUYING = '是给电龙买的吧？乔叔一早来闻了半天，又空着手走了。蜂蜜的三份，我给你们挑大的。'


def facts(f):
    """What the lines depend on. Only what has really happened."""
    story, hour = f.tide_story, f.life.hour(f.now)
    seats = f.seen[:1 if f.solo else 2]
    active = story['active']
    return dict(
        idle=not active, day=6 <= hour < 18, night=not 6 <= hour < 18, evening=EVENING <= hour < 18,
        board=BOARD <= hour < 18,
        rain=f.sky in ('小雨', '雷雨'), heard=active and story['heard'],
        give=active and 'give' in story['choice'], keep=active and 'keep' in story['choice'],
        photo=active and bool(f.dragon_photo()), letters=active and bool(story['letters'] and story['letters']['told']),
        badge=any(row.get('tide') == '胜利' for row in seats),
        home=any(row.get('maple') == '胜利' for row in seats))


def words(f, i, n):
    """What resident n says to trainer i now; None for the common line in life.PEOPLE."""
    now = facts(f)
    fitting = [line for key, line in LINES[n] if not key or now[key]]
    at, turn = f.tide_said.get((i, n), (None, 0))
    now_at = (f.life.day(f.now), now['night'], now['evening'], now['board'], now['rain'])
    turn = turn+1 if at == now_at else 0  # another time of the day: start with what fits best
    f.tide_said[i, n] = (now_at, turn)
    return fitting[turn % len(fitting)]


def moment(f, i, n, text):
    """The part of the day for what a resident usually says, or any other text itself."""
    from activities.life import PEOPLE
    own = n < 5 and (text in PEOPLE[n][4:6] or any(text == line for _, line in LINES[n]))
    return f.tide_said[i, n][0] if own and (i, n) in f.tide_said else text


def place(f, person):
    """Before the common walk: choose the places of the hour and stay long enough to be seen."""
    from activities.life import PEOPLE, STROLLS
    hour, n = f.life.hour(f.now), person.n
    late = LATE.get(n) if _late(n, hour) and f.sky not in ('雷雨',) else None
    if late:
        if len(late) == 2:
            spots = [late]*2
        else:
            other, dx, dy = late
            _, x, y = PEOPLE[other][3]
            spots = [_near(x+dx, y+dy)]*2
    elif n == MAIZI and EVENING <= hour < 18:  # Acheng comes to her stall
        spots = [PEOPLE[n][3][1:]]*2
    else:
        spots = [PEOPLE[n][3][1:], STROLLS[n]]
    person.outside = (TOWN, *spots[0])
    if person.z != TOWN:
        return
    if person.waypoints or person.moving:
        person.rested = None
    elif getattr(person, 'rested', None) is None:
        person.rested = f.now
        person.next = max(person.next, f.now+STAY+n*3)
    if spots[0] == spots[1]:  # nowhere else to go now
        here = _at(person, spots[0])
        if late and len(late) == 2 and not here and not person.waypoints:
            # Residents stop two cells before the lighthouse door, but the stool stands closer.
            person.walk(*late, stop=False)
        person.to_work, person.next = True, f.now+1 if here else min(person.next, f.now)


def _late(n, hour):
    return (BOARD if n in CHESS else EVENING) <= hour < 18


def _at(person, spot):
    from field.spacing import rest_spot
    from world.regions import cell
    here = tuple(cell(person.pos))
    return here == tuple(spot if tuple(spot) in LATE.values() else rest_spot(TOWN, *spot))


def _near(x, y):
    """The place, or the free cell next to it."""
    from world.regions import center, clear
    return next(((x+dx, y+dy) for dx, dy in ((0, 0), (0, -1), (0, 1), (1, 0), (-1, 0))
                 if clear(center(x+dx, y+dy), TOWN)), (x, y))


def acts(f, z):
    """{name: [gesture, face or None]} of the residents standing in this region."""
    from activities.life import PEOPLE
    out, hour = {}, f.life.hour(f.now)
    for person in f.life.residents[:5]:
        if person.z != z or person.moving or person.waypoints:
            continue
        kinds, n = ACTS[person.n], person.n
        errand = n == QIAO and f.tide_errand
        if errand:
            out[NAMES[n]] = [errand['act'], person.direction]
        elif z >= OUTDOORS:
            out[NAMES[n]] = [kinds[3], None]
        elif _late(n, hour) and (n not in LATE or _at(person, person.outside[1:])):
            both = all(_at(r, r.outside[1:]) and not r.waypoints for r in f.life.residents[:5]
                       if r.n in CHESS)
            act = kinds[2] if n not in CHESS or both else kinds[0]
            out[NAMES[n]] = [act, CHESS.get(n) if act == 'chess' else None]
        else:
            home = _at(person, PEOPLE[n][3][1:])
            out[NAMES[n]] = [kinds[0 if home else 1], None]
    return out


assert Z('tide_town') == TOWN
