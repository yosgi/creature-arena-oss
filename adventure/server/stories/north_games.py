"""The games of the broken bridge: herding, following Aron, flying Hoppip home, and building the bridge. What only
runs by itself is in north_stage.py.

Only walking and the action button are used. Nothing here is saved; finished steps go into flags
through north_go and north_give.
"""
from math import atan2, cos, dist, pi, sin

from stories.north_data import (ACT, ASIDE, BLOW, CALM_IN, CATCH, DEN_MID, FIELD_MID, FLIGHT, FOUND, GATE_POST, HATCH, HOME, LIES, LOGS,
                                NAILS, NEARBY, NOOKS, NORTH, NUAN, PEN_MID, QIU, QUIET, SCARE, SHEEP_START, SHIELD, SLIP,
                                SLOPE_MID, SOUTH, SPOT_KEYS, STUDS, TEA, TIED, TUFT_START, WIND, WIND_EASE, WIND_GUST, WIND_PERIOD,
                                WIND_WARN)
from world import north_map as nm
from world.boxes import Aside
from world.places import SPOTS
from world.regions import GATES, MAPS, PASSABLE, SIGNS, cell, center, clear

BEAM_HINT = '横梁歪着呢，就等你了。按「扶一把」！'
NAIL_HINT = '轮到你了。按「敲一下」！'
HINT_EVERY = 14  # seconds
UNTOUCHED = .6  # of the beam: so far it goes up when nobody has lent a hand yet


def step(pos, angle, length):
    return [pos[0]+cos(angle)*length, pos[1]+sin(angle)*length]


def toward(a, b):
    return atan2(b[1]-a[1], b[0]-a[0])


def face(dx, dy):
    """One of eight facings, numbered as in wild.direction."""
    return round(atan2(-dx, dy)*4/pi) % 8


