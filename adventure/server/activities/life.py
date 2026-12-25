"""Local life in a shared exploration room."""
from math import dist, atan2, pi
from random import Random, SystemRandom

from activities import elbow_room, fishing
from activities import shop
from activities.items import ITEMS
from creatures.field_data import FORMS, partner_rarity
from i18n import say
from stories import registry
from world import swimmers
from world.regions import (GATES, OUTDOORS, ROOMS, TILE, Z, ROOM_POS, ZONES, REGION_IDS, cell,
                           center, clear, counter_cell, keeper_cell, neighbours, route, visible)
from world.rooms import ROOMS as OWN_ROOMS

# What the first of them says by day while the way to the lake is still closed.
# Name, portrait, indoor post, daytime post, two lines of dialogue.
PEOPLE = [
    ('阿澄', 8, (Z('room.lab'), 3, 4), (Z('tide_town'), 26, 16),
     '我在照相馆右边那棵树上系了条丝带。穿过去就到星落湖南岸了。', '嘘，我在听风。……没事了，是我肚子在叫。'),
    ('弥生', 9, (Z('room.photo_studio'), 7, 4), (Z('tide_town'), 45, 25),
     '衣服在铺子里随便试，不买也行。要拍灯塔，等窗子亮起来再去。', '底片还没干。你看，角上那两个人又没站好。'),
    ('老汀', 10, (Z('room.tackle_shop'), 3, 4), (Z('tide_town'), 13, 30),
     '浮漂轻轻点两下，别理它。等它猛地一沉，再提竿！白天有杰尼龟，夜里碰得上化石盔。', '夜钓啊？带几粒香饵。咬了钩，它肯多等你一会儿。'),
    ('麦子', 11, (Z('room.bakery'), 7, 4), (Z('tide_town'), 44, 29),
     '刚出炉。别把两块都吃了，给同行的那位也留一块吧。', '明早的面团醒着呢，我倒是困了。'),
    ('乔叔', 10, (Z('room.lighthouse'), 3, 5), (Z('tide_town'), 19, 37),
     '有条小路连着沉船湾和月见洞。天一黑，湾里断船北边的石头就会发亮。', '看见海上那两个小点没？最后两条船也回来了。'),
    ('小穗', 9, (Z('room.windmill'), 7, 4), (Z('windmill_meadow'), 32, 15),
     '磨坊正南，路边有棵树一直往外吹冷风。穿过去就是雾松林。', '听，磨盘还在转。明早镇上等着这袋面粉呢。'),
    ('阿牧', 12, (Z('room.herder_hut'), 3, 4), (Z('ranch'), 30, 20),
     '小羊总往西边跑。风车底下那条小路，连它都知道。', '嘘。铃铛都裹好了，让它们睡会儿吧。'),
    ('青禾', 11, (Z('room.herbalist'), 7, 4), (Z('ranch'), 40, 28),
     '打赢了，它会趴一会儿。别发呆，赶紧投球。', '这些捣碎的叶子，闻着像不像下过雨的森林？'),
    ('砾子', 13, (Z('room.wreck_hold'), 3, 3), (Z('shipwreck_bay'), 35, 28),
     '我在这儿等天黑。右边那块石头后面有条矿道，白天可看不清。', '船往下沉的时候，那只铜钟还响了一下。'),
    ('石伯', 12, (Z('room.miner_shelter'), 7, 4), (Z('moonview_cave'), 38, 27),
     '避难所正南有块大石头。等夜里矿石发光，顺着石缝能走到海边。', '从这儿出去闻到海腥味，别慌。那头就是沉船湾。'),
]
# A room with a plan of its own says itself where its resident stands.
PEOPLE = [(name, look, (inside[0], *OWN_ROOMS.get(REGION_IDS[inside[0]], {}).get('post', inside[1:])),
           *rest) for name, look, inside, *rest in PEOPLE]
# Each discovery permanently opens both directions for this expedition.
PASSAGES = [
    ('芦苇隧道', (Z('tide_town'), 49, 21), (Z('starfall_lake'), 32, 35), False),
    ('穿林风道', (Z('windmill_meadow'), 36, 24), (Z('mist_pines'), 28, 20), False),
    ('夜光矿道', (Z('moonview_cave'), 37, 24), (Z('shipwreck_bay'), 39, 28), True),
]
# One convenient cast per region. Any accessible shoreline works.
PIERS = {Z(k): v for k, v in [('mist_pines', (28, 30)), ('evergreen_wood', (27, 29)),
                              ('windmill_meadow', (45, 38)), ('starfall_lake', (33, 34)),
                              ('rocky_shore', (36, 41)), ('tide_town', (33, 41)),
                              ('white_sand', (34, 41)), ('shipwreck_bay', (34, 41))]}
