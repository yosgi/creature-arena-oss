"""Scenes 22 to 26 in Maple Town: the trail ends at the station, a lap with the old driver, what the twins say after
the badge, the rails seen from the roof, and the wristband at the door. The town itself is in maple_town.py.

Everything said only once is waited for, read along and repeated by the shared rules (field/both.py). Nothing here
closes a door: whoever goes to the gym or up the tower first hears the rest later.
"""
from math import dist

from field.awake import awake
from i18n import say
from stories.bay_data import PHOTO as HIS_PHOTO
from stories.episode import Once
from world import town_train
from world.boxes import creature, person
from world.places import SPOTS
from world.regions import TILE, Z, center

TOWN, WOOD, GYM = Z('maple_bridge'), Z('maple_wood'), Z('room.maple_gym')
LOBBY, ROOF = Z('room.sprout_lobby'), Z('room.sprout_roof')

# Talks said once to each trainer.
LOST, ASKED, HINT, RAILS = 'maple_lost', 'maple_ask', 'maple_hint', 'maple_rails'
BAND, BOARD = 'sprout_band', 'maple_board'
MASTER, VIEW, DESK, DOOR = 'stamp_desk', 'maple_railing', 'sprout_desk', 'sprout_door'
LINES = {
    LOST: (
        ('B', '您见过一个往北走的人吗？他有只电龙，没带在身边。'),
        ('站长', '他叫什么名字？'),
        ('A', '……'),
        ('B', '我们忘了问。'),
        ('站长', '背旅行包的那位？见过。问我往北的货车几点开。'),
        ('站长', '我说货车不载客。他说，知道，就问问。'),
        ('A', '后来呢？'),
        ('站长', '后来他就不见了。车倒是准点开的。'),
        ('旁白', '站长低头看了看怀表。'),
        ('站长', '下一班往北的货车，还没排上时刻表。'),
        ('B', '到这儿就没人见过他了。'),
        ('A', '那就等。……你看那边，是不是在捞鲤鱼王？')),
    ASKED: (
        ('B', '你们见过一个往北走的人吗？'),
        ('阿穗', '往北？那得问站长，镇上的车他都认得。'),
        ('阿麦', '他就在中央站门口，拿着怀表的那位。')),
    HINT: (
        ('阿麦', '你们在等往北的货车？镇上最高那栋楼，屋顶谁都能上。'),
        ('阿穗', '往北的铁轨，那儿看得最远。')),
    RAILS: (
        ('A', '好远啊。'),
        ('B', '他就是往那边去的。')),
}
TITLES = {LOST: '站长', ASKED: '阿穗', HINT: '阿麦', RAILS: '屋顶'}
STAGE = (12, 4)  # where the twins stand in the gym, for the picture of their talk
HEARS = 130  # pixels from them within which they speak to somebody
SETTLED = 1.5  # seconds after what they said last, so that the badge has its moment
RAILING = (7, 3)  # the north side of the roof, and how near one sees over it, in pixels
SEES = 66
LOOKOUT = (6, 3), (9, 3)  # where the two stand to look north, the rails between them

# Scene 23: seconds after he was woken, who speaks, and the words. '~' is the friend, or the one who woke him.
WAKING = (
    (0, 'grandpa', '「嗯……到哪儿了？」'),
    (3.4, 'grandpa', '「我知道啊，我就是喜欢坐。」'),
    (7.2, 'grandpa', '「以前我开这趟车，光看前头，没看过两边。」'),
    (11.4, '~', '两边有什么？'),
    (14, 'grandpa', '「你坐下。」'))
HIS_CAR = 2
NEAR = 64  # pixels from his carriage at which something is seen best
LAPPED, HEARD = 'maple_lap', 'maple_told'
# What passes by the window: cell, his words, and those at night. The tower comes last.
SIGHTS = {
    'wheel': ((23, 32), '「那个轮子，比我开得还慢。」', '「那个轮子，晚上是一圈灯。」'),
    'bridge': ((8, 27), '「桥是红的。我开了三十年，都没留意。」', '「桥是红的。水里还有一座，我开了三十年，都没留意。」'),
    'stalls': ((8, 28), '「糖饼的味道，要坐这一节才闻得到。」', '「摊子收了，糖饼的味道还在。」'),
    'tower': ((50, 16), '「那栋楼，以前没有。」', '「那栋楼，以前没有。晚上也不关灯。」')}
