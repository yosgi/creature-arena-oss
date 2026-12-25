"""Twelve more people of Tide Town: they have no shop, only their work, a home and each other. Only the
house of Uncle Dowell can be visited.

Shelly sells the fish that Laoting catches, and Hank, who carries the crates, is her brother. Granny
Nettie mends everybody's nets. The skipper keeps the ferry and lives on the landing. The farmer and
Juju have the farm in the north-west, Auntie Indigo is the mother of Pitter and Patter, Captain
Woolsey has given up the sea for wool, Penny brings the post and Uncle Dowell builds boats.

They are residents like those of activities/life.py and follow the hour, the weather and what has
happened; web/tide_folk.js draws their looks and what their hands do: only what goes with the sky, the
fire of the skewer stall and the boat on the beach (Folk.act). Nothing here is saved.
"""
from math import atan2, dist, pi

from stories.episode import Episode
from stories.tide_people import old_news
from world.regions import GATES, REGION_IDS, TOWN, Z, cell, center, route
from world.rooms import ROOMS as OWN_ROOMS
from world.sky import RAIN

FERRY = Z('shipwreck_bay')  # where the ferry goes
HIDDEN = -1  # at home, in a house without a room to visit
DAY, EVENING, NIGHT = 7, 16.5, 20.5
STAY = 18  # seconds at one place of a round


class Person:
    """day, evening, rain and night: places as (column, row, gesture, direction), None for home. With
    several of them somebody goes round. pace in pixels per second."""

    def __init__(self, name, home, day, evening, rain, night=(None,), pace=30, stay=STAY, late=0, room=None, lines=()):
        self.name, self.home, self.pace, self.stay, self.late, self.lines = name, home, pace, stay, late, lines
        self.room = Z(room) if room else HIDDEN  # where they are when at home
        self.rounds = dict(day=day, evening=evening, rain=rain, night=night)


