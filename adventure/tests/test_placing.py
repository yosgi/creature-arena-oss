"""Two trainers at the same person or thing stand on places of their own, side by side: over every
person and thing of every map, from every side, at the same moment and one after the other."""
import itertools
import json
import math
import random
import re
import subprocess
import sys
import tempfile
import unittest
from dataclasses import replace
from pathlib import Path
from unittest import mock

from activities.life import PEOPLE, PIERS
from activities.map_play import SPOTS as PLAY
from field.placing import APART, DETOUR, EXIT, HALLS, clash, length
from field.wild import Field
from rooms.saves import checkpoint
from stories.registry import ONCE
from test_saves import restored, room
from world.places import SPOTS
from world.regions import FURNITURE, GATES, MAPS, OUTDOORS, SIGNS, TILE, Z, cell, center, clear, counter_cell, neighbours, route, visible

WEB = Path(__file__).parents[1]/'web'

STEP = .075  # what a room really uses
SIDES = ((0, 3), (3, 0), (0, -3), (-3, 0))


def field(solo=False):
    f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], solo, seed=3)
    f.tide_story['active'] = True
    f.locked = lambda *a: False
    return f


class Ground:
    """One field in which the two walk to things; nothing else moves."""

    def __init__(self):
        self.f = f = field()
        self.reached = []
        f.nearest = lambda i, key: dict(SPOTS[key])
        self.away = set()
        f.inspect = self.inspect
        f.share = lambda i, *a, **k: self.reached.append(i)
        f.notice = lambda *a, **k: None
        f.life.speak = lambda f, i, n, counter: self.reached.append(i)
        f.stepped_out = lambda *a: None
        f.play_use = lambda i, key: self.reached.append(i)
        f.use_skill = f.read_sign = lambda i, key: self.reached.append(i)
        self.f.life.cast = lambda f, i, *a: self.reached.append(i)
        self.f.life.passage = lambda *a: False

    def inspect(self, i, key):
        s = SPOTS[key]
        self.reached.append(i)
        if math.dist(center(s['x'], s['y']), self.f.players[i]['pos']) > s.get('reach', 46):
            self.away.add(key)  # Points.inspect would say that nothing is there

    def starts(self, z, x, y):
        """Open cells some steps away in the four directions from which one can walk there."""
        f, out = self.f, []
        near = [center(x+a, y+b) for a in (-1, 0, 1) for b in (-1, 0, 1)
                if (a or b) and clear(center(x+a, y+b), z, f.walls(0, z))]
        for dx, dy in SIDES:
            for far in (1, 2/3, 1/3):
                q = center(x+round(dx*far), y+round(dy*far))
                if clear(q, z, f.walls(0, z)) and any(route(q, n, z, True, f.walls(0, z)) for n in near[:1]):
                    out.append(q)
                    break
        return out

    def walk(self, z, a, b, go, delay):
        f = self.f
        self.reached.clear()
        for i, q in enumerate((a, b)):
            f.stop(i)
            f.turn[i] = None
            f.players[i].update(region=z, pos=list(q))
        f.now += 100
        f.act = None
        start = f.now
        go(0)
        sent = False
        for _ in range(140):
            if not sent and f.now-start >= delay:
                go(1)
                sent = True
            f.now += STEP
            f.tick_players(STEP)
            f.tick_placing()
            if sent and not any(f.paths) and not any(f.walk_to):
                break
        self.faces = [p.get('face') for p in f.players]
        return [p['pos'] for p in f.players]


class EverywhereTest(unittest.TestCase):
    """The two walk to the same thing from every open side, in both orders."""

    @classmethod
    def setUpClass(cls):
        cls.g = Ground()

    def check(self, kind, key, z, x, y, go, steps=(STEP,)):
        g = self.g
        starts = g.starts(z, x, y)
        used = 0
        for a, b in itertools.product(starts, starts):
            for delay in (0, .8):
                p, q = g.walk(z, a, b, go, delay)
                if set(g.reached) != {0, 1}:
                    continue
                used += 1
                walls = g.f.walls(0, z)
                self.assertTrue(clear(p, z, walls) and clear(q, z, walls), (kind, key, p, q))
                # With the thing itself between them, to the north and south of it, neither is hidden.
                across = abs(p[1]-q[1]) >= 2*TILE-1
                self.assertTrue(abs(p[0]-q[0]) >= APART-.6 or across, (kind, key, a, b, delay, p, q))
        return used

    def test_spots(self):
        f = self.g.f
        used = sum(self.check('spot', k, s['z'], s['x'], s['y'], lambda i, k=k: f.visit(i, k))
                   for k, s in SPOTS.items() if s['kind'] != 'elite')
        self.assertGreater(used, 7000)
        self.assertEqual(set(), self.g.away)

    def test_people(self):
        f = self.g.f
        used = 0
        for r in f.life.residents:
            z, x, y = f.life.post(r.n)
            used += self.check('talk', r.n, z, x, y, lambda i, n=r.n: f.interact(i, {'talk': n}))
        self.assertGreater(used, 200)

    def test_furniture_and_counters(self):
        f = self.g.f
        used = 0
        for z in range(OUTDOORS, OUTDOORS+len(FURNITURE)):
            for n, (name, x, y, *_) in enumerate(FURNITURE[z-OUTDOORS]):
                used += self.check('prop', name, z, x, y, lambda i, n=n: f.interact(i, {'prop': n}))
            used += self.check('counter', z, z, *counter_cell(z), lambda i: f.interact(i, 'counter'))
        self.assertGreater(used, 3000)

    def test_signs_piers_and_things_to_play_with(self):
        f = self.g.f
        used = sum(self.check('sign', z, z, x, y, lambda i, z=z: f.walk_sign(i, z)) for z, x, y, _ in SIGNS)
        used += sum(self.check('pier', z, z, x, y, lambda i: f.interact(i, 'pier'))
                    for z, (x, y) in PIERS.items())
        # Seats are places of their own already.
        used += sum(self.check('play', k, s['z'], *s['at'], lambda i, k=k: f.interact(i, {'play': k}))
                    for k, s in PLAY.items() if s['do'] != 'seat')
        self.assertGreater(used, 1000)


