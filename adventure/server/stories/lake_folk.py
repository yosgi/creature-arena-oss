"""The four people of Starfall Lake and their days.

Old Bobber and Old Sinker are brothers. Eleven years ago one huge fish took both their hooks, the lines
crossed, the fish left, and since then they have not spoken. They fish back to back, so that each can hear
whether the other is still there. In the rain there is only one small roof. Auntie Sedge cuts reeds and
mends the boardwalk; Dipper, who lives with her, scoops stars out of the lake at night and sleeps by day.
Once the lake is clear the fish itself comes back: a big pale one, round as the moon, whom they call
Full Moon. It jumps higher on each of three days, and the third time right over the boardwalk.
Nothing here is needed for the main story.
"""
from math import atan2, dist, pi

from field.movement import direction
from stories.episode import Episode
from stories.lake_data import LAKE
from stories.lake_stage import FIRST, NET
from world.regions import cell, center
from world.sky import RAIN

BOBBER, SINKER, SEDGE, DIPPER = 'lake_bobber', 'lake_sinker', 'lake_sedge', 'lake_dipper'
NAMES = {BOBBER: '浮伯', SINKER: '沉叔', SEDGE: '苇姨', DIPPER: '阿勺'}
# (figure, look in web/lake_folk_looks.js)
LOOKS = {BOBBER: (4, 'lake_bobber'), SINKER: (0, 'lake_sinker'), SEDGE: (5, 'lake_sedge'), DIPPER: (3, 'lake_dipper')}
SPEED = 34
# (from this hour, cell, what they do there, which way they look: 0 down, 2 left, 4 up, 6 right). The last entry also holds for the
# hours before the first.
DAYS = {
    BOBBER: ((6, (40, 21), 'fish', 4), (18, (50, 41), 'evening', 6), (21, (50, 40), 'door', 0)),
    SINKER: ((6, (43, 23), 'fish', 0), (18, (54, 41), 'evening', 2), (21, (54, 40), 'door', 0)),
    SEDGE: ((5, (9, 28), 'cut', 6), (10, (5, 28), 'mat', 0), (17, (18, 24), 'mend', 0), (21, (4, 20), 'home', 4)),
    DIPPER: ((6, (8, 9), 'doze', 0), (19, (26, 22), 'scoop', 6)),
}
# Where they wait for the rain to end; whoever stands before the own door already stays there.
WET = {BOBBER: ((34, 22), 2), SINKER: ((35, 22), 6), SEDGE: ((6, 20), 0), DIPPER: ((11, 7), 0)}
ROOF = {WET[BOBBER][0], WET[SINKER][0]}
STAYS = ('door', 'evening', 'home')

