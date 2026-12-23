"""Rebuilt gyms: the puzzle after the entrance, the students, and how the leader enters and
reacts.
Each gym is a Room subclass listed in PUZZLES. Plans are in gym_plans.py, the drawing in
web/gyms.js and the battle rules in scripts/battle/gym_rules.gd. A new gym needs a plan, a Room
subclass and its drawing; nothing else changes.

The progress of a puzzle is not saved and resets when the room is empty. Solving it, or holding
the badge, sets flags['gym_open:<leader>'] and keeps it open.
Whoever is alone in the room gets help from their lead partner for the other half. Two trainers do
one half each, and the partner only steps in when nobody does.
After HINT_AFTER mistakes, or a long time without progress, a student explains the way. Winning a
battle against a student opens the way too.
"""
from collections import deque
from math import dist
from random import Random

from world.gym_plans import PLANS, GATED, cells
from world.regions import Z, cell, center, clear, route

HINT_AFTER = 3
IDLE_HINT = 75  # also give a hint after this long without progress
REACH = 46  # as for other places: closer than this to act
ENTRANCE = 2.6  # entrance of the leader
# after solving, show the open way first, so that the leader's line does not overlap it
BREATH = 1.8
REACTION = 7  # how long the reaction to a win or a loss stays
SAY = 6  # how long a student's speech bubble stays
OPEN = 'gym_open:'
FROM = {'tide': 'tide', 'tide_rematch': 'tide', 'wind': 'wind', 'wind_rematch': 'wind',
        'maple': 'maple'}

# Lines of the leader: entrance, entrance for a rematch, the challenger won, the challenger lost.
LINES = {
    'tide': dict(enter='听见铃了吧？潮水把你们送来了。', again='又是涨潮的日子。我就知道你会来。',
                 lost='好漂亮的一浪！你听见潮水往回走的声音了。', won='别泄气。潮水退了，还会再涨回来的。'),
    'wind': dict(enter='接住我——哈，站稳啦！风正好！', again='风铃挂高了一格，你听出来没有？',
                 lost='哎呀，风跟着你跑了！我服气。', won='嘿嘿，这阵风是我的。歇一歇，换个方向再来！'),
    'maple': dict(enter='便当好了！——两份！', again='今天多放了一片胡萝卜！',
                  lost='阿麦，把那盒最好的端出来！——早就端好啦！', won='肚子饿了可打不赢。来，先吃一口再说。'),
}
# Lines of the students: greeting, and the explanation of the puzzle.
GUIDES = {
    'tide': '「水车有人扶着，水就退；一松手，水又涨回来。退潮走石头路，涨潮坐木筏。」',
    'wind': '「坐上草橇，风往哪边吹就往哪边滑，撞到草垛才停。北边的风向舵一转，风就换方向。」',
    'maple': '「双胞胎喊什么菜，就去台子上切什么，切好的会顺着传送带过去。落叶可别装进便当！」',
}