class RealTalkTest(unittest.TestCase):
    """Nothing replaced: the talk itself, the friend who listens, and the stick."""

    def setUp(self):
        self.f = field()

    def person(self):
        f = self.f
        for r in f.life.residents:
            z, x, y = f.life.post(r.n)
            if z < OUTDOORS and not f.life.serving(r.n) and all(
                    clear(center(x+a, y+b), z, f.walls(0, z)) for a in (-1, 0, 1) for b in (1, 2, 3)):
                return r.n, z, x, y
        self.fail('nobody stands in the open')

    def put(self, z, a, b):
        for i, q in enumerate((a, b)):
            self.f.players[i].update(region=z, pos=list(q))
            self.f.stop(i)

    def run_for(self, seconds, step):
        f, before = self.f, [p['pos'][:] for p in self.f.players]
        for _ in range(round(seconds/step)):
            f.now += step
            f.tick_players(step)
            f.tick_placing()
            for i, p in enumerate(f.players):
                self.assertTrue(clear(p['pos'], p['region'], f.walls(i, p['region'])), p['pos'])
                self.assertLess(math.dist(before[i], p['pos']), 24, 'walked, not set there')
                before[i] = p['pos'][:]

    def test_a_listener_ends_beside_the_speaker(self):
        n, z, x, y = self.person()
        for step in (.025, 1/30, .075):
            for delay in (0, .8):
                with self.subTest(step=step, delay=delay):
                    self.f = field()
                    f = self.f
                    self.put(z, center(x, y+3), center(x, y+3))
                    f.interact(0, {'talk': n})
                    if delay:
                        self.run_for(delay, step)
                    f.interact(1, {'talk': n})
                    self.run_for(4, step)
                    a, b = (p['pos'] for p in f.players)
                    self.assertTrue(f.life.talk[0] or f.panel[0])
                    self.assertGreaterEqual(abs(a[0]-b[0]), APART-.6, (a, b))

    def test_a_story_told_by_a_resident(self):
        """The panel has no place of its own: the one who tells it is meant, also while the friend is
        stopped half way to listen."""
        n = next(k for k, p in enumerate(PEOPLE) if p[0] == '乔叔')
        for side, delay in itertools.product(SIDES, (0, .8)):
            with self.subTest(side=side, delay=delay):
                self.f = f = field()
                z, x, y = f.life.post(n)
                a = center(x+side[0], y+side[1])
                if not clear(a, z, f.walls(0, z)):
                    continue
                self.put(z, a, [a[0]+20, a[1]] if clear([a[0]+20, a[1]], z) else a)
                f.interact(0, {'talk': n})
                self.run_for(delay, STEP)
                f.interact(1, {'talk': n})
                self.run_for(5, STEP)
                who = f.life.residents[n].pos
                was = who.copy()
                for _ in range(100):
                    f.life.tick(f, STEP)
                self.assertEqual(was, f.life.residents[n].pos, 'nobody walks off in the middle of their story')
                self.assertTrue(f.panel[0] and f.panel[1])
                for i, p in enumerate(f.players):
                    self.assertLess(math.dist(p['pos'], who), 52)
                    self.assertLess(math.dist(f.attention(i), who), 2)
                a, b = (p['pos'] for p in f.players)
                self.assertTrue(abs(a[0]-b[0]) >= APART-.6 or abs(a[1]-b[1]) >= 2*TILE-1, (a, b))

    def test_a_talk_that_comes_back(self):
        """Both lost the connection in a talk said only once, and come back in one place: beside its
        person, or anywhere when it has no place of its own."""
        guest, (_, z, x, y) = SPOTS['valley_guest'], self.person()
        for key, z, spot, at in (('valley_guest', guest['z'], (guest['x'], guest['y']), (guest['x'], guest['y']+1)),
                                 ('tide_departure', z, None, (x, y+3))):
            with self.subTest(key=key), mock.patch.dict(ONCE, {key: replace(ONCE[key], still=None, first=None)}):
                f = self.f = field()
                self.put(z, center(*at), center(*at))
                for i in (0, 1):
                    f.owe_talk(i, key)
                    f.talk_back(i)
                self.assertEqual([key, key], [panel and panel[0] for panel in f.panel])
                self.run_for(3, STEP)
                a, b = (p['pos'] for p in f.players)
                self.assertGreaterEqual(abs(a[0]-b[0]), APART-.6, (a, b))
                self.assertTrue(f.panel[0] and f.panel[1], 'stepping aside closes no page')
                if spot:
                    self.assertEqual([center(*spot)]*2, [f.attention(i) for i in (0, 1)])

    def test_a_thing_lies_where_it_says(self):
        """Partners keep out of the way of the thing itself, also when it lies beside or in front."""
        for key, s in PLAY.items():
            if s['do'] == 'seat':
                continue
            f = self.f = field()
            if s.get('only'):
                setattr(f, s['only'], lambda: True)  # the story lets people use it by now
            (x, y), (dx, dy) = center(*s['at']), s.get('aim', (0, -1))
            f.players[0].update(region=s['z'], pos=[x, y])
            f.play_at = {key: f.now}
            self.assertEqual([x+dx*TILE, y+dy*TILE], f.attention(0), key)

    def test_hands_on_a_thing_keep_their_place(self):
        """Things with `work` let go of whoever moves: a place of their own comes first there, and
        elsewhere the press counts at once."""
        key = next(k for k, s in PLAY.items() if s['do'] == 'look')
        for work in (False, True):
            f = self.f = field()
            s = dict(PLAY[key], **(dict(work=[(-20, 0, 2), (20, 0, 6)]) if work else {}))
            at = center(*s['at'])
            self.put(s['z'], at, at)
            with mock.patch.dict(PLAY, {key: s}):
                dest, _ = f.play_target(1, key)
            self.assertEqual(work, dest != at)

    def test_the_stick_wins_over_stepping_aside(self):
        n, z, x, y = self.person()
        f = self.f
        self.put(z, center(x, y+1), center(x, y+1))
        f.make_room(1, center(x, y))
        self.assertTrue(f.paths[1])
        f.act(1, 'axis', [0, 1])
        self.assertFalse(f.paths[1])
        f.tick_placing()
        self.assertIsNone(f.turn[1])

    def test_an_idle_friend_is_never_moved(self):
        n, z, x, y = self.person()
        f = self.f
        self.put(z, center(x, y+3), center(x, y+1))
        f.interact(0, {'talk': n})
        self.run_for(3, STEP)
        self.assertEqual(f.players[1]['pos'], center(x, y+1))
        self.assertGreaterEqual(abs(f.players[0]['pos'][0]-center(x, y+1)[0]), APART-.6)