# The first talk, by what they are doing.
MEET = {
    SEDGE: {
        '': (('苇姨', '从牧场来的？走栈道中间，边上那几块板子爱翘。'), ('A', '这么长的栈道，都是您修的？'),
             ('苇姨', '我修。湖拆。扯平了。')),
        'mend': (('苇姨', '停。你脚底下那块，松的。'), ('A', '……我能动了吗？'), ('苇姨', '能。慢点儿。它认生。')),
    },
    BOBBER: {
        '': (('浮伯', '嘘。帮我听听，我后头那个老头，还在不在？'), ('A', '在呢。您怎么不自己回头看？'),
             ('浮伯', '回头？十一年没回过了，不能败在今天。')),
        'wet': (('浮伯', '这顶棚是我先来的。'), ('B', '可是您二位都快挤成一个人了。'), ('浮伯', '那是他挤。')),
    },
    SINKER: {
        '': (('沉叔', '……'), ('B', '您好，今天钓着了吗？'), ('沉叔', '后头那个问的？'), ('B', '不是，是我问的。'),
             ('沉叔', '哦。那没有。')),
        'wet': (('沉叔', '棚子漏。'), ('B', '是漏在您那边了。'), ('沉叔', '他那边不漏就行。……别跟他说。')),
    },
    DIPPER: {
        '': (('阿勺', '呼……三百零一……呼……'), ('A', '他在数羊吗？'), ('阿勺', '星星。白天捞不着，我先在梦里数。')),
        'scoop': (('阿勺', '别踩水！星星会碎的！'), ('B', '你在捞星星呀？'), ('阿勺', '嗯。捞上来就不亮了。可我还是想捞。')),
    },
}
LINES = {
    SEDGE: {
        'cut': ('苇子割到脚脖子就停。根留着，明年它自己回来。', '那边那丛不割。鸭子坐着呢，它先来的。'),
        'mat': ('晒席子看天，天看湖，湖看心情。', '一张席子织三天，阿勺睡一晚上就睡出个坑。'),
        'mend': ('栈道为什么拐来拐去？让鸭子的窝呀。直走谁不会。', '锤子？不用。这块板子，坐一坐它就服了。',
                 '篱笆上那盏灯，是我给两个老头挂的。各走各的，总得看得见路。'),
        'home': ('阿勺又跑去捞星星了。门我不锁，灯也不熄。',),
        'wet': ('下雨好。雨一下，那两个老头就得站一块儿。', '席子收了，苇子喝饱了，就我闲着。'),
        'walk': ('边走边说，板子不等人。',),
    },
    BOBBER: {
        'fish': ('那条鱼呀，有这栈道这么长！……好吧，有这块板子这么长。', '我不急。它在底下，我在上头，看谁先饿。',
                 '后头那个下竿总比我重。扑通一声，鱼都吓一跳。'),
        'evening': ('那盏灯挂在篱笆正中间。谁挂的？反正不是我。', '他晚饭又是鱼汤。我闻见的，我可没问。'),
        'door': ('他那边灯还亮着。他不熄，我也不熄。', '夜里湖里有动静，一准儿是那条鱼翻身。'),
        'wet': ('我没跟他站一块儿。是棚子小。', '雨打在湖上，一个圈套一个圈。十一年前那两根线，就这么缠上的。'),
        'walk': ('我先走。……他跟上来没有？',),
    },
    SINKER: {
        'fish': ('钓着了，放了。不是那条。', '他那浮漂，红的，隔着三里都看得见。……我没看。', '柱子上的道道？我刻的。长的是鱼，短的也是鱼。'),
        'evening': ('汤多了一碗。……放篱笆上了。猫吃。', '没有猫。你别问。'),
        'door': ('嗯。睡了。', '他咳了两声。……明天要凉。'),
        'wet': ('挤。', '他站里头。他腿不好。'),
        'walk': ('嗯，走着。',),
    },
    DIPPER: {
        'doze': ('呼……这颗是我的……', '别挡望远镜……我睡着了也看着呢……'),
        'scoop': ('今晚捞了十七颗！倒出来一看，全跑回天上去了。', '苇姨说，桶里那个是月亮，不能带回家，别人也要用。',
                  '湖里的比天上的好，够得着。'),
        'wet': ('下雨天星星都躲起来了。我也躲起来。', '雨点落进湖里，会不会也变成星星呀？'),
        'walk': ('快点快点，天黑了它们就出来了！',),
    },
}
# Before Suicune was met the lake is wrong; while the net is there somebody heard it; then all is well.
NEWS = {
    SEDGE: dict(dark='今天别伸手碰水。水珠往回滚，我修了三十年栈道，头一回见。',
                net='昨晚有人在南岸拖东西，拖得很沉。我听了半宿，没敢点灯。', clear='水又看得见底了。昨晚我数了数，底下的石头一块没少。'),
    BOBBER: dict(dark='收竿了，今天谁也不钓。这水黑得，鱼都不认识它了。',
                 net='南边有动静，咚，咚，像撞在木头上。鱼可没这么大力气。', clear='清了！我一早就看见底下有个大影子。你别告诉后头那个。'),
    SINKER: dict(dark='水不对。鱼都沉底了。', net='泉眼那边。木桩在响。', clear='清了。……他看见那条鱼了？我也看见了。'),
    DIPPER: dict(dark='湖里一颗星星都没有了。昨天还有的……', net='夜里有两个黑衣服的人，走路踩碎了好多星星。往泉眼那边去了。',
                 clear='回来了！全回来了！你看，这儿，这儿，还有那儿！'),
}
# Said once each after the third jump: the first words between the two in eleven years.
MOON = {
    BOBBER: (('浮伯', '……看见了？'), ('沉叔', '看见了。'), ('浮伯', '比我说的还大。'), ('沉叔', '嗯。比你说的大。')),
    SINKER: (('沉叔', '他问我看见没有。'), ('A', '您回他了？'), ('沉叔', '回了。……十一年，就这一句，我想了十一年。')),
    SEDGE: (('苇姨', '满月从栈道上头过去了？难怪，那两个老头今天坐得比平时近。'),),
    DIPPER: (('阿勺', '我就说嘛！桶里装不下的那个月亮，是条鱼！'),),
}
# Where Full Moon jumps: over the east boardwalk, from the south water to the north. Seconds a jump takes.
LEAP, LEAP_TIME, EAST_WALK = ((39, 25), (39, 19)), 3.6, (37, 21, 46, 23)
FENCE = (52, 41)  # between the two gardens, with the lamp
FOLK_TOLD = {name: lambda f, i, flag=flag: flag in f.flags for name, flag in (
    *(('lake_meet:'+key, 'lake_met:'+key) for key in DAYS),
    *((f'lake_news:{key}:{now}',)*2 for key, rows in NEWS.items() for now in (*rows, 'moon')))}