class Room:
    leader = ''
    deck = 0  # this row or further north counts as standing before the leader

    def __init__(self, f, z):
        self.f, self.z = f, z
        self.plan = PLANS[f.gym_key(z)]
        self.rows = self.plan['plan']
        self.rng = Random()
        self.fails = self.hints = 0
        self.progress = f.now
        self.opened = None
        self.stage = dict(state='away', at=f.now, line='')
        self.said = None
        self.entry = (self.plan['door'], self.plan['entry'])

    @property
    def open(self):
        return self.f.gym_opened(self.leader)

    def seats(self):
        f = self.f
        return [i for i, p in enumerate(f.players)
                if p['region'] == self.z and not (f.solo and i) and not f.offline[i]]

    def alone(self, i):
        """Whether nobody else can do the other half, so that the lead partner helps."""
        f = self.f
        j = 1-i
        return f.solo or f.offline[j] or f.players[j]['region'] != self.z or bool(f.fights[j])

    def near(self, i, spot, reach=REACH):
        return dist(self.f.players[i]['pos'], center(*spot)) <= reach

    def step(self):
        """Progress: restart the timer before the next hint."""
        self.progress = self.f.now

    def fail(self, note, seats):
        self.fails += 1
        self.step()
        for i in seats:
            self.f.notice(i, note)
        if self.fails % HINT_AFTER == 0:
            self.tip()

    def tip(self):
        """A student explains the way unasked."""
        self.hints += 1
        self.step()
        key = 'gym_staff:%s:0' % self.leader
        self.said = dict(key=key, text=self.hint(), at=self.f.now)
        name = self.f.gym_guide(self.leader)['name']
        for i in self.seats():
            self.f.notice(i, name+'：「'+self.hint()+'」')

    def hint(self):
        return ''

    def unlock(self, how):
        f = self.f
        if self.open:
            return
        f.flags[OPEN+self.leader] = how
        f.want_save = True
        self.opened = f.now
        self.solved()
        for i in self.seats():
            f.notice(i, how)
            f.changes[i] += 1

    def solved(self):
        pass

    # For subclasses.
    def blocked(self):
        return set() if self.open else self.gates

    def devices(self, i):
        return []

    def use(self, i, n):
        pass

    def held(self, i):
        return ''

    def steer(self, i, dx, dy):
        pass

    def release(self, i):
        pass

    def update(self):
        pass

    def state(self, i):
        return {}

    def mates(self):
        """Where a helping partner stands: [whose lead, x, y]."""
        return []

    def tick(self):
        seats = self.seats()
        for i in range(2):
            if i not in seats or self.f.fights[i]:
                self.release(i)
        if not self.open:
            self.update()
            if (self.f.now-self.progress > IDLE_HINT and seats
                and not any(self.f.fights[i] for i in seats)):
                self.tip()
        s = self.stage
        age = self.f.now-s['at']
        if s['state'] == 'away' and self.open and (self.opened is None
                                                   or self.f.now-self.opened > BREATH) and any(
                self.f.players[i]['pos'][1] < center(0, self.deck+1)[1]-12 and not self.f.fights[i]
                for i in seats):
            # The leader enters once someone reaches the stage, with a different line for earlier
            # winners.
            words = LINES[self.leader]
            again = any(self.f.seen[i].get(self.leader) == '胜利' for i in seats)
            self.act_out('enter', words['again' if again else 'enter'])
        elif (s['state'] == 'enter' and age > ENTRANCE or s['state'] in ('won', 'lost')
              and age > REACTION):
            self.act_out('idle', '')
        if self.said and self.f.now-self.said['at'] > SAY:
            self.said = None

    def act_out(self, state, line):
        self.stage = dict(state=state, at=self.f.now, line=line)

    def view(self, i):
        now = self.f.now
        age = lambda t: round(now-t, 2)
        out = dict(id=self.leader, open=self.open, unlocked=age(self.opened)
                   if self.opened is not None else None,
                   stage=dict(state=self.stage['state'], age=age(self.stage['at']),
                              line=self.stage['line']),
                   say=dict(key=self.said['key'], text=self.said['text']) if self.said else None,
                   held=self.held(i), mates=[] if self.open else self.mates(),
                   devices=[] if self.open else self.devices(i))
        out.update(self.state(i))
        return out


