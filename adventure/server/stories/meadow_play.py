"""Playing with Snorlax (stories/meadow.py): pushing it in vain while it lies in the lane, and jumping
on its belly once it sleeps somewhere else. Also the short walks to one's place in a scene.
"""
from math import dist

from field.movement import direction

from stories.meadow_data import (ALONE_RESULTS, AWAKE, BODY, BOTH_RESULTS, CHEERS, ENTRANCE, HOP,
                                 JOURNAL, MEADOW, MUMBLES, NAPS, PAT, PAT_AT, PAT_LEAVE, PAWS, PAW_AT, PAW_CHEEK, PAW_LANE,
                                 PAW_REACH, LANE_AT, ROAD, HELLO, SHOVE, SIDE, SLIDE, WAITS_AT)
from world.regions import TILE, cell, center, clear, route

STEP = 118  # pixels a second on the way to one's place
FAR = 11*TILE  # nobody is led further than this


def rest_cell(x, y, z=MEADOW, walls=()):
    """The nearest cell where one can stand, below the picture if possible."""
    near = sorted(((x+a, y+b) for a in range(-6, 7) for b in range(-6, 7)),
                  key=lambda q: abs(q[0]-x)+abs(q[1]-y)*(1 if q[1] >= y else 2))
    return next((q for q in near if clear(center(*q), z, walls)), (x, y))


