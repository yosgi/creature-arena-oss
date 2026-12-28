"""The five hut owners of the fishing village, out of doors: where they flee to while it burns, how they
work on their huts afterwards, and the soup they share once the last roof is mended.

Each of them is in one place at a time. While somebody is out here, the same person is not at home
(stories/homes.py asks bay_indoors). They walk on the server, round houses and never through them;
web/bay.js draws them. Nothing here is saved: everything follows from the progress, the day and the hour.
"""
from math import dist

from field.give_way import ROOM, give_way, in_the_way, past_corners
from stories.bay_data import COME, AFTER, AUNT, BAY, CALLS_FROM, ELDER, GYARADOS, HIDE, HOMECOMING, HOUSES, MAN, MEND_AT, RAIN, TABLE_DAY
from stories.bay_ground import cells_of
from stories.homes_data import HOSTS
from world.places import SPOTS
from world.regions import TILE, cell, center, clear, route
from world.sky import RAIN as WET

PACE, RUN = 44, 110  # pixels per second; Auntie Pearl on the way to a house that can be saved
STACK, HAMMER = 2, 14  # seconds at the wreck for the next beam, and at the hut with the last one
SUPPER = 17, 22  # hours at the long table
MORNING, NIGHT = 6, 20
KEYS = tuple('bay_folk%d' % n for n in range(5))
HOSTS_AT = tuple('home_bay%d' % n for n in range(5))  # the same people at home
# Around the wreck and on her deck, more than two cells away from every lane of the beam.
REFUGE = ((35, 25), (39, 31), (35, 32), (40, 34), (42, 22))
# Beside the own door, never on its cell.
WORK = ((44, 29), (52, 29), (58, 29), (42, 36), (60, 35))
# Round the long table on the east shore.
SEATS = ((57, 36), (58, 36), (60, 36), (58, 38), (60, 38))
# What each of them says: during the fire, when the beam has stopped, on the first day, while the hut is
# mended, at supper, and at night while there is no roof yet.
WORDS = (
    dict(burn=('锅还在灶上呢。……算了，锅会等我的。', '人数过了，一个不少。我数了三遍。'),
         ready=('你们听，不响了。',),
         ash=('灶台还在！灶台在，家就在。', '今晚先喝姜汤，用我抢出来的那只锅。'),
         mend=('先修灶，再修墙。墙可以等，肚子不行。', '晚饭多煮了两碗。总会有人来的。'),
         supper=('来来来，碗不够就轮着用。', '今天的汤里有盐田的盐，有菜地的葱。'),
         night=('今晚睡大船底下。它护过我们爷爷那一辈，也护我们。',)),
    dict(burn=('我抱了一张网出来。最旧的那张，手自己挑的。', '那伙人的网，网眼小得连虾苗都漏不过去。那不是打鱼。'),
         ready=('让我听听……是小鱼尾巴拍水的声音。',),
         ash=('网烧了三张，线还有两团。够了。',),
         mend=('他们修屋顶，我修网。都是补窟窿。', '歪的结别拆。歪的更牢。'),
         supper=('我牙不好，豆腐都归我，说好了的。', '今天这桌子，比我那张网还大。'),
         night=('老骨头睡沙子，正好，软的。',)),
    dict(burn=('木头我不心疼。船上还有的是木头。', '别往街上走，梁要塌了。我听得出来。'),
         ready=('停了。……我去看看还剩几根好梁。',),
         ash=('这根能用，这根也能用。这根……留着烧汤。',),
         mend=('我这间最难修，所以先修你们的。', '帮我听听：咚，还是哐？咚就对了。', '钉子要一下一下来。急的钉子会歪。'),
         supper=('这桌子也是船板。你摸，边上还有个旧船号。', '吃完别走，桌腿有一根我还想再垫垫。'),
         night=('躺在这儿看得见所有的屋顶。……看得见它们的窟窿。',)),
    dict(burn=('我的贝壳没来得及拿。它们不怕火吧？', '最小的那只，叫声最尖。我听见了，在东边。'),
         ready=('六只！我数的是六只！',),
         ash=('找到一只贝壳！黑了一点，可是还有海的声音。',),
         mend=('阿桥哥让我递钉子。一次递一根，这是规矩。', '窗户要开大一点，我跟他说好了。'),
         supper=('我站这儿，这儿看得见它。', '它闻到汤味了！你看水面，在冒泡。'),
         night=('我不困。我在数星星有没有被烟熏掉几颗。',)),
    dict(burn=('灯还亮着。灯亮着，船就知道往哪儿回。', '水桶都给阿满了。我看着这几个，一个也不许回去拿东西。'),
         ready=('海静下来了。三十年没见它这么闹过。',),
         ash=('灯碎了。先挂个灯笼，船今晚还要回来。',),
         mend=('屋顶先不急，先把窗台修好。灯得有地方站。',),
         supper=('我喝一碗就走，灯还等着我点呢。', '往东看，那条水路多亮。以前可没人站在这儿看。'),
         night=('我不睡，我看着。你们睡。',)),
)