WIDE = 200  # pixels from the station master within which somebody still walks up to him
LAST = 'tower'
SPEAKS = 5  # seconds before he says the next thing

INSIDE = (4, 10), (5, 10)  # where the two stop in the lobby; the lady comes to their right side
LADY = [162, 254]  # her place there in pixels, the last of TO_DOOR in web/town_rooms.js
WAIT = 60  # seconds one waits at the door for the answer of the friend
STATION_SAID = '「往北的货车，一排上我就去叫你们。」'


class MapleStory:
    """Mixed into Field with MapleTown."""

    def init_maple_story(self):
        self.town_beside = {}  # (talk, seat) -> (place, when they set out): who steps to a place of their own for it
        self.town_tale = None  # dict(at, n, seat): the grandpa has been woken and tells
        self.town_seen_at = -99  # when he last named something outside
        self.town_asked = [None, None]  # since when this trainer has the page of the wristband before them
        self.town_passed = [False, False]  # was asked at the door this time; again on the next visit
        self.town_offer = None  # [since, until or None]: the lady from the desk stands at the door

    # ---- What each trainer knows ----
    def maple_known(self):
        """Whether the two follow the man whose photo they found."""
        return HIS_PHOTO in self.flags

    def maple_badge(self, i):
        return self.seen[i].get('maple') == '胜利'

    def maple_wants(self, i):
        """The talk this trainer should hear where they stand now, or None."""
        if not self.maple_known():
            return None
        z = self.players[i]['region']
        if z == GYM and self.maple_badge(i) and self.maple_sees_twins(i):
            if not self.has_read(i, LOST):
                return None if self.has_read(i, ASKED) else ASKED
            return None if self.has_read(i, HINT) or self.has_read(i, RAILS) else HINT
        if z == ROOF and self.maple_sees_north(i) and self.has_read(i, LOST) and not self.has_read(i, RAILS):
            return RAILS
        return None

    def maple_sees_twins(self, i):
        """Whether this trainer stands before the twins, who have come in and finished what they said about the battle."""
        room, p = self.gym_rooms.get(GYM), self.players[i]
        return bool(room and room.stage['state'] == 'idle' and self.now-room.stage['at'] > SETTLED and p['region'] == GYM
                    and dist(p['pos'], center(*STAGE)) <= HEARS)

    def maple_sees_north(self, i):
        p = self.players[i]
        return p['region'] == ROOF and dist(p['pos'], center(*RAILING)) <= SEES

    def tick_maple_talks(self):
        if self.solo:  # the shared rule only writes down what two have read
            for key in TALKS:
                if key in self.read[0] and not self.has_read(0, key):
                    self.note_read(0, key)
        for i in range(1 if self.solo else 2):
            if self.offline[i] or self.panel[i] or self.fights[i] or self.results[i] or self.closed[i] is not None:
                continue
            key = self.maple_wants(i)
            if key and not self.owes(i, key) and not self.paths[i] and not self.players[i]['moving']:
                self.tide_open(i, key)
        x, y = SPOTS[MASTER]['x'], SPOTS[MASTER]['y']
        self.maple_step_beside(LOST, TOWN, ((x-1, y), (x+1, y)), (x, y), WIDE)
        self.maple_step_beside(RAILS, ROOF, LOOKOUT, (RAILING[0], 0), 6*TILE)
        if any(p and p[0] == RAILS for p in self.panel):
            for seat, p in enumerate(self.players):
                if self.maple_sees_north(seat) and not p['moving']:
                    p['face'] = 4  # both look out, not at each other

    def maple_step_beside(self, key, z, places, at, near):
        """Whoever reads this talk goes to a place of their own beside it, the left one of the two to the left place:
        off the rails, and nobody hides the station master, the view or the friend."""
        from field.placing import way_to  # which imports the stories
        reads = [i for i in (0, 1) if self.panel[i] and self.panel[i][0] == key]
        if not reads:
            for i in (0, 1):
                self.town_beside.pop((key, i), None)
            return
        sides, there = [center(*q) for q in places], center(*at)
        here = [i for i, p in enumerate(self.players) if p['region'] == z and dist(p['pos'], there) <= near]
        left = min(here, key=lambda i: self.players[i]['pos'][0], default=None)
        for i in here:
            p = self.players[i]
            goal, since = self.town_beside.get((key, i), (None, -9))
            if (not (self.solo or i in reads) or p.get('ride') or self.paths[i] or self.now-since < 1
                    or goal and dist(p['pos'], goal) < 6):
                continue  # on the way, there already, or pushed aside by the train a moment ago
            goal = goal or (sides[i != left] if len(here) == 2 else min(sides, key=lambda q: dist(q, p['pos'])))
            self.town_beside[key, i] = goal, self.now
            way = way_to(p['pos'], goal, z, self.walls(i, z))
            if way:
                self.turn_aside(i, way, there)

    def maple_attends(self, i):
        """Whom or what the talks here are about: partners keep out of the way of it (web/world/aside.js)."""
        reader, p = 0 if self.solo else i, self.players[i]  # the companion hears what the player reads
        key = self.panel[reader] and self.players[reader]['region'] == p['region'] and self.panel[reader][0]
        if key == BAND:
            return LADY
        if key == LOST:
            return center(SPOTS[MASTER]['x'], SPOTS[MASTER]['y'])
        if key in (ASKED, HINT):
            return center(*STAGE)
        return [p['pos'][0], p['pos'][1]-40] if key == RAILS else None

    def maple_cast(self, key):
        if key == LOST:
            s = SPOTS[MASTER]
            return [person(s['x'], s['y'])]
        if key == RAILS:
            return [creature(RAILING[0], RAILING[1]-1, 40, 60)]
        return [person(STAGE[0]-1, STAGE[1]), person(STAGE[0]+1, STAGE[1])]

    def maple_panel(self, i, key, ticket):
        rows = self.cast_lines(i, LINES[key], ticket=ticket)
        return self.story_panel(dict(ticket=ticket, id=key, title=TITLES[key], text=self.tide_lines(rows),
                                     buttons=[], form='', level=0))

    # ---- Scene 22 and the time after it ----
    def maple_master(self, i):
        """The station master is spoken to. True when he had something else to say than his stamps."""
        if self.maple_known() and not self.has_read(i, LOST):
            self.tide_open(i, LOST)
            return True
        n = self.town_turn.get((i, MASTER), 0)
        self.town_turn[i, MASTER] = n+1
        if self.maple_known() and self.has_read(i, RAILS) and n % 2 == 0:
            self.town_say(MASTER, STATION_SAID)
            return True
        return False

    # ---- Scene 23: once round the town ----
    def maple_riders(self):
        return [i for i in (0, 1) if self.town_ride[i] and self.town_ride[i]['car'] == HIS_CAR
                and not (self.solo and i) and not self.offline[i]]

    def maple_wake(self, i):
        """Somebody beside him presses the button."""
        if self.town_tale:
            return
        if LAPPED in self.flags:
            n = self.town_turn.get(('grandpa', i), 0)
            self.town_turn['grandpa', i] = n+1
            self.town_say('grandpa', '「我知道啊，我就是喜欢坐。」' if n % 2 else '「嗯……到哪儿了？」')
        elif HEARD in self.flags:
            self.town_say('grandpa', WAKING[-1][2])
            self.town_seen_at = self.now
        else:
            self.town_tale = dict(at=self.now, n=0, seat=i)

    def tick_maple_ride(self):
        riders, tale = self.maple_riders(), self.town_tale
        if not riders:
            self.town_tale = None  # nobody beside him: he sleeps on, and tells it when woken again
            return
        if tale:
            while tale['n'] < len(WAKING) and self.now-tale['at'] >= WAKING[tale['n']][0]:
                _, who, words = WAKING[tale['n']]
                tale['n'] += 1
                if who == 'grandpa':
                    self.town_say('grandpa', words)
                else:
                    me = tale['seat'] if tale['seat'] in riders else riders[0]
                    mate = 1-me
                    self.speak_up(mate if self.solo or mate in riders and awake(self, mate) else me, words)
                if tale['n'] == 2:
                    self.maple_note('maple_grandpa')
            if tale['n'] == len(WAKING):
                self.maple_note(HEARD)
                self.town_tale, self.town_seen_at = None, self.now
            return
        if HEARD not in self.flags or LAPPED in self.flags or self.now-self.town_seen_at < SPEAKS:
            return
        x, y, _ = town_train.car(self.rail_time(), HIS_CAR)
        for name, (at, words, night) in SIGHTS.items():
            flag = 'maple_saw:'+name
            if flag in self.flags or dist((x, y), center(*at)) > NEAR:
                continue
            if name == LAST and any('maple_saw:'+other not in self.flags for other in SIGHTS if other != LAST):
                continue
            self.maple_note(flag)
            self.town_seen_at = self.now
            self.town_say('grandpa', night if self.life.night(self.now) else words)
            if name == LAST:
                self.maple_note(LAPPED)

    def maple_note(self, flag):
        if flag not in self.flags:
            self.flags[flag] = '1'
            self.want_save = True

    # ---- Scene 26: each answers for themselves ----
    def band_due(self, i):
        """Whether the lady at the desk still wants to ask this trainer."""
        return (self.players[i]['region'] == LOBBY and not (self.solo and i) and not self.offline[i]
                and 'maple_band:%d' % i not in self.flags and bool(self.town_flag('maple_tour', i)))

    def band_open(self, i):
        self.stop(i)
        self.ticket += 1
        self.panel[i] = (BAND, self.ticket)
        self.changes[i] += 1
        self.town_asked[i], self.town_passed[i] = self.now, True
        if not self.town_offer or self.town_offer[1] is not None:
            self.town_offer = [self.now, None]
        self.band_step_in(i)

    def band_step_in(self, i):
        """From the doormat back into the hall, so that nobody hears the lady from outside."""
        from field.placing import way_to  # which imports the stories
        seats = [s for s in ((0, 1) if self.solo else (i,)) if self.players[s]['region'] == LOBBY]
        for seat in seats:
            p, goal = self.players[seat], center(*INSIDE[seat])
            way = way_to(p['pos'], goal, LOBBY, self.walls(seat, LOBBY))
            if way:
                self.turn_aside(seat, way, center(INSIDE[1][0]+2, INSIDE[1][1]))

    def band_reads(self, j):
        """Whether the friend still thinks about it and is waited for: a minute at most, and nobody who sleeps."""
        return bool(not self.solo and self.panel[j] and self.panel[j][0] == BAND and self.players[j]['region'] == LOBBY
                    and awake(self, j) and self.now-self.town_asked[j] < WAIT)

    def band_bars(self, i):
        """Trainer i wants to leave the lobby. The friend in the lobby gets a page of their own at the same time."""
        j = 1-i
        if self.band_due(i) and not (self.town_passed[i] and self.band_reads(j)):
            self.band_open(i)
            if not self.solo and self.band_due(j) and not self.town_passed[j] and awake(self, j) and self.can_listen(j, i):
                self.band_open(j)
            return True
        if not self.solo and self.band_due(j) and not self.town_passed[j] and awake(self, j) and self.can_listen(j, i):
            self.band_open(j)
        if self.band_reads(j):
            self.stop(i)
            self.notice(i, say('等{name}选好，就一起出去。', name=self.partner_name(i)))
            return True
        self.band_close(j)
        return False

    def band_close(self, i):
        """Take the page away without an answer: this trainer is asked again another time."""
        if self.panel[i] and self.panel[i][0] == BAND:
            self.panel[i] = None
            self.changes[i] += 1
        self.town_asked[i] = None

    def band_answer(self, i, cmd):
        """One answer for one trainer; in solo play the companion does the same."""
        for seat in (0, 1) if self.solo else (i,):
            if 'maple_band:%d' % seat not in self.flags:
                self.town_set('maple_band', seat, 'yes' if cmd == 'yes' else 'no')
        self.town_say(DESK, '「戴上真好看！路上小心。」' if cmd == 'yes' else '「好的，下次再来玩！」')
        self.band_leave(i)

    def band_leave(self, i):
        """This trainer is done with the page: out, unless the friend is still choosing."""
        self.band_close(i)
        if self.band_reads(1-i):
            self.notice(i, say('等{name}选好，就一起出去。', name=self.partner_name(i)))
        else:
            self.band_close(1-i)
            self.town_out(i)

    def tick_band(self):
        for i, p in enumerate(self.players):
            if p['region'] != LOBBY:
                self.town_passed[i] = False
                self.band_close(i)  # carried along by the friend
        if self.town_offer and self.town_offer[1] is None and not any(p and p[0] == BAND for p in self.panel):
            self.town_offer[1] = self.now

    # ---- The journal ----
    def maple_goal(self, i, home):
        """The next step in and around the town."""
        if home not in (TOWN, WOOD) or home == WOOD and TOWN not in self.visited[i]:
            return None
        known = self.maple_known()
        if known and not self.has_read(i, LOST):
            return MASTER
        if not self.maple_badge(i):
            return 'maple'
        if known and not self.has_read(i, RAILS):
            return VIEW
        if self.band_due(i) and not self.town_passed[i]:
            return DOOR
        return BOARD if known and self.maple_rest(i) else None

    def maple_rest(self, i):
        """Whether nothing of the story is open elsewhere, so that only the wait for the freight train is left."""
        from field.signs import GOALS  # which imports the stories
        return all(self.goal_done(i, k) for k in GOALS) and not self.order_goal(i)

    def maple_later(self, i):
        return self.maple_goal(i, TOWN) if TOWN in self.visited[i] and self.maple_rest(i) else None

    def maple_goal_location(self, i, key):
        z = self.players[i]['region']
        if key == MASTER:
            return dict(SPOTS[key], next='问问中央站的站长，有没有见过那个往北走的人。')
        if key == 'maple' and self.maple_known() and key not in self.gym_defeats[i] and not self.maple_badge(i):
            return dict(SPOTS[key], next='往北的货车还没排上时刻表。等车的时候，去枫桥双人道馆试试。')
        if key == VIEW:
            floors = self.town_floors()
            lift = floors.index(z) if z in floors[:-1] else 0
            at = SPOTS[VIEW] if z == ROOF else SPOTS['sprout_lift_%d' % (lift+1) if lift else 'sprout_lift']
            return dict(at, name='镇上最高的那栋楼', next='到镇上最高那栋楼的屋顶，看看往北的铁轨。' if z not in floors else '坐电梯，到七楼屋顶看看往北的铁轨。' if z != ROOF else '到栏杆边，看看往北的铁轨。')
        if key == DOOR:  # the lady speaks to whoever goes out, so the way leads through the door
            return dict(SPOTS[BOARD], next='从一楼大厅出去，回镇上等车。' if self.maple_known() else '从一楼大厅出去，回到镇上。')
        if key == BOARD:
            return dict(SPOTS[key], next='等往北的货车。站前的时刻板上，会写着它几点开。')
        return None


TALKS = (LOST, ASKED, HINT, RAILS)
ONCE = {
    LOST: Once(cast=lambda f, i: f.maple_cast(LOST)),
    ASKED: Once(near=lambda f, i: f.maple_sees_twins(i), still=lambda f, i: not f.has_read(i, LOST), cast=lambda f, i: f.maple_cast(ASKED)),
    HINT: Once(near=lambda f, i: f.maple_sees_twins(i), still=lambda f, i: not f.has_read(i, RAILS), cast=lambda f, i: f.maple_cast(HINT)),
    RAILS: Once(near=lambda f, i: f.maple_sees_north(i), cast=lambda f, i: f.maple_cast(RAILS)),
}