class BesideAnExit(unittest.TestCase):
    def test_nobody_is_sent_nearer_to_an_exit(self):
        """A tree beside the way out: the second one must not leave the map for shaking it."""
        f, seen = field(), 0
        for z in range(OUTDOORS):
            for g in (g for g in GATES[z] if g['kind'] == 'gate'):
                exit_ = center(g['x'], g['y'])
                for x in range(g['x']-2, g['x']+3):
                    for y in range(g['y']-2, g['y']+3):
                        choices = [center(*q) for q in neighbours(x, y) if clear(center(*q), z, f.walls(1, z))]
                        if not 0 <= y < len(MAPS[z]['rows']) or MAPS[z]['rows'][y][x] not in 'TR' or not choices:
                            continue
                        best = max(choices, key=lambda q: math.dist(q, exit_))
                        f.players[0].update(region=z, pos=list(best))
                        f.players[1].update(region=z, pos=list(best))
                        place = f.own_place(1, [center(x, y)], [best])
                        seen += 1
                        self.assertGreaterEqual(math.dist(place, exit_)+1, min(EXIT, math.dist(best, exit_)), (z, x, y, place))
        self.assertGreater(seen, 10)


class ReachableTest(unittest.TestCase):
    def test_everything_works_beside_a_friend(self):
        """Tree or stone, friend at any side of it: there is a way, and never a long one round."""
        f, seen = field(), 0
        for z in range(OUTDOORS):
            walls = f.walls(0, z)
            for y, row in enumerate(MAPS[z]['rows']):
                for x, kind in enumerate(row):
                    choices = [center(*q) for q in neighbours(x, y) if clear(center(*q), z, walls)
                               ] if kind in 'TR' else []
                    for a, b in itertools.permutations(choices, 2):
                        f.players[0].update(region=z, pos=list(a))
                        f.players[1].update(region=z, pos=list(b))
                        way = route(a, f.own_place(0, [center(x, y)], choices), z, True, walls)
                        seen += 1
                        self.assertTrue(way, (z, x, y, a, b))
                        self.assertLessEqual(length(a, way), DETOUR, (z, x, y, a, b))
        self.assertGreater(seen, 1000)

    def test_used_from_where_they_stand(self):
        """No place beside the friend can be reached, or only by a long way round."""
        for rid, thing, mine, theirs in (('moonview_cave', [33, 43], [804, 1020], [804, 1068]),
                                         ('ranch', [61, 22], [1476, 516], [1476, 564]),
                                         ('mist_pines', [11, 9], [276, 276], [276, 204])):
            f, z = field(), Z(rid)
            f.players[0].update(region=z, pos=list(mine))
            f.players[1].update(region=z, pos=list(theirs))
            f.interact(0, thing)
            for _ in range(20):
                f.now += STEP
                f.tick_players(STEP)
            self.assertIn((z, *thing), f.shakes, (rid, thing))
            self.assertLess(math.dist(f.players[0]['pos'], mine), 2*TILE)
            self.assertGreater(math.dist(f.players[0]['pos'], theirs), TILE)


class ImportTest(unittest.TestCase):
    def test_the_modules_load_from_every_side(self):
        """The server loads them in another order than the tests; a circle only shows there."""
        server = str(WEB.parent/'server')
        for name in ('stories.registry', 'field.wild', 'field.placing', 'field.somebody',
                     'activities.life', 'activities.steeds', 'rooms.saves'):
            done = subprocess.run([sys.executable, '-c', 'import '+name], cwd=server,
                                  capture_output=True, text=True)
            self.assertEqual(0, done.returncode, (name, done.stderr[-400:]))


class StandingTest(unittest.TestCase):
    """Two who end up in one place without using anything."""

    def setUp(self):
        self.f = field()
        self.z = Z('windmill_meadow')

    def put(self, a, b, z=None):
        for i, q in enumerate((a, b)):
            self.f.stop(i)
            self.f.players[i].update(region=self.z if z is None else z, pos=list(q))

    def run_for(self, seconds, step=STEP):
        f, before = self.f, [p['pos'][:] for p in self.f.players]
        for _ in range(round(seconds/step)):
            f.now += step
            f.tick_players(step)
            f.tick_placing()
            for i, p in enumerate(f.players):
                self.assertTrue(clear(p['pos'], p['region'], f.walls(i, p['region'])), p['pos'])
                self.assertLess(math.dist(before[i], p['pos']), 24, 'walked, not set there')
                before[i] = p['pos'][:]

    def gap(self):
        a, b = (p['pos'] for p in self.f.players)
        return abs(a[0]-b[0])

    def test_at_every_road_of_every_map(self):
        """At the edge of the map too, and nobody leaves by it."""
        f, used = self.f, 0
        f.cross = lambda i, gate: self.fail(('left the map', gate))
        f.gate_open = lambda *a: True
        f.story_regions = lambda: set(range(OUTDOORS))  # what lies on a closed road (SHUT_CELLS) is gone
        for z in range(OUTDOORS):
            for g in GATES[z]:
                near = [center(g['x']+dx, g['y']+dy) for dx in range(-2, 3) for dy in range(-2, 3)]
                near = [q for q in near if clear(q, z, f.walls(0, z))]
                for q in near[::6]:
                    for i in (0, 1):
                        f.exit_used[i], f.exit_from[i] = z, list(q)
                    # Along an edge there may be no room; then they stay and nothing else happens.
                    self.put(q, q, z)
                    room = f.side_step(1)
                    self.run_for(2.4, .15)
                    used += bool(room)
                    if room:
                        a, b = (p['pos'] for p in f.players)
                        self.assertFalse(clash(a, b, False), (z, g['name'], q, a, b))
        self.assertGreater(used, 60)

    def test_gently_and_only_when_nobody_does_anything(self):
        at = center(32, 18)
        for step in (.025, 1/30, .075):
            self.f = field()
            self.put(at, at)
            self.run_for(.6, step)
            self.assertEqual(0, self.gap(), 'not at once')
            self.run_for(2, step)
            self.assertGreaterEqual(self.gap(), APART-.6)
            still = [p['pos'][:] for p in self.f.players]
            self.run_for(4, step)
            self.assertEqual(still, [p['pos'] for p in self.f.players], 'only once')
        f = self.f = field()
        self.put(at, at)
        for _ in range(40):
            f.axis[0] = (1, 0, f.now+1)  # one of them presses a key
            f.now += STEP
            f.tick_placing()
        self.assertFalse(any(f.paths))

    def test_not_in_a_gym_and_not_while_seated(self):
        hall = next(iter(HALLS))
        spot = next(center(x, y) for y in range(4, 30) for x in range(4, 30) if clear(center(x, y), hall, self.f.walls(0, hall)))
        self.put(spot, spot, hall)
        self.run_for(3)
        self.assertEqual(0, self.gap())
        self.put(center(32, 18), center(32, 18))
        self.f.rest[0] = dict(id='mead_hay', seat=0, at=self.f.now)
        self.assertFalse(self.f.idle(0))

    def test_the_absent_friend_stays_behind_and_the_companion_steps_aside(self):
        f = self.f
        f.offline[1] = True
        self.put(center(32, 18), center(32, 22))
        self.run_for(4)
        self.assertGreater(math.dist(*(p['pos'] for p in f.players)), 30, 'never into the friend')
        self.put(center(32, 18), center(32, 18))
        self.run_for(3)
        self.assertGreaterEqual(self.gap(), APART-.6)
        self.assertEqual(center(32, 18), f.players[0]['pos'])
        self.f = field(solo=True)
        self.put(center(32, 18), center(32, 18))
        self.run_for(3)
        self.assertGreaterEqual(self.gap(), APART-.6)
        self.assertEqual(center(32, 18), self.f.players[0]['pos'])

    def test_arrivals_and_saves_begin_side_by_side(self):
        f = self.f
        f.gate_open = lambda *a: True
        gate = next(g for g in GATES[self.z] if g['kind'] == 'gate')
        there = center(*gate['landing'])
        self.put(center(32, 18), there)
        f.players[1]['region'] = gate['to']
        f.leaving = lambda i, to, go, far=False: [i]
        f.cross(0, gate)
        self.assertEqual(gate['to'], f.players[0]['region'])
        self.assertGreaterEqual(self.gap(), APART-.6)
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            for p in r.game.field.players:
                p.update(region=self.z, pos=center(32, 18))
            checkpoint(r)
            a, b = (p['pos'] for p in restored(r.path).game.field.players)
        self.assertGreaterEqual(abs(a[0]-b[0]), APART-.6)


