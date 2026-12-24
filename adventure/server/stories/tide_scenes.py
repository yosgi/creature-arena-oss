"""What happens on the map in the scenes of Tide town: people walk up, hand things over, sit down.

A scene runs on the server clock, so both trainers and both cameras see the same moment; web/tide.js
draws it. Every result (bread given, photo taken, letters written) is stored before its scene starts,
so closing the game half way loses nothing but the picture. Nothing here is saved.
"""
from math import atan2, dist, pi

from world.places import SPOTS
from world.regions import OUTDOORS, ROOMS, TOWN, Z, center, clear, route

QIAO = 4
LIGHTHOUSE = Z('room.lighthouse')
# Length in seconds. During these the trainers in them stand still.
SCENES = {
    'sea': 4.8,  # the bread lies there, Ampharos does not turn; the camera follows its eyes
    'feed': 3.8,  # it smells the bread and lowers its head; it goes on eating while they talk
    'sit': 5.6,  # they sit down beside it
    'shoot': 4.6,  # close together, three, two, one
    'write': 8.0,  # both write, one peeks, both hold up the page
}
# Small gestures that hold nobody.
MOMENTS = {'coins': 2.2, 'eat': 16, 'tin': 3.2}
# Where the trainers go, in cells from Ampharos: the first free pair counts.
BESIDE = (((-1, 0), (1, 0)), ((-2, 0), (2, 0)), ((-1, 1), (1, 1)), ((-1, -1), (1, -1)))
FRONT = ((0, 3), (0, 2), (1, 2), (-1, 2), (2, 1), (-2, 1), (3, 0), (-3, 0), (2, -1), (-2, -1))
# Uncle Qiao with something in his arms, beside them and not in front.
ASIDE = ((2, -1), (-2, -1), (2, 1), (-2, 1), (3, 0), (-3, 0), (0, 2))
WALK = 1.1  # seconds for the few steps to the place
RUN = 105  # pixels per second: Uncle Qiao in a hurry