def wind_at(now, calm=False):
    """The wind at this moment: (phase, direction dx, dy, strength 0-1, how long ago this gust
    began).
    It depends only on time, so the server and both screens use the same gust. calm: only a light
    breeze once the bridge stands.
    """
    n = int(now//WIND_PERIOD)
    t = now-n*WIND_PERIOD
    # from the north, turning a little east and west in between
    angle = (pi/2, pi*.32, pi*.68, pi*.42, pi*.6)[n % 5]
    dx, dy = cos(angle), sin(angle)
    if calm:
        return 'calm', dx, dy, .12, t
    if t < WIND_WARN:
        return 'calm', dx, dy, .25, t
    if t < WIND_GUST:
        return 'warn', dx, dy, .55, t-WIND_WARN
    if t < WIND_EASE:
        return 'gust', dx, dy, 1, t-WIND_GUST
    return 'calm', dx, dy, .35, t-WIND_EASE


class NorthGames:
    """Mixed into NorthStory."""

    def north_reset(self):
        self.north_sheep_reset()
        self.north_den_reset()
        self.n_tufts = [dict(pos=center(*at), mode='roam', seat=None, t=0, turn=0, face=0,
                             home=center(*at)) for at in TUFT_START]
        self.north_rope_reset()
        self.n_beam = dict(tilt=.7, grow=0, t=self.now, help=0)
        self.n_nail = dict(done=0, t=self.now, bonk=0)
        self.n_hint = [-99, -99]  # by seat: when they were last told that it is their turn
        self.n_walk = 0

    def north_rope_reset(self):
        """aside: how far the wind carries the sandbag to the side, in pixels."""
        self.n_rope = dict(mode='ready', t=self.now, miss=0, good=False, aside=0)

    def north_sheep_reset(self):
        self.n_gate = False
        self.n_gate_at = self.now
        self.n_slip = -99  # when the last one began to wander out
        self.n_sheep = [dict(pos=center(*at), face=2, turn=0, aim=None, moving=False, slip=False)
                        for at in SHEEP_START]

    def north_den_reset(self):
        self.n_aron = dict(mode='hide', nook=0, pos=center(*NOOKS[0]), t=self.now, face=0,
                           moving=False)
        self.n_pot = None
        self.n_loot = []
        self.n_got = 0

    def north_shouter(self):
        """With only one trainer herding, their partner works the gate and moves it on a call."""
        if QIU in self.flags:
            return None
        # As far as the sheep are herded, once that has begun; before it only who stands near the pen.
        crew = self.north_crew(FIELD_MID, 420) if self.north_herding() else self.north_crew(HATCH, 230)
        if len(crew) != 1 or dist(self.players[crew[0]]['pos'], GATE_POST) <= 42:
            return None
        # Only from the field or the pen: outside the fence the button belongs to other things.
        x, y = cell(self.players[crew[0]]['pos'])
        a, b, c, d = nm.FIELD
        if not (self.north_penned(self.players[crew[0]]['pos']) or a-2 <= x <= c+2 and b-2 <= y <= d+2):
            # An open gate can still be called shut from out there, where nobody and nothing else wants the button.
            if not self.n_gate or self.north_wanted(self.players[crew[0]]['pos']):
                return None
        if QIU+'_met' not in self.flags and dist(self.players[crew[0]]['pos'], self.north_folk_of(QIU)['pos']) < 72:
            return None  # she comes first: only she tells how the herding goes
        return crew[0]

    def north_wanted(self, here):
        """Whether something else at this place wants the button: somebody, a thing, a door, a road or the stone."""
        spots = [self.north_point(dict(SPOTS[k])) for k in SPOT_KEYS if k != ACT and self.visible_spot(SPOTS[k])]
        at = [(s['x'], s['y']) for s in (*spots, *GATES[WIND])]+[SIGNS[WIND][1:3]]
        return any(dist(here, center(*q)) < 72 for q in at)

    def north_herding(self):
        """Whether the herding goes on: somebody was asked for it, or has begun by themselves."""
        return QIU not in self.flags and bool(
            QIU+'_met' in self.flags or self.n_gate or any(self.north_penned(s['pos']) for s in self.n_sheep))

    def north_gate(self):
        if QIU in self.flags:
            return
        self.n_gate = not self.n_gate
        self.n_gate_at = self.now
        self.north_pop('gate', HATCH)

    def north_penned(self, pos):
        x, y = cell(pos)
        return nm.PEN[0] < x < nm.PEN[2] and nm.PEN[1] < y < nm.PEN[3]

    def north_grass(self, pos):
        x, y = cell(pos)
        if (x, y) in nm.PEN_GATE:
            return self.n_gate
        a0, b0, a1, b1 = nm.FIELD
        if not (self.north_penned(pos) or a0 <= x <= a1 and b0 <= y <= b1):
            return False
        return MAPS[WIND]['rows'][y][x] in PASSABLE

    def north_step_sheep(self, s, angle, length):
        """One step towards angle; when blocked try both sides, following the edge as real sheep
        do.
        """
        for turn in (0, .45, -.45, .9, -.9, 1.4, -1.4, 1.9, -1.9, 2.4, -2.4):
            ahead = step(s['pos'], angle+turn, 13)
            if self.north_grass(ahead):
                s['pos'] = step(s['pos'], angle+turn, length)
                s.update(moving=True, face=face(cos(angle+turn), sin(angle+turn)))
                return
        s['moving'] = False

    def tick_north_sheep(self, dt):
        crew = self.north_crew(FIELD_MID, 420)
        if not crew:
            return
        threats = [self.players[i]['pos'] for i in crew
                   if dist(self.players[i]['pos'], GATE_POST) > QUIET]
        inside = [s for s in self.n_sheep if self.north_penned(s['pos'])]
        calm = CALM_IN[len(crew) == 1]
        for s in self.n_sheep:
            s['in'] = s.get('in') or self.now if s in inside else None
        for s in self.n_sheep:
            s['moving'] = False
            here = s in inside or cell(s['pos']) in nm.PEN_GATE
            near = min(threats, key=lambda q: dist(q, s['pos']), default=None)
            if here and not s['slip']:
                if (cell(s['pos']) in nm.PEN_GATE or s['pos'][0] > PEN_MID[0]+30
                    and self.now-s['turn'] < 1.5):
                    # Walk a few steps in first, so that they do not block the gate.
                    self.north_step_sheep(s, toward(s['pos'], PEN_MID), 46*dt)
                elif (self.n_gate and self.now-self.n_gate_at > SLIP and self.now-max(s['in'] or 0, self.n_slip) > calm
                      and s is min(inside, key=lambda q: dist(q['pos'], HATCH), default=None)
                      and not any(q['slip'] for q in self.n_sheep)):
                    s.update(slip=True, turn=self.now)
                    self.n_slip = self.now
                else:
                    self.north_graze(s, dt)
                continue
            if s['slip']:
                # The gate stood open too long, and the sheep inside wander out.
                out = [HATCH[0]+64, HATCH[1]+8]
                goal = out if s['pos'][0] > HATCH[0]-10 else HATCH
                if not self.n_gate and s in inside or dist(s['pos'], out) < 14:
                    s.update(slip=False, turn=self.now)
                    continue
                self.north_step_sheep(s, toward(s['pos'], goal), 40*dt)
                continue
            far = dist(near, s['pos']) if near else 999
            if far < SCARE:
                away = toward(near, s['pos'])
                ax, ay = cos(away), sin(away)
                door = dist(s['pos'], HATCH)
                # While the gate is open, the closer they are, the more they want to go in.
                pull = .3 if door > 150 else .9 if self.n_gate else .1
                goal = (HATCH if s['pos'][0] < HATCH[0]+30 or abs(s['pos'][1]-HATCH[1]) < 14
                        else [HATCH[0]+34, HATCH[1]])
                to = toward(s['pos'], goal)
                angle = atan2(ay+sin(to)*pull, ax+cos(to)*pull)
                self.north_step_sheep(s, angle, (78 if far < 50 else 60)*dt)
                if cell(s['pos']) in nm.PEN_GATE or self.north_penned(s['pos']):
                    s['turn'] = self.now
                s['aim'] = None
            else:
                self.north_graze(s, dt)
        if not self.n_gate:
            # Sheep in the gateway when it closes count as inside.
            for s in self.n_sheep:
                if cell(s['pos']) in nm.PEN_GATE:
                    s.update(pos=[HATCH[0]-22, HATCH[1]], slip=False, turn=self.now)
            if all(self.north_penned(s['pos']) for s in self.n_sheep):
                self.north_give(QIU, FIELD_MID, 420)

    def north_graze(self, s, dt):
        if s['aim'] is None or self.now > s['aim'][2]:
            goal = [s['pos'][0]+self.n_rng.uniform(-50, 50),
                    s['pos'][1]+self.n_rng.uniform(-40, 40)]
            s['aim'] = [*goal, self.now+self.n_rng.uniform(1.5, 4)]
        if dist(s['pos'], s['aim'][:2]) > 8 and self.n_rng.random() < .97:
            angle = toward(s['pos'], s['aim'])
            if self.north_grass(step(s['pos'], angle, 13)):
                self.north_step_sheep(s, angle, 13*dt)

    def north_dash(self):
        a = self.n_aron
        a.update(mode='dash', nook=(a['nook']+1) % len(NOOKS), t=self.now)
        self.north_pop('dash', a['pos'])

    def tick_north_den(self, dt):
        if self.north_trail() != 5:
            return
        crew = self.north_crew(DEN_MID, 420)
        a = self.n_aron
        if not crew:
            return
        people = [self.players[i]['pos'] for i in crew]
        a['moving'] = False

        def go(dest, speed):
            """Move towards dest; among the rocks it slips through gaps where nothing else fits."""
            gap = dist(a['pos'], dest)
            length = min(gap, speed*dt)
            angle = toward(a['pos'], dest)
            a.update(pos=step(a['pos'], angle, length), face=face(cos(angle), sin(angle)),
                     moving=True)
            return gap <= length+1

        mode = a['mode']
        if self.n_pot and mode in ('sneak', 'eat'):
            # Neither a trainer nor a partner stands in the pot while it eats.
            self.make_way('north_pot', WIND, Aside(ways=([list(self.n_pot), [self.n_pot[0]+15, self.n_pot[1]]],)))
        if mode == 'dash':
            if go(center(*NOOKS[a['nook']]), 170):
                a.update(mode='hide', t=self.now)
        elif mode == 'hide':
            if self.n_pot and self.now-a['t'] > 1 and all(dist(q, self.n_pot) > 58 for q in people):
                a.update(mode='sneak', t=self.now)
        elif mode == 'sneak':
            if any(dist(q, a['pos']) < 40 for q in people):
                self.north_dash()
                for i in crew:
                    self.notice(i, '靠太近，又把它吓跑了。离铁锅远一点。')
            elif self.n_pot is None:
                self.north_dash()
            elif go([self.n_pot[0]+15, self.n_pot[1]], 42):
                a.update(mode='eat', t=self.now, face=2)
        elif mode == 'eat':
            n = int((self.now-a['t']-1.2)//.55)+1
            while len(self.n_loot)+self.n_got < min(NAILS, max(0, n)):
                self.north_burp()
            if n > NAILS+1:
                a.update(mode='full', t=self.now)
        for q in people:
            for nail in [n for n in self.n_loot if self.now-n[2] > .5 and dist(q, n[:2]) < 26]:
                self.n_loot.remove(nail)
                self.n_got += 1
                self.north_pop('nail', nail)
        if self.n_got >= NAILS and a['mode'] == 'full':
            self.flags[FOUND] = 6
            self.north_record('钉子都捡齐了。可可多拉吃饱了，摇摇摆摆地跟了上来。')
            for i in crew:
                self.notice(i, '钉子齐了！可可多拉摇摇摆摆地跟了上来，带它去见铁叔吧。')

    def north_burp(self):
        """Burp up one nail, which lands on reachable ground around the iron pot."""
        n = len(self.n_loot)+self.n_got
        for k in range(12):
            at = step(self.n_pot, n*2.4+k*.9, 34+(n*13+k*7) % 34)
            if clear(at, WIND, self.walls(0, WIND)):
                break
        else:
            at = list(self.n_pot)
        self.n_loot.append([*at, self.now])
        if not n:
            for i in self.north_crew(DEN_MID, 420):
                self.notice(i, '一个嗝，一颗钉子！走过去，把钉子一颗颗捡起来吧。')
        self.north_pop('burp', self.n_aron['pos'])

    def north_follow(self):
        """Whom Aron follows once all nails are collected."""
        if self.north_trail() != 6:
            return None
        crew = self.north_crew()
        return crew[0] if crew else None

    def north_wind(self):
        return wind_at(self.now, self.north_past('soup'))

    def north_shielded(self, pos, dx, dy, people):
        """Whether someone stands on the windward side and shields it."""
        for q in people:
            u, v = q[0]-pos[0], q[1]-pos[1]
            ahead = -(u*dx+v*dy)
            if 4 <= ahead <= SHIELD and abs(u*dy-v*dx) <= 24:
                return True
        return False

    def tick_north_tufts(self, dt):
        if NUAN in self.flags:
            return
        crew = self.north_crew(SLOPE_MID, 620)
        if not crew:
            return
        phase, dx, dy, _, since = self.north_wind()
        homed = self.north_homed()
        people = [self.players[i]['pos'] for i in crew]
        helped = len(crew) < 2
        walls = self.walls(crew[0], WIND)
        x0, y0, x1, y1 = nm.SLOPE

        def drift(t, length, ux, uy):
            for turn in (0, .5, -.5, 1, -1):
                c, n = cos(turn), sin(turn)
                ahead = [t['pos'][0]+(ux*c-uy*n)*length, t['pos'][1]+(ux*n+uy*c)*length]
                x, y = cell(ahead)
                if x0 <= x <= x1 and y0 <= y <= y1 and clear(ahead, WIND, walls):
                    t['pos'] = ahead
                    return

        for n, t in enumerate(self.n_tufts):
            if n in homed:
                continue
            mode, seat = t['mode'], t['seat']
            if seat is not None and seat not in crew:
                t.update(mode='roam', seat=None)
                mode = 'roam'
            if phase == 'warn' and mode == 'follow':
                t.update(mode='cling', held=False)
            elif phase == 'gust':
                if mode in ('cling', 'follow', 'blown'):
                    if mode != 'blown' and self.north_shielded(t['pos'], dx, dy, people):
                        t['held'] = True
                        continue
                    if mode != 'blown' and t.get('held') and since > .5:
                        # most of the gust was already blocked, so the exact position no longer
                        # matters
                        continue
                    t['mode'] = 'blown'
                    drift(t, BLOW*(.5 if helped else 1)*dt/(WIND_EASE-WIND_GUST), dx, dy)
            elif phase == 'calm' and mode in ('cling', 'blown'):
                # The lead partner runs after it, so it is not blown far and hops back; with two
                # players someone has to fetch it again.
                back = mode == 'cling' or helped
                if mode == 'cling' and t.get('held'):
                    self.north_pop('heart', t['pos'])
                t.update(mode='follow' if back else 'roam', seat=seat if back else None, held=False)
            elif mode == 'follow':
                lead = self.players[seat]['pos']
                gap = dist(lead, t['pos'])
                if gap > 26:
                    dest = step(t['pos'], toward(t['pos'], lead),
                                min(gap-24, (108 if gap > 70 else 84)*dt))
                    t['pos'] = dest if gap < 260 else list(lead)
                # On any side of the stall or of the old lady, also when only the trainer is that near yet.
                if gap < 60 and any(dist(q, at) < 64 for q in (t['pos'], lead) for at in (TEA, self.north_folk_of(NUAN)['pos'])):
                    self.flags[HOME] = ''.join(sorted(self.flags.get(HOME, '')+str(n)))
                    t.update(mode='home', seat=None, t=self.now)
                    self.want_save = True
                    self.north_pop('home', center(28, 31))
                    for i in crew:
                        self.notice(i, ('一只到家了，在暖婆婆头上转了一圈。', '两只到家了。还剩最后一只！',
                                        '三只都到家了！')[len(self.north_homed())-1])
        if len(self.north_homed()) == 3 and self.now-max(t['t'] for t in self.n_tufts) > 3.2:
            self.north_give(NUAN, center(26, 32), 420)

    def north_side(self, i):
        """Which end of the bridge this trainer is at: 0 south, 1 north, None neither."""
        pos = self.players[i]['pos']
        if self.players[i]['region'] != WIND:
            return None
        return (0 if dist(pos, SOUTH) < 130 and pos[1] > SOUTH[1]-14 else 1
                if dist(pos, NORTH) < 130 and pos[1] < NORTH[1]+14 else None)

    def north_hands(self):
        """Who works at each end: a list of seats, and who fills an empty end (Machamp in the
        south, the lead partner across in the north).
        """
        crew = self.north_crew()
        return [[i for i in crew if self.north_side(i) == n] for n in (0, 1)]

    def north_ready(self):
        """Whether somebody is at the bridge to build it. The other end, when nobody stands there, is held by the
        partner in front or by Machamp: nobody ever waits for a friend to walk round."""
        south, north = self.north_hands()
        return bool(south or north) and not self.north_shows()

    def north_press(self, i):
        at, side = self.north_step(), self.north_side(i)
        if at == 'rope':
            r = self.n_rope
            r['hand'] = True
            if side == 0 and r['mode'] == 'ready':
                self.north_throw(r['miss'] >= 2 or .28 <= self.north_mark() <= .72)
            elif side == 1 and r['mode'] in ('fly', 'catch') and r['good'] and self.now-r['t'] > .35:
                if dist(self.players[i]['pos'], self.north_landing()) <= CATCH:
                    self.north_caught()
                else:
                    self.notice(i, '走进雪地上的圈里，再接。')
        elif at == 'beam':
            self.n_beam['hand'] = True
            self.north_prompted(i)
            self.n_beam['tilt'] += .38 if side else -.38
            self.north_pop('push', NORTH if side else SOUTH)
        elif at == 'nail':
            self.north_prompted(i)
            self.n_nail['hands'] = {*self.n_nail.get('hands', ()), side}  # also when it is not their turn
            self.north_hammer(side)

    def north_turn(self):
        """The seat whose blow is next, or None when the partner or Machamp hammers there. Two at that end: the first."""
        return next(iter(self.north_hands()[self.n_nail['done'] % 2]), None)

    def north_prompted(self, i):
        """They have found the button: the hint is not said again for a while."""
        self.n_hint[i] = self.now
        if self.notices[i] and self.notices[i][1] in (BEAM_HINT, NAIL_HINT):
            self.unsay(i)

    def north_prompt(self, seats, text):
        """Nothing goes on until one of these lends a hand: they are told so, and again after a while."""
        for i in seats:
            if self.now-self.n_hint[i] > HINT_EVERY and not self.panel[i]:
                self.n_hint[i] = self.now
                self.notice(i, text)

    def north_throw(self, good):
        _, dx, _, force, _ = self.north_wind()
        # The third one always comes down at their feet.
        aside = 0 if self.n_rope['miss'] >= 2 else round(max(-1, min(1, dx*2))*force*ASIDE)
        weak = self.north_mark() < .5
        self.n_rope.update(good=good, mode='fly', t=self.now, aside=aside, thrown=self.now, weak=weak)

    def north_rope_shared(self):
        """From the throw to the knot both look at the bridge in one picture; never for longer than one throw
        takes, and not when a friend has left or put the controller down."""
        r = self.n_rope
        return (self.north_step() == 'rope' and r['mode'] in ('fly', 'catch', 'tie') and len(self.north_crew()) == 2
                and self.now-r.get('thrown', -99) < FLIGHT+LIES+TIED+.5)

    def north_landing(self):
        return [NORTH[0]+self.n_rope['aside'], NORTH[1]]

    def north_mark(self):
        """Strength of the throw: swings between 0 and 1, best in the middle."""
        t = (self.now-self.n_rope['t'])/1.5 % 2
        return t if t < 1 else 2-t

    def north_caught(self):
        """Caught: the rope winds itself round the post, and only then Skarmory comes."""
        self.n_rope.update(mode='tie', t=self.now)
        self.north_pop('catch', self.north_landing())

    def north_tied(self):
        self.n_rope.update(mode='done', t=self.now)
        self.north_go('bird')
        self.n_cry = ('bird', self.now)
        self.north_record(LOGS['rope'])
        self.north_missed('rope')

    def north_hammer(self, side):
        n = self.n_nail
        if self.now-n['t'] < .25:
            return
        if side == n['done'] % 2:
            n.update(done=n['done']+1, t=self.now)
            self.north_pop('clang', NORTH if side else SOUTH)
        elif self.now-n['bonk'] > .8:
            # Took the other one's turn: the hammer hits Machamp's finger. It shakes its hand and
            # nothing else happens.
            n['bonk'] = self.now
            self.north_pop('bonk', NORTH if side else SOUTH)

    def tick_north_build(self, dt):
        at = self.north_step()
        if at == 'rope' and self.n_rope['mode'] == 'tie':
            if self.now-self.n_rope['t'] > TIED:
                self.north_tied()  # whoever walks away now has caught it all the same
            return
        if at not in ('rope', 'beam', 'nail') or not self.north_ready():
            if at == 'rope' and self.n_rope['mode'] != 'ready':
                self.n_rope.update(mode='ready', t=self.now)
            return
        south, north = self.north_hands()
        if at == 'rope':
            r, t = self.n_rope, self.now-self.n_rope['t']
            if r['mode'] == 'ready' and not south and t > 1.8:
                self.north_throw(True)  # nobody is in the south, so Machamp throws
            elif r['mode'] == 'fly' and t > FLIGHT:
                r.update(mode='catch' if r['good'] else 'back', t=self.now)
                if not r['good']:
                    r['miss'] += 1
                    self.north_pop('plop', center(32, 11))
                    for i in south:
                        self.notice(i, '力气小了一点，绳子没够到对岸。等指针走到绿色那段再抛。' if r['weak'] else
                                    '力气大了一点，绳子飞过了头。等指针走到绿色那段再抛。')
            elif (r['mode'] == 'catch'
                  # Never without a hand of theirs: with one page back before the other it tied itself.
                  and (not north and t > .3 or north and r['miss'] >= 2 and r.get('hand') and t > 1)):
                self.north_caught()
            elif r['mode'] == 'catch' and t > LIES:
                r.update(mode='back', t=self.now, miss=r['miss']+1)
                self.north_pop('plop', center(32, 11))
                for i in north if r['miss'] < 3 or r['miss'] % 4 == 0 else ():  # Machamp goes on throwing
                    self.notice(i, '绳子滑回去了。看它往哪边飘，站进雪地上的圈里再接。')
                for i in south:
                    self.notice(i, '抛得正好，对岸没接住。再抛一次吧。')
            elif r['mode'] == 'back' and t > 1:
                r.update(mode='ready', t=self.now)
        elif at == 'beam':
            b = self.n_beam
            age = self.now-b['t']
            b['tilt'] += (.5*sin(age*1.3)+.35*sin(age*2.9+1))*dt*1.5
            if (self.now-b['help'] > .7
                and (not north and b['tilt'] < -.3 or not south and b['tilt'] > .3)):
                b['help'] = self.now
                b['tilt'] += -.3 if b['tilt'] > 0 else .3
                self.north_pop('push', NORTH if not north else SOUTH)
            b['tilt'] = max(-1, min(1, b['tilt']))
            # a tilted beam still moves, only slowly, so it never gets stuck
            b['grow'] += dt/(6.5 if abs(b['tilt']) < .5 else 26)
            if not b.get('hand') and b['grow'] > UNTOUCHED:
                # The last bit takes a hand of theirs: it leans to their side until somebody pushes.
                b['grow'] = UNTOUCHED
                if not (south and north):
                    b['tilt'] = max(b['tilt'], .55) if south else min(b['tilt'], -.55)
                self.north_prompt([*south, *north], BEAM_HINT)
            if b['grow'] >= 1:
                self.n_nail = dict(done=0, t=self.now, bonk=0)
                self.north_go('nail')
                self.north_pop('flex', center(30, 15))
                for i in self.north_crew(SOUTH, NEARBY):
                    self.notice(i, '横梁架稳了！最后一步：你一锤，我一锤，轮着敲。')
        else:
            n = self.n_nail
            turn = n['done'] % 2
            # The partner hammers at an empty end. At a staffed one it is their turn; Machamp only helps when the friend
            # at the other end has tried as well and would have to wait for them.
            staffed = (south, north)[turn]
            for i in (0, 1):  # two texts "your turn" at once said the opposite of the button
                if i not in staffed and self.notices[i] and self.notices[i][1] == NAIL_HINT:
                    self.unsay(i)
            if self.now-n['t'] > (.6 if not staffed else 6) and (not staffed or 1-turn in n.get('hands', ())):
                self.north_hammer(turn)
            elif staffed and self.now-n['t'] > 4:
                self.north_prompt(staffed, NAIL_HINT)
            if n['done'] >= STUDS:
                self.n_walk = 0
                self.north_go('walk')
                self.north_record(LOGS['nail'])