class MeadowPlay:
    """Mixed into Field."""

    # ---- To one's place in a scene ----
    def scene_walk(self, i, goal, face, push=False, far=FAR):
        """Lead a trainer to an exact place on foot, never by a jump. False when the way is long."""
        p = self.players[i]
        x, y = cell(goal)
        path = route(p['pos'], center(x, y), MEADOW, travel=True, blocked=self.walls(i, MEADOW))
        way = [p['pos'], *reversed(path)]
        if not path or sum(dist(a, b) for a, b in zip(way, way[1:])) > far:
            return False
        path[0] = list(goal)  # route() lists the destination first
        self.stop(i)
        self.mead_go[i] = dict(path=path, face=face, push=push)
        return True

    def tick_scene_walk(self, dt):
        for i, go in enumerate(self.mead_go):
            if not go:
                continue
            p = self.players[i]
            if p['region'] != MEADOW or self.fights[i] or self.offline[i] or p.get('ride'):
                self.mead_go[i] = None
                continue
            left = STEP*dt
            while go['path'] and left > 0:
                (x, y), (u, v) = p['pos'], go['path'][-1]
                far = dist((x, y), (u, v))
                if far <= left:
                    p['pos'] = list(go['path'].pop())
                else:
                    p.update(pos=[x+(u-x)*left/far, y+(v-y)*left/far], face=direction(u-x, v-y))
                left -= far
            p['moving'] = bool(go['path'])
            if not go['path']:
                self.mead_go[i] = None
                p['face'] = go['face']
                self.changes[i] += 1
                if go['push'] and self.road_asleep():
                    p['moving'] = True  # the feet go on while pushing
                    self.mead_shove[i] = self.now

    # ---- Room for the big sleeper ----
    def nest_empty(self):
        """Whether nobody sleeps in the bed in the field: then one lies in the middle of the hollow."""
        return not ('road' in self.flags and self.road_way() == 'flute' and self.road_lies())

    def way_around(self, pos, path, shuns=frozenset()):
        """This way (destination first) or, when it leads through Snorlax, the cart or the cells in shuns,
        another."""
        walls = set(self.road_walls(MEADOW)) | shuns
        points = [pos, *reversed(path)]
        for a, b in zip(points, points[1:]):
            n = max(1, int(dist(a, b)/8))
            if walls and any(cell([a[0]+(b[0]-a[0])*k/n, a[1]+(b[1]-a[1])*k/n]) in walls for k in range(1, n+1)):
                return (route(pos, path[0], MEADOW, travel=True, blocked=walls)
                        or shuns and self.way_around(pos, path) or path)
        return path

    def mead_make_room(self):
        """Nobody lies under Snorlax or the cart: whoever stands there steps aside."""
        for i, p in enumerate(self.players):
            closed = self.road_walls(p['region'])
            inside = [c for c in self.stands_on(i) if c in closed]
            if not inside:
                continue
            x, y = inside[0]
            if (x, y) in BODY and p['region'] == MEADOW and not self.road_ready():
                self.set_place(i, center(ENTRANCE-1, ROAD[1]))
            else:
                self.set_place(i, center(*rest_cell(x, y+1, p['region'], closed)))
        walls = self.road_walls(MEADOW)
        girl = self.life.residents[WAITS_AT]
        for who in (*self.local[MEADOW].values(), *self.mead_folk.values(),
                    *([dict(girl=girl, pos=girl.pos)] if girl.z == MEADOW else [])):
            x, y = cell(who['pos'])
            if (x, y) in walls:
                who['pos'] = center(*rest_cell(x, y+1, MEADOW, walls))
                if cell(who.get('home', who['pos'])) in walls:
                    who['home'] = list(who['pos'])  # a wild one would try to go back for ever
                if 'girl' in who:
                    girl.pos = who['pos']
        # Ways that were planned before lead through it now.
        self.mead_way_seen = None
        for who in self.mead_folk.values():
            if who['path']:
                who['path'] = self.way_around(who['pos'], who['path'])

    # ---- Pushing ----
    def road_asleep(self):
        """It still lies in the lane, and nobody is waking or fighting it."""
        return (self.tide_story['active'] and 'road' not in self.flags and self.road_move is None
                and 'road' not in self.busy_sites)

    def pushing(self, i):
        """Whether this trainer pushes or is on the way to it."""
        return bool(self.mead_shove[i] or self.mead_go[i] and self.mead_go[i]['push'])

    def beside_lane(self, i):
        p = self.players[i]
        return (p['region'] == MEADOW and not self.offline[i] and not self.fights[i]
                and dist(p['pos'], center(*SIDE)) < 6*TILE)

    def mead_react_now(self):
        return bool(any(self.mead_shove) or self.mead_pat
                    or self.mead_react and self.now-self.mead_react['at'] < 2.6)

    def road_push(self, i):
        if not self.road_asleep() or self.mead_pat or self.mead_react and self.now-self.mead_react['at'] < 1.2:
            return
        for seat in [0, 1] if self.solo else [i]:
            if self.held(seat) or self.players[seat]['region'] != MEADOW:
                continue
            x, y = center(ENTRANCE, SIDE[1]+seat)
            self.scene_walk(seat, [x-9, y+(12 if seat else -8)], 6, push=True)
            self.changes[seat] += 1
        if any(self.mead_shove) or any(self.mead_go):
            # Who did it remembers it when the flute works (result_rows).
            who = {'AB'[seat] for seat in range(2) if self.pushing(seat)}
            self.flags['mead_tried'] = ''.join(sorted(who | set(self.flags.get('mead_tried', '')) & set('AB')))

    def stop_pushing(self):
        """It woke up, or a battle with it began."""
        self.mead_pat = None
        for i in range(2):
            if self.pushing(i):
                self.mead_shove[i] = self.mead_go[i] = None
                self.players[i]['moving'] = False
                self.changes[i] += 1

    # ---- A pat on the head ----
    def pat_next(self):
        """The next in the row steps under the paw."""
        while self.mead_pat:
            i = self.mead_pat['seats'][0]
            p = self.players[i]
            if (p['region'] == MEADOW and not self.offline[i] and not self.fights[i] and not p.get('ride')
                    and self.scene_walk(i, PAT_AT, 0)):
                self.mead_pat['at'] = None
                return
            self.pat_done()

    def pat_done(self):
        self.changes[self.mead_pat['seats'].pop(0)] += 1
        if not self.mead_pat['seats']:
            self.mead_pat = None

    def tick_pat(self):
        pat = self.mead_pat
        if not pat:
            return
        i = pat['seats'][0]
        if not self.road_asleep():
            for seat in pat['seats']:
                self.mead_go[seat] = None
                self.players[seat]['moving'] = False
                self.changes[seat] += 1
            self.mead_pat = None
        elif self.players[i]['region'] != MEADOW or self.offline[i] or self.fights[i]:
            self.pat_done()
            self.pat_next()
        elif pat['at'] is None:
            if self.mead_go[i]:
                return
            if dist(self.players[i]['pos'], PAT_AT) > 2:  # did not get there
                self.pat_done()
                return self.pat_next()
            pat['at'] = self.mead_react['at'] = self.now
            self.mead_effect('pat', i)
            if not pat['said'] and self.life.residents[WAITS_AT].z == MEADOW:
                self.mead_say('xiaosui', CHEERS['pat'])
            pat['said'] = True
        elif self.now-pat['at'] >= PAT:
            self.pat_done()
            if self.mead_pat:
                self.scene_walk(i, center(*PAT_LEAVE), 6)
                self.pat_next()

    def tick_push(self):
        self.tick_pat()
        if any(self.mead_shove) and not self.road_asleep():
            self.stop_pushing()
        for i, at in enumerate(self.mead_shove):
            if at is not None and (self.fights[i] or self.players[i]['region'] != MEADOW or self.offline[i]):
                self.mead_shove[i] = None
        busy = [i for i, at in enumerate(self.mead_shove) if at is not None]
        # Both count as together when the second starts before the first gives up.
        # Alone it takes longer while the friend stands close enough to join in.
        alone = len(busy) == 1 and not self.solo and self.beside_lane(1-busy[0])
        coming = len(busy) == 1 and self.pushing(1-busy[0]) and self.now-self.mead_shove[busy[0]] < 5
        if busy and not coming and self.now-max(self.mead_shove[i] for i in busy) >= SHOVE+alone*1.4:
            both = len(busy) == 2
            n = self.mead_pushes[both]
            self.mead_pushes[both] += 1
            kinds = BOTH_RESULTS if both else ALONE_RESULTS
            kind = kinds[n % len(kinds)]
            self.mead_react = dict(kind=kind, at=self.now, seats=busy)
            if kind != 'pat':
                self.mead_effect(kind, busy[0])
            if both and 'mead_pushed' not in self.flags:
                self.flags['mead_pushed'] = '1'
                self.want_save = True
                for i in self.tide_seats():
                    self.record(i, JOURNAL['push'])
            if kind != 'pat' and self.life.residents[WAITS_AT].z == MEADOW:
                self.mead_say('xiaosui', CHEERS[kind])
            for i in busy:
                self.mead_shove[i] = None
                self.players[i]['moving'] = False
                if kind in ('boing', 'roll'):
                    a = list(self.players[i]['pos'])
                    self.mead_slide[i] = (self.now+(.5 if kind == 'roll' else 0), a, center(50, SIDE[1]+i))
                self.changes[i] += 1
            if kind == 'pat':  # the nearer one first
                self.mead_pat = dict(seats=busy[::-1], at=None, said=False)
                self.pat_next()
        for i, slide in enumerate(self.mead_slide):
            if slide:
                at, a, b = slide
                k = max(0, min(1, (self.now-at)/SLIDE))
                self.players[i]['pos'] = [u+(v-u)*(1-(1-k)**2) for u, v in zip(a, b)]
                if k >= 1:
                    self.mead_slide[i] = None
                    self.changes[i] += 1

    # ---- On its belly, once it sleeps elsewhere ----
    def road_awake(self):
        """Whether it sits up at this hour. It sleeps through a hello to its end first."""
        first, last = AWAKE.get(self.road_way(), (0, 0))
        return first <= self.life.hour(self.now) < last and not self.mead_paw

    def road_napping(self):
        return (self.road_ready() and self.tide_story['active'] and not self.mead_walk
                and not self.road_awake() and not self.shared_story_claimed('road')
                and 'road' not in self.busy_sites)

    def road_jump(self, i):
        if not self.road_napping():
            return
        x, y = NAPS[self.road_way()]
        for seat in [0, 1] if self.solo else [i]:
            p = self.players[seat]
            if self.mead_hop[seat] or self.held(seat) or p['region'] != MEADOW or p.get('ride'):
                continue
            self.stop(seat)
            top = [center(x, y)[0]+(-10 if seat else 14), center(x, y)[1]+1]
            back = center(*rest_cell(x+(-1 if seat else 1), y+1, MEADOW, self.road_walls(MEADOW)))
            self.mead_hop[seat] = (self.now+(.4 if self.solo and seat else 0), list(p['pos']), top, back)
            p['face'] = 0
            self.changes[seat] += 1
        self.mead_effect('hop', i)
        n = self.mead_again = self.mead_again+1
        if n % 2 == 0:
            self.mead_say('snorlax', MUMBLES[n//2 % len(MUMBLES)])

    def road_paw(self, i):
        """Say hello from right beside it. Something of it moves, and it mumbles in its sleep."""
        if self.mead_paw is None and self.scene_walk(i, self.paw_place(), self.paw_face()):
            self.mead_paw = dict(seat=i, at=None)

    def paw_place(self):
        """The exact place beside its hand."""
        if self.road_napping():
            x, y = center(*NAPS[self.road_way()])
            return [x+PAW_AT[0], y+7+PAW_AT[1]]
        return [LANE_AT[0]+PAW_LANE[0], LANE_AT[1]+PAW_LANE[1]]

    def paw_face(self):
        return (PAW_AT if self.road_napping() else PAW_LANE)[2]

    def at_paw(self, i):
        """Whether its hand is right in front of this trainer: that comes before all else one could do."""
        return (self.mead_paw is not None and self.mead_paw['seat'] == i
                or self.near_paw(self.players[i]['pos']))

    def near_paw(self, pos):
        """Beside its hand, and all along its cheek where it does not lie in a road."""
        x, y = self.paw_place()
        left = min(max(pos[0], x-PAW_CHEEK), x) if self.road_napping() else x
        return dist(pos, (left, y)) < PAW_REACH

    def tick_paw(self):
        paw = self.mead_paw
        if not paw:
            return
        i = paw['seat']
        if paw['at'] is None:
            if self.mead_go[i]:
                return
            if dist(self.players[i]['pos'], self.paw_place()) > 3 or self.road_move:
                self.mead_paw = None  # held up on the way
                return
            paw['at'], self.mead_hellos = self.now, self.mead_hellos+1
            self.players[i]['face'] = self.paw_face()
            self.mead_effect('paw', i, self.mead_hellos)
            self.mead_say('snorlax', PAWS[self.mead_hellos % len(PAWS)], .5)
        elif self.now > paw['at']+HELLO or dist(self.players[i]['pos'], self.paw_place()) > 6:
            self.mead_paw = None

    def tick_hops(self):
        for i, hop in enumerate(self.mead_hop):
            if not hop:
                continue
            at, a, top, back = hop
            t = self.now-at
            if self.players[i]['region'] != MEADOW or self.fights[i]:
                self.mead_hop[i] = None
                continue
            k = max(0, min(1, t/.5))
            pos = [u+(v-u)*k for u, v in zip(a, top)]
            if t > HOP-.5:
                k = min(1, (t-HOP+.5)/.5)
                pos = [u+(v-u)*k for u, v in zip(top, back)]
            self.players[i].update(pos=pos, moving=False)
            if t >= HOP:
                self.mead_hop[i] = None
                self.changes[i] += 1