BALLS = [('balls', 1, 5), ('balls', 5, 22)]
# The key is the room's position in ROOMS, which is also the number of the resident who lives
# there.
GOODS = {
    ROOM_POS['room.lab']: BALLS,
    ROOM_POS['room.photo_studio']: [],
    ROOM_POS['room.tackle_shop']: [('bait', 1, 6)],
    ROOM_POS['room.bakery']: [('bread', 1, 9)],
    ROOM_POS['room.herbalist']: BALLS,
}
# Two self-service counters in the harbour. Extra goods and daily offers of each shop are in
# shop.EXTRA and shop.SPECIALS.
GOODS.update(shop.COUNTER_POS)
# Shop assistants serve while the owner walks outside by day and leave when the owner is behind the
# counter in the evening. The Maple bakery has no resident, so its assistant is always there.
# (name, look, outfit, greeting, line when buying)
KEEPERS = {ROOM_POS[k]: v for k, v in {
    'room.lab': ('豆丁', 2, 'labcoat', '欢迎！阿澄在外面呢，球找我拿。', '每一颗我都擦过，丢出去可漂亮了。'),
    'room.photo_studio': ('小影', 5, 'purple_dress', '请进！看中哪件，随便试。', '转一圈给我看看？好看，真好看。'),
    'room.tackle_shop': ('鱼丸', 1, 'fisher', '老汀去海边占位子啦！要香饵吗？', '这桶是今早拌的，鱼闻见就走不动。'),
    'room.bakery': ('面团', 3, 'baker', '欢迎！小心烫，刚出炉的。', '蜂蜜面包吃一个，能一口气跑到风车那边。'),
    'room.herbalist': ('薄荷', 7, 'green_dress', '闻到了吗？今天晒的是甜树果。', '出远门的话，多带几颗球准没错。'),
    'room.maple_bakery': ('枫婆婆', 4, 'granny', '来得正好，枫糖卷还热着。', '不着急，慢慢挑。试吃的那块不算钱。'),
}.items()}
HOUR = 60  # real seconds: a day is 24 minutes, ten of them until it gets dark on the first one


# Residents take a short walk between two stops, then walk home at dusk.
STROLLS = [(29, 15), (38, 24), (38, 35), (51, 29), (28, 29),
           (28, 13), (33, 19), (38, 31), (35, 31), (41, 25)]


def rest_spot(z, x, y):
    from field.spacing import rest_spot
    return rest_spot(z, x, y)


def stroll_route(pos, x, y, z):
    # spacing imports this module, so import it on use.
    from field.spacing import stroll_route
    return stroll_route(pos, x, y, z)


class Assistant:
    """Who minds a shop while its owner is out. At a change of shift both are in the room for a
    moment: the assistant stands aside (rooms: aside), the owner waits (rooms: wait), and one follows
    the other behind the counter. They come and go by the door."""
    SPEED = 30

    def __init__(self, n, night):
        z = n+OUTDOORS
        self.z, (aside, wait) = z, (center(*OWN_ROOMS[REGION_IDS[z]][k]) for k in ('aside', 'wait'))
        self.desk, self.aside, self.wait = center(*keeper_cell(z)), aside, wait
        self.door = center(*(GATES[z][0][k] for k in 'xy'))
        self.pos = None if night else self.desk  # None: not in the room
        self.goal, self.waypoints, self.direction, self.moving = None, [], 0, False
        self.yields = night  # the way behind the counter belongs to the owner

    def clear_of_desk(self):
        return self.pos in (None, self.aside)

    def step(self, dt, owner, night):
        self.moving = False
        away = dist(owner.pos, self.desk) if owner.z == self.z else None
        # From the moment the owner waits until they stand there, and in the morning until they are
        # past the place to wait. Their way to the door may come close to the counter again.
        if away is None or not night and away > dist(self.wait, self.desk)+1:
            self.yields = False
        elif away < 1 or night and owner.pos == self.wait:
            self.yields = True
        goal = None if night and away is not None and away < 1 else self.aside if self.yields else self.desk
        if self.pos is None:
            if goal is None:
                return
            self.pos, self.goal = self.door, None
        to = goal or self.door
        if self.goal != to:
            self.goal = to
            self.waypoints = [] if self.pos == to else route(self.pos, to, self.z, travel=True)
        if self.waypoints:
            go(self, dt*self.SPEED)
        if goal is None and self.pos == self.door:
            self.pos = None