class Tide(Room):
    """High and low tide: hold the water wheel to lower the water, let go and it rises. Low tide
    shows the stones, high tide floats the raft.
    """
    leader = 'tide'
    deck = 6
    TURN = 1.3  # from the bell to the change of the water
    MATE = 12  # how long a partner can hold the wheel
    MATE_MAX = 22  # it holds on a little longer while someone is still on the stones
    WHEELS = ((5, 19), (11, 12))
    # Landing places after being washed back: both ends of the stones and of the raft.
    BANKS = {'=': ((8, 18), (8, 13)), '+': ((13, 13), (13, 6))}

    def __init__(self, f, z):
        super().__init__(f, z)
        self.low = False
        self.turning = None  # (new state, when)
        self.wheels = [None, None]  # each wheel: ('seat', i) or ('mate', start time, for whom)
        # how long someone has stood at a closed crossing: seat -> (which, since when)
        self.waiting = {}
        self.kind = {p: k for k in GATED for p in cells(self.rows, k)}
        self.gates = {k: {p for p, v in self.kind.items() if v == k} for k in GATED}

    def blocked(self):
        return set() if self.open else self.gates['+' if self.low else '=']

    def devices(self, i):
        out = []
        for n, (x, y) in enumerate(self.WHEELS):
            who = self.wheels[n]
            mine = who and (who[0] == 'seat' and who[1] == i)
            label = '扶住水车' if not who else '让伙伴来扶' if mine else '让伙伴松手' if who[0] == 'mate' else ''
            if label:
                out.append([n, x, y, label])
        return out

    def use(self, i, n):
        who = self.wheels[n]
        if who and who[0] == 'seat' and who[1] != i:
            return self.f.notice(i, '好友正扶着呢，趁水退了快过去！')
        self.step()
        if who and who[0] == 'mate':
            self.wheels[n] = None
            return self.f.notice(i, '伙伴松开了水车。水要涨回来了。')
        if who or self.alone(i):
            self.wheels[n] = ('mate', self.f.now, i)
            return self.f.notice(i, self.f.gym_mate(i)+'扶住了水车！趁水退了，快走石头路。')
        self.wheels[n] = ('seat', i)
        self.f.players[i]['face'] = 4
        self.f.notice(i, '你扶住了水车，走开就会松手。再按一次，让伙伴替你扶。')

    def held(self, i):
        return 'wheel' if ('seat', i) in self.wheels else ''

    def release(self, i):
        self.wheels = [None if w == ('seat', i) else w for w in self.wheels]

    def on(self, kind):
        """Everyone on the stones or the raft, including the solo companion."""
        return [i for i, p in enumerate(self.f.players)
                if p['region'] == self.z and self.kind.get(cell(p['pos'])) == kind]

    def across(self):
        """Whether everyone in the room has crossed the stones, including the solo companion."""
        here = [p['pos'] for p in self.f.players if p['region'] == self.z]
        return bool(here) and all(cell(pos)[1] <= 13 for pos in here)

    def explain(self):
        """Explain why a crossing is closed to whoever stands at it, without waiting for a
        student's hint.
        """
        f, now = self.f, self.f.now
        for i in self.seats():
            x, y = cell(f.players[i]['pos'])
            at = ('' if self.turning else '=' if not self.low and y == 18 and x in (8, 9) else '+'
                  if self.low and y == 11 and x in (13, 14) else '')
            was = self.waiting.get(i)
            if not at:
                self.waiting.pop(i, None)
            elif not was or was[0] != at:
                self.waiting[i] = (at, now)
            elif now-was[1] > 1.2:
                self.waiting[i] = (at, now+10)
                f.notice(i, '石头路还在水下。扶住左边的水车，潮水就会退。' if at == '=' else
                         '木筏还搁在沙地上。松开水车，水涨起来它就浮了。')

    def update(self):
        f, now = self.f, self.f.now
        self.explain()
        for n, who in enumerate(self.wheels):
            if who and who[0] == 'seat' and not self.near(who[1], self.WHEELS[n], 30):
                self.wheels[n] = None
            elif who and who[0] == 'mate':
                age = now-who[1]
                # Everyone is on the island, so the first wheel is no longer needed. Let go at
                # once instead of making them wait for the raft.
                if n == 0 and age > .5 and self.across():
                    self.wheels[n] = None
                    for i in self.seats():
                        f.notice(i, f.gym_mate(who[2])+'松开了水车，水要涨起来了。去右边坐木筏吧！')
                    continue
                if age > self.MATE_MAX or age > self.MATE and not self.on('='):
                    self.wheels[n] = None
        want = any(self.wheels)
        if want == self.low:
            self.turning = None
        elif not self.turning:
            self.turning = (want, now+self.TURN)
        elif now >= self.turning[1]:
            self.low, self.turning = want, None
            self.wash('+' if self.low else '=')
        if any(f.players[i]['pos'][1] < center(0, 9)[1]-12 for i in self.seats()):
            self.unlock('水车「咔」地卡住了，石头路和木筏都留在水面上。去见馆主吧！')

    def wash(self, kind):
        caught = self.on(kind)
        for i in caught:
            p = self.f.players[i]
            self.f.stop(i)
            p['pos'] = min((center(*b) for b in self.BANKS[kind]), key=lambda b: dist(b, p['pos']))
        people = [i for i in caught if i in self.seats()]
        if people:
            self.fail('哗——水涨上来，把你冲回了岸边。' if kind == '=' else '水退下去，木筏搁浅了，你跳回了岸边。', people)

    def mates(self):
        return [[w[2], *self.WHEELS[n]] for n, w in enumerate(self.wheels) if w and w[0] == 'mate']

    def hint(self):
        if any(self.f.players[i]['pos'][1] < center(0, 13)[1]+13 for i in self.seats()):
            return '到小岛了就松开水车，等水涨起来，坐右边的木筏过去。'
        return '一个扶住水车，水就退了；另一个走左边的石头路，到了小岛再换过来。'

    def state(self, i):
        now = self.f.now
        return dict(low=self.low or self.open, turning=round(self.turning[1]-now, 2)
                    if self.turning else None,
                    wheels=[None if not w else [w[0], w[1] if w[0] == 'seat' else w[2]]
                            for w in self.wheels])