class TideScenes:
    """Mixed into TideStory."""

    def init_tide_scenes(self):
        self.tide_scene = None  # dict(kind, at, seats, start, marks)
        self.tide_moment = None  # dict(kind, at, seats)
        self.tide_errand = None  # what Uncle Qiao is running for: dict(steps, act, wait)

    def dragon_cell(self):
        s = SPOTS['lamplight']
        return s['x'], s['y']

    def tide_free(self, offsets, taken=()):
        """The first of these cells beside Ampharos on which one can stand."""
        x, y = self.dragon_cell()
        return next(((x+dx, y+dy) for dx, dy in offsets
                     if (x+dx, y+dy) not in taken and clear(center(x+dx, y+dy), TOWN)), (x, y))

    def tide_marks(self):
        x, y = self.dragon_cell()
        for pair in BESIDE:
            cells = [(x+dx, y+dy) for dx, dy in pair]
            if all(clear(center(*c), TOWN) for c in cells):
                return cells
        return [self.tide_free(((-1, 0), (-1, 1), (-1, -1), (0, 1))), self.tide_free(((1, 0), (1, 1), (1, -1), (0, 1)))]

    # ---- Scenes ----
    def tide_near_seats(self, i, reach=200):
        """i and, when free and close by, the friend; alone, the companion always belongs to it."""
        j = 1-i
        if self.solo:
            return [0, 1] if self.players[1]['region'] == TOWN else [0]
        waiting = self.panel[j] and self.panel[i] is None and self.panel[j][0] in (
            'lamplight', 'dragon_photo', 'tide_letter')
        return sorted([i, j]) if self.near_dragon(j, reach) and (waiting or not self.busy(j)) else [i]

    def tide_play(self, kind, seats):
        for seat in seats:
            self.stop(seat)
            self.changes[seat] += 1
        self.tide_scene = dict(kind=kind, at=self.now, seats=list(seats),
                               start=[list(p['pos']) for p in self.players], marks={})
        if kind != 'sea':
            cells = self.tide_marks()
            order = sorted(seats, key=lambda n: self.players[n]['pos'][0])
            if len(order) == 1 and self.players[order[0]]['pos'][0] > center(*self.dragon_cell())[0]:
                cells = cells[::-1]
            self.tide_scene['marks'] = {n: list(center(*c)) for n, c in zip(order, cells)}
        self.refresh = 0

    def tide_scene_step(self):
        s = self.tide_scene
        if not s:
            return
        age = self.now-s['at']
        for n, mark in s['marks'].items():
            p, a = self.players[n], s['start'][n]
            if p['region'] != TOWN:
                continue
            k = min(1, age/WALK)
            p['pos'] = [a[0]+(mark[0]-a[0])*k, a[1]+(mark[1]-a[1])*k]
            p['moving'] = k < 1 and dist(a, mark) > 2
            if not p['moving']:
                p['face'] = self.tide_camera_side() if s['kind'] == 'shoot' else 0  # else out to sea
            elif abs(mark[0]-a[0]) > abs(mark[1]-a[1]):
                p['face'] = 6 if mark[0] > a[0] else 2
            else:
                p['face'] = 0 if mark[1] > a[1] else 4
        if age >= SCENES[s['kind']]:
            self.tide_scene = None
            if s['kind'] == 'feed':
                self.tide_gesture('eat', s['seats'], s['at'])
            for n in s['seats']:
                self.players[n]['moving'] = False
            self.tide_after(s['kind'], [n for n in s['seats'] if not (self.solo and n)])

    def tide_camera_side(self):
        """Where to look while Uncle Qiao takes the picture: straight ahead or a little aside."""
        dx = self.tide_free(FRONT)[0]-self.dragon_cell()[0]
        return 7 if dx > 1 else 1 if dx < -1 else 0

    def tide_after(self, kind, seats):
        """The words belonging to the scene that has just ended."""
        follow = dict(feed='tide_outcome', sit='tide_outcome', shoot='dragon_print',
                      write='tide_letter_same').get(kind)
        for seat in seats:
            if follow and self.players[seat]['region'] == TOWN and not self.panel[seat]:
                self.tide_open(seat, follow)

    def tide_gesture(self, kind, seats, at=None):
        self.tide_moment = dict(kind=kind, at=self.now if at is None else at, seats=list(seats))
        self.refresh = 0

    def tide_held(self, i):
        return bool(self.tide_scene and i in self.tide_scene['seats'])

    # ---- Uncle Qiao runs ----
    def qiao_door(self):
        x, y = ROOMS[QIAO][1:3]
        return x, y+1

    def qiao_send(self, *steps, act=''):
        """Give him an errand: cells to run to, or a number of seconds inside the lighthouse."""
        person = self.life.residents[QIAO]
        if person.z != TOWN:  # in the evening he comes out of the lighthouse
            person.z, person.pos = TOWN, center(*self.qiao_door())
        person.waypoints = []
        self.tide_errand = dict(steps=list(steps), act=act, path=None, until=None, free=None)

    def qiao_for_coat(self):
        self.qiao_send(self.tide_free(ASIDE, self.tide_marks()), act='coat')

    def qiao_for_camera(self):
        """He is back with the camera long before anyone has finished reading."""
        self.qiao_send(self.qiao_door(), 1.2, 'camera', self.tide_free(FRONT))

    def qiao_with_paper(self):
        self.qiao_send(self.tide_free(ASIDE, self.tide_marks()), act='paper')

    def qiao_wanted(self):
        """Whether the errand still has something to wait for."""
        keys = ('tide_outcome', 'dragon_photo', 'dragon_print', 'tide_letter', 'tide_letter_same')
        return bool(self.tide_scene or self.tide_moment or any(p and p[0] in keys for p in self.panel))

    def qiao_step(self, person, dt):
        e = self.tide_errand
        person.moving = False
        if not e['steps']:
            if self.qiao_wanted():
                e['free'] = None
            elif e['free'] is None:
                e['free'] = self.now+2.5
            elif self.now >= e['free']:
                self.tide_errand = None
                person.waypoints, person.next = [], self.now
            person.direction = 0 if e['act'] == 'tin' else self.qiao_face(person)
            return
        step = e['steps'][0]
        if isinstance(step, str):
            e['act'] = step
            e['steps'].pop(0)
        elif isinstance(step, (int, float)):
            if e['until'] is None:
                e['until'] = self.now+step
                person.z, person.pos = LIGHTHOUSE, center(5, 7)
            elif self.now >= e['until']:
                e['until'] = None
                person.z, person.pos = TOWN, center(*self.qiao_door())
                e['steps'].pop(0)
        else:
            goal = center(*step)
            if e['path'] is None:
                e['path'] = route(person.pos, goal, TOWN, travel=True) or [goal]
            left = RUN*dt
            while e['path'] and left > 0:
                q = e['path'][-1]
                gap = dist(person.pos, q)
                if gap > .5:
                    person.moving = True
                    person.direction = _heading(q[0]-person.pos[0], q[1]-person.pos[1])
                if gap <= left:
                    person.pos, left = list(q), left-gap
                    e['path'].pop()
                else:
                    person.pos = [a+(b-a)*left/gap for a, b in zip(person.pos, q)]
                    left = 0
            if not e['path']:
                e['path'] = None
                e['steps'].pop(0)

    def qiao_face(self, person):
        """Towards Ampharos."""
        x, y = center(*self.dragon_cell())
        return _heading(x-person.pos[0], y-person.pos[1])

    def tide_tick(self, dt):
        """True while something moves here, so that the browsers get every step."""
        if self.tide_moment and self.now-self.tide_moment['at'] >= MOMENTS[self.tide_moment['kind']]:
            self.tide_moment = None
        self.tide_scene_step()
        return bool(self.tide_scene or self.tide_moment or self.tide_errand and self.tide_errand['steps'])

    def tide_stage_view(self, z):
        """Scenes and gestures for the browser, in the clock of the server."""
        out = {}
        for name, row, spans in (('scene', self.tide_scene, SCENES), ('moment', self.tide_moment, MOMENTS)):
            if row and z == TOWN:
                out[name] = dict(kind=row['kind'], at=round(row['at'], 2), seats=row['seats'],
                                 span=spans[row['kind']])
                out['now'] = round(self.now, 2)
        return out


def _heading(dx, dy):
    return round(atan2(-dx, dy)*4/pi) % 8


assert LIGHTHOUSE >= OUTDOORS