def register(places):
    for key, day in DAYS.items():
        places.spot(key, LAKE, *day[0][1], NAMES[key], 'story', verb='对话')


def plan(key, hour, wet=False):
    """(cell, doing, face) of this person now."""
    day = DAYS[key]
    row = next((row for row in reversed(day) if hour >= row[0]), day[-1])[1:]
    if wet and row[1] not in STAYS:
        return WET[key][0], 'wet', WET[key][1]
    return row


class LakeFolk:
    """Mixed into Field."""

    def init_lake_folk(self):
        self.lake_folk = {}  # key -> dict(pos, goal, path, doing, face, moving)
        self.lake_leap = None  # [which jump, since when], while Full Moon is in the air
        self.lake_turn = {}  # (seat, key) -> lines heard, so that nobody repeats at once

    def lake_plan(self, key):
        return plan(key, self.life.hour(self.now), self.sky in RAIN)

    def lake_folk_of(self, key):
        if key not in self.lake_folk:
            goal, doing, face = self.lake_plan(key)
            self.lake_folk[key] = dict(pos=center(*self.lake_folk_cell(goal)), goal=goal, path=[], face=face,
                                       doing=doing, moving=False)
        return self.lake_folk[key]

    @staticmethod
    def lake_folk_cell(goal):
        """The planned cell. Under the small roof the brothers stand shoulder to shoulder, so there nobody
        is moved to the next free cell, which is the other one's."""
        from activities.life import rest_spot
        return goal if goal in ROOF else rest_spot(LAKE, *goal)

    def lake_folk_held(self, key):
        """Someone talks to this person or is on the way to them."""
        return any(p and p[0] == key for p in self.panel) or any(
            w and tuple(w[1][:2]) == ('spot', key) for w in self.walk_to)

    def tick_lake_folk(self, dt):
        from activities.life import stroll_route
        seen = any(p['region'] == LAKE and not self.offline[i] for i, p in enumerate(self.players))
        for key in DAYS:
            goal, doing, face = self.lake_plan(key)
            who = self.lake_folk_of(key)
            who['moving'] = False
            if goal != who['goal']:
                who['goal'], who['path'] = goal, None
            if who['path'] is None:
                x, y = self.lake_folk_cell(goal)
                # With nobody on the map they are simply there.
                who['path'] = (stroll_route(who['pos'], x, y, LAKE) or []) if seen else []
                if not who['path']:
                    who['pos'] = center(x, y)
            if not who['path']:
                who.update(doing=doing, face=face)
                continue
            who['doing'] = 'walk'
            if self.lake_folk_held(key):
                continue
            left = SPEED*dt
            while who['path'] and left > 0:
                (u, v), (x, y) = who['path'][-1], who['pos']
                far = dist((x, y), (u, v))
                if far:
                    who['face'], who['moving'] = round(atan2(x-u, v-y)*4/pi) % 8, True
                if far <= left:
                    who['pos'] = who['path'].pop()
                    left -= far
                else:
                    who['pos'] = [x+(u-x)*left/far, y+(v-y)*left/far]
                    left = 0

    # ---- Full Moon ----
    def lake_leaps(self):
        """How often it has jumped so far, 0 to 3."""
        return int(self.flags.get('lake_moon', '0').split(':')[0])

    def tick_lake_moon(self):
        """One jump a day, before whoever comes to the east boardwalk by day and has time to look. It counts
        when it is over: whoever leaves in the middle, or loses the connection, sees it anew."""
        x0, y0, x1, y1 = EAST_WALK
        sees = [i for i, p in enumerate(self.players) if p['region'] == LAKE and not self.offline[i]
                and not (self.solo and i) and x0-4 <= p['pos'][0]//24 <= x1+4 and y0-2 <= p['pos'][1]//24 <= y1+3]
        if self.lake_leap:
            n, at = self.lake_leap
            if not sees:
                self.lake_leap = None
            elif self.now-at >= LEAP_TIME:
                self.lake_leap = None
                self.flags['lake_moon'] = f'{n}:{self.egg_morning()}'
                self.want_save = True
            return
        if NET not in self.flags or self.lake_leaps() >= 3 or self.sky in RAIN or self.life.night(self.now):
            return
        last = self.flags.get('lake_moon', '0:-1').split(':')[1]
        there = [i for i in sees if x0 <= self.players[i]['pos'][0]//24 <= x1 and y0 <= self.players[i]['pos'][1]//24 <= y1]
        if there and int(last) != self.egg_morning() and all(self.lake_calm(i) for i in there):
            self.lake_leap = [self.lake_leaps()+1, self.now]
            self.refresh = 0

    def lake_folk_view(self, z):
        if z != LAKE:
            return {}
        out = dict(leaps=self.lake_leaps(), clock=round(self.now, 2), way=[list(c) for c in LEAP], fence=list(FENCE))
        if self.lake_leap:
            out['leap'] = [self.lake_leap[0], round(self.lake_leap[1], 2)]
        return dict(lakeFolk=out)

    def lake_folk_stand(self, z):
        """Nobody walks through them (field/somebody.py)."""
        return [who['pos'] for who in self.lake_folk.values()
                if not who['moving'] and who['doing'] != 'home'] if z == LAKE else ()

    def lake_folk_moves(self):
        return any(who['moving'] for who in self.lake_folk.values()) and any(
            p['region'] == LAKE for p in self.players)

    def lake_folk_point(self, point):
        key = point['id']
        who, (look, outfit) = self.lake_folk_of(key), LOOKS[key]
        x, y = cell(who['pos'])
        point.update(trainer=look, outfit=outfit, lake=key, x=x, y=y, px=round(who['pos'][0], 1),
                     py=round(who['pos'][1], 1), face=who['face'], moving=who['moving'], doing=who['doing'])
        talks = next((p for i, p in enumerate(self.players) if self.panel[i] and self.panel[i][0] == key
                      and p['region'] == LAKE), None)
        if self.lake_leap and who['doing'] == 'fish':
            point['doing'] = 'look'  # the rod is forgotten: both stand and look at it
            point['heed'] = 2 if who['pos'][0] > center(*LEAP[0])[0] else 6
        if talks:
            point['heed'] = direction(talks['pos'][0]-who['pos'][0], talks['pos'][1]-who['pos'][1])
        return point

    def lake_news(self):
        """How the lake is, for the people who live from it, or '' without the story."""
        if not self.tide_story['active']:
            return ''
        if self.lake_leaps() >= 3:
            return 'moon'
        return 'clear' if NET in self.flags else 'net' if FIRST in self.flags else 'dark'

    def lake_folk_part(self, i, key, ticket):
        """Each trainer is told who they are once and each news once, to the last page."""
        if self.untold(i, ticket, 'lake_meet:'+key):
            return 'meet', ''
        now = self.page(ticket, self.lake_news, 'news')
        return ('news', now) if now and self.untold(i, ticket, f'lake_news:{key}:{now}') else ('', '')

    def lake_folk_flag(self, flag):
        if flag not in self.flags:
            self.flags[flag] = '1'
            self.want_save = True

    def lake_folk_rows(self, i, key, part, now):
        """What this person says now, chosen once for each time someone comes."""
        doing = self.lake_folk_of(key)['doing']
        if part == 'meet':
            self.lake_folk_flag('lake_met:'+key)
            return MEET[key].get(doing, MEET[key][''])
        if part == 'news':
            self.lake_folk_flag(f'lake_news:{key}:{now}')
            return MOON[key] if now == 'moon' else ((NAMES[key], NEWS[key][now]),)
        lines = LINES[key][doing]
        n = self.lake_turn.get((i, key, doing), 0)
        self.lake_turn[i, key, doing] = n+1
        return ((NAMES[key], lines[n % len(lines)]),)

    def lake_folk_panel(self, i, key, ticket):
        part = self.lake_folk_part(i, key, ticket)
        rows = self.page(ticket, lambda: self.lake_folk_rows(i, key, *part), part)
        return self.story_panel(dict(ticket=ticket, id=key, title=NAMES[key], buttons=[], form='', level=0,
                                     text=self.tide_lines(rows)))


CARDS = {
    SEDGE: dict(name='苇姨', look=LOOKS[SEDGE], zone=LAKE, line='我修。湖拆。扯平了。', moments=[
        ('lake_met:'+SEDGE, '割苇子，织席子，一个人修整条栈道。'),
        (f'lake_news:{SEDGE}:clear', '水清了以后，把湖底的石头数了一遍。'),
    ]),
    BOBBER: dict(name='浮伯', look=LOOKS[BOBBER], zone=LAKE, line='回头？十一年没回过了。', moments=[
        ('lake_met:'+BOBBER, '跟身后的沉叔背对背钓鱼，十一年没说过话。'),
        (f'lake_news:{BOBBER}:clear', '看见了水底的大影子，叫我们别告诉沉叔。'),
        (f'lake_news:{BOBBER}:moon', '满月从栈道上跳过去那天，他回头跟沉叔说了话。'),
    ]),
    SINKER: dict(name='沉叔', look=LOOKS[SINKER], zone=LAKE, line='他那边不漏就行。', moments=[
        ('lake_met:'+SINKER, '话很少。浮伯在不在，他一直听着。'),
        (f'lake_news:{SINKER}:clear', '也看见了那条鱼，没告诉浮伯。'),
    ]),
    DIPPER: dict(name='阿勺', look=LOOKS[DIPPER], zone=LAKE, line='捞上来就不亮了。可我还是想捞。', moments=[
        ('lake_met:'+DIPPER, '夜里到湖上捞星星，白天在望远镜旁边补觉。'),
        (f'lake_news:{DIPPER}:clear', '湖里的星星全回来了，一颗一颗指给我们看。'),
    ]),
}

EPISODE = Episode(
    'lake_folk', LakeFolk,
    register=register,
    places=frozenset(DAYS),
    talks=frozenset(DAYS),
    told=FOLK_TOLD,
    visible=lambda f, key: False if key == SEDGE and f.lake_folk_of(key)['doing'] == 'home' else None,
    walls=lambda f, z: (FENCE,) if z == LAKE else (),
    view=lambda f, i, z: f.lake_folk_view(z),
    point=lambda f, point: f.lake_folk_point(point),
    people=lambda f, z: f.lake_folk_stand(z),
    panel=lambda f, i, key, ticket: f.lake_folk_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: None,
    start=lambda f: f.init_lake_folk(),
    tick=lambda f, dt: (f.tick_lake_folk(dt), f.tick_lake_moon()) and (f.lake_folk_moves() or bool(f.lake_leap)),
    cards=CARDS)