class Wind(Room):
    """Run with the wind: the grass sled slides until it hits a bale, and the wind vane changes
    the direction.
    """
    leader = 'wind'
    deck = 7
    MAT, VANE = (6, 16), (19, 17)
    DIRS = {'up': (0, -1), 'down': (0, 1), 'left': (-1, 0), 'right': (1, 0)}
    NAMES = {'up': '上', 'down': '下', 'left': '左', 'right': '右'}
    CHIME = .55  # the chime rings before the sled moves
    SPEED = 11  # cells per second
    # with two trainers, a partner turns the vane if nobody does so this long after the call
    WAIT = 4

    def __init__(self, f, z):
        super().__init__(f, z)
        self.gates = set(cells(self.rows, '='))
        self.start = cells(self.rows, 's')[0]
        self.goal = cells(self.rows, 'g')[0]
        self.at = self.start
        self.rider = self.holder = None
        self.wind = 'right'
        self.run = None  # dict(to, dir, t0, t1, end)
        self.wish = None  # (direction, called since when)
        self.changed = f.now

    # Sliding as pure functions, shared by the hints and the tests.
    def slide(self, at, way):
        dx, dy = self.DIRS[way]
        x, y = at
        while True:
            k = self.rows[y+dy][x+dx]
            if k not in 'hsgm':
                return (x, y), 'stop'
            x, y = x+dx, y+dy
            if k == 'g':
                return (x, y), 'goal'
            if k == 'm':
                return (x, y), 'mud'

    def path(self, at):
        """The shortest list of moves from `at` to the goal."""
        prev, todo = {at: None}, deque([at])
        while todo:
            p = todo.popleft()
            for way in self.DIRS:
                q, end = self.slide(p, way)
                if end == 'mud' or q in prev:
                    continue
                prev[q] = (p, way)
                if end == 'goal':
                    out = []
                    while prev[q]:
                        q, w = prev[q]
                        out.append(w)
                    return out[::-1]
                todo.append(q)
        return []

    def devices(self, i):
        out = []
        if self.rider is None:
            out.append([0, *self.MAT, '坐上草橇'])
        elif self.rider == i:
            return [[0, *self.MAT, '下草橇']]
        if self.holder is None:
            out.append([1, *self.VANE, '转风向舵'])
        elif self.holder == i:
            return [[1, *self.VANE, '松开风向舵']]
        return out

    def use(self, i, n):
        f = self.f
        if self.held(i):
            return self.release(i)
        self.step()
        if n == 0 and self.rider is None:
            self.rider = i
            self.at, self.run, self.wish = self.start, None, None
            f.stop(i)
            self.follow()
            f.notice(i, '坐稳了！推方向，'+(f.gym_mate(i)+'会去转风向舵。' if self.alone(i) else '告诉好友你想往哪边滑。'))
        elif n == 1 and self.holder is None:
            self.holder = i
            f.stop(i)
            f.players[i]['face'] = 4
            f.notice(i, '推方向转动风向舵。再按一次松手。' if self.rider is not None or not self.alone(i)
                     else '风向舵能转。先让人坐上草橇吧。')

    def held(self, i):
        return 'sled' if self.rider == i else 'vane' if self.holder == i else ''

    def release(self, i):
        if self.holder == i:
            self.holder = None
        if self.rider == i:
            self.rider = self.run = self.wish = None
            self.at = self.start
            self.f.players[i].update(pos=center(*self.MAT), moving=False)

    def steer(self, i, dx, dy):
        if max(abs(dx), abs(dy)) < .5:
            return
        way = ('right' if dx > 0 else 'left') if abs(dx) > abs(dy) else ('down' if dy > 0 else 'up')
        if self.holder == i or self.alone(i):
            return self.blow(way)
        if not self.wish or self.wish[0] != way:
            self.wish = (way, self.f.now)

    def blow(self, way):
        now = self.f.now
        if self.run or now-self.changed < .25:
            return
        if way != self.wind:
            self.wind, self.changed = way, now
        if self.rider is None:
            return
        to, end = self.slide(self.at, way)
        if to == self.at:
            return
        self.step()
        start = now+self.CHIME
        self.run = dict(to=to, t0=start, t1=start+.15+dist(self.at, to)/self.SPEED, end=end)
        self.wish = None

    def follow(self):
        """The rider follows the sled."""
        pos = center(*self.at)
        if self.run:
            r = self.run
            k = min(1, max(0, (self.f.now-r['t0'])/(r['t1']-r['t0'])))
            k = k*k*(3-2*k)
            pos = [a+(b-a)*k for a, b in zip(pos, center(*r['to']))]
        self.f.players[self.rider].update(pos=pos, moving=False)

    def update(self):
        if self.rider is None:
            return
        i, now = self.rider, self.f.now
        if self.wish and now-self.wish[1] > self.WAIT:
            way = self.wish[0]
            self.wish = None
            self.f.notice(i, self.f.gym_mate(i)+'跑去帮你转了风向舵。')
            self.blow(way)
        r = self.run
        if r and now >= r['t1']:
            self.at = r['to']
            if r['end'] == 'mud' and now < r['t1']+.9:
                return self.follow()  # stuck in the mud for a moment, then pulled back to the start
            self.run = None
            if r['end'] == 'mud':
                self.at = self.start
                self.fail('噗叽！草橇陷进泥里，被大家拉回了起点。', [i])
            elif r['end'] == 'goal':
                self.f.players[i]['pos'] = center(self.goal[0], self.deck)
                self.rider = None
                self.unlock('草橇一头扎进软草堆！旁边的木栈道也铺好了，大家都能过来。')
                return
        self.follow()

    def solved(self):
        if self.rider is not None:
            self.f.players[self.rider]['pos'] = center(*self.MAT)
        self.rider = self.holder = self.run = self.wish = None

    def mates(self):
        return ([[self.rider, *self.VANE]] if self.rider is not None and self.holder is None
                and (self.run or self.alone(self.rider)) else [])

    def hint(self):
        ways = self.path(self.at if not self.run else self.start)
        return '从这儿先往'+'，再往'.join(self.NAMES[w] for w in ways[:2])+'吹。草垛能帮你停下来，泥坑要绕开。'

    def state(self, i):
        now = self.f.now
        r = self.run
        return dict(wind=self.wind, sled=[*self.at], rider=self.rider, holder=self.holder,
                    run=dict(to=[*r['to']], start=round(r['t0']-now, 2),
                             span=round(r['t1']-r['t0'], 2), end=r['end']) if r else None,
                    wish=self.wish[0] if self.wish else '')