def go(person, far):
    """One step along the waypoints. Whether the next one was reached."""
    x, y = person.pos
    u, v = person.waypoints[-1]
    d = dist(person.pos, (u, v))
    if d:
        person.moving = True
        person.direction = round(atan2(x-u, v-y)*4/pi)%8
    if d <= far:
        person.pos = person.waypoints.pop()
        return True
    person.pos = [x+(u-x)*far/d, y+(v-y)*far/d]
    return False


PATIENCE = 6  # seconds somebody waits when there is no way round
FOLLOW = 30  # pixels between two who walk the same way
AHEAD = 58  # pixels they look ahead


def behind(f, person):
    """Whether somebody goes the same way just ahead: two who leave one house together would walk as one.
    The one behind waits until there is room between them."""
    step = lambda r: (r.waypoints[-1][0]-r.pos[0], r.waypoints[-1][1]-r.pos[1])
    dx, dy = step(person)
    room = FOLLOW+10 if getattr(person, 'follows', False) else FOLLOW
    person.follows = False
    for r in f.life.residents:
        if r is person or r.z != person.z or not r.waypoints or getattr(r, 'follows', False):
            continue
        gap = r.pos[0]-person.pos[0], r.pos[1]-person.pos[1]
        far, (u, v) = dist(r.pos, person.pos), step(r)
        ahead = gap[0]*dx+gap[1]*dy
        same = u*dx+v*dy > .7*max(1e-6, dist((u, v), (0, 0))*dist((dx, dy), (0, 0)))
        if far < room and same and (ahead > 0 or far < 1 and r.n < person.n):
            person.follows = True
            return True
    return False