class SomebodyTest(unittest.TestCase):
    """Nobody walks through people or stops inside them, and nobody is ever locked in by them."""

    def setUp(self):
        self.f = field()
        self.f.gate_open = lambda *a: True

    def put(self, i, z, q):
        self.f.stop(i)
        self.f.panel[i] = None
        self.f.players[i].update(region=z, pos=list(q))

    def far(self, z):
        self.put(1, 0 if z else 1, center(5, 5))

    def folk(self):
        for z in range(len(MAPS)):
            for q in self.f.people(z):
                yield z, q

    @staticmethod
    def reach_from(start, z, walls):
        seen, todo = {start}, [start]
        while todo:
            for q in neighbours(*todo.pop()):
                if q not in seen and clear(center(*q), z, walls):
                    seen.add(q)
                    todo.append(q)
        return seen

    def test_no_way_is_closed_on_any_map(self):
        f, closed = self.f, 0
        for hour in (12, 23):
            f.life.offset = hour*3600
            f.now += 5
            for _ in range(400):
                f.life.tick(f, .25)
            for z in range(len(MAPS)):
                people = f.people_cells(z)
                closed += len(people)
                f.standing[z] = (f.standing.get(z, (None,))[0], frozenset())
                open_ = set(f.walls(0, z))
                for g in GATES[z]:
                    start = next((c for c in ((g['x'], g['y']), *neighbours(g['x'], g['y'])) if clear(center(*c), z, open_)), None)
                    if start and start not in people:
                        was, now = self.reach_from(start, z, open_), self.reach_from(start, z, open_ | people)
                        self.assertEqual(set(), was-people-now, (z, g['name']))
        self.assertGreater(closed, 60)

    def test_the_stick_never_leads_into_somebody(self):
        f, used = self.f, 0
        for z, q in list(self.folk()):
            self.far(z)
            if cell(q) not in f.people_cells(z):
                continue
            for dx, dy in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (-1, 1)):
                start = [q[0]+dx*40, q[1]+dy*40]
                if not clear(start, z, f.walls(0, z)):
                    continue
                for step in (.025, .075):
                    self.put(0, z, start)
                    f.cross = lambda *a: None
                    for _ in range(round(.8/step)):
                        f.axis[0] = (-dx, -dy, f.now+9)
                        f.now += step
                        f.tick_players(step)
                        self.assertNotEqual(cell(q), cell(f.players[0]['pos']), (z, q, dx, dy))
                    used += 1
        self.assertGreater(used, 300)

    def test_whoever_talks_from_inside_steps_out(self):
        """Also alone, and with the page open."""
        for solo in (False, True):
            for n in (0, 6):
                self.f = f = field(solo)
                z, x, y = f.life.post(n)
                who = f.life.residents[n].pos
                for off in ((0, 0), (3, 8), (0, 12), (-9, -4)):
                    at = [who[0]+off[0], who[1]+off[1]]
                    if not clear(at, z, f.walls(0, z)-{cell(who)}):
                        continue
                    self.put(0, z, at)
                    self.put(1, z, [who[0]+90, who[1]])
                    f.interact(0, {'talk': n})
                    last = f.players[0]['pos'][:]
                    for _ in range(40):
                        f.now += STEP
                        f.tick_players(STEP)
                        f.tick_placing()
                        self.assertLess(math.dist(last, f.players[0]['pos']), 13, 'steps, no jump')
                        last = f.players[0]['pos'][:]
                    self.assertTrue(f.life.talk[0] or f.panel[0])
                    self.assertFalse(f.inside(0), (n, off, last, who))
                    self.assertLess(math.dist(last, who), 46)

    def test_somebody_who_comes_to_a_trainer_locks_nobody_in(self):
        f = self.f
        z, x, y = f.life.post(6)
        who = f.life.residents[6].pos
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            self.put(0, z, who)
            self.far(z)
            f.standing.clear()
            self.assertIn(cell(who), f.people_cells(z))
            for _ in range(12):
                f.axis[0] = (dx, dy, f.now+9)
                f.now += STEP
                f.tick_players(STEP)
            self.assertGreater(math.dist(f.players[0]['pos'], who), 40, 'walks out in every direction')
        self.put(0, z, who)
        for _ in range(40):
            f.now += STEP
            f.tick_players(STEP)
            f.tick_placing()
        self.assertFalse(f.inside(0), 'and steps out without a key')

    def test_a_tap_on_somebody_leads_beside_them(self):
        f = self.f
        z, x, y = f.life.post(6)
        who = f.life.residents[6].pos
        self.put(0, z, [who[0]+72, who[1]])
        self.far(z)
        f.act(0, 'move', [round(v) for v in who])
        for _ in range(60):
            f.now += STEP
            f.tick_players(STEP)
        self.assertFalse(f.inside(0))
        self.assertLess(math.dist(f.players[0]['pos'], who), 40)

    def test_nobody_arrives_in_somebody(self):
        """Through every door and road, with a resident standing or walking right where the first or
        the second one comes out."""
        f, seen = self.f, 0
        f.road_blocked = lambda *a: False
        who = f.life.residents[2]
        for source, row in enumerate(GATES):
            for g in row:
                z = g['to']
                if z in HALLS or source in HALLS or not clear(center(*g['landing']), z, f.walls(0, z)):
                    continue  # gyms place people themselves; a road under repair brings nobody
                for moving in (False, True):
                    who.z = -1
                    ends = []
                    for turn in range(3):  # nobody there; on the first one's place; on the second's
                        if turn:
                            who.z, who.pos, who.moving = z, list(ends[turn-1]), moving
                        for i in (0, 1):
                            self.put(i, source, center(g['x'], g['y']))
                        f.standing.clear()
                        if f.cross(0, g) is False or f.players[0]['region'] != z:
                            break
                        if not turn:
                            ends = [p['pos'][:] for p in f.players]
                            continue
                        for i, p in enumerate(f.players):
                            if p['region'] == z and f.inside(i, True) and self.roomy(p['pos'], z):
                                self.fail((source, g['name'], turn, i, moving, p['pos'], who.pos))
                        seen += 1
        self.assertGreater(seen, 300)

    def roomy(self, q, z):
        """A narrow road or a tiny room may leave no other place; anywhere else there is one."""
        walls = self.f.walls(0, z)
        return sum(clear([q[0]+dx*TILE, q[1]+dy*TILE], z, walls)
                   for dx in (-1, 0, 1) for dy in (-1, 0, 1)) > 6