# Said at supper instead of the lines about the big one in the bay, once it travels with the trainers.
AWAY = {3: ('它不在，水面好平。我给它留了一碗，凉了我就替它喝。',)}

# These three have no hut of their own. Once the fire is out Auntie Pearl and Manny eat with the
# others, and at night Manny keeps the buckets full. The old boatman watches the water, and comes to
# the table once an evening.
EVENING = {AUNT: dict(supper=(59, 36)), MAN: dict(supper=(59, 38), night=(50, 33)), ELDER: dict(visit=(61, 37))}
VISIT = 18, 19
EVENING_WORDS = {
    AUNT: dict(supper=('都过来，都过来！今天谁也不许饿着走。', '老船工嘴上说水边吃更香，可每天总要来桌边站一站。')),
    MAN: dict(supper=('我可没迟到。我是闻着味来的。', '修屋顶的人，汤里多一块鱼。这是老规矩。'),
              night=('夜里我守着这口井。桶都是满的，大家才睡得踏实。', '听，今晚只有浪的声音。')),
    ELDER: dict(visit=('我就站一站，喝一口就走。……嗯，咸淡正好。', '人都在，碗也够。行，我回水边去了。')),
}


SIDE, BACK = 24, 32  # pixels between two who stand side by side, and one behind the other


def covers(p, q):
    """Whether two people with their feet here hide a face or a body of one another."""
    return abs(p[0]-q[0]) < SIDE-4 and abs(p[1]-q[1]) < 30


class Neighbour:
    def __init__(self, n, at):
        self.n, self.pos, self.goal, self.waypoints, self.turn, self.part = n, center(*at), None, [], [0, 0], ''
        self.z, self.direction, self.aside = BAY, 0, None  # as field/give_way.py wants it
        self.closed = frozenset()  # what this way leads around
        self.beside = None  # where they step so that a trainer who talks is not covered, until the usual place is free
        self.load, self.fetch, self.rest = False, False, None  # a beam on the shoulder; on the way to the wreck; stood since


