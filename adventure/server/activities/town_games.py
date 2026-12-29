"""Small games in Maple town: scooping Magikarp, ring toss, drums, partner race, Ferris wheel,
cutest partner contest and photos, plus the check-up and fruit sorting at Sprout Biotech, the
portrait and the stamp card.
Every round runs on the server, so both players and both halves of a shared screen see the same
one.
- A round first shows its rules for a few seconds (gather). It starts when everybody in it pressed
A or the time is up. The friend can also join a round in progress (late), so starting early never
locks anyone out.
- Input is only A / B / X / Y and directions (maple_town forwards 'axis' and 'town'). B leaves at
any time. A key may carry the time its player saw on screen, so a slow connection does not spoil
the timing (moment).
- Nobody can fail: when the time is up, the closing page (end) says something kind, and A closes
it.
The texts are here, the drawing is in web/town_games.js and web/town.js.
"""
from math import atan2, cos, dist, hypot, pi, sin
from random import Random

from creatures.field_data import FORMS
from i18n import listing, say
from world import town_map

GATHER = 9  # seconds to wait for a friend who is on the map
READY = 5  # time to read the rules once everybody is here
LAG = .35  # how far back a key press may lie, in seconds
AGAIN = .95  # a press this soon after the end still belongs to the game
DIRS = ('left', 'right', 'up', 'down')


class Play:
    kind = ''
    title = ''
    how = ''
    stamp = True
    limit = 40
    solo_only = False  # one person at a time (check-up, portrait)
    skip_gather = False
    ready_time = READY
    late_time = 0  # a friend who joins late gets at least this many seconds

    def __init__(self, f, i, seed):
        self.f, self.seats, self.rng = f, [i], Random(seed)
        self.id = seed
        self.phase, self.t0 = 'gather', f.now
        friend = f.town_friend(i)
        self.wait = (0 if self.skip_gather else GATHER if friend is not None and not self.solo_only
                     else self.ready_time)
        self.agreed = set()  # seats that pressed A during gather
        self.at = 0  # the moment of the current key press
        self.start = self.end = 0
        self.lines = {}
        self.dir = {i: ''}
        self.stick = {i: (0, 0)}
        self.setup()

    # For subclasses.
    def setup(self):
        pass

    def joined(self, i):
        pass

    def press(self, i, k):
        pass

    def step(self, dt):
        pass

    def over(self):
        return False

    def summary(self, i):
        return ''

    def state(self):
        return {}

    def bar(self, i):
        return []

    def ending(self):
        """The second button on the closing page: another round."""
        return [['x', '再来一次']] if self.stamp else []

    def next_seats(self, seats):
        """Who plays the next round; the first seat starts it."""
        return seats

    def late(self):
        """Whether a friend can still join the round in progress."""
        return False

    def together(self):
        """A line about what both did, for the closing page."""
        return ''

    # Common flow.
    @property
    def t(self):
        return self.f.now-self.start if self.phase != 'gather' else 0

    def left(self):
        self_t = self.f.now-self.t0
        return (max(0, self.wait-self_t) if self.phase == 'gather' else max(0, self.limit-self.t)
                if self.phase == 'play' else 0)

    def open(self):
        """Whether the friend can join now."""
        return (not self.solo_only and len(self.seats) == 1
                and (self.phase == 'gather' or self.phase == 'play' and self.late()))

    def join(self, i):
        if i in self.seats or not self.open():
            return False
        self.seats.append(i)
        self.seats.sort()
        self.dir[i], self.stick[i] = '', (0, 0)
        self.at = self.t
        self.joined(i)
        if self.phase == 'gather':
            # No need to wait longer once everyone is here.
            self.wait = self.f.now-self.t0+self.ready_time
            self.check_ready()
        elif self.late_time:
            self.limit = max(self.limit, self.t+self.late_time)
        return True

    def check_ready(self):
        if self.seats and self.agreed >= set(self.seats):
            self.wait = 0

    def quit(self, i):
        if i in self.seats:
            self.seats.remove(i)
        self.agreed.discard(i)
        if self.phase == 'gather':
            self.check_ready()

    def moment(self, seen):
        """The time of a key press: what the player's screen showed, but at most LAG ago."""
        if type(seen) not in (int, float) or not self.t-LAG <= seen <= self.t:
            return self.t
        return max(0, seen)

    def key(self, i, k, seen=None):
        if self.phase == 'gather':
            # The press that opened the panel, or that skipped a text just before, does not count.
            if k == 'a' and self.f.now-self.t0 > .6:
                self.agreed.add(i)
                self.check_ready()
        elif self.phase == 'play':
            self.at = self.moment(seen)
            self.press(i, k)
        elif self.f.now-self.end > AGAIN:
            if k == 'a':
                self.f.town_shut[i] = (self.f.now, self.kind)
                self.f.town_leave(i)
            elif k == 'x' and self.ending():
                self.f.town_again(self)

    def axis(self, i, x, y):
        self.stick[i] = (x, y)
        now = ('' if hypot(x, y) < .45 else ('left' if x < 0 else 'right') if abs(x) >= abs(y)
               else ('up' if y < 0 else 'down'))
        if now != self.dir.get(i, ''):
            self.dir[i] = now
            if now:
                self.key(i, now)

    def tick(self, dt):
        f = self.f
        if self.phase == 'gather' and f.now-self.t0 >= self.wait:
            self.phase, self.start = 'play', f.now
            self.begin()
        elif self.phase == 'play':
            self.step(dt)
            if self.over() or self.t >= self.limit:
                self.finish()
        elif self.phase == 'end' and f.now-self.end > 14:
            for i in list(self.seats):
                f.town_leave(i)

    def begin(self):
        pass

    def finish(self):
        self.phase, self.end = 'end', self.f.now
        self.both = self.together() if len(self.seats) > 1 else ''
        for i in self.seats:
            self.lines[i] = self.summary(i)
            self.f.town_finished(i, self)

    def view(self, i):
        base = dict(id=self.id, kind=self.kind, title=self.title, phase=self.phase,
                    left=round(self.left(), 1), t=round(self.t, 2), seats=list(self.seats),
                    how=self.how, **self.state())
        if self.phase == 'end':
            base['line'] = self.lines.get(i, '')
            base['since'] = round(self.f.now-self.end, 1)
            base['together'] = self.both
        if self.phase == 'gather':
            base['agreed'] = sorted(self.agreed)
            # Alone on the page while the friend is around: "start" means nobody is locked out.
            base['waiting'] = self.open() and self.f.town_friend(i) is not None
        bar = ([] if i in self.agreed else [['a', '先开始' if base['waiting'] else '开始']]
               ) if self.phase == 'gather' else self.bar(i) if self.phase == 'play' else (
                   [['a', '好']]+self.ending())
        base['bar'] = bar+([['b', '不玩了']] if self.phase != 'end' and self.kind != 'card' else [])
        return base

    def helper(self):
        """The seat that helps in solo play (the AI companion), or None."""
        return 1 if self.f.solo and self.seats == [0] else None


