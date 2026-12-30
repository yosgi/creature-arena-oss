"""What happens on the map in the scenes of Tide town: people walk up, hand things over, sit down.

A scene runs on the server clock, so both trainers and both cameras see the same moment; web/tide.js
draws it. Every result (bread given, photo taken, letters written) is stored before its scene starts,
so closing the game half way loses nothing but the picture. Nothing here is saved.

Who takes part is decided by tide_cast(): only somebody who is free, on foot and a short walk away.
They walk there on the paths everybody uses, and the scene begins when they have arrived.
"""
from math import atan2, dist, inf, pi

from field.dialogue import WORD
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
RISE = 1.0  # called away while eating it gulps the rest down and sits up (rise() in web/tide.js)
# Where the trainers go, in cells from Ampharos: the first free pair counts.
BESIDE = (((-1, 0), (1, 0)), ((-2, 0), (2, 0)), ((-1, 1), (1, 1)), ((-1, -1), (1, -1)))
# While it eats and looks at them it stands sideways, its tail to the left: pixels further out for the one
# on the left and the one on the right. For a picture they stay close together.
OUT, NARROW = {-1: -15, 1: 6}, ('shoot',)
FRONT = ((0, 3), (0, 2), (1, 2), (-1, 2), (2, 1), (-2, 1), (3, 0), (-3, 0), (2, -1), (-2, -1))
# Uncle Qiao with something in his arms, beside them and not in front.
ASIDE = ((2, -1), (-2, -1), (2, 1), (-2, 1), (3, 0), (-3, 0), (0, 2))
IN_FRONT = 16, 66  # pixels beside and before Ampharos that hide it from Uncle Qiao's camera
WALK = 1.1  # the scenes in web/tide.js leave this long for the last steps
PACE = 125  # pixels per second on the way to the place
FAR = 360  # a longer way than this (pixels) is not walked for a scene
HURRY = 3.5  # the companion may have fallen behind, and runs to be there in this time
QIAO_LATE = 9  # seconds a picture or a letter waits for Uncle Qiao to come running
# Pages that may be open when a scene begins: they lead into it, or come back after it.
PAGES = (WORD, 'tide_quest', 'lamplight', 'dragon_photo', 'dragon_print', 'tide_letter')
RUN = 105  # pixels per second: Uncle Qiao in a hurry