# (condition, line), the most fitting first, as in tide_people.py. Conditions are names in facts(); old
# news comes after the everyday lines. Two names: both have to be true. Once its road is open the ferry
# sails at every hour and in every weather; until then the landing on the other side is being mended.
FOLK = (
    Person('石花', (21, 23), [(36, 33, 'fish', 0), (36, 33, 'fish', 0), (33, 33, 'weigh', 0)], [(42, 29, 'basket', 0)],
           [(36, 33, 'fish', 0)], lines=(
        ('rain', '下雨好啊，鱼都以为自己还在海里。'),
        ('evening', '收摊啦。剩两条小的，有只猫已经等了一下午。'),
        ('give', '电龙吃东西啦？早说呀！明天我挑条没刺的给它。'),
        ('', '鲜鱼！早上还在跟我吵架的鲜鱼！'),
        ('', '阿夯是我弟。搬箱子从来不看路，我这秤就是他撞歪的。'),
        ('', '老汀钓的，归我卖。他天天来问，那条大的在哪儿。卖啦！'))),
    Person('阿夯', (21, 23), [(38, 34, 'crate', 4), (33, 35, 'crate', 0)], [(33, 35, 'skewer', 2)],
           [(38, 34, 'crate', 4), (33, 35, 'crate', 0)], pace=38, stay=7, lines=(
        ('rain', '箱子怕水，我不怕。'),
        ('feast', '干完活来一串，胳膊自己就有劲了。'),
        ('hungry', '等他这火着起来，我都能把码头搬空了。'),
        ('work', '三十一箱。……三十箱？你一说话我就忘了。'),
        ('work', '小心脚下。箱子看不见你，我也看不见你。'),
        ('', '别的本事没有，就是搬得动。'),
        ('', '我姐喊一嗓子，海鸥都掉头。'))),
    Person('梭婆婆', (39, 21), [(5, 28, 'net', 0), (10, 28, 'net', 0)], [(12, 30, 'look', 0)],
           [(38, 22, 'net', 0)], lines=(
        ('rain', '雨是给网洗澡的。我不急。'),
        ('evening', '眼睛花了，手还认得路。走，回家。'),
        ('photo', '你们跟电龙那张合照，弥生给我看了。真好，就是有根鞋带散着。'),
        ('heard', '那条船走的时候，带的是我补的网。结实着呢。'),
        ('', '网补来补去，剩下的还是洞。鱼就是从那儿看我的。'),
        ('', '老汀说网都是他自己补的。我夜里再偷偷补一遍，没告诉他。'))),
    Person('老帆', (35, 37), [(35, 38, 'rope', 0), (35, 36, 'look', 0)], [(35, 37, 'lantern', 0)], [(35, 37, 'look', 0)],
           [(35, 38, 'lantern', 0)], stay=30, lines=(
        ('moored night', '灯先挂着。对岸的码头还在修，等修好了，夜里也开船。'),
        ('night', '夜里我把灯挂出来。灯塔照远的，我照近的。'),
        ('moored rain', '对岸的码头让浪掀了几块板，下着雨也在修。修好了才能开。'),
        ('moored evening', '今天也没开成。对岸的码头还缺几块板，我天天往那边望。'),
        ('moored', '板子还没钉齐，船先歇着。对岸的码头一修好，头一班叫你们。'),
        ('sails rain', '下雨照开。船有雨篷，我有帽子，海本来就是湿的。'),
        ('sails evening', '天晚了也照开。落下一个人，我这觉就睡不踏实。'),
        ('sails', '下一班？人齐就开。……齐了，上来吧。'),
        ('', '我这船慢。慢有慢的好，海鸥也能搭一段。'),
        ('', '老乔守灯塔，我守码头。三十年了，还没凑齐过一顿晚饭。'))),
    Person('禾伯', (6, 14), [(13, 14, 'hoe', 4), (15, 13, 'water', 4), (15, 16, 'hoe', 4)], [(8, 14, 'look', 0)],
           [(13, 14, 'look', 0)], lines=(
        ('rain', '下吧下吧，省我三桶水！'),
        ('evening', '水浇完了，太阳也收工了。'),
        ('', '苗不听话，你得比它还有耐心。'),
        ('', '小枣说，苹果要挑会笑的摘。我看着都一个样。'),
        ('', '麦子的葱油面包，葱是我家的。每回都偷偷给我留两个。'))),
    Person('小枣', (6, 14), [(10, 7, 'pick', 4), (6, 7, 'pick', 4)], [(10, 14, 'apples', 0)], [(10, 9, 'apples', 0)], lines=(
        ('rain', '雨打下来的苹果最甜。抢在虫子前头就行！'),
        ('evening', '篮子满了，我也满了。'),
        ('slept', '我在电龙旁边放了个苹果。第二天去看，只剩核了！'),
        ('', '接着！……哎呀，忘了你手里没篮子。'),
        ('', '禾伯说我摘一个吃一个。才没有。是摘两个，吃一个。'),
        ('', '那边的菜地，我也帮忙浇过一回。就一回，禾伯说够了。'))),
    Person('滴滴', (15, 23), [(28, 25, 'laugh', 6), (32, 22, 'laugh', 6), (36, 24, 'laugh', 2), (32, 22, 'chalk', 0)],
           [(13, 24, 'hop', 6)], [(29, 28, 'splash', 0)], pace=78, stay=3, lines=(
        ('rain', '踩水坑要两只脚一起，才响！'),
        ('evening', '妈妈喊到第三遍，才算真的喊。'),
        ('badge', '你们赢了海音？！那……那我让你们先跑三步。'),
        ('photo', '我们也要跟电龙拍！哒哒说他要站中间。'),
        ('', '抓到你了！……咦，你不是哒哒。'),
        ('', '我是船长，哒哒是船。'))),
    Person('哒哒', (15, 23), [(32, 21, 'laugh', 6), (37, 24, 'laugh', 2), (32, 21, 'laugh', 2), (27, 25, 'chalk', 0)],
           [(11, 24, 'hop', 2)], [(34, 29, 'splash', 0)], pace=74, stay=3, lines=(
        ('rain', '我的鞋会唱歌！咕叽，咕叽。'),
        ('evening', '再玩一会会儿。就一会会儿。'),
        ('', '别告诉滴滴我在这儿。'),
        ('', '我是船。呜——'),
        ('', '滴滴说，影子被踩到就不能动。可是她踩的是她自己的。'))),
    Person('蓝姨', (15, 23), [(7, 22, 'wash', 4), (9, 22, 'wash', 2)], [(14, 23, 'call', 1)], [(14, 23, 'look', 0)],
           stay=26, lines=(
        ('rain', '刚晾上就下！这天跟我家哒哒一样，专挑时候。'),
        ('evening', '滴滴！哒哒！回家吃饭！……这是第二遍了啊。'),
        ('', '五件衣服，七只袜子。……怎么又是七只。'),
        ('', '看见我家那两个没有？看见了就说饭好了。没好也这么说。'),
        ('', '出远门，袜子带够了没？路上什么都买得到，就是买不到干袜子。'))),
    Person('绒爷爷', (57, 29), [(58, 30, 'knit', 0)], [(29, 26, 'knit', 6)], [(56, 30, 'knit', 0)], lines=(
        ('rain', '雨天的线听话，不乱跑。'),
        ('tune', '阿笺吹的这首，我们船上也唱。词我全忘了，调子没忘。'),
        ('', '掌舵四十年。织了毛衣才发现，我最会的是打结。'),
        ('', '这条围巾是给老帆的。他天天站在风里，还嘴硬。'),
        ('', '阿笺是我孙女。她送信，比我当年开船还准时。'))),
    Person('阿笺', (57, 29), [(14, 23, 'post', 7), (24, 30, 'post', 4), (39, 22, 'post', 4), (57, 30, 'post', 4), (28, 30, 'letters', 0)],
           [(28, 24, 'harmonica', 0)], [(28, 30, 'letters', 0), (39, 22, 'post', 4)], [(28, 24, 'harmonica', 0)],
           pace=46, stay=9, late=21.5, lines=(
        ('night', '夜里要吹轻一点。灯塔那边有一位，听着听着，尾巴会跟着亮。'),
        ('rain', '信不能湿。我湿一点没关系。'),
        ('evening', '最后一封送完，就轮到我自己出声了。'),
        ('letters', '乔叔叫我别惦记那个饼干盒。我就问了一句。……三句。'),
        ('', '信不重。重的是有人在门口等。'),
        ('', '梭婆婆的信，都是她寄给自己的。她说，拆信高兴。'))),
    Person('刨子叔', (24, 29), [(11, 33, 'hammer', 2), (11, 34, 'plane', 2)], [(29, 33, 'skewer', 6)], [(11, 34, 'look', 0)], room='room.boat_home', lines=(
        ('rain', '下雨正好，看看哪儿漏。'),
        ('feast', '阿夯吃三串，我吃一串，账我们对半分。……好像哪里不对。'),
        ('hungry', '闻不着香味。看来今天这火又没着。'),
        ('wet', '漆还没干，我只看，不碰。明天一早就下水。'),
        ('', '船是一刀一刀，慢慢想出来的。'),
        ('bare', '这船要下水，还差层漆。刷子在那边，颜色随你们。'),
        ('', '我家屋顶就是条旧船。下雨的时候，睡着睡着就出海了。'))),
)
SHIFT = .13  # hours between two of them, so that they do not all leave at once