class Maple(Room):
    """Packing lunch together: one trainer cuts, the other packs what the twins call out. Leaves
    on the conveyor must not go in.
    """
    leader = 'maple'
    deck = 7
    FOODS = ('rice', 'egg', 'sausage', 'carrot')
    NAMES = {'rice': '米饭', 'egg': '鸡蛋', 'sausage': '香肠', 'carrot': '胡萝卜', 'leaf': '落叶',
             'acorn': '橡果'}
    STRAYS = ('leaf', 'acorn')
    STATIONS = ((5, 14), (8, 14), (11, 14), (14, 14))
    PACK = (19, 14)
    ROUNDS = (2, 3)  # two items on the first menu, three on the second
    SPEED = 2  # cells per second on the conveyor
    CUT = .7
    REACHED = 1.1  # distance from the packing table (cells) at which an item can be taken
    END = 21.5

    def __init__(self, f, z):
        super().__init__(f, z)
        self.gates = set(cells(self.rows, '='))
        self.round = 0
        self.box, self.belt = [], []
        self.serial = self.missed = 0
        self.cuts = {}  # who (seat or 'mate'): (item, when it is cut)
        self.stray = f.now+6
        self.mate_at = f.now+1.5
        self.pause = 0  # a short pause between menus
        self.last = None  # latest packing result, for picture and sound
        self.menu = self.pick(self.ROUNDS[0])

    def pick(self, n):
        return self.rng.sample(self.FOODS, n)

    def wanted(self):
        """Items still missing from the menu and not on the conveyor."""
        return [k for k in self.menu if k not in self.box]

    def x(self, item):
        return item['x']+(self.f.now-item['at'])*self.SPEED

    def put(self, kind, x):
        self.serial += 1
        self.belt.append(dict(id=self.serial, kind=kind, x=x, at=self.f.now))

    def helper(self):
        """Which half the partner does now: 'pack', 'cut' or '' when no help is needed.
        For one trainer the partner cuts while they stand at the packing table and packs
        otherwise. For two it steps in after two misses.
        """
        seats = self.seats()
        if not seats:
            return ''
        at_box = any(self.near(i, self.PACK, 40) for i in seats)
        if self.alone(seats[0]):
            return 'cut' if at_box else 'pack'
        return '' if self.missed < 2 or at_box else 'pack'

    def devices(self, i):
        out = [[n, x, y, '切'+self.NAMES[self.FOODS[n]]] for n, (x, y) in enumerate(self.STATIONS)]
        return out+[[4, *self.PACK, '装进便当盒']]

    def use(self, i, n):
        now = self.f.now
        if now < self.pause:
            return
        if n < 4:
            if i in self.cuts:
                return
            self.step()
            self.f.players[i]['face'] = 4
            self.cuts[i] = (self.FOODS[n], now+self.CUT)
            return
        self.f.players[i]['face'] = 4
        near = [m for m in self.belt if abs(self.x(m)-self.PACK[0]) <= self.REACHED]
        if not near:
            return self.f.notice(i, '还没送到手边，再等等。')
        self.pack(min(near, key=lambda m: abs(self.x(m)-self.PACK[0])), [i])

    def mark(self, what, kind):
        self.serial += 1
        self.last = [self.serial, what, kind]

    def pack(self, item, seats):
        self.belt.remove(item)
        kind = item['kind']
        if kind not in self.wanted():
            self.box = []
            self.mark('spill', kind)
            why = ('「便当里不能放'+self.NAMES[kind]+'呀！」' if kind in self.STRAYS
                   else '「菜单上没有'+self.NAMES[kind]+'！」' if kind not in self.menu
                   else '「'+self.NAMES[kind]+'已经放过啦！」')
            return self.fail(why+'双胞胎把这一盒倒掉了，重新装吧。', seats)
        self.box.append(kind)
        self.step()
        self.mark('pack', kind)
        if len(self.box) < len(self.menu):
            return
        self.round += 1
        self.mark('done', '')
        if self.round >= len(self.ROUNDS):
            return self.unlock('「两份便当，齐活！」饭厅的门推开了，香味一下子涌出来。')
        self.pause = self.f.now+2
        self.box, self.belt, self.cuts = [], [], {}
        self.menu = self.pick(self.ROUNDS[self.round])
        for i in self.seats():
            self.f.notice(i, '第一份装好了！双胞胎又喊了一张新菜单。')

    def update(self):
        now = self.f.now
        if now < self.pause:
            return
        for who, (kind, when) in list(self.cuts.items()):
            if now >= when:
                del self.cuts[who]
                self.put(kind, self.STATIONS[self.FOODS.index(kind)][0])
        if now >= self.stray:
            self.stray = now+self.rng.uniform(4, 6)
            # Do not overlap an item that is about to arrive.
            if all(abs(self.x(m)-3) > 1.6 for m in self.belt):
                self.put(self.rng.choice(self.STRAYS), 3)
        mate = self.helper()
        seats = self.seats()
        for item in list(self.belt):
            x = self.x(item)
            if mate == 'pack' and x >= self.PACK[0] and item['kind'] in self.wanted():
                self.pack(item, seats)
                if now < self.pause or self.open:
                    return
            elif x >= self.END:
                self.belt.remove(item)
                self.mark('eat', item['kind'])
                if item['kind'] in self.wanted():
                    self.missed += 1
                    if self.missed == 2:
                        for i in seats:
                            self.f.notice(i, self.f.gym_mate(i)+'看不下去了，跑来帮忙装盒。')
                elif item['kind'] not in self.STRAYS and mate == 'pack':
                    self.fail('多切的'+self.NAMES[item['kind']]+'被伙伴一口吃掉了。看看菜单还缺什么？', seats)
        if mate == 'cut' and now >= self.mate_at and 'mate' not in self.cuts:
            coming = {m['kind'] for m in self.belt}
            todo = [k for k in self.wanted() if k not in coming]
            if todo:
                self.cuts['mate'] = (todo[0], now+self.CUT)
                self.mate_at = now+3

    def mates(self):
        job, seats = self.helper(), self.seats()
        if not job:
            return []
        busy = self.cuts.get('mate')
        return [[seats[0],
                 *(self.PACK if job == 'pack'
                   else self.STATIONS[self.FOODS.index(busy[0]) if busy else 3])]]

    def hint(self):
        return '菜单还缺'+'、'.join(self.NAMES[k] for k in self.wanted())+'。去左边写着名字的台子上切，落叶和橡果放它过去就好。'

    def state(self, i):
        now = self.f.now
        if self.open:
            return dict(menu=[], box=[], belt=[], cuts=[], mate='', last=self.last)
        return dict(menu=self.menu, box=self.box, round=self.round, mate=self.helper(),
                    last=self.last,
                    belt=[[m['id'], m['kind'], round(self.x(m), 2)] for m in self.belt],
                    cuts=[[who, self.FOODS.index(kind)] for who, (kind, _) in self.cuts.items()])