def lead(f, i):
    p = f.players[i]
    return dict(form=p['lead'], shiny=bool(p.get('shiny')), name=FORMS[p['lead']])


# Scooping Magikarp.
class Koi(Play):
    kind, title = 'koi', '捞鲤鱼王'
    how = '方向移动，A 下网。纸网沾水太多次会破。X 换成木勺，拍水能把鱼赶过去。'
    W, H, limit, LIFE = 300, 150, 40, 5
    REACH = 22  # how close to the middle of the net a fish has to be
    late_time = 20

    def late(self):
        return any(q['by'] is None for q in self.fish)

    def setup(self):
        r = self.rng
        self.fish = [dict(x=r.uniform(40, 260), y=r.uniform(30, 120), a=r.uniform(-pi, pi),
                          gold=n == 0, by=None) for n in range(7)]
        self.hands = {}
        self.joined(self.seats[0])
        if self.f.solo:
            self.joined(1)
            self.hands[1].update(tool='paddle', x=240)

    def joined(self, i):
        self.hands[i] = dict(x=90+120*i, y=75, tool='net', life=self.LIFE, dip=-9, wet=0, torn=0,
                             broken=0)

    def quit(self, i):
        super().quit(i)
        self.hands.pop(i, None)

    def press(self, i, k):
        h = self.hands[i]
        if k == 'x' and self.t-h['dip'] > .4:
            h['tool'] = 'paddle' if h['tool'] == 'net' else 'net'
        elif k == 'a' and self.t-h['dip'] > .5 and self.t >= h['torn']:
            h['dip'] = self.t
            h['done'] = False

    def land(self, i, h):
        """The moment the net or spoon touches the water."""
        h['done'] = True
        near = [q for q in self.fish if q['by'] is None]
        if h['tool'] == 'paddle':
            for q in near:
                d = dist((q['x'], q['y']), (h['x'], h['y']))
                if d < 75:
                    q['a'] = atan2(q['y']-h['y'], q['x']-h['x'])
                    q['rush'] = self.t+.8
            return
        got = min(near, key=lambda q: dist((q['x'], q['y']), (h['x'], h['y'])), default=None)
        if got and dist((got['x'], got['y']), (h['x'], h['y'])) < self.REACH:
            got['by'] = i
            got['at'] = round(self.t, 2)
        h['life'] -= 1
        if h['life'] <= 0:
            # A torn net does not matter: the owner hands over a new one at once.
            h.update(life=self.LIFE, torn=self.t+1.6, broken=h['broken']+1)

    def assist(self, h, dt):
        """The AI companion takes a spoon and drives the fish from the other side towards the
        player's net.
        """
        me = self.hands.get(self.seats[0]) if self.seats else None
        near = [q for q in self.fish if q['by'] is None]
        if not me or not near:
            return
        q = min(near, key=lambda q: dist((q['x'], q['y']), (me['x'], me['y'])))
        a = atan2(q['y']-me['y'], q['x']-me['x'])
        gx, gy = q['x']+cos(a)*34, q['y']+sin(a)*34
        d = hypot(gx-h['x'], gy-h['y'])
        if d > 6:
            h['x'] += (gx-h['x'])/d*min(d, 70*dt)
            h['y'] += (gy-h['y'])/d*min(d, 70*dt)
        elif self.t-h['dip'] > 2.2:
            h['dip'], h['done'] = self.t, False

    def step(self, dt):
        for i, h in self.hands.items():
            if i not in self.seats:
                self.assist(h, dt)
            elif self.t-h['dip'] > .3:
                x, y = self.stick.get(i, (0, 0))
                h['x'] += x*105*dt
                h['y'] += y*105*dt
            h['x'], h['y'] = min(self.W-14, max(14, h['x'])), min(self.H-14, max(14, h['y']))
            if self.t-h['dip'] >= .16 and not h.get('done', True):
                self.land(i, h)
        for q in self.fish:
            if q['by'] is not None:
                continue
            fast = 1 if q.get('rush', 0) > self.t else 0
            q['a'] += self.rng.uniform(-2.2, 2.2)*dt
            for i, h in self.hands.items():
                x, y = self.stick.get(i, (0, 0))
                d = dist((q['x'], q['y']), (h['x'], h['y']))
                if i in self.seats and h['tool'] == 'net' and hypot(x, y) > .3 and d < 34:
                    q['a'] = atan2(q['y']-h['y'], q['x']-h['x'])+self.rng.uniform(-.6, .6)
                    fast = max(fast, .6)
            v = (34 if not q['gold'] else 48)+62*fast
            q['x'] += cos(q['a'])*v*dt
            q['y'] += sin(q['a'])*v*dt
            if not 16 < q['x'] < self.W-16:
                q['a'] = pi-q['a']
            if not 16 < q['y'] < self.H-16:
                q['a'] = -q['a']
            q['x'], q['y'] = min(self.W-16, max(16, q['x'])), min(self.H-16, max(16, q['y']))

    def over(self):
        return all(q['by'] is not None and self.t-q['at'] > .9 for q in self.fish)

    def summary(self, i):
        n = sum(q['by'] is not None for q in self.fish)
        torn = sum(h['broken'] for h in self.hands.values())
        text = '捞起一条，看够了又放回水里。' if n == 1 else say('一共捞起 {n} 条，看够了又一条条放回水里。', n=n) if n else '一条也没捞着，鲤鱼王倒是跳起来给你们鼓了鼓掌。'
        return text+(say('破了 {torn} 张网，老板笑得直拍腿。', torn=torn) if torn else '')

    def bar(self, i):
        h = self.hands[i]
        return [['a', '下网' if h['tool'] == 'net' else '拍水'],
                ['x', '换木勺' if h['tool'] == 'net' else '换纸网']]

    def state(self):
        return dict(fish=[[round(q['x']), round(q['y']), round(q['a'], 2), int(q['gold']),
                           -1 if q['by'] is None else q['by']] for q in self.fish],
                    hands={i: [round(h['x']), round(h['y']), h['tool'], h['life'],
                               round(self.t-h['dip'], 2), int(self.t < h['torn'])]
                           for i, h in self.hands.items()})