class Folk:
    """One of them on the map; the same fields as life.Resident."""

    def __init__(self, n, k, hour, sky=None):
        self.n, self.k, self.folk = n, k, FOLK[k]
        self.shown = (self.folk.name, k % 8)  # web/tide_folk.js dresses them
        self.turn, self.quiet = 0, 0
        self.settle(hour, sky)

    def period(self, hour, sky):
        who, h = self.folk, (hour-self.k*SHIFT) % 24
        if DAY <= h < NIGHT:
            return 'rain' if sky in RAIN else 'day' if h < EVENING else 'evening'
        # Nobody plays outside in the rain at night; the lantern of the ferry hangs there in all weathers.
        return 'home' if who.late and (sky in RAIN or not NIGHT <= h < who.late) else 'night'

    def place(self):
        """The place to be at now, None for home."""
        row = self.folk.rounds.get(self.part, (None,))
        return row[self.turn % len(row)]

    def settle(self, hour, sky):
        """At the right place at once, for a new day or while nobody is in town."""
        self.part = self.period(hour, sky)
        spot = self.place()
        self.z, self.pos = (TOWN, center(*spot[:2])) if spot else (self.folk.room, self.indoors())
        self.waypoints, self.moving, self.met, self.next = [], False, False, None
        self.direction = spot[3] if spot else 0

    def indoors(self):
        """Where they stand at home."""
        return center(*(self.folk.home if self.folk.room == HIDDEN else OWN_ROOMS[REGION_IDS[self.folk.room]]['post']))

    def step(self, f, dt, held):
        hour = f.life.hour(f.now)
        if not any(p['region'] in (TOWN, self.folk.room) for p in f.players):
            if f.now >= self.quiet:
                self.quiet = f.now+5
                self.settle(hour, f.sky)
            return
        self.moving = False
        if held:
            return
        part = self.period(hour, f.sky)
        if part != self.part:
            self.part, self.turn, self.next = part, 0, None
            self.go()
        elif self.next is not None and f.now >= self.next and len(self.folk.rounds.get(part, ())) > 1:
            self.turn, self.next = self.turn+1, None
            self.go()
        left = self.folk.pace*dt
        while self.waypoints and left > 0:
            q = self.waypoints[-1]
            gap = dist(self.pos, q)
            if gap > .5:
                self.moving = True
                self.direction = round(atan2(self.pos[0]-q[0], q[1]-self.pos[1])*4/pi) % 8
            if gap <= left:
                self.pos, left = list(q), left-gap
                self.waypoints.pop()
            else:
                self.pos = [a+(b-a)*left/gap for a, b in zip(self.pos, q)]
                left = 0
        if self.waypoints:
            return
        spot = self.place()
        if not spot:
            if getattr(self, 'aside', None):
                return  # beside the door for a moment
            if self.z == TOWN:
                self.enter()
            else:
                self.direction = 0
        elif self.z != TOWN:
            self.leave()  # out at the door
        elif self.next is None:
            self.next, self.direction = f.now+self.folk.stay+self.k % 3, spot[3]

    def go(self):
        spot = self.place()
        if self.z != TOWN:
            if self.z == HIDDEN and spot:
                self.leave()
            elif self.z != HIDDEN:
                self.waypoints = route(self.pos, self.door() if spot else self.indoors(), self.z, travel=True)
            return
        from activities.life import stroll_route  # imports the stories itself
        goal = center(*(spot[:2] if spot else self.folk.home))
        self.waypoints = [] if dist(self.pos, goal) < 1 else stroll_route(self.pos, *cell(goal), TOWN)

    def door(self):
        return center(*(GATES[self.folk.room][0][k] for k in 'xy'))

    def enter(self):
        self.z = self.folk.room
        if self.z != HIDDEN:
            self.pos = self.door()
            self.waypoints = route(self.pos, self.indoors(), self.z, travel=True)

    def leave(self):
        self.z, self.pos = TOWN, center(*self.folk.home)
        self.go()

    def act(self, f):
        """[gesture, direction] or None. A crate is carried on the way to the landing, not back."""
        spot = self.place()
        if self.z != TOWN or not spot or getattr(self, 'aside', None) and not self.waypoints:
            return None  # nor beside their work, while a trainer needs the room
        if self.moving or self.waypoints:
            return ['carry', None] if spot[2] == 'crate' and self.turn % 2 else None
        gesture = spot[2]
        if gesture == 'skewer' and not fire(f):
            gesture = 'hungry'
        elif gesture in ('hammer', 'plane') and (boards := painted(f)):
            # No plane on fresh paint, and no tool at all on the finished boat.
            gesture = 'look' if boards == 'all' else 'hammer'
        return [gesture, spot[3]]

    def words(self, f, i):
        now = facts(f, self)
        old = old_news(f)
        lines = [(key in old, line) for key, line in self.folk.lines if all(now[k] for k in key.split())]
        fitting = [line for late in (False, True) for old_line, line in lines if old_line == late]
        at, turn = f.tide_said.get((i, self.n), (None, 0))
        part = (f.life.day(f.now), self.part)
        turn = turn+1 if at == part else 0
        if len(fitting) > 1 and fitting[turn % len(fitting)] == f.tide_last.get((i, self.n)):
            turn += 1
        f.tide_said[i, self.n] = (part, turn)
        line = f.tide_last[i, self.n] = fitting[turn % len(fitting)]
        return line