PUZZLES = {'tide': Tide, 'wind': Wind, 'maple': Maple}
GYM_ZONES = {Z(room): room for room, plan in PLANS.items() if plan['leader'] in PUZZLES}


class Gyms:
    """Mixed into Field before Expedition: students no longer block the way, they can be talked
    to.
    """

    def init_gyms(self):
        self.gym_rooms = {}
        self.gym_after = [None, None]

    def gym_key(self, z):
        return GYM_ZONES[z]

    def gym_room(self, i):
        z = self.players[i]['region']
        if z not in GYM_ZONES:
            return None
        room = self.gym_rooms.get(z)
        if room is None:
            room = self.gym_rooms[z] = PUZZLES[PLANS[GYM_ZONES[z]]['leader']](self, z)
        return room

    def gym_opened(self, leader):
        return OPEN+leader in self.flags or any(row.get(leader) == '胜利' for row in self.seen)

    def gym_mate(self, i):
        """The helping partner: the lead of seat i."""
        from creatures.field_data import FORMS
        return FORMS[self.players[i]['lead']]

    def gym_guide(self, leader):
        from field.journey import GYM_STAFF
        return GYM_STAFF['gym_staff:%s:0' % leader]

    def gym_held(self, i):
        room = self.gym_rooms.get(self.players[i]['region'])
        held = room.held(i) if room else ''
        return held if held in ('sled', 'vane') else ''

    def gym_walls(self, z):
        if z not in GYM_ZONES:
            return ()
        room = self.gym_rooms.get(z)
        if room:
            return room.blocked()
        # Nobody has entered yet, so use the initial state: everything is closed until the gym is
        # solved.
        plan = PLANS[GYM_ZONES[z]]
        return () if self.gym_opened(plan['leader']) else set(cells(plan['plan'], GATED))

    def gym_act(self, i, action, value):
        """Return True when the gym handled this action and act() should stop."""
        room = self.gym_room(i)
        if action != 'gym':
            if not room:
                return False
            held = room.held(i)
            if held in ('sled', 'vane'):
                if action == 'axis':
                    if (isinstance(value, list) and len(value) in (2, 3)
                        and all(type(n) in (int, float) and -1 <= n <= 1 for n in value)):
                        room.steer(i, *value[:2])
                    return True
                if action == 'move':
                    # A click on the ground pushes in that direction.
                    if (isinstance(value, list) and len(value) == 2
                        and all(type(n) is int for n in value)):
                        x, y = self.players[i]['pos']
                        dx, dy = value[0]-x, value[1]-y
                        size = max(abs(dx), abs(dy), 1)
                        room.steer(i, dx/size, dy/size)
                    return True
                if action in ('approach', 'interact', 'site', 'sign', 'skill', 'throw', 'challenge',
                              'search', 'meet'):
                    return True
            return False
        if not room or self.panel[i]:
            return True
        if value == 'leave':
            room.release(i)
            return True
        if not isinstance(value, dict):
            return True
        n, key = value.get('use'), value.get('talk')
        if type(n) is int:
            if room.held(i) in ('sled', 'vane'):
                room.release(i)
                return True
            spot = next((d for d in room.devices(i) if d[0] == n), None)
            if spot:
                self.gym_walk(i, spot[1:3], ('use', n))
        elif isinstance(key, str):
            staff = next((s for s in self.gym_staff(i) if s['id'] == key), None)
            if staff:
                self.gym_walk(i, cell(staff['pos']), ('talk', key))
        return True

    def gym_walk(self, i, spot, job):
        """Walk up to it first, or act at once when already there."""
        p = self.players[i]
        dest = center(*spot)
        walls = self.walls(i, p['region'])
        if job[0] == 'talk':
            around = [center(spot[0]+dx, spot[1]+dy)
                      for dx, dy in ((0, 1), (-1, 0), (1, 0), (0, -1))]
            around = [q for q in around if clear(q, p['region'], walls)]
            if dist(p['pos'], dest) <= 42 or not around:
                return self.gym_arrive(i, job)
            dest = min(around, key=lambda q: dist(q, p['pos']))
        elif dist(p['pos'], dest) <= 14:
            return self.gym_arrive(i, job)
        self.stop(i)
        self.paths[i] = route(p['pos'], dest, p['region'], travel=True, blocked=walls)
        if self.paths[i]:
            self.walk_to[i] = (dest, ('gym', job))

    def gym_arrive(self, i, job):
        room = self.gym_room(i)
        if not room:
            return
        self.stop(i)
        if job[0] == 'use':
            spot = next((d for d in room.devices(i) if d[0] == job[1]), None)
            if spot and room.near(i, spot[1:3]):
                room.use(i, job[1])
            return
        staff = next((s for s in self.gym_staff(i) if s['id'] == job[1]), None)
        if staff and dist(staff['pos'], self.players[i]['pos']) <= REACH:
            self.ticket += 1
            self.panel[i] = (job[1], self.ticket)

    # Students can be talked to and do not block the way.
    def gym_staff_remaining(self, i, key):
        return [] if key in PUZZLES else super().gym_staff_remaining(i, key)

    def tick_gym_staff(self, i, p):
        if p['region'] in GYM_ZONES:
            self.staff_approach[i] = None
            return
        return super().tick_gym_staff(i, p)

    def gym_apprentice(self, key):
        from field.journey import GYM_STAFF
        staff = GYM_STAFF.get(key)
        return staff if staff and staff['leader'] in PUZZLES else None

    def actions(self, i):
        key, ticket = self.panel[i]
        staff = self.gym_apprentice(key)
        if not staff:
            return super().actions(i)
        room = self.gym_room(i)
        beaten = self.seen[i].get(key) == '胜利'
        text = '「'+staff['line']+'」'
        buttons = []
        if room and not room.open:
            text += '\n'+GUIDES[staff['leader']]
            buttons.append(['hint', '具体怎么走？'])
            buttons.append(['fight', '和我打一场，赢了就放行'])
        elif not beaten:
            buttons.append(['fight', '切磋一场'])
        else:
            text = '「路都开着，馆主就在里头。别让人家等急了。」'
        return self.story_panel(dict(ticket=ticket, id=key, title=staff['name'], text=text,
                                     buttons=buttons, form=staff['form'], level=staff['level']))

    def resolve(self, i, value):
        key = self.panel[i][0] if self.panel[i] else None
        staff = self.gym_apprentice(key) if key else None
        if not staff:
            return super().resolve(i, value)
        if not isinstance(value, list) or len(value) != 2:
            return
        ticket = self.panel[i][1]
        if value[0] != ticket or not any(a == value[1] for a, _ in self.actions(i)['buttons']):
            return
        self.panel[i] = None
        room = self.gym_room(i)
        if not room or dist(center(staff['x'], staff['y']), self.players[i]['pos']) > REACH:
            return
        if value[1] == 'hint':
            room.said = dict(key=key, text=room.hint(), at=self.now)
            self.notice(i, staff['name']+'：「'+room.hint()+'」')
        elif (value[1] == 'fight' and key not in self.busy_sites
              and not self.busy(i, include_walk=False)):
            self.begin_trial(i, key, False)

    # After a battle.
    def finish_trial(self, trial, outcome):
        super().finish_trial(trial, outcome)
        site = trial.site
        staff = self.gym_apprentice(site['id'])
        if staff and outcome == 'A':
            room = self.gym_room(trial.host)
            if room:
                room.unlock(staff['name']+'让开了路，「你们已经用不着我教了。」')
        leader = FROM.get(site['id'])
        if leader and outcome in ('A', 'B'):
            for i in trial.seats:
                self.gym_after[i] = (leader, 'lost' if outcome == 'A' else 'won')

    def gym_result(self, i):
        """The leader reacts once the player closes the result and is back in the room."""
        after, self.gym_after[i] = self.gym_after[i], None
        room = self.gym_room(i)
        if after and room and room.leader == after[0]:
            room.act_out(after[1], LINES[after[0]][after[1]])

    def tick_gyms(self):
        for z in {p['region'] for p in self.players if p['region'] in GYM_ZONES}:
            i = next(n for n, p in enumerate(self.players) if p['region'] == z)
            room = self.gym_room(i)
            if room:
                room.tick()
        for z in list(self.gym_rooms):
            if not any(p['region'] == z for p in self.players):
                del self.gym_rooms[z]

    def gym_restore(self, moved):
        """After loading, puzzles restart and anyone halfway returns to the door. moved: the room
        changed since an old save, so everyone enters again.
        """
        for i, p in enumerate(self.players):
            z = p['region']
            if z not in GYM_ZONES:
                continue
            plan = PLANS[GYM_ZONES[z]]
            entry = center(plan['door'], plan['entry'])
            walls = self.gym_walls(z)
            if (moved or not clear(p['pos'], z, walls)
                or not route(p['pos'], entry, z, travel=True, blocked=walls)):
                p['pos'] = entry

    def gym_scene(self, i):
        room = self.gym_room(i)
        return room.view(i) if room else None