# Ring toss.
PRIZES = [('doll', '皮丘布偶'), ('mask', '狐狸面具'), ('cup', '枫叶马克杯'), ('snow', '小镇雪球'), ('boat', '小木船'),
          ('bell', '玻璃风铃'), ('kite', '小风筝'), ('train', '铁皮小火车'), ('drum', '拨浪鼓')]
PRIZE_NAMES = dict(PRIZES)


class Ring(Play):
    kind, title = 'ring', '套圈'
    how = '第一下 A 定方向，第二下 A 定远近。每人五个圈。'
    limit, RINGS = 60, 5
    late_time = 45

    def late(self):
        return self.t < self.limit-8 and any(q['by'] is None for q in self.items)

    def setup(self):
        order = self.rng.sample(PRIZES, len(PRIZES))
        self.items = [dict(id=k, x=-.72+.72*(n % 3)+(.12 if n//3 % 2 else 0), d=.3+.28*(n//3),
                           by=None) for n, (k, _) in enumerate(order)]
        self.hands = {}
        self.joined(self.seats[0])

    def joined(self, i):
        self.hands[i] = dict(left=self.RINGS, step='aim', since=self.t, aim=0, power=0, land=None,
                             hit=None)

    def aim(self, h, at=None):
        return sin(max(0, (self.t if at is None else at)-h['since'])*2.1)

    def power(self, h, at=None):
        k = max(0, (self.t if at is None else at)-h['since'])*.75 % 2
        return k if k < 1 else 2-k

    def press(self, i, k):
        h = self.hands[i]
        if k != 'a' or not h['left']:
            return
        if h['step'] == 'aim':
            h.update(aim=self.aim(h, self.at), step='power', since=self.at)
        elif h['step'] == 'power' and self.at-h['since'] > .15:
            h.update(power=self.power(h, self.at), step='fly', since=self.t)
            h['left'] -= 1
            want = [q for q in self.items if q['by'] is None and abs(q['x']-h['aim']) < .26
                    and abs(q['d']-h['power']) < .15]
            q = min(want, key=lambda q: abs(q['x']-h['aim'])+abs(q['d']-h['power']), default=None)
            h['hit'] = q['id'] if q else None
            if q:
                q['by'] = i
                self.f.town_prize(i, q['id'])

    def step(self, dt):
        for h in self.hands.values():
            if h['step'] == 'fly' and self.t-h['since'] > 1.25:
                h.update(step='aim' if h['left'] else 'done', since=self.t)

    def over(self):
        return all(self.hands[i]['step'] == 'done' for i in self.seats if i in self.hands)

    def summary(self, i):
        won = [PRIZE_NAMES[q['id']] for q in self.items if q['by'] == i]
        if won:
            return say('套中了{names}！老板说会送到红叶旅馆的架子上。', names=listing(won))
        return '圈圈滚进了草丛，老板的伙伴追着它跑了三圈。它玩得很开心。'

    def together(self):
        n = sum(q['by'] is not None for q in self.items)
        return say('两个人一共套中 {n} 样！', n=n) if n else ''

    def bar(self, i):
        return [['a', {'aim': '定方向', 'power': '扔！'}.get(self.hands[i]['step'], '……')]]

    def state(self):
        return dict(items=[[q['id'], round(q['x'], 2), round(q['d'], 2),
                            -1 if q['by'] is None else q['by']] for q in self.items],
                    hands={i: [h['left'], h['step'], round(self.t-h['since'], 2),
                               round(h['aim'], 3), round(h['power'], 3), h['hit']]
                           for i, h in self.hands.items()})


# Drums.
BEAT = .56
LEAD_IN = 4  # listen for the first four beats
# Eight beats per phrase: L left, R right, . rest. The phrases alternate, and the last one closes
# the piece.
PHRASES = ('L.R.L.R.', 'L.R.LLR.', 'R.L.RRL.', 'LRL.RLR.', 'L.L.R.R.', 'LRLRL.R.')


class Drums(Play):
    kind, title = 'drums', '踩鼓'
    how = '豆子落到鼓面上就踩：左边的按左，右边的按右。伙伴会跟着跳。'
    GREAT, GOOD = .16, .27  # seconds off the beat; less than half a beat, so notes never mix

    def late(self):
        return self.t < self.limit*.6

    def setup(self):
        text = PHRASES[0]+''.join(self.rng.choice(PHRASES) for _ in range(4))+PHRASES[-1]
        self.notes = [(round((LEAD_IN+n)*BEAT, 3), 'left' if k == 'L' else 'right')
                      for n, k in enumerate(text) if k != '.']
        self.limit = (LEAD_IN+len(text)+2)*BEAT
        self.hits = {self.seats[0]: {}}
        self.since = {self.seats[0]: 0}  # when each player came in
        self.last = {}

    def joined(self, i):
        self.hits[i] = {}
        self.since[i] = self.t

    def press(self, i, k):
        lane = {'left': 'left', 'x': 'left', 'right': 'right', 'a': 'right'}.get(k)
        if not lane:
            return
        mine = self.hits[i]
        n = min((n for n, (t, side) in enumerate(self.notes) if side == lane and n not in mine),
                key=lambda n: abs(self.notes[n][0]-self.at), default=None)
        off = abs(self.notes[n][0]-self.at) if n is not None else 9
        grade = 2 if off < self.GREAT else 1 if off < self.GOOD else 0
        if grade:
            mine[n] = grade
        self.last[i] = [round(self.at, 2), lane, grade]

    def axis(self, i, x, y):
        # The client sends drum hits as ['hit', side]; the stick must not count a second time.
        self.stick[i] = (x, y)

    def summary(self, i):
        good = len(self.hits[i])
        # Somebody who came in late is only measured by the beats they could hear.
        rate = good/max(1, sum(t > self.since[i]+.5 for t, _ in self.notes))
        mate = lead(self.f, i)['name']
        if rate > .85:
            return say('踩中 {good} 下，全场跟着一起拍手！{mate}转了三个圈才停下来。', good=good, mate=mate)
        if rate > .5:
            return say('踩中 {good} 下。{mate}的尾巴比鼓点还准。', good=good, mate=mate)
        return say('踩中 {good} 下。{mate}有自己的节奏，大家觉得更好听。', good=good, mate=mate)

    def together(self):
        both = [set(self.hits[i]) for i in self.seats]
        n = len(set.intersection(*both))
        return say('有 {n} 下，你们踩在了同一拍上！', n=n) if n else ''

    def bar(self, i):
        return [['left', '左鼓'], ['right', '右鼓']]

    def state(self):
        return dict(notes=[[t, int(side == 'right')] for t, side in self.notes], beat=BEAT,
                    length=round(self.limit, 1),
                    hits={i: [[n, g] for n, g in sorted(v.items())] for i, v in self.hits.items()},
                    last=self.last)


# Partner race.
FUN = [('flower', '停下来闻花'), ('butterfly', '追蝴蝶去了'), ('nap', '趴下打了个盹'), ('dance', '跳起舞来了')]
LOCALS = [('sentret', '站台的尾立'), ('mapleling', '面包店的枫铃鼠')]
LAPS = 2


class Race(Play):
    kind, title = 'race', '伙伴赛跑'
    how = '伙伴自己会跑两圈。它停下来玩的时候按 A 喊名字，跑着的时候按 A 是加油。'
    limit = 60
    late_time = 45

    def late(self):
        return all(q['d'] < 1 for q in self.runners)

    def setup(self):
        self.runners = []
        self.joined(self.seats[0])
        for form, name in LOCALS:
            self.add(form, name, None)
        self.order = []

    def add(self, form, name, seat, shiny=False):
        r = self.rng
        stops = sorted(r.uniform(.25, .8)+n*.62 for n in range(3))
        self.runners.append(dict(form=form, name=name, seat=seat, shiny=shiny, d=0, fun=None,
                                 since=0, boost=0, cheer=-9, pace=r.uniform(.098, .108),
                                 wave=r.uniform(0, 6), done=None,
                                 stops=[(round(s, 2), r.choice(FUN)[0]) for s in stops
                                        if s < LAPS-.1]))

    def joined(self, i):
        a = lead(self.f, i)
        # A late runner sets off beside the last one.
        behind = min((q['d'] for q in self.runners), default=0)
        self.add(a['form'], a['name'], i, a['shiny'])
        mine = self.runners[-1]
        mine.update(d=behind, stops=[q for q in mine['stops'] if q[0] > behind+.1])
        self.runners.sort(key=lambda q: 9 if q['seat'] is None else q['seat'])
        r = town_map.RACE
        self.f.town_stand(i, (r['x']+(1 if i else 0), r['y']))

    def quit(self, i):
        super().quit(i)
        self.runners = [q for q in self.runners if q['seat'] != i]

    def press(self, i, k):
        q = next((q for q in self.runners if q['seat'] == i), None)
        if k != 'a' or not q or q['done'] is not None:
            return
        if q['fun']:
            if self.t-q['since'] > .35:
                q.update(fun=None, boost=self.t+1.7)
        elif self.t-q['cheer'] > 1.3:
            q.update(cheer=self.t, boost=max(q['boost'], self.t+.7))

    def step(self, dt):
        for q in self.runners:
            if q['done'] is not None:
                continue
            if q['fun']:
                # It remembers the race by itself, even if nobody calls.
                if self.t-q['since'] > (2 if q['seat'] is None else 5):
                    q.update(fun=None)
                continue
            q['d'] += q['pace']*(1+.12*sin(self.t*1.7+q['wave']))*(
                1.45 if self.t < q['boost'] else 1)*dt
            if q['stops'] and q['d'] >= q['stops'][0][0]:
                q.update(fun=q['stops'].pop(0)[1], since=self.t)
            if q['d'] >= LAPS:
                q.update(d=LAPS, done=round(self.t, 1))
                self.order.append(q)

    def over(self):
        mine = [q for q in self.runners if q['seat'] is not None]
        return all(q['done'] is not None and self.t-q['done'] > 1.5 for q in mine)

    def summary(self, i):
        q = next((q for q in self.runners if q['seat'] == i), None)
        if not q:
            return ''
        if q not in self.order:
            return say('{name}还在跟蝴蝶说话呢。大家等它聊完，给了它最长的一次掌声。', name=q['name'])
        n = self.order.index(q)
        if n == 0:
            return say('{name}第一个冲过终点！它绕回来，先来找你。', name=q['name'])
        if n == 1:
            return say('{name}第二个到，头上还顶着一朵小花。', name=q['name'])
        return say('{name}不着急，一路看够了风景，领到了「跑得最开心」的彩带。', name=q['name'])

    def bar(self, i):
        q = next((q for q in self.runners if q['seat'] == i), None)
        if not q:
            return []
        return [['a', say('喊「{name}！」', name=q['name']) if q['fun'] else '加油！']]

    def state(self):
        return dict(runners=[[q['form'], q['name'], -1 if q['seat'] is None else q['seat'],
                              int(q['shiny']), round(q['d'], 4), q['fun'], int(self.t < q['boost']),
                              q['done']] for q in self.runners], laps=LAPS,
                    order=[self.runners.index(q) for q in self.order if q in self.runners])


# Ferris wheel. Each player has a telescope and points out places they have been to.
class Ferris(Play):
    kind, title = 'ferris', '摩天轮'
    how = '左右移动望远镜。看见去过的地方，就按 A 指给大家看。'
    limit, ready_time = 34, 3
    # Where each place lies on the horizon: -1 the left edge of the window, 1 the right one.
    PLACES = {'lighthouse': -.93, 'lake': -.61, 'mill': -.26, 'wreck': .33, 'peak': .79}
    REACH = .15
    HIGH = .5  # how high the car has to be, 0 to 1, before the places can be made out

    def setup(self):
        self.eye, self.point, self.found = {}, {}, {}
        for i in (0, 1) if self.f.solo else self.seats:
            self.joined(i)

    def joined(self, i):
        self.eye[i] = .56 if i else -.44  # between two places, and far enough apart for what is written above each

    def late(self):
        return self.t < self.limit-8

    def high(self):
        return sin(min(1, self.t/self.limit)*pi) > self.HIGH

    def press(self, i, k):
        if k in ('left', 'right'):
            self.eye[i] = min(1, max(-1, self.eye[i]+(.07 if k == 'right' else -.07)))
        elif k == 'a':
            self.show(i)

    def show(self, i):
        self.point[i] = round(self.t, 2)
        if self.high():
            near = min(self.PLACES, key=lambda k: abs(self.PLACES[k]-self.eye[i]))
            if abs(self.PLACES[near]-self.eye[i]) < self.REACH:
                self.found.setdefault(near, i)

    def step(self, dt):
        for i in self.seats:
            x = self.stick.get(i, (0, 0))[0]
            self.eye[i] = min(1, max(-1, self.eye[i]+x*.85*dt))
        i = self.helper()
        if i is not None and self.high():
            # The AI companion looks for a place too, and takes its time.
            left = [k for k in self.PLACES if k not in self.found]
            if left:
                gap = self.PLACES[left[-1]]-self.eye[i]
                self.eye[i] += max(-.22*dt, min(.22*dt, gap))
                if abs(gap) < .02 and self.t-self.point.get(i, -9) > 5:
                    self.show(i)

    def bar(self, i):
        return [['left', '◀'], ['a', '指一指'], ['right', '▶']]

    def summary(self, i):
        name = lead(self.f, i)['name']
        n = sum(by == i for by in self.found.values())
        if n:
            return say('你指出了 {n} 个去过的地方，{name}趴在窗边看了又看。', n=n, name=name)
        return say('落地的时候，{name}还趴在窗边，舍不得下来。', name=name)

    def together(self):
        n = len(self.found)
        return say('你们一起找到了 {n} 个去过的地方！', n=n) if n else ''

    def state(self):
        return dict(length=self.limit, eye={i: round(v, 3) for i, v in self.eye.items()},
                    point=self.point, found=self.found, places=self.PLACES)


# Cutest partner contest.
HATS = [('leaf', '枫叶帽'), ('straw', '小草帽'), ('party', '尖尖帽'), ('crown', '纸皇冠'), ('bow', '大蝴蝶结'),
        ('pot', '小汤锅')]
POSES = [('jump', '蹦蹦跳'), ('spin', '转圈圈'), ('nap', '假装睡着'), ('proud', '挺起胸'), ('sway', '摇摇摆摆')]
AWARD_WHERE = ['', '全镇', '河边', '早饭前', '下雨天', '站台上', '午睡时', '月亮下', '回头时', '排队时', '落叶里', '吃饱后']
AWARD_WHAT = ['最会打哈欠', '最像小面包', '鼻子最忙', '最会歪头', '屁股最圆', '最会装没听见', '眨眼最慢', '最想回家吃饭',
              '脚步最轻', '最会挡路', '影子最可爱', '最会认真发呆', '打喷嚏最响', '最会撒娇', '最不怕痒', '最会偷看',
              '耳朵最有主意', '最会抱大腿', '最像一朵云', '笑得最晚', '最会晒太阳', '最懂音乐', '肚皮最软']
FORM_INDEX = {k: n for n, k in enumerate(FORMS)}


def award(form):
    """A different prize for every form."""
    n = FORM_INDEX.get(form, 0)
    return say('「{where}{what}」奖', where=AWARD_WHERE[n//len(AWARD_WHAT)],
               what=AWARD_WHAT[n % len(AWARD_WHAT)])


assert len(AWARD_WHERE)*len(AWARD_WHAT) >= len(FORMS)


class Contest(Play):
    kind, title = 'contest', '最可爱伙伴大赛'
    how = '左右挑一顶帽子，再挑一个姿势，然后上台！'
    limit, SHOW, HURRY = 60, 8, 15
    late_time = 40

    def late(self):
        return all(a['step'] != 'show' for a in self.acts.values())

    def setup(self):
        self.acts = {}
        self.joined(self.seats[0])

    def joined(self, i):
        self.acts[i] = dict(step='hat', hat=i, pose=i, since=self.t, votes=0,
                            **{k: v for k, v in lead(self.f, i).items() if k != 'name'})

    def quit(self, i):
        super().quit(i)
        self.acts.pop(i, None)

    def press(self, i, k):
        a = self.acts[i]
        if a['step'] not in ('hat', 'pose'):
            return
        many = len(HATS) if a['step'] == 'hat' else len(POSES)
        if k in ('left', 'right'):
            a[a['step']] = (a[a['step']]+(1 if k == 'right' else -1)) % many
        elif k == 'a':
            a.update(step='pose' if a['step'] == 'hat' else 'wait', since=self.t)

    def step(self, dt):
        # Everyone appears together once all are dressed.
        if all(a['step'] == 'wait' for a in self.acts.values()):
            for a in self.acts.values():
                a.update(step='show', since=self.t)
        elif (self.t > self.limit-self.SHOW-4
              or any(a['step'] == 'wait' and self.t-a['since'] > self.HURRY
                     for a in self.acts.values())):
            for a in self.acts.values():
                if a['step'] in ('hat', 'pose'):
                    a.update(step='wait', since=self.t)
        for a in self.acts.values():
            if a['step'] == 'show':
                a['votes'] = min(12, int((self.t-a['since'])*2.4))

    def over(self):
        return (bool(self.acts)
                and all(a['step'] == 'show' and self.t-a['since'] > self.SHOW
                        for a in self.acts.values()))

    def summary(self, i):
        return say('{name}得了{award}！全场十二颗爱心，一颗不少。', name=lead(self.f, i)['name'],
                   award=award(self.acts[i]['form']))

    def bar(self, i):
        step = self.acts[i]['step']
        if step == 'hat':
            return [['left', '◀'], ['a', '戴这顶'], ['right', '▶']]
        if step == 'pose':
            return [['left', '◀'], ['a', '就这个'], ['right', '▶']]
        return []

    def state(self):
        return dict(acts={i: dict(step=a['step'], hat=HATS[a['hat']][0], hatName=HATS[a['hat']][1],
                                  pose=POSES[a['pose']][0], poseName=POSES[a['pose']][1],
                                  since=round(self.t-a['since'], 2), votes=a['votes'],
                                  form=a['form'], shiny=a['shiny'],
                                  award=award(a['form']) if a['step'] == 'show' else '')
                          for i, a in self.acts.items()})


# Photos on the red-leaf bridge.
SNAPS = [('stand', '站直'), ('peace', '比个耶'), ('hug', '抱抱伙伴'), ('jump', '跳起来'), ('back', '看河水')]


class Photo(Play):
    kind, title = 'photo', '红叶桥合影'
    how = '左右换姿势，按 A 就准备好了。数到三，看镜头！'
    limit, ready_time, HURRY = 45, 3, 15
    late_time = 35
    BESIDE = 60  # pixels

    def setup(self):
        self.pose = {self.seats[0]: 0}
        self.ready, self.ready_at, self.count = set(), 0, None
        self.snap = None

    def late(self):
        return self.snap is None

    def joined(self, i):
        self.pose[i] = 1
        # The friend ran into the picture: count again once they are ready too.
        self.count = None
        self.ready_at = self.t

    def quit(self, i):
        super().quit(i)
        self.pose.pop(i, None)
        self.ready.discard(i)

    def press(self, i, k):
        # Changing the pose stays possible until the shutter clicks.
        if self.snap is None and k in ('left', 'right'):
            self.pose[i] = (self.pose[i]+(1 if k == 'right' else -1)) % len(SNAPS)
        elif k == 'a' and self.count is None and i not in self.ready:
            self.ready.add(i)
            self.ready_at = self.t

    def shown(self):
        """Who is in the picture: also a friend who stands beside them without a hand in it."""
        f, i = self.f, self.seats[0]
        p, q = f.players[i], f.players[1-i]
        beside = q['region'] == p['region'] and dist(p['pos'], q['pos']) < self.BESIDE and not f.fights[1-i]
        return [0, 1] if f.solo or len(self.seats) > 1 or beside else [i]

    def step(self, dt):
        if self.count is None and (self.ready >= set(self.seats) or self.t > self.limit-6
                                   or self.ready and self.t-self.ready_at > self.HURRY):
            self.count = self.t
        if self.count is not None and self.snap is None and self.t-self.count > 3:
            f = self.f
            who = self.shown()
            self.snap = dict(place='bridge', night=f.life.night(f.now), day=f.life.day(f.now),
                             seats=[
                dict(look=f.players[i]['look'], outfit=f.players[i].get('outfit', ''),
                     accessories=dict(f.players[i].get('accessories', {})),
                     pose=SNAPS[self.pose.get(i, 1)][0], **lead(f, i)) for i in who])

    def over(self):
        return self.snap is not None and self.t-self.count > 3.6

    def summary(self, i):
        return '拍好了！相片夹进了手记里。'

    def bar(self, i):
        if self.count is not None or i in self.ready:
            return [['left', '◀'], ['right', '▶']]
        return [['left', '◀'], ['a', '拍！'], ['right', '▶']]

    def state(self):
        return dict(pose={i: SNAPS[n] for i, n in self.pose.items()}, ready=sorted(self.ready), shown=self.shown(),
                    count=None if self.count is None else round(self.t-self.count, 2),
                    snap=self.snap)


# Sprout Biotech: fruit sorting and check-up.
class Sort(Play):
    """Two players each have their own fruit, side by side on the belt; now and then one needs the
    hands of both. The AI companion does the second player's part.
    """
    kind, title = 'sort', '分拣树果'
    how = '红树果往左，蓝树果往右。两个人各分各的，双色圈的那颗要一起推。'
    stamp = False
    COUNT, FALL = 18, 1.9
    EVERY = 4  # with two players every fourth fruit is for both

    def late(self):
        return any(q['t'] > self.t+3 for q in self.items)

    def setup(self):
        t, self.items = 1, []
        for n in range(self.COUNT):
            self.items.append(self.fruit(t))
            t += 1.25-.03*n
        self.limit = t+2
        self.claps, self.clap = 0, None
        if self.f.solo:
            self.share(1)

    def fruit(self, t, who=None):
        return dict(t=round(t, 2), blue=self.rng.random() < .5, to=None, by=None, at=0, who=who,
                    hands={})

    def joined(self, i):
        self.share(i)

    def share(self, i):
        """Give the second player their own fruit from here on."""
        coming = [q for q in self.items if q['t'] > self.t+.3]
        for n, q in enumerate(coming):
            if n % self.EVERY == self.EVERY-1:
                q['who'] = 2
            else:
                q['who'] = 1-i
                self.items.append(self.fruit(q['t']+.5, i))
        self.items.sort(key=lambda q: q['t'])

    def owner(self, q):
        # Whoever stays alone looks after everything.
        return None if len(self.seats) < 2 and not self.f.solo else q['who']

    def press(self, i, k):
        side = {'left': 0, 'x': 0, 'right': 1, 'a': 1}.get(k)
        if side is not None:
            self.push(i, side)

    def push(self, i, side):
        # A fruit that has only just appeared cannot have been meant.
        q = next((q for q in self.items if q['to'] is None and .1 <= self.t-q['t'] < self.FALL
                  and self.owner(q) in (None, i, 2) and q['hands'].get(i) != side), None)
        if not q:
            return
        if self.owner(q) == 2:
            q['hands'][i] = side
            if q['hands'].get(1-i) != side:
                return
            self.claps, self.clap = self.claps+1, round(self.t, 2)
        q.update(to=side, by=i, at=round(self.t, 2))

    def step(self, dt):
        for q in self.items:
            age = self.t-q['t']
            if q['to'] is not None or not .1 <= age < self.FALL:
                continue
            if self.helper() == 1:
                if q['who'] == 1 and age > .9:
                    self.push(1, int(q['blue']))
                elif q['who'] == 2 and 1 not in q['hands'] and 0 in q['hands']:
                    self.push(1, q['hands'][0])
            if q['hands'] and age > self.FALL-.12 and q['to'] is None:
                # One hand is enough at the last moment.
                q.update(to=list(q['hands'].values())[-1], at=round(self.t, 2))

    def good(self):
        return sum(q['to'] == int(q['blue']) for q in self.items if q['to'] is not None)

    def summary(self, i):
        good = self.good()
        return (say('{good} 颗全分对了！机械臂朝你们点了点头。', good=good) if good == len(self.items)
                else say('分对了 {good} 颗。滚错篮子的那几颗，进了{name}的肚子。', good=good,
                         name=lead(self.f, i)['name']))

    def bar(self, i):
        return [['left', '红树果'], ['right', '蓝树果']]

    def together(self):
        return say('还一起推了 {n} 颗！', n=self.claps) if self.claps else ''

    def state(self):
        return dict(items=[[q['t'], int(q['blue']), q['to'], q['at'],
                            -1 if self.owner(q) is None else q['who'], sorted(q['hands'])]
                           for q in self.items if -1 < self.t-q['t'] < 4], fall=self.FALL,
                    good=self.good(), total=len(self.items), clap=self.clap)


CHECKS = [('睡眠', ['优秀', '优秀，有点太优秀了', '在检查的时候睡着了']), ('毛发', ['蓬松', '粘着饼干渣', '摸起来像刚晒过的被子']),
          ('胃口', ['很好', '非常好', '把压舌板也吃了']), ('心情', ['开心', '开心，尾巴停不下来', '看见你以后更开心了']),
          ('胆量', ['被自己的影子吓了一跳', '敢看镜子', '勇敢地打了个喷嚏'])]
ADVICE = ['多晒太阳', '每天夸三次', '饼干减半（它不同意）', '继续这样长大', '睡前摸摸头']


def checkup(form):
    r = Random(form)
    rows = [[name, r.choice(words)] for name, words in r.sample(CHECKS, 3)]
    return dict(rows=rows, advice=r.choice(ADVICE))


class Checkup(Play):
    """The first seat's partner is examined. It is ticklish: both players stroke it. Afterwards the
    friend's partner can have its turn.
    """
    kind, title = 'checkup', '伙伴体检'
    how = '伙伴站上圆台，光圈从头扫到脚。它有一点点痒，按 A 摸摸它。'
    stamp, limit, ready_time = False, 8, 3
    late_time = 4

    def setup(self):
        self.patient = self.seats[0]
        self.pats, self.last = {}, {}
        self.card = checkup(lead(self.f, self.patient)['form'])

    def late(self):
        return self.t < self.limit-2

    def press(self, i, k):
        if k == 'a' and self.t-self.last.get(i, -9) > .3:
            self.pat(i)

    def pat(self, i):
        self.last[i] = round(self.t, 2)
        self.pats[i] = self.pats.get(i, 0)+1

    def step(self, dt):
        i = self.helper()
        if i is not None and self.t-self.last.get(i, 0) > 1.3:
            self.pat(i)

    def next_seats(self, seats):
        return sorted(seats, key=lambda i: i == self.patient)

    def summary(self, i):
        n = sum(self.pats.values())
        return ('身体好得很！体检卡收进了手记。' if n < 6 else
                '身体好得很！被摸得太舒服，差点睡着了。体检卡收进了手记。')

    def together(self):
        n = sum(self.pats.values())
        return say('你们一共摸了它 {n} 下。', n=n) if n else ''

    def bar(self, i):
        return [['a', '摸摸它']]

    def ending(self):
        return [['x', '换伙伴检查']] if len(self.seats) > 1 else []

    def state(self):
        a = lead(self.f, self.patient)
        return dict(form=a['form'], name=a['name'], shiny=a['shiny'], length=self.limit,
                    pats=sum(self.pats.values()), last=self.last,
                    card=self.card if self.phase == 'end' else None)


# The young painter on the platform. Two sitters hold still together and are both drawn.
class Sitting(Play):
    kind, title = 'sitting', '站好，别动'
    how = '小画家要画你们了。松开方向，站一会儿。'
    stamp, limit, HOLD, ready_time = False, 60, 6, 3

    def setup(self):
        self.still = 0
        self.moved, self.mover = -9, None

    def late(self):
        return True

    def joined(self, i):
        self.still = 0

    def step(self, dt):
        # Whoever is still walking over is not standing yet.
        if any(self.f.paths[i] for i in self.seats):
            self.still = 0
            return
        who = next((i for i in self.seats if hypot(*self.stick[i]) > .3), None)
        if who is not None:
            if self.still > .4:
                self.moved, self.mover = self.t, who
            self.still = 0
        else:
            self.still += dt

    def over(self):
        return self.still >= self.HOLD

    def summary(self, i):
        return '「画好了！一模一样！」'

    def state(self):
        done = self.phase == 'end'
        return dict(still=round(min(1, self.still/self.HOLD), 2),
                    oops=round(self.t-self.moved, 1) if self.moved > 0 else None,
                    mover=self.mover,
                    drawing=self.f.town_drawing(self.seats[0]) if done and self.seats else None,
                    drawings=[d for d in map(self.f.town_drawing, self.seats) if d] if done else [])


class Card(Play):
    """The stamp card: not a game, just a look."""
    kind, title, stamp, skip_gather, solo_only = 'card', '集章卡', False, True, True
    limit = 9999

    def press(self, i, k):
        if k in ('a', 'b'):
            self.f.town_leave(i)

    def bar(self, i):
        return [['a', '收好']]


GAMES = {c.kind: c
         for c in (Koi, Ring, Drums, Race, Ferris, Contest, Photo, Sort, Checkup, Sitting, Card)}
