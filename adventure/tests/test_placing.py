"""Two trainers at the same person or thing stand on places of their own, side by side: over every
person and thing of every map, from every side, at the same moment and one after the other."""
import itertools
import json
import math
import subprocess
import unittest
from pathlib import Path

from activities.life import PEOPLE, PIERS
from activities.map_play import SPOTS as PLAY
from field.placing import APART
from field.wild import Field
from world.places import SPOTS
from world.regions import FURNITURE, MAPS, OUTDOORS, SIGNS, TILE, center, clear, counter_cell, route, visible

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
        f.inspect = lambda i, key: self.reached.append(i)
        f.share = lambda i, *a, **k: self.reached.append(i)
        f.notice = lambda *a, **k: None
        f.life.speak = lambda f, i, n, counter: self.reached.append(i)
        f.stepped_out = lambda *a: None
        f.play_use = lambda i, key: self.reached.append(i)
        f.use_skill = f.read_sign = lambda i, key: self.reached.append(i)
        self.f.life.cast = lambda f, i, *a: self.reached.append(i)
        self.f.life.passage = lambda *a: False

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

    def test_people(self):
        f = self.g.f
        used = 0
        for r in f.life.residents:
            z, x, y = f.life.post(r.n)
            used += self.check('talk', PEOPLE[r.n][0], z, x, y, lambda i, n=r.n: f.interact(i, {'talk': n}))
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


if __name__ == '__main__':
    unittest.main()