class TideScenes:
    """Mixed into TideStory."""

    def init_tide_scenes(self):
        self.tide_scene = None  # dict(kind, at, seats, start, marks), and after: what it leads to instead, lasts: how long then
        self.tide_moment = None  # dict(kind, at, seats), and until when eating was cut short
        self.tide_errand = None  # what Uncle Qiao is running for: dict(steps, act, wait)
        self.tide_away = True  # a trainer was gone, or the save was just opened: tide_resume()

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
        both = sorted([i, j])
        if self.solo:
            return both if self.tide_free_hands(j) and self.tide_ways(both) else [i]
        return both if self.near_dragon(j, reach) and self.tide_free_hands(j) and self.tide_ways(both) else [i]

    def tide_free_hands(self, n, own=False):
        """Whether trainer n can take part now; own: it is they who ask, so their panel is this one."""
        p = self.players[n]
        if self.solo and n:
            return not p.get('ride')  # the companion does what the player does
        if p['region'] != TOWN or p.get('ride') or self.offline[n]:
            return False
        if self.fights[n] or self.results[n] or p.get('battling') or self.life.lines[n] or self.lurk[n]:
            return False
        if n in self.dragon_pats:
            return False
        # A short news box counts as free: it comes back after the scene.
        waiting = self.panel[n] and self.panel[n][0] in PAGES
        return bool(own or waiting or not self.busy(n))

    def tide_ways(self, seats, kind=''):
        """{seat: [points to walk through]} to the places beside Ampharos, or None when it is too far."""
        cells = self.tide_marks()
        order = sorted(seats, key=lambda n: self.players[n]['pos'][0])
        if len(order) == 1 and self.players[order[0]]['pos'][0] > center(*self.dragon_cell())[0]:
            cells = cells[::-1]
        x, y = self.dragon_cell()
        spots = {}
        for n, spot in zip(order, cells):
            u, v = center(*spot)
            out = [u+(OUT.get(spot[0]-x, 0) if spot[1] == y and kind not in NARROW else 0), v]
            spots[n] = out if clear(out, TOWN, self.walls(n, TOWN)) else [u, v]
        return self.tide_paths(spots)

    def tide_paths(self, goals):
        out = {}
        for n, spot in goals.items():
            p, mate = self.players[n], self.solo and n == 1
            out[n] = walk_way(p['pos'], spot, self.walls(n, TOWN)) if p['region'] == TOWN else None
            if mate and (not out[n] or length(out[n]) > FAR*3):
                # The companion got lost on the way and comes from where the player stands.
                out[n] = walk_way(self.players[0]['pos'], spot, self.walls(n, TOWN))
            if not out[n] or not mate and length(out[n]) > FAR:
                return None
        return out

    def tide_cast(self, i):
        """Whether both can walk to Ampharos now, asked by trainer i."""
        return bool(not self.tide_scene and self.tide_free_hands(i, own=True) and self.tide_free_hands(1-i)
                    and self.tide_ways((0, 1)))

    def tide_play(self, kind, seats):
        if self.tide_scene:
            self.tide_end()  # the friend's own scene: what belongs to it still comes
        self.tide_stop_eating()
        for seat in seats:
            self.stop(seat)
            self.play_stand(seat)
            self.changes[seat] += 1
        ways = self.tide_ways(seats, kind) or {} if kind != 'sea' else {}
        if self.solo and 1 in ways:
            self.players[1]['region'] = TOWN  # never left behind on another map
        pace = {n: max(PACE, length(way)/HURRY) for n, way in ways.items()}
        arrive = max((length(way)/pace[n] for n, way in ways.items()), default=0)
        self.tide_scene = dict(kind=kind, go=self.now, at=self.now+max(0, arrive-WALK), seats=list(seats),
                               ways=ways, pace=pace)
        self.refresh = 0

    def tide_scene_step(self):
        s = self.tide_scene
        if not s:
            return
        for n, way in s['ways'].items():
            p = self.players[n]
            if p['region'] != TOWN:
                continue
            p['pos'], step = along(way, (self.now-s['go'])*s['pace'][n])
            p['moving'] = step is not None
            p['face'] = (heading(*step) if step else
                         self.tide_camera_side() if s['kind'] == 'shoot' else 0)  # else out to sea
        errand = self.tide_errand
        if (s['kind'] in ('shoot', 'write') and errand and errand['steps']
                and self.now-s['go'] < QIAO_LATE):
            s['at'] = max(s['at'], self.now+.3)  # no picture without the camera, no letter without paper
        if self.now-s['at'] >= s.get('lasts', SCENES[s['kind']]):
            self.tide_end()

    def tide_end(self):
        s, self.tide_scene = self.tide_scene, None
        if s['kind'] == 'feed':
            self.tide_gesture('eat', s['seats'], s['at'])
        if s['kind'] == 'write' and self.tide_story['letters']:
            self.tide_story['letters']['shown'] = self.want_save = True
        for n in s['seats']:
            self.players[n]['moving'] = False
        if 'after' in s:  # an evening beside it, long after the first one (lamplight.py)
            return self.lamp_answer(s['after'][1])
        self.tide_after(s['kind'], [n for n in s['seats'] if not (self.solo and n)])

    def tide_camera_side(self):
        """Where to look while Uncle Qiao takes the picture: straight ahead or a little aside."""
        dx = self.tide_free(FRONT)[0]-self.dragon_cell()[0]
        return 7 if dx > 1 else 1 if dx < -1 else 0

    def tide_after(self, kind, seats):
        """The words belonging to the scene that has just ended."""
        for seat in seats:
            if kind in ('feed', 'sit'):
                self.tide_follow(seat, 'tide_outcome')
            elif kind == 'shoot':
                self.tide_follow(seat, 'dragon_print')
            elif kind == 'write':
                self.tide_follow(seat, 'tide_letter_same')

    def tide_follow(self, seat, key):
        if self.players[seat]['region'] != TOWN:
            return
        if self.offline[seat]:
            self.owe_talk(seat, key)
        elif not self.panel[seat]:
            self.tide_open(seat, key)

    def tide_gesture(self, kind, seats, at=None):
        self.tide_moment = dict(kind=kind, at=self.now if at is None else at, seats=list(seats),
                                z=self.players[seats[0]]['region'])
        self.refresh = 0

    def tide_eating(self):
        return bool(self.tide_moment and self.tide_moment['kind'] == 'eat')

    def tide_stop_eating(self):
        """Something else needs Ampharos now. It does not go on eating afterwards."""
        if self.tide_eating() and 'until' not in self.tide_moment:
            self.tide_moment['until'] = self.now
            self.refresh = 0

    def tide_moment_over(self):
        m = self.tide_moment
        return self.now >= min(m['at']+MOMENTS[m['kind']], m.get('until', inf)+RISE)

    def tide_held(self, i):
        return bool(self.tide_scene and i in self.tide_scene['seats'] or i in self.dragon_pats)

    def tide_engaged(self, i):
        """Whether a small gesture of theirs is going on."""
        m = self.tide_moment
        return bool(m and i in m['seats'] and m['z'] == self.players[i]['region']
                    and not self.tide_moment_over())

    # ---- Uncle Qiao runs ----
    def qiao_door(self):
        x, y = ROOMS[QIAO][1:3]
        return x, y+1

    def qiao_send(self, *steps, act=''):
        """Give him an errand: cells to run to, or a number of seconds inside the lighthouse."""
        person = self.life.residents[QIAO]
        if person.z != TOWN and steps:  # in the evening he comes out of the lighthouse
            steps = ('out', *steps)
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
        if step == 'out':
            if self.qiao_run(person, e, person.z, (5, 7), dt):
                person.z, person.pos = TOWN, center(*self.qiao_door())
        elif isinstance(step, str):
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
            self.qiao_run(person, e, TOWN, step, dt)

    def qiao_run(self, person, e, z, spot, dt):
        """One step of his way to a cell; True on arrival, when this part of the errand is done."""
        goal = center(*spot)
        if e['path'] is None:
            e['path'] = route(person.pos, goal, z, travel=True) or [goal]
        left = RUN*dt
        while e['path'] and left > 0:
            q = e['path'][-1]
            gap = dist(person.pos, q)
            if gap > .5:
                person.moving = True
                person.direction = heading(q[0]-person.pos[0], q[1]-person.pos[1])
            if gap <= left:
                person.pos, left = list(q), left-gap
                e['path'].pop()
            else:
                person.pos = [a+(b-a)*left/gap for a, b in zip(person.pos, q)]
                left = 0
        if e['path']:
            return False
        e['path'] = None
        e['steps'].pop(0)
        return True

    def qiao_face(self, person):
        """Towards Ampharos."""
        x, y = center(*self.dragon_cell())
        return heading(x-person.pos[0], y-person.pos[1])

    def tide_tick(self, dt):
        """True while something moves here, so that the browsers get every step."""
        if self.tide_moment and self.tide_moment_over():
            self.tide_moment = None
        self.tide_scene_step()
        self.tide_practice_step()
        self.tide_resume()
        self.clear_picture()
        return bool(self.tide_scene or self.tide_moment or self.dragon_pats or self.tide_errand and self.tide_errand['steps'])

    def clear_picture(self):
        """Uncle Qiao is about to take the photo: whoever stands between him and Ampharos, for they left the
        talk and spoke to him, say, steps to their own side of it."""
        if self.tide_scene or not any(p and p[0] == 'dragon_photo' for p in self.panel):
            return
        x, y = center(*self.dragon_cell())
        for n in (0, 1):
            u, v = self.players[n]['pos']
            if (self.players[n]['region'] != TOWN or abs(u-x) > IN_FRONT[0] or not 0 < v-y < IN_FRONT[1]
                or self.paths[n] or self.walk_to[n] or self.turn[n] or self.axis[n] and self.axis[n][2] > self.now
                or self.life.talk[n] or not self.tide_free_hands(n, own=True)):
                continue
            way = (self.tide_ways((0, 1)) or self.tide_ways([n]) or {}).get(n)
            if way and length(way) > 2:
                self.turn_aside(n, way[:0:-1], [x, y])

    def tide_resume(self):
        """The letters were interrupted by a closed page: they go on by themselves once both are back
        beside Ampharos, before any other news."""
        if any(self.offline[n] for n in self.tide_seats()):
            self.tide_away = True
        if not self.tide_away or self.offline[0] or not self.tide_story['active']:
            return
        letters = self.tide_story['letters']
        open_ = letters and not letters['told'] or (
            self.letters_open() and self.tide_story['asked'] is None and not self.life.night(self.now))
        if not open_:
            self.tide_away = False
        elif (not self.tide_scene and not self.tide_moment and all(self.near_dragon(n, 200) for n in self.tide_seats())
              and not any(self.panel) and not any(self.unread) and self.tide_cast(0)):
            self.tide_away = False
            if letters:
                self.qiao_errand(0)
            else:
                self.offer_letters(0)

    def tide_stage_view(self, z):
        """Scenes and gestures for the browser, in the clock of the server."""
        out = {}
        for name, row, spans in (('scene', self.tide_scene, SCENES), ('moment', self.tide_moment, MOMENTS)):
            if row and z == row.get('z', TOWN):  # coins also change hands inside the lighthouse
                out[name] = dict(kind=row['kind'], at=round(row['at'], 2), seats=row['seats'],
                                 span=row.get('lasts', spans[row['kind']]))
                if 'after' in row:
                    out[name]['dusk'] = True
                if 'until' in row:
                    out[name]['until'] = round(row['until'], 2)
                out['now'] = round(self.now, 2)
        if z == TOWN and self.dragon_pats:
            out['petting'] = dict(seats=list(self.dragon_pats))
        return out


def walk_way(start, goal, walls):
    """The points from start to goal in walking order, or None."""
    if dist(start, goal) < 1:
        return [list(start), list(goal)]
    way = route(start, goal, TOWN, travel=True, blocked=walls)
    return [list(start), *(list(q) for q in reversed(way))] if way else None


def length(way):
    return sum(dist(a, b) for a, b in zip(way, way[1:]))


def along(way, gone):
    """Where one is after so many pixels of this way, and the step being walked, None at the end."""
    for a, b in zip(way, way[1:]):
        gap = dist(a, b)
        if gone < gap:
            return [p+(q-p)*gone/gap for p, q in zip(a, b)], (b[0]-a[0], b[1]-a[1])
        gone -= gap
    return list(way[-1]), None


def heading(dx, dy):
    return round(atan2(-dx, dy)*4/pi) % 8


assert LIGHTHOUSE >= OUTDOORS