class BayFolk:
    """Mixed into BayStory."""

    def init_bay_folk(self):
        self.bay_folk = [Neighbour(n, REFUGE[n]) for n in range(5)]
        self.bay_pair = {k: Neighbour(k, (SPOTS[k]['x'], SPOTS[k]['y'])) for k in EVENING}
        self.bay_called = [None, None]  # the day each trainer was last called to supper
        self.bay_settled = False  # everybody goes to their place with the first tick, once a save is loaded
        for who in (*self.bay_folk, *self.bay_pair.values()):
            self.bay_folk_settle(who)

    def bay_folk_part(self, n):
        """What this one does now; '' at home."""
        if n in EVENING:
            return self.bay_pair_part(n)
        if not self.bay_calm():
            return 'ready' if self.bay_cleared() else 'burn'
        if RAIN not in self.flags and not self.bay_legacy():
            return 'ready'
        hour, days = self.life.hour(self.now), self.bay_days()
        if self.bay_supper():
            return 'supper'
        if self.bay_lived_in(n):
            return ''
        if not MORNING <= hour < NIGHT:
            return 'night'
        return 'mend' if days else 'ash'

    def bay_supper(self):
        return (self.bay_days() >= TABLE_DAY and SUPPER[0] <= self.life.hour(self.now) < SUPPER[1]
                and self.sky not in WET)

    def tick_bay_supper(self):
        """Once an evening Auntie Pearl calls everybody who is in the village to the table, as soon as they are free."""
        if not self.bay_supper():
            return
        today = self.life.day(self.now)
        for i in self.bay_here():
            if self.bay_called[i] != today and not self.bay_occupied(i) and not self.egg_scene and not self.bay_scene:
                self.bay_called[i] = today
                self.notice(i, '海生婶喊大家开饭啦！东边的长桌，位子都给你们留好了。')

    def bay_pair_part(self, key):
        """What one of the three does now, '' at their usual place."""
        if not self.bay_calm() or RAIN not in self.flags and not self.bay_legacy():
            return ''
        if key == ELDER:
            return 'visit' if self.bay_supper() and VISIT[0] <= self.life.hour(self.now) < VISIT[1] else ''
        if self.bay_supper():
            return 'supper'
        if key == MAN:
            if not MORNING <= self.life.hour(self.now) < NIGHT:
                return 'night'
            if self.bay_days() in MEND_AT:
                return 'mend'
        return ''

    def bay_folk_goal(self, n, part):
        if n in EVENING:
            if (self.bay_scene or {}).get('kind') == 'home' or any(p and p[0] == HOMECOMING for p in self.panel):
                return COME[n][0]
            if self.bay_phase() == 'rain' and (RAIN in self.flags or (self.bay_scene or {}).get('kind') == 'rain'):
                return self.bay_come(n)
            at = MEND_AT[self.bay_days()] if part == 'mend' else EVENING[n].get(part)
            if self.bay_phase() in ('before', 'burn'):
                at = None
            elif self.bay_burning():
                at = HIDE.get(n)
            if n == AUNT and self.bay_next_house() is not None:
                at = CALLS_FROM[self.bay_next_house()]
            return at or not self.bay_burning() and self.bay_calm() and AFTER.get(n) or (SPOTS[n]['x'], SPOTS[n]['y'])
        if part == 'mend' and self.bay_folk[n].fetch:
            return REFUGE[n]
        return {'': (SPOTS[HOUSES[n]]['x'], SPOTS[HOUSES[n]]['y']), 'mend': WORK[n], 'ash': WORK[n],
                'supper': SEATS[n]}.get(part, REFUGE[n])

    def bay_come(self, n):
        """Where one of the three watches the rain, seen by everybody. They keep a place that is still free."""
        who = self.bay_pair[n]
        free = [at for at in COME[n] if all(dist(self.players[i]['pos'], center(*at)) > 1.4*TILE for i in self.bay_here())]
        return who.goal if who.goal in free or not free and who.goal in COME[n] else (free or COME[n])[0]

    def bay_attends(self, i):
        """In the rain everybody listens to Auntie Pearl: the partners keep out of her way."""
        if self.players[i]['region'] != BAY or self.bay_phase() != 'rain' or not (self.bay_scene or self.panel[i]):
            return None
        at = center(*self.bay_pair[AUNT].goal)
        return at if dist(at, self.players[i]['pos']) < 6*TILE else None

    def bay_step_back(self, who):
        """Whoever stopped beside their place, because somebody stood on it, goes there once it is free."""
        back = who.aside['back']
        if all(dist(back, pos) >= room for pos, room, *_ in in_the_way(self, BAY)):
            who.waypoints, who.aside = route(who.pos, back, BAY, travel=True, blocked=who.closed), None

    def bay_aside(self, who):
        """The nearest place, a step or two away, where nobody hides anybody and a talk still reaches."""
        here = [self.players[i]['pos'] for i in self.bay_here()]
        others = [w.pos for w in (*self.bay_folk, *self.bay_pair.values()) if w is not who]
        heels = [self.heels[i][0] for i in self.bay_here() if self.heels[i]]
        spots = [center(x+dx, y+dy) for x, y in (cell(who.pos),) for dx in range(-2, 3) for dy in range(-2, 3)]
        spots += [(x+dx, y) for x, y in here for dx in (-SIDE, SIDE)]
        near = min(here, key=lambda pos: dist(pos, who.pos))
        spots = [q for q in spots if dist(q, near) <= 40 and cell(q) not in who.closed and past_corners(who.pos, BAY, [q])
                 and not any(covers(q, pos) for pos in (*here, *others)) and all(dist(q, pos) >= ROOM for pos in heels)]
        return min(spots, key=lambda q: dist(q, who.pos), default=None)

    def bay_step_off(self, who, here):
        """At the full table nobody can move up: whoever reads there takes the small step back."""
        for i in here:
            x, y = self.players[i]['pos']
            if not self.panel[i] or not covers(who.pos, (x, y)):
                continue
            q = [x, who.pos[1]+(BACK if y > who.pos[1] else -BACK)]
            if clear(q, BAY, self.walls(i, BAY)) and all(dist(q, p['pos']) >= ROOM for k, p in enumerate(self.players) if k != i):
                self.set_place(i, q)

    def bay_make_room(self, who, here, dt):
        """Whoever stands so close above or below a trainer who reads a page that one hides the other takes a step
        aside, and goes back once nobody is hidden there. Returns whether that is what they do now. Somebody who is
        wanted elsewhere goes there as soon as their own talk is over, whatever the friend still reads."""
        own = any(self.panel[i] and self.panel[i][0] == (who.n if who.n in EVENING else KEYS[who.n]) for i in here)
        readers = [i for i in here if self.panel[i] and dist(self.players[i]['pos'], who.pos) < 3*TILE]
        if (who.beside is None and (own or not who.waypoints) and (who.n in EVENING or not self.bay_indoors(who.n))
                and any(covers(who.pos, self.players[i]['pos']) for i in readers)):
            who.beside = self.bay_aside(who)
            if who.beside is None:
                self.bay_step_off(who, here)
        if who.beside is None:
            return False
        if not own and (self.bay_folk_goal(who.n, self.bay_folk_part(who.n)) != who.goal
                        or not readers and not any(covers(center(*who.goal), self.players[i]['pos']) for i in here)):
            who.beside, who.goal = None, None  # looks for the way again
            return False
        gap, step = dist(who.pos, who.beside), PACE*dt
        who.pos = list(who.beside) if gap <= step else [a+(b-a)*step/gap for a, b in zip(who.pos, who.beside)]
        return True

    def bay_haul(self, who):
        """While a hut is only a tent or a frame, its owner fetches old timber from the wreck, beam by beam."""
        if who.n in EVENING:
            return
        if who.part != 'mend' or self.bay_state(who.n) not in ('tent', 'frame'):
            who.load, who.fetch, who.rest = False, False, None
        elif who.waypoints or who.aside:
            who.rest = None
        elif who.rest is None:
            who.rest = self.now
            who.load = who.fetch
        elif self.now-who.rest > (STACK if who.fetch else HAMMER):
            who.fetch, who.rest = not who.fetch, None

    def bay_folk_settle(self, who):
        who.load, who.fetch, who.rest = False, False, None
        who.part = self.bay_folk_part(who.n)
        who.goal = self.bay_folk_goal(who.n, who.part)
        who.pos, who.waypoints, who.aside, who.beside = center(*who.goal), [], None, None

    def tick_bay_folk(self, dt):
        here, closed = self.bay_here() if self.bay_settled else (), cells_of(self.bay_due())
        self.bay_settled = True
        for who in (*self.bay_folk, *self.bay_pair.values()):
            if not here:
                self.bay_folk_settle(who)
                continue
            if self.bay_make_room(who, here, dt):
                continue
            if any(self.panel[i] and self.panel[i][0] == (who.n if who.n in EVENING else KEYS[who.n]) for i in here):
                continue  # nobody walks off in the middle of a talk
            self.bay_haul(who)
            part = self.bay_folk_part(who.n)
            goal = self.bay_folk_goal(who.n, part)
            if part != who.part:
                who.part, who.turn = part, [0, 0]
            if goal != who.goal or who.closed != closed:
                who.goal, who.closed = goal, closed
                who.waypoints, who.aside = route(who.pos, center(*goal), BAY, travel=True, blocked=closed), None
            if who.aside and not who.waypoints:
                self.bay_step_back(who)
            if give_way(self, who, closed):
                continue
            left = (RUN if who.n == AUNT and self.bay_next_house() is not None else PACE)*dt
            while who.waypoints and left > 0:
                q = who.waypoints[-1]
                gap = dist(who.pos, q)
                if gap <= left:
                    who.pos, left = list(q), left-gap
                    who.waypoints.pop()
                else:
                    who.pos = [a+(b-a)*left/gap for a, b in zip(who.pos, q)]
                    left = 0

    def bay_indoors(self, n):
        """Whether the owner of hut n is at home. On the way there they are still out."""
        who = self.bay_folk[n]
        return not who.part and not who.waypoints and not who.aside

    def bay_folk_words(self, i, n):
        who = self.bay_folk[n]
        part = who.part or 'mend'
        lines = AWAY[n] if part == 'supper' and n in AWAY and self.shared_story_claimed(GYARADOS) else WORDS[n][part]
        return ((HOSTS[HOSTS_AT[n]][3], lines[max(0, who.turn[i]-1) % len(lines)]),)

    def bay_folk_heard(self, i, n):
        (self.bay_pair if n in EVENING else self.bay_folk)[n].turn[i] += 1

    def bay_pair_words(self, i, key):
        """Lines of the evening, or None when the usual ones fit."""
        who = self.bay_pair[key]
        lines = EVENING_WORDS[key].get(who.part)
        return lines and ((SPOTS[key]['name'], lines[max(0, who.turn[i]-1) % len(lines)]),)