def fire(f):
    """Whether skewers come off the grill now, as the page shows it: during a scene of the stall the
    fire is out for a moment, and the first time nothing is done before the end."""
    s = f.egg_scene
    if s and s['egg'].id == 'skewers' and (grill := s['props'].get('grill')):
        return grill in ('done', 'lit')
    state, day = f.egg_props.get('skewers.grill', (None, None))
    return state == 'lit' and (day is None or day == f.egg_morning())


def painted(f):
    """'some' or 'all' boards of the boat on the beach, or None."""
    from activities.tide_play import BOARDS, coats  # which imports the stories
    done = len(coats(f)[0])
    return 'all' if done >= BOARDS else 'some' if done else None


def facts(f, person):
    """Only what has happened and what can be seen now."""
    story, active, eating = f.tide_story, f.tide_story['active'], person.part == 'evening'
    sails = f.gate_open(TOWN, FERRY)
    at_boat = person.z == TOWN and not eating  # in the evening he stands at the skewers
    given, lit = active and 'give' in story['choice'], fire(f)
    return dict(
        rain=f.sky in RAIN, evening=eating, night=person.part == 'night', work=person.part == 'day',
        tune=(acts(f, TOWN).get('阿笺') or [''])[0] == 'harmonica', wet=painted(f) == 'all' and at_boat,
        sails=sails, moored=not sails, bare=painted(f) != 'all' and at_boat, feast=eating and lit, hungry=eating and not lit, give=given,
        slept=given and story['since'] is not None and story['since'] < f.life.day(f.now),
        heard=active and story['heard'], photo=active and bool(f.dragon_photo()),
        letters=active and bool(story['letters'] and story['letters']['told']),
        badge=any(row.get('tide') == '胜利' for row in f.seen[:1 if f.solo else 2]))


def arrive(first, hour, sky=None):
    """All of them, numbered after the residents of life.PEOPLE."""
    return [Folk(first+k, k, hour, sky) for k in range(len(FOLK))]


def of(f):
    return [p for p in f.life.residents if hasattr(p, 'folk')]


def acts(f, z):
    return {p.folk.name: act for p in of(f) for act in [p.act(f)] if act} if z == TOWN else {}


def stall_open(f):
    """Whether Shelly is at her stall, next to the scale."""
    shelly = of(f)[0]
    return shelly.z == TOWN and shelly.part in ('day', 'rain') and not shelly.waypoints


EPISODE = Episode('tide_folk', folk=arrive)