class WayTest(unittest.TestCase):
    """Somebody who stops on the way is walked round, and followers come to rest."""

    def start(self, solo=False):
        f = field(solo)
        shut = [f.walls(0, z) for z in range(OUTDOORS)]
        z, y, x = next((z, y, x) for z in range(OUTDOORS) for y in range(12, 40) for x in range(12, 46)
                       if any(g['kind'] != 'gate' for g in GATES[z])
                       and all(clear(center(x+k, y+j), z, shut[z]) for k in range(12) for j in (-1, 0, 1)))
        f.players[1].update(region=0, pos=center(5, 5))
        f.players[0].update(region=z, pos=center(x, y))
        return f, z, x, y

    def run_until(self, f, step, seconds=12):
        """Walks on; the longest time on the spot with a way to go."""
        still = worst = 0
        for _ in range(round(seconds/step)):
            was = f.players[0]['pos'][:]
            f.now += step
            f.tick_players(step)
            f.tick_placing()
            if not f.paths[0] and not f.walk_to[0]:
                break
            still = still+step if math.dist(was, f.players[0]['pos']) < .05 else 0
            worst = max(worst, still)
        return worst

    def stops_at(self, f, z, at, n=2):
        who = f.life.residents[n]
        who.z, who.pos, who.moving, who.waypoints = z, list(at), False, []
        f.standing.clear()
        return who

    def test_a_tapped_way_leads_round(self):
        for step in (.025, 1/30, .075):
            for late in (0, .6, 1.3):  # early, near, and right in front of the trainer
                f, z, x, y = self.start()
                goal = center(x+11, y)
                f.act(0, 'move', [round(v) for v in goal])
                for _ in range(round(late/step)):
                    f.now += step
                    f.tick_players(step)
                self.stops_at(f, z, center(x+6, y))
                self.assertLess(self.run_until(f, step), .2, (step, late))
                self.assertLess(math.dist(f.players[0]['pos'], goal), 3)

    def test_a_line_that_grazes_a_corner(self):
        """With nobody near: a slanted line can pass a corner at which the steps hang."""
        f, used = field(), 0
        for r in f.life.residents:
            r.z = -1
        f.stepped_out = lambda *a: None
        f.players[1].update(region=-1, pos=center(5, 5))
        z = Z('tide_town')
        cases = [(z, center(26, 37), [825, 848]), (z, [766.166, 864.188], [825, 848])]
        rnd = random.Random(3)
        for _ in range(400):
            z = rnd.randrange(OUTDOORS)
            walls = f.walls(0, z)
            x, y = rnd.randrange(4, 60), rnd.randrange(4, 44)
            a = center(x, y)
            b = [v+rnd.uniform(-11, 11) for v in center(x+rnd.randint(-7, 7), y+rnd.randint(-7, 7))]
            if clear(a, z, walls) and clear(b, z, walls):
                cases.append((z, a, [round(v) for v in b]))
        for z, a, b in cases:
            if not clear(a, z, f.walls(0, z)) or not clear(b, z, f.walls(0, z)):
                continue
            f.stop(0)
            f.players[0].update(region=z, pos=list(a))
            f.act(0, 'move', list(b))
            if f.paths[0]:
                used += 1
                self.assertLess(self.run_until(f, STEP, 40), .3, (z, a, b))
                self.assertLess(math.dist(f.players[0]['pos'], b), 3, (z, a, b))
        self.assertGreater(used, 80)

    def test_a_way_that_is_shut_meanwhile(self):
        f, z, x, y = self.start()
        f.act(0, 'move', [round(v) for v in center(x+11, y)])
        shut, walls = {(x+6, n) for n in range(60)}, f.walls
        f.walls = lambda i, zone: walls(i, zone) | shut
        self.assertLess(self.run_until(f, .075), .2)
        self.assertEqual([], f.paths[0])
        self.assertFalse(f.players[0]['moving'])

    def test_somebody_on_the_very_goal(self):
        f, z, x, y = self.start()
        f.act(0, 'move', [round(v) for v in center(x+6, y)])
        self.stops_at(f, z, center(x+6, y))
        self.assertLess(self.run_until(f, .075), .2)
        self.assertLess(math.dist(f.players[0]['pos'], center(x+6, y)), 40)
        self.assertFalse(f.inside(0))

    def test_an_aim_is_still_reached_and_carried_out(self):
        """A door and a person, with somebody on the way or on the place itself."""
        for where in ('way', 'goal'):
            f, z, x, y = self.start()
            who = self.stops_at(f, z, center(x+9, y), 3)
            with mock.patch.object(f.life, 'post', lambda n: (z, x+9, y)), \
                    mock.patch.object(f.life, 'speak') as speak:
                f.interact(0, {'talk': 3})
                self.assertTrue(f.walk_to[0])
                self.stops_at(f, z, center(x+5, y) if where == 'way' else f.walk_to[0][0])
                self.assertLess(self.run_until(f, .075), .2)
                speak.assert_called_once()
                self.assertLess(math.dist(f.players[0]['pos'], who.pos), 46)
            f, z, x, y = self.start()
            gate = next(n for n, g in enumerate(GATES[z]) if g['kind'] != 'gate' and clear(center(g['x'], g['y']), z))
            crossed = []
            f.cross = lambda i, g: crossed.append(g)
            f.interact(0, gate)
            path = f.paths[0]
            self.stops_at(f, z, path[len(path)//2] if where == 'way' else path[0])
            self.assertLess(self.run_until(f, .075, 40), .2)
            self.assertEqual([GATES[z][gate]], crossed[:1])

    def test_somebody_on_the_only_place(self):
        """The woodpile of the bakery can be reached from one cell: taken before the tap, on the way
        and as the last thing before arriving."""
        z = Z('room.bakery')
        n = next(k for k, row in enumerate(FURNITURE[z-OUTDOORS])
                 if [(a, b) for u in range(row[1], row[1]+row[3]) for v in range(row[2], row[2]+row[4])
                     for a, b in neighbours(u, v) if clear(center(a, b), z)] == [(4, 4)])
        for before in (True, False):
            for steps in (0, 3, 9):
                f = field()
                for r in f.life.residents:
                    r.z = -1
                f.players[1].update(region=0, pos=center(5, 5))
                f.players[0].update(region=z, pos=center(4, 7))
                if before:
                    self.stops_at(f, z, center(4, 4))
                f.interact(0, {'prop': n})
                self.assertEqual(before, not f.paths[0])
                for _ in range(steps):
                    f.now += STEP
                    f.tick_players(STEP)
                self.stops_at(f, z, center(4, 4))
                self.assertLess(self.run_until(f, STEP), .2)
                self.assertFalse(f.inside(0))
                self.assertEqual((None, []), (f.walk_to[0], f.paths[0]))

    def test_every_thing_with_every_place_taken(self):
        """Nothing fails when people stand all around it, asked for or walked to."""
        f, used = field(), 0
        f.gate_open, f.stepped_out = lambda *a, **k: True, lambda *a: None
        f.cross = lambda *a: None
        nearest = f.nearest
        f.nearest = lambda i, key: nearest(i, key) or f.location(key, f.players[i]['region'])
        for z in range(len(MAPS)):
            if z in HALLS:
                continue
            free = [(x, y) for y, row in enumerate(MAPS[z]['rows']) for x in range(len(row))
                    if clear(center(x, y), z, f.walls(0, z))]
            asks = [(f.interact, v) for v in (*range(len(GATES[z])), 'inspect', 'counter', 'pier')]
            asks += [(f.interact, {'talk': r.n}) for r in f.life.residents if r.z == z]
            asks += [(f.interact, {'play': k}) for k, s in PLAY.items() if s['z'] == z]
            asks += [(f.visit, k) for k, s in SPOTS.items() if s['z'] == z and f.location(k, z)]
            if z < OUTDOORS:
                asks += [(f.walk_sign, z)]
                asks += [(f.interact, [x, y]) for y, row in enumerate(MAPS[z]['rows'])
                         for x, kind in enumerate(row) if kind in 'TR~'][::60]
            else:
                asks += [(f.interact, {'prop': n}) for n in range(len(FURNITURE[z-OUTDOORS]))]
            for ask, what in asks:
                for late in (False, True):
                    f.players[1].update(region=0 if z else 1, pos=center(5, 5))
                    f.stop(0)
                    f.players[0].update(region=z, pos=center(*free[len(free)//2]))
                    everybody = frozenset(free)
                    if late:
                        ask(0, what)
                    with mock.patch.object(f, 'people_cells', lambda zone: everybody):
                        if not late:
                            ask(0, what)
                        for _ in range(4):
                            f.now += STEP
                            f.tick_players(STEP)
                    used += 1
        self.assertGreater(used, 1000)

    def test_without_a_way_round_they_stop(self):
        f, z, x, y = self.start()
        f.act(0, 'move', [round(v) for v in center(x+11, y)])
        shut = {(x+6, y+k) for k in range(-40, 41)}
        f.people_cells = lambda zone: frozenset(shut)
        self.assertLess(self.run_until(f, .075), .2)
        self.assertEqual([], f.paths[0])
        self.assertFalse(f.players[0]['moving'])

    def test_followers_settle_beside_people(self):
        """Not inside them and not to and fro, also when a resident comes and stops there later."""
        for solo in (True, False):
            f, z, x, y = self.start(solo)
            f.offline[1] = not solo
            for dx in (24, 32, 40, 48, 60, 72, 80):
                for dy in (-13, 0, 13, 20):
                    who = self.stops_at(f, z, center(x+5, y))
                    q = who.pos
                    for i, at in enumerate(([q[0]+dx, q[1]+dy], [q[0]+dx-110, q[1]+dy])):
                        f.stop(i)
                        f.turn[i] = f.yielded[i] = None
                        f.players[i].update(region=z, pos=at)
                    for late in (False, True):
                        if late:
                            who = self.stops_at(f, z, f.players[1]['pos'])
                        far = 0
                        for n in range(160):
                            f.now += STEP
                            was = f.players[1]['pos'][:]
                            f.tick_players(STEP)
                            f.tick_placing()
                            far += n > 70 and math.dist(was, f.players[1]['pos'])
                        self.assertEqual((0, False), (round(far), f.inside(1)), (solo, dx, dy, late))
                    # They follow again when the other one walks on.
                    f.players[0]['pos'] = center(x+11 if f.players[1]['pos'][0] < center(x+6, y)[0] else x, y)
                    f.standing.clear()
                    was = f.players[1]['pos'][:]
                    for _ in range(30):
                        f.now += STEP
                        f.tick_players(STEP)
                    self.assertGreater(math.dist(was, f.players[1]['pos']), 40)

    def test_one_behind_the_other_in_a_lane(self):
        f, z, x, y = self.start()
        lane = {(x+a, y+b) for a in (4, 6) for b in range(-9, 10)}
        with mock.patch.object(f, 'people_cells', lambda zone: frozenset(lane)):
            for i in (0, 1):
                f.players[i].update(region=z, pos=center(x+5, y))
            f.set_apart(1)
        a, b = (p['pos'] for p in f.players)
        self.assertEqual(a[0], b[0])
        self.assertGreaterEqual(abs(a[1]-b[1]), 30)

    def test_a_saved_place_inside_somebody(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            who = f.life.residents[6]
            for i, p in enumerate(f.players):
                p.update(region=who.z, pos=[who.pos[0]+90*i, who.pos[1]])
            checkpoint(r)
            g = restored(r.path).game.field
            self.assertEqual(who.z, g.players[0]['region'])
            self.assertFalse(g.inside(0, True))


ASIDE = '''
import fs from 'fs'
const A = await import('%s'), {rows, cases} = JSON.parse(fs.readFileSync(0, 'utf8'))
const out = cases.map(([z, at, own, friend, start], n) => {
  const free = (x, y) => '.,=+'.includes(rows[z][Math.floor(y / 24)]?.[Math.floor(x / 24)] || '#')
  let f = {pos: start, anchor: own, trail: [own], length: 0, face: 0, moving: false, motionTime: 0, headingAt: start, walkPhase: 0, idlePhase: 0}
  const first = A.cost(start, at, own, [friend], [], free)
  let bad = 0, still = 0
  for (let k = 0; k < 150; k++) {
    const g = A.step(n, at, own, false, f, [friend], [], free, .033) || f
    if (Math.hypot(g.pos[0] - f.pos[0], g.pos[1] - f.pos[1]) > 6) bad = 'jump'
    if (!free(...g.pos)) bad = 'wall'
    still = g.moving ? 0 : still + 1
    f = g
  }
  if (still < 20) bad = 'never still'
  // Afterwards it is in the ordinary way of following, and its way back is open.
  if (A.step(n, null)) bad = 'does not end'
  if (!A.reach(f.pos, own, free) && f.trail.length < 2) bad = 'no way back'
  return [first, A.cost(f.pos, at, own, [friend], [], free), bad]
})
console.log(JSON.stringify(out))
'''


class PartnerAsideTest(unittest.TestCase):
    """The partner leaves the picture while its trainer is busy (web/world/aside.js)."""

    def run_node(self, cases):
        code = ASIDE % (WEB/'world/aside.js').as_uri()
        data = json.dumps(dict(rows=[m['rows'] for m in MAPS], cases=cases))
        out = subprocess.run(['node', '--input-type=module', '-e', code], input=data, capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-1500:])
        return json.loads(out.stdout)

    def test_hay_and_the_place_where_a_trainer_is_seen(self):
        code = '''
const A = await import('%s'), hay = (x, y) => !(y > 60 && y < 84 && x > 76 && x < 124)
const all = () => true, own = [100, 100], at = [100, 76]
const f = {pos: [100, 50], role: 'eevee', anchor: own, trail: [own], length: 0, face: 0, moving: false, motionTime: 0, headingAt: own, walkPhase: 0, idlePhase: 0}
// Behind the hay it is hidden, on open ground north of nobody it is not.
const behind = A.cost([140, 60], [300, 300], [300, 300], [], [], (x, y) => y < 70), open = A.cost([140, 60], [300, 300], [300, 300], [], [], all)
// Drawn 26 px to the right of the ground place: the partner there has to leave.
A.bodyAt(0, own, [126, 100])
let g = {...f, pos: [130, 104]}
for (let k = 0; k < 120; k++) g = A.step(0, at, own, false, g, [], [], hay, .033) || g
console.log(JSON.stringify([behind, open, A.body(0, own), A.body(0, [400, 100]), Math.abs(g.pos[0] - 126) >= 24 || g.pos[1] - 100 >= 34, g.role,
  A.step(0, [100, 400], own, false, g, [], [], all, .03)]))
''' % (WEB/'world/aside.js').as_uri()
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-1500:])
        self.assertEqual([45, 0, [126, 100], [400, 100], True, 'eevee', None], json.loads(out.stdout))

    def test_it_does_not_stand_in_a_broad_creature(self):
        """One that lies beside the thing its trainer uses is wider than a person."""
        code = '''
const A = await import('%s'), all = () => true, own = [100, 100], at = [100, 76], out = []
for (const wide of [0, 10]) for (const x of [140, 150, 160]) {
  const p = A.choose(at, own, [128, 100], [], [[x, 96, wide]], all) || [128, 100]
  out.push(Math.abs(p[0] - x) >= 24 + wide || Math.abs(p[1] - 96) >= 30)
}
console.log(JSON.stringify([out, A.cost([130, 100], at, own, [], [[160, 100, 10]], all) > A.cost([130, 100], at, own, [], [[160, 100]], all)]))
''' % (WEB/'world/aside.js').as_uri()
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-1500:])
        self.assertEqual([[True]*6, True], json.loads(out.stdout))

    def test_a_large_partner_goes_further_aside(self):
        code = '''
const A = await import('%s'), all = () => true, own = [100, 100], at = [100, 76]
const p = A.choose(at, own, [126, 90], [[60, 100]], [], all, 14)
console.log(JSON.stringify([!!p, A.cost([...p, 14], at, own, [[60, 100]], [], all) < 60, A.choose(at, own, [128, 100], [[60, 100]], [], all)]))
''' % (WEB/'world/aside.js').as_uri()
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-1500:])
        self.assertEqual([True, True, None], json.loads(out.stdout))

    def test_it_keeps_out_of_the_little_ones_of_a_story(self):
        """The ring of small Koffing is a place without a form of its own: a large partner stood among them."""
        world = (WEB/'world.js').read_text(encoding='utf-8')
        rule = world[world.index('function partnerAside('):]
        rule = rule[:rule.index('\n}\n')+3]
        code = """
import { kept } from '%s'
const WIDE = 10, BESIDE = 56, placed = [[132, 132], null], companions = new Map(), gyms = {}, ground = () => ({}), outOfWay = {body() {}, kept, step: (i, at) => at || null}
""" % (WEB/'world/aside.js').as_uri() + rule + """
const who = [{p: {region: 0}}, {}], beside = spot => !!partnerAside({}, {trip: {spots: [{x: 6, y: 5, ...spot}]}}, who, 0, .03)
console.log(JSON.stringify([beside({form: 'weezing'}), beside({form: '', young: true}), beside({form: ''})]))
"""
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-1500:])
        self.assertEqual([True, True, False], json.loads(out.stdout))

    def test_two_partners_at_rest_never_share_a_place(self):
        code = '''
const A = await import('%s'), all = () => true, lane = (x, y) => Math.abs(y - 100) < 12
const out = []
for (const free of [all, lane]) for (const at of [[60, 100], [66, 94], [74, 108]]) {
  const own = [100, 100], other = {pos: [62, 100], moving: false}
  let g = {pos: at, anchor: own, trail: [own], length: 40, face: 0, moving: false, motionTime: 0, headingAt: at, walkPhase: 0, idlePhase: 0}
  for (let k = 0; k < 200; k++) g = A.part(1, own, false, g, other, [[24, 100]], [], free, .033) || g
  const rest = [...g.pos]
  for (let k = 0; k < 30; k++) g = A.part(1, own, false, g, other, [[24, 100]], [], free, .033) || g
  out.push([A.onOneSpot(g.pos, other.pos), Math.hypot(g.pos[0] - rest[0], g.pos[1] - rest[1]) < .01, free(...g.pos), A.part(1, own, true, g, other, [], [], free, .033)])
}
// Beside one another, or while one still walks, nobody is sent away.
const f = {pos: [90, 100], anchor: [100, 100], trail: [], length: 0, moving: false}
out.push([A.part(0, [100, 100], false, f, {pos: [62, 100], moving: false}, [], [], all, .03), A.part(0, [100, 100], false, f, {pos: [90, 100], moving: true}, [], [], all, .03), 0, null])
console.log(JSON.stringify(out))
''' % (WEB/'world/aside.js').as_uri()
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-1500:])
        self.assertEqual([[False, True, True, None]]*6+[[None, None, 0, None]], json.loads(out.stdout))

    def test_both_rules_for_partners_at_once(self):
        """One gives way to its trainer's scene or a creature of the story, two keep apart: with both at
        work they come to rest, on two spots, and in nobody."""
        world = (WEB/'world.js').read_text()
        rules = ''.join(re.search(r'^function %s\(.*?^}\n' % name, world, re.M | re.S).group(0)
                        for name in ('partnerAside', 'partnersPart'))
        consts = ''.join(re.search(r'^const %s=.*\n' % name, world, re.M).group(0) for name in ('WIDE', 'BESIDE'))
        code = '''
const outOfWay = await import('%s'), {companionStep} = await import('%s')
const gyms = {}, companions = new Map(), ground = () => ({walkable: () => true})
let placed = []
''' % ((WEB/'world/aside.js').as_uri(), (WEB/'world/motion.js').as_uri())+consts+rules+'''
const cell = q => (q - 12) / 24, out = []
const creature = [132, 108], use = [132, 84]
// The creature lies beside them, on either side, or far off; nobody, one or both of them attend to something;
// the partners meet between the two, or where the creature lies.
for (const x of [84, 132, 180, 400]) for (const from of [[132, 132], [x === 400 ? 108 : x, 112]]) for (const attend of [[null, null], [use, null], [null, use], [use, use], [creature, null], [creature, creature]]) {
  const spots = [{form: 'mareep', x: cell(x), y: cell(108)}]
  placed = [[108, 132], [156, 132]]
  const scene = {attend: attend.map(q => q === creature ? [x, 108] : q), trip: {spots}, people: []}
  const who = [0, 1].map(() => ({p: {region: 1, moving: false}}))
  for (const i of [0, 1]) {
    outOfWay.step(i); outOfWay.part(i)
    const pos = [from[0] + i * 6, from[1] + i * 4], length = Math.hypot(pos[0] - placed[i][0], pos[1] - placed[i][1])
    companions.set('f'+i, {pos, anchor: placed[i], trail: [placed[i]], length, face: 0,
      moving: false, motionTime: 0, headingAt: placed[i], walkPhase: 0, idlePhase: 0})
  }
  let still = 0
  for (let n = 0; n < 700; n++) for (const i of [0, 1]) {
    const old = companions.get('f'+i), busy = partnerAside({}, scene, who, i, .033), apart = !busy && partnersPart(scene, who, i, {}, .033)
    const now = busy || apart || companionStep(old, ...placed[i], 0, i ? 18 : -18, 44, .033, () => true)
    companions.set('f'+i, now)
    if (n >= 400) still += Math.hypot(now.pos[0] - old.pos[0], now.pos[1] - old.pos[1])
  }
  const [a, b] = [0, 1].map(i => companions.get('f'+i).pos)
  out.push([outOfWay.onOneSpot(a, b), still < .01, [a, b].some(q => Math.abs(q[0] - x) < 20 && Math.abs(q[1] - 108) < 12)])
}
console.log(JSON.stringify(out))
'''
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-1500:])
        self.assertEqual([[False, True, False]]*48, json.loads(out.stdout))

    def test_it_stands_clear_at_every_place(self):
        g, cases = Ground(), []
        for k, s in SPOTS.items():
            z, thing = s['z'], center(s['x'], s['y'])
            starts = g.starts(z, s['x'], s['y'])
            if s['kind'] == 'elite' or not starts:
                continue
            p, q = g.walk(z, starts[0], starts[-1], lambda i, k=k: g.f.visit(i, k), 0)
            if set(g.reached) != {0, 1}:
                continue
            for a, b in ((p, q), (q, p)):
                for dx, dy in ((0, 30), (-24, 24), (24, 24), (0, -30), (20, 0), (-20, 0)):
                    start = [a[0]+dx, a[1]+dy]
                    if clear(start, z) and visible(start, a, z):
                        cases.append([z, thing, a, b, start])
        self.assertGreater(len(cases), 1500)
        rows = self.run_node(cases)
        self.assertEqual([], [(c, r) for c, r in zip(cases, rows) if r[2]][:5])
        self.assertTrue(all(last <= first+20 for first, last, _ in rows))
        covering = [c for c, (first, last, _) in zip(cases, rows) if last >= 60]
        # Only narrow places, such as a jetty or the end of a corridor, have no free ground at all.
        self.assertLess(len(covering), len(cases)*.05, covering[:8])


class Front(unittest.TestCase):
    """A partner of a story and a gravestone are seen whole while somebody uses them."""

    def test_nobody_is_sent_right_before_them(self):
        g, seen = Ground(), set()
        for k, s in SPOTS.items():
            z, x, y = s['z'], s['x'], s['y']
            if not (s['kind'] == 'boss' or s.get('whole')) or not any(
                    clear(center(x+d, y+1), z) for d in (-1, 1)):
                continue  # on a jetty there is only the place before them
            starts = [q for q in g.starts(z, x, y) if cell(q) != (x, y+1)]  # whoever is there already stays
            for a, b in itertools.product(starts, starts):
                for at in g.walk(z, a, b, lambda i, k=k: g.f.visit(i, k), 0):
                    self.assertNotEqual((x, y+1), cell(at), (k, a, b))
            if starts:
                seen.add(k)
        self.assertLessEqual({'village', 'valley_grave', 'bridge', 'north_bird', 'road'}, seen)


if __name__ == '__main__':
    unittest.main()