def give_way(f, person, kept=frozenset()):
    """Residents walk round the trainers who stand still, and not between the two; nor does that lead
    them through a creature that stays where it is. kept: more cells to stay out of (elbow_room.py).
    True while one waits."""
    from field.spacing import beasts
    if not person.waypoints or person.z >= OUTDOORS:
        return False
    if behind(f, person):
        return True
    still = [cell(p['pos']) for p in f.players if p['region'] == person.z and not p['moving'] and not p.get('ride')]
    # Round each other as well, but nobody waits for that: two may share a doorstep for a moment.
    others = {cell(r.pos) for r in f.life.residents
              if r is not person and r.z == person.z and not r.waypoints}
    if not still and not kept and not others:
        return False
    # Nobody stops right on top of a trainer, but from there they still walk round a busy one.
    near = any(p['region'] == person.z and not p.get('ride') and dist(p['pos'], person.pos) < TILE for p in f.players)
    if near and not kept and cell(person.waypoints[0]) not in still:
        return False
    taken = set(still) | kept
    if len(still) == 2 and max(abs(still[0][k]-still[1][k]) for k in (0, 1)) <= 2:
        taken.add(tuple((still[0][k]+still[1][k])//2 for k in (0, 1)))
    goal = person.waypoints[0]
    others -= {cell(goal)}
    taken |= beasts(person.z) | others
    taken.discard(cell(person.pos))
    # The next steps, a little more than two cells.
    at, free = person.pos, True
    for q in person.waypoints[:-3:-1]:
        far = dist(at, q)
        q = q if far <= AHEAD else [a+(b-a)*AHEAD/far for a, b in zip(at, q)]
        free, at = free and visible(at, q, person.z, taken), q
        if far > AHEAD:
            break
    if free:
        person.waits = None
        return False
    around = None if cell(goal) in taken else route(person.pos, goal, person.z, travel=True, blocked=taken)
    if around:
        person.waypoints = around
        return False
    if not kept and not still or near and cell(goal) not in still and (cell(goal) not in kept or cell(person.pos) in kept):
        return False
    if cell(goal) in still or cell(goal) in kept:
        return True  # a trainer has their place just now
    if getattr(person, 'waits', None) is None:
        person.waits = f.now
    return f.now-person.waits < PATIENCE


class Resident:
    def __init__(self, n, now, night):
        self.n = n
        self.shown = PEOPLE[n][:2]  # name and look
        self.inside, self.outside = PEOPLE[n][2:4]
        self.z, x, y = self.inside if night else self.outside
        self.pos = center(*rest_spot(self.z, x, y))
        self.waypoints = []
        self.next = now+8+n*.8
        self.direction = 0
        self.moving = False
        self.to_work = False
        self.assistant = (Assistant(n, night) if n in KEEPERS and self.inside[0] == n+OUTDOORS
                          and 'aside' in OWN_ROOMS.get(REGION_IDS[n+OUTDOORS], {}) else None)

    def walk(self, x, y, stop=True):
        # A stop (post or stroll) too close to a battle place or a door moves to the nearest free
        # cell. Walking to a door (stop=False) does not.
        if stop:
            x, y = rest_spot(self.z, x, y)
        self.waypoints = stroll_route(self.pos, x, y, self.z)

    def step(self, now, dt, night, held):
        self.moving = False
        if held:
            return
        indoors = self.z >= OUTDOORS
        # The counter is handed over: nobody leaves it before the other is there, and nobody steps
        # behind it before the other is out of the way.
        shift = self.assistant if indoors else None
        if shift and not night and self.pos == shift.desk and shift.pos != shift.aside:
            return
        if shift and night and self.pos == shift.wait and not self.waypoints and shift.clear_of_desk():
            self.walk(*self.inside[1:])
        # On the way out, or held up in the doorway by a talk, when evening comes: back inside.
        gate = GATES[self.inside[0]][0]
        if indoors and night and (self.waypoints or [self.pos])[0] == center(gate['x'], gate['y']):
            self.walk(*(cell(shift.wait) if shift else self.inside[1:]), stop=not shift)
        if indoors != night:
            # Finish the walk to the nearest door before changing maps.
            x, y = ROOMS[self.n][1:3]
            out = GATES[self.inside[0]][0]
            door = (out['x'], out['y']) if indoors else (x, y+1)
            if self.pos == center(*door):
                self.z = self.inside[0] if night else self.outside[0]
                self.pos = center(out['x'], out['y']-1) if night else center(x, y+1)
                if night and self.assistant:
                    self.walk(*cell(self.assistant.wait), stop=False)
                else:
                    self.walk(*(self.inside if night else self.outside)[1:])
                self.to_work = False
            elif not self.waypoints or self.waypoints[0] != center(*door):
                self.walk(*door, stop=False)
        elif not indoors and now >= self.next and not self.waypoints:
            self.walk(*(self.outside[1:] if self.to_work else STROLLS[self.n]))
            self.to_work = not self.to_work
        if not self.waypoints:
            return
        if go(self, dt*26):
            self.next = now+5+self.n%4


class Life:
    def __init__(self, seed):
        self.rng = Random(seed)
        self.offset = 8 * HOUR
        # What was used in a room with its own plan: {(room, piece): (how often, when)}. Both
        # trainers see it move (web/rooms); nothing depends on it, so it is not saved.
        self.touched = {}
        self.gather(0, False)
        self.coins = [30, 30]
        self.bags = [dict(balls=10, bait=0, bread=0, autoBait=True)
                     for _ in range(2)]
        self.sprint = [0, 0]
        self.lines = [None, None]
        self.talk = [None, None]
        self.tells = [None, None]  # (panel, resident) of a story told by a resident
        self.ticket = 0
        # Fishing: cast number, token bucket for reeling input, latest catch. The number starts at
        # random so that it never matches one the client remembers from before a restart; no other
        # random stream is touched.
        self.casts = SystemRandom().randrange(1<<20)
        self.hauls = [None, None]
        self.hauls_serial = SystemRandom().randrange(1<<20)
        self.found = set()
        self.votes = [None, None]
        # Lasting effects, wardrobe, daily offers bought, and nights slept (shop.py).
        shop.init_life(self)

    def gather(self, now, night, sky=None):
        """Everybody at the right place: PEOPLE, then those a story adds, who have no shop or room."""
        self.residents = [Resident(n, now, night) for n in range(len(PEOPLE))]
        for folk in registry.hooks('folk'):
            self.residents += folk(len(self.residents), self.hour(now), sky)

    def hour(self, now):
        return (self.offset + now) / HOUR % 24

    def day(self, now):
        return int((self.offset + now) // (24 * HOUR))

    def night(self, now):
        return not 6 <= self.hour(now) < 18

    def touch(self, z, piece, now):
        self.touched[z, piece] = (self.touched.get((z, piece), (0, 0))[0]+1, now)

    def desk(self, n):
        return counter_cell(n+OUTDOORS)

    def serving(self, n):
        """Whether this resident stands behind the counter of their own shop."""
        return (n in GOODS and n < len(PEOPLE) and self.residents[n].z == n+OUTDOORS
                and 'keeper' in OWN_ROOMS.get(REGION_IDS[n+OUTDOORS], {})
                and dist(self.residents[n].pos, center(*keeper_cell(n+OUTDOORS))) < 7)

    def teller(self, f, i):
        """The resident who tells trainer i the story of the open panel, or None."""
        told, panel = self.tells[i], f.panel[i]
        return told[1] if told and panel and panel[0] == told[0] else None

    def post(self, n):
        person = self.residents[n]
        return person.z, *cell(person.pos)

    def rest(self, f, i, hour, agreed=False):
        if type(hour) is not int or hour not in (8, 20):
            return
        if any(f.fights) or any(self.lines):
            return f.notice(i, '先结束对战或收竿吧。')
        if not agreed and f.ask_rest(i, hour):
            return
        self.votes[i] = (hour, f.now+20)
        other = self.votes[1-i]
        if (not agreed and not f.solo and not f.offline[1-i]
            and not (other and other[1] > f.now and other[0] == hour)):
            f.notice(i, '等好友也选同一时间。')
            return f.notice(1-i, say('好友想休息到{hour}点。点背包一起休息。', hour=hour))
        self.votes = [None, None]
        current = self.offset + f.now
        target = (self.day(f.now)*24 + hour)*HOUR
        if target <= current:
            target += 24*HOUR
        self.offset = target-f.now
        f.want_save = True
        self.gather(f.now, hour == 20, f.sky)
        for j in range(2):
            self.talk[j] = None
            f.notice(j, '天亮了。' if hour == 8 else '镇上的灯亮了。')

    def keeper(self, n):
        """The assistant now serving in this shop, or None while the owner is behind the counter.
        One of the two serves at every moment, a change of shift included."""
        if n in KEEPERS and not self.serving(n) and self.assistant_at(n):
            return KEEPERS[n]

    def assistant_at(self, n):
        """Where the assistant of this shop is in the room, in cells, or None."""
        a = self.residents[n].assistant if n < len(PEOPLE) else None
        if not a:
            return keeper_cell(n+OUTDOORS) if n in KEEPERS and not any(r.z == n+OUTDOORS for r in self.residents) else None
        return a.pos and tuple(round(v/TILE-.5, 2) for v in a.pos)

    def keeper_view(self, n):
        """Fields of the scene: keeper serves, leaving is an assistant who no longer does, or not
        yet; gait is how they walk: [direction, moving, whether the owner is in the room]."""
        at = self.assistant_at(n) if n in KEEPERS else None
        if not at:
            return dict(keeper=None)
        k = KEEPERS[n]
        out = {'keeper': None, 'keeper' if self.keeper(n) else 'leaving': [*k[:3], *at, k[3]]}
        a = self.residents[n].assistant if n < len(PEOPLE) else None
        if a and (a.moving or self.residents[n].z == a.z):
            out['gait'] = [a.direction, a.moving, self.residents[n].z == a.z]
        return out

    def speak(self, f, i, n, counter):
        own = not counter and n >= len(PEOPLE) and self.residents[n]  # somebody a story added
        if not counter:
            for seat in f.witnesses(i):
                f.seen[seat]['met:'+self.residents[n].shown[0]] = '1'
        if not counter and not own and any(talk(f, i, n) for talk in registry.hooks('talk')):
            self.tells[i] = f.panel[i] and (f.panel[i][0], n)
            return
        self.ticket += 1
        keeper = self.keeper(n) if counter else None
        goods = None if own else GOODS.get(n)  # the numbers of rooms and of added people overlap
        # Whoever is behind their own counter serves; the box with the coins is for an empty shop.
        owner = counter and self.serving(n)
        self.talk[i] = dict(id=self.ticket, n=n, counter=counter,
                            name=keeper[0] if keeper else "自助柜台" if counter and not owner else self.residents[n].shown[0],
                            shop_name=None if own else shop.LABELS.get(n),
                            text=(own and own.words(f, i) or n == 3 and f.tide_errand_words()
                                  or (keeper[4] if keeper else "把零钱放进木盒里。" if counter and not owner
                                      else f.town_words(i, n)) or PEOPLE[n][4+self.night(f.now)]),
                            offers=shop.offers(self, f, i, n, goods) if goods is not None else None,
                            message='')
        if not counter and f.town_treat(i, n, self.talk[i]['text']):
            self.talk[i]['offers'] = None  # a present is not sold in the same breath
        # A friend who stands beside them hears it too, once for the same words; people with several things
        # to say stop the friend once in each part of the day. A shop opens for one of them, and
        # the other only gets the greeting.
        words = ('talk', n, f.town_moment(i, n, self.talk[i]['text']))
        if counter or words in f.heard:
            return
        # The greeting of a shop stops nobody, so everybody near gets it.
        j = next(iter(f.witnesses(i)[1:]), None) if goods is not None else f.beside_chat(i)
        if j is None or not f.can_listen(j, i) or f.busy(j, include_walk=False):
            return
        f.heard.add(words)
        f.town_overheard(j, i, n)
        if goods is not None:
            return f.notice(j, self.talk[i]['text'])
        way = f.halt(j)
        self.ticket += 1
        self.talk[j] = dict(self.talk[i], id=self.ticket)
        f.finish_step(j, way)
        f.changes[j] += 1

    def buy(self, f, i, request):
        panel = self.talk[i]
        if not panel or not panel['offers'] or not isinstance(request, list) or len(request) != 2:
            return
        ticket, slot = request
        n = panel['n']
        if (type(ticket) is not int or ticket != panel['id'] or
                type(slot) is not int or not 0 <= slot < len(panel['offers'])):
            return
        # The harbour counters have no resident, so their position cannot come from a resident
        # number.
        z, x, y = (n+OUTDOORS, *self.desk(n)) if panel['counter'] or self.serving(n) else self.post(n)
        p = f.players[i]
        if p['region'] != z or dist(p['pos'], center(x, y)) > 46:
            self.talk[i] = None
            return
        item, coins = panel['offers'][slot][0], self.coins[i]
        self.ticket += 1
        panel['id'] = self.ticket
        if not f.ch4_shop_ok(i, 'balls' if item in shop.BALL_KINDS else item):
            # On a held day the balls are at the homing society. Balls bought now would be cut off
            # by the bag limit when they return, so none are sold.
            from stories.chapter4 import SHOP_HOLDING
            panel['message'] = SHOP_HOLDING
        else:
            panel['message'] = shop.purchase(self, f, i, n, panel['offers'][slot])
        panel['bought'] = self.coins[i] < coins
        # The offer or the badges may have changed, so rebuild the shelf after each purchase.
        # Order and indexes stay the same.
        panel['offers'] = shop.offers(self, f, i, n, GOODS[n])

    def use(self, f, i, value):
        if shop.use(self, f, i, value):
            return
        bag = self.bags[i]
        if value == 'bread' and bag['bread'] and any(self.sprint[seat] <= f.now
                                                      for seat in shop.sharing(f, i)):
            bag['bread'] -= 1
            for seat in shop.sharing(f, i):
                self.sprint[seat] = f.now+90
                if seat != i:
                    f.notice(seat, say('{name}分给你半个蜂蜜面包，脚步轻快了。', name=f.partner_name(seat)))
        elif (isinstance(value, list) and len(value) == 2 and
              value[0] == 'autoBait' and type(value[1]) is bool):
            bag[value[0]] = value[1]

    def saved_bags(self):
        """Bags as saved. A fishing line is not saved, but its bait is already spent. The save
        gives it back (up to the limit), so a restart with a line in the water does not lose
        it; the next save after the line is in stores the real number.
        """
        out = [dict(b) for b in self.bags]
        for i, line in enumerate(self.lines):
            if line and line.get('baitSpent', line.get('bait')):
                out[i]['bait'] = min(ITEMS['bait'][1], out[i].get('bait', 0)+1)
        return out

    def cast(self, f, i, z, x, y):
        """Cast: schedule one to three nibbles and one real bite, and send the times to the
        client, which draws the float itself.
        """
        bag = self.bags[i]
        bait = bool(bag['autoBait'] and bag['bait'] > 0)
        bait_spent = bait and not shop.equipped(f, i, 'save_bait')
        bag['bait'] -= int(bait_spent)
        nibbles, bite, window = fishing.schedule(self.rng, bait)
        self.casts += 1
        now = f.now
        self.lines[i] = dict(id=self.casts, z=z, x=x, y=y, cast=now,
                             nibbles=[now+n for n in nibbles], bite=now+bite, window=window,
                             end=now+bite+window+fishing.TABLE['grace'], bait=bait,
                             baitSpent=bait_spent, night=self.night(now), phase='wait')

    def reel(self, f, i, value=None):
        """Pull up. Only inside the window of the real bite does the fish hook (judged by the
        server with some network tolerance); then the reeling game starts. `bite` says that the
        page already shows the float pulled under, which may be a little ahead of this clock.
        """
        line = self.lines[i]
        if not line:
            return
        if line['phase'] == 'fight':
            # Keys while reeling come as `fish`; `reel` only cuts the line.
            if value == 'cut':
                self.lines[i] = None
                f.notice(i, '你剪断了线。')
            return
        now = f.now
        if now < line['bite']-(fishing.AHEAD if value == 'bite' else 0):
            return f.notice(i, '等浮漂猛沉再提竿。')
        if now >= line['end']:
            self.lines[i] = None
            return f.notice(i, '它溜走了。')
        z = line['z']
        coast = z < OUTDOORS and ZONES[z].get('coast', False)
        catch = fishing.outcome(self.rng, line['bait'], coast, line['night'], REGION_IDS[z],
                                swimmers.near(z, line['x'], line['y'], line['night']))
        line.update(phase='fight', catch=catch,
                    sim=fishing.Reel(self.rng, catch[0], line['bait'], now))

    def reeling(self, f, i):
        """Whose fish this trainer can reel in now: their own, or that of the friend beside whom
        they stand still. None when there is none.
        """
        j = f.company(i)
        for host in (i,) if j is None else (i, j):
            line = self.lines[host]
            if not line or line['phase'] != 'fight':
                continue
            if host == i:
                return i
            p, q = f.players[i], f.players[j]
            if (not self.lines[i] and dist(p['pos'], q['pos']) <= fishing.HELP_NEAR
                and (p.get('ride') or not p.get('moving')) and not f.mount_busy(i)
                and not f.lurk[i]):
                return j
        return None

    def fish(self, f, i, value):
        """Accept only keys for the current line and prompt; the room clock decides the time
        limit. A friend helps with the same prompts: whoever is first answers this one, and a
        wrong key of the helper does not count.
        """
        host = self.reeling(f, i)
        line = self.lines[host] if host is not None else None
        if not line or not fishing.tap_ok(value) or value[0] != line['id']:
            return
        sim = line['sim']
        if value[1] != sim.turn or host != i and value[2] != sim.key:
            return
        done = sim.done
        sim.advance(f.now, value[2])
        if host != i and sim.done > done:
            line['helped'] = True
        if sim.result:
            self.resolve(f, host)

    def resolve(self, f, i):
        line = self.lines[i]
        self.lines[i] = None
        result = line['sim'].result
        # A friend who helped gets the same as the angler.
        seats = [i, 1-i] if line.get('helped') else [i]
        if result != 'win':
            for seat in seats:
                f.notice(seat, '没跟上按键提示，它挣脱了。' if result == 'lose'
                         else '收线时间到了，它游走了。')
            return
        m = None
        if line['catch'][0] != 'loot' and not f.ch4_holding(i):
            m = self.land(f, i, line['catch'])
        for seat in seats:
            self.haul(f, seat, line['catch'], m)

    def land(self, f, i, catch):
        """The hooked partner lies on the shore, one for both. None when there is no room."""
        tier, key, low, high = catch
        # Fishing must not supply a creature above the lead's level to a new trainer.
        level = min(self.rng.randint(low, high), f.books[i][f.players[i]['slot']]['level'])
        return f.hook(i, key, level, fishing.RANKS[tier])

    def haul(self, f, i, catch, m):
        """What this trainer gets out of a catch. m is the partner on the shore, if any."""
        tier, key, *rest = catch
        self.hauls_serial += 1
        if tier == 'loot':
            qty = rest[0]
            bag = self.bags[i]
            if key == 'coins':
                self.coins[i] += qty
                text = say('金币 +{qty}', qty=qty)
            elif bag[key]+qty > ITEMS[key][1] or not f.ch4_shop_ok(i, key):
                # The bag is full, or the balls are away on a held day: pay 3 coins each instead.
                self.coins[i] += 3
                text = say('{item}装不下了 · 金币 +3', item=ITEMS[key][0])
            else:
                bag[key] += qty
                text = say('{item} +{qty}', item=ITEMS[key][0], qty=qty)
            self.hauls[i] = [self.hauls_serial, f.now, 'loot', key, qty, text]
            return
        if not m and f.ch4_holding(i):
            # On a held day it wriggles and falls back into the water.
            self.coins[i] += 5
            self.hauls[i] = [self.hauls_serial, f.now, 'gone', key, 0, '金币 +5']
            return f.notice(i, say('{mon}扑通一声跳回水里了。精灵球不在身边，收不了它 · 金币 +5', mon=FORMS[key]))
        if not m:
            self.coins[i] += 5
            self.hauls[i] = [self.hauls_serial, f.now, 'gone', key, 0, '金币 +5']
            return
        # Whether there is a ball depends on the kind this throw would use (shop.ball_kind).
        armed = self.bags[i].get(shop.ball_kind(self, i), 0) > 0
        self.hauls[i] = [self.hauls_serial, f.now, 'mon', key, m['level'],
                         '打倒它再投球' if armed else '没球也能先打倒它，赢了送 1 个球',
                         partner_rarity(key, m['rank'])]
        f.notice(i, say('{mon}被拉到了跟前！打倒它再投球。' if f.players[i].get('ride')
                        else '{mon}被拽上了岸！打倒它再投球。', mon=FORMS[key]))

    def passage(self, f, i, point):
        for n, (name, a, b, dark) in enumerate(PASSAGES):
            if point not in (a, b):
                continue
            z, x, y = b if point == a else a
            if not f.gate_open(point[0], z):
                f.notice(i, '前面现在还过不去。以后再来看看吧。')
                return True
            if n not in self.found:
                if dark and not self.night(f.now):
                    f.notice(i, '石缝里全是碎晶。等天黑再来看看吧。')
                    return True
                self.found.add(n)
                for seat in range(2):
                    f.big(seat, say('发现了{name}！地图上多了一条路。', name=name))
                return True
            landing = next(q for q in neighbours(x, y) if clear(center(*q), z))
            f.cross(i, dict(to=z, landing=landing))
            return True
        return False

    def tick(self, f, dt):
        # Asking for directions holds a resident in place while the player walks up.
        held = {panel['n'] for panel in self.talk if panel and not panel['counter']}
        held.update(w[1][1] for w in f.walk_to if w and w[1][0] == 'talk')
        held.update(self.teller(f, i) for i in (0, 1))
        kept = elbow_room.kept(f)
        talking = held | {panel['n'] for panel in self.talk if panel}
        for person in self.residents:
            if any(post(f, person) for post in registry.hooks('posts')):
                continue
            cells = kept.get(person.z, frozenset())
            if person.n not in talking:
                elbow_room.make_room(f, person, cells)
            waits = person.n in held or give_way(f, person, cells)
            if person.n >= len(PEOPLE):
                person.step(f, dt, waits)
            else:
                person.step(f.now, dt, self.night(f.now), waits)
        for person in self.residents[:len(PEOPLE)]:
            if person.assistant:
                person.assistant.step(dt, person, self.night(f.now))
        for i, line in enumerate(self.lines):
            if not line:
                continue
            if f.fights[i] or f.results[i]:
                # A story or something else pulled this player into a battle: drop the line
                # without a catch.
                self.lines[i] = None
            elif line['phase'] == 'wait' and f.now >= line['end']:
                self.lines[i] = None
                f.notice(i, '浮漂又浮上来了。它溜走了。')
            elif line['phase'] == 'fight':
                line['sim'].advance(f.now)
                if line['sim'].result:
                    self.resolve(f, i)

    def game_view(self, f, i):
        """The prompt for this trainer. When two reel it in, they take turns: `mine` says whose
        beat it is, though either may answer.
        """
        host = self.reeling(f, i)
        if host is None:
            return None
        sim = self.lines[host]['sim']
        out = sim.view(f.now)
        if i != host or f.company(i) is not None and self.reeling(f, 1-i) == host:
            out.update(mate=f.partner_name(i), mine=(sim.done % 2 == 0) == (i == host))
        return out

    def line_view(self, f, l, i):
        """A fishing line with times relative to the cast. The client aligns t with its own clock
        and draws the float. The trainer reeling it in, or helping, gets the prompt as well.
        """
        c = l['cast']
        out = dict(id=l['id'], x=l['x'], y=l['y'], bait=l['bait'], phase=l['phase'],
                   t=round(f.now-c, 3), nib=[round(n-c, 3) for n in l['nibbles']],
                   bite=round(l['bite']-c, 3), win=l['window'])
        host = self.reeling(f, i)
        if host is not None and self.lines[host] is l:
            out['game'] = self.game_view(f, i)
        return out

    def view(self, f, i):
        p = f.players[i]
        z = p['region']
        routes, glints = [], []
        for n, (name, a, b, dark) in enumerate(PASSAGES):
            src, dst = (a, b) if a[0] == z else (b, a)
            if not f.gate_open(src[0], dst[0]):
                continue
            if n in self.found:
                routes.append([name, *src, dst[0], n])
            elif (src[0] == z and (not dark or self.night(f.now))
                  and dist(p['pos'], center(*src[1:])) < 135):
                glints.append(src[1:])
        residents = [[r.n, *r.shown, *(round(v/TILE-.5, 2) for v in r.pos),
                      r.n < len(PEOPLE) and r.n in GOODS, r.direction, r.moving] for r in self.residents if r.z == z]
        lines = [None if not l or l['z'] != z else self.line_view(f, l, i)
                 for l in self.lines]
        haul = self.hauls[i] if self.hauls[i] and f.now-self.hauls[i][1] < 6 else None
        other = self.votes[1-i]
        return shop.view_extra(self, f, i,
                               dict(minutes=int(self.hour(f.now)*60), day=self.day(f.now)+1,
                                    coins=self.coins[i], bag=self.bags[i].copy(),
                                    sprint=max(0, round(self.sprint[i]-f.now)), lines=lines,
                                    people=residents, met=[r[0] for r in residents if 'met:'+r[1] in f.seen[i]], conversation=self.talk[i], haul=haul,
                                    routes=routes, glints=glints, pier=PIERS.get(z),
                                    counter=z-OUTDOORS in GOODS,
                                    **self.keeper_view(z-OUTDOORS),
                                    shopName=shop.LABELS.get(z-OUTDOORS),
                                    **({'touched': [[k, count, round(f.now-t, 2)]
                                                    for (r, k), (count, t) in self.touched.items()
                                                    if r == z]} if REGION_IDS[z] in OWN_ROOMS else {}),
                                    invitation=other[0] if other and other[1] > f.now else None))