# Entries for the character cards (people.py). Only what is seen in the gym; entries with the same
# id are merged into one card.
CARDS = {
    'haiyin': dict(name='海音', look=6, zone=Z('tide_town'), line='「听，水要变了。」', moments=[
        (OPEN+'tide', '水车卡住的那一声，她在台上全听见了。'),
        ('seen:tide', '胜利', '把浪花徽章放进你手心：「下回涨潮的时候，再来听听。」'),
        ('seen:tide_rematch', '胜利', '她把你赢的那天，在潮位表上又圈了一次。')]),
    'lingye': dict(name='铃野', look=9, zone=Z('ranch'), line='「别跟风犟，跟着它走！」', moments=[
        (OPEN+'wind', '你坐着草橇冲进草堆的时候，她笑得最大声。'),
        ('seen:wind', '胜利', '摘下一枚风铃给你：「风会记住你的。」'),
        ('seen:wind_rematch', '胜利', '风铃又挂高了一格。她说是给你下次留的。')]),
    'asui': dict(name='阿穗', look=7, zone=Z('maple_bridge'), line='「今天的菜单，听好啦！」', moments=[
        (OPEN+'maple', '吃过你们装的便当，说「明天可以来上班」。'),
        ('seen:maple', '胜利', '和弟弟一人一边，把枫叶徽章放进你们手心。')]),
    'amai': dict(name='阿麦', look=11, zone=Z('maple_bridge'), line='「最好吃的那口，给姐姐。」', moments=[
        (OPEN+'maple', '偷偷往你的那盒里多放了一片胡萝卜。'),
        ('seen:maple', '胜利', '输了也要先问一句：「饭凉了没有？」')]),
}
