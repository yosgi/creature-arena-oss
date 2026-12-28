"""Residents go round trainers and partners, or stop; they walk through nobody (field/give_way.py)."""
import math
import unittest
from random import Random

from field.give_way import HEELS, PATIENCE, ROOM
from field.wild import Field
from world.regions import OUTDOORS, Z, center, clear, route

TOWN = Z('tide_town')
STEPS = (1/30, .075, .025)


class GiveWay(unittest.TestCase):
    def field(self, solo=False):
        f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], solo, seed=5)
        f.life.offset = 10*3600 if f.life.night(0) else f.life.offset
        for i in (0, 1):
            f.grace[i], f.title_until[i] = 1e9, 0
            f.title_seen[i].add(TOWN)
            f.players[i].update(region=TOWN, pos=center(3, 3))
        for r in f.life.residents:
            r.next = 1e9
        return f

    def row(self, f, n, above=2):
        """The middle of an open field of the town, n cells wide, with so many
        free rows above and two below."""
        walls = f.walls(0, TOWN)
        for y in range(4, 40):
            for x in range(4, 60-n):
                if all(clear(center(x+a, y+b), TOWN, walls) for a in range(n) for b in range(-above, 3)):
                    return x, y
        self.fail('no open field')

    def send(self, f, start, goal):
        r = f.life.residents[0]
        r.pos, r.z = center(*start), TOWN
        r.waypoints = route(r.pos, center(*goal), TOWN, travel=True)
        return r

    def run_(self, f, r, step, seconds, others):
        """The closest anybody came, and how long the resident stood still."""
        near, still = 1e9, 0
        for _ in range(int(seconds/step)):
            f.tick(step)
            near = min([near, *(math.dist(r.pos, q) for q in others())])
            still += 0 if r.moving else step
            if not r.waypoints:
                break
        return near, still

    def test_round_a_trainer_who_stands_in_the_way(self):
        for step in STEPS:
            f = self.field()
            x, y = self.row(f, 9)
            f.players[0]['pos'] = center(x+4, y)
            r = self.send(f, (x, y), (x+8, y))
            near, _ = self.run_(f, r, step, 20, lambda: [f.players[0]['pos']])
            self.assertEqual(center(x+8, y), r.pos)
            self.assertGreater(near, ROOM-2)

    def test_round_both_and_not_between_them(self):
        f = self.field()
        x, y = self.row(f, 9)
        f.players[0]['pos'], f.players[1]['pos'] = center(x+4, y), [center(x+4, y)[0], center(x+4, y)[1]+26]
        r = self.send(f, (x, y), (x+8, y))
        near, _ = self.run_(f, r, .075, 20, lambda: [p['pos'] for p in f.players])
        self.assertEqual(center(x+8, y), r.pos)
        self.assertGreater(near, ROOM-2)

    def test_stops_for_somebody_who_comes_towards_them(self):
        for step in STEPS:
            f = self.field()
            x, y = self.row(f, 11, above=1)  # south of the tall grass on the meadow
            f.players[0]['pos'] = center(x+10, y)
            r = self.send(f, (x, y), (x+10, y))
            near, still, passed = 1e9, 0, False
            for _ in range(int(20/step)):
                if not passed:
                    f.axis[0] = (-1, 0, f.now+1)
                f.tick(step)
                passed = passed or f.players[0]['pos'][0] < r.pos[0]-50
                near = min(near, math.dist(r.pos, f.players[0]['pos']))
                still += 0 if r.moving or not r.waypoints else step
                if passed and not r.waypoints:
                    break
            self.assertGreater(near, 10, step)
            self.assertTrue(passed, step)
            self.assertEqual(center(x+10, y), r.pos, step)

    def test_waits_in_a_narrow_way(self):
        """Not for ever: a trainer who left the game standing there closes no road."""
        f = self.field()
        x, y = self.row(f, 9)
        r = self.send(f, (x, y), (x+8, y))
        f.players[0]['pos'] = center(x+4, y)
        import field.give_way as way
        real, way.around = way.around, lambda *a: None
        try:
            for _ in range(int(3.2/.075)):
                f.tick(.075)
            self.assertFalse(r.moving)
            self.assertGreaterEqual(math.dist(r.pos, f.players[0]['pos']), ROOM-1)
            for _ in range(9):  # goes on, and the partner behind them
                f.players[0]['pos'][1] += 10
                f.tick(.075)
            self.assertTrue(r.moving)
            r = self.send(f, (x, y), (x+8, y))
            f.players[0]['pos'] = center(x+4, y)
            for _ in range(int((PATIENCE+10)/.075)):
                f.tick(.075)
            self.assertEqual(center(x+8, y), r.pos)
        finally:
            way.around = real

    def test_no_feet_on_the_corner_of_a_wall(self):
        """Round a trainer at a corner, nobody takes the short way over the wall or the water."""
        rng, moved = Random(4), 0
        for z in sorted({r.z for r in self.field().life.residents if r.z < OUTDOORS}):
            f = self.field()
            town = [r for r in f.life.residents if r.z == z]
            for i in (0, 1):
                f.players[i]['region'] = z
            for n in range(2400):
                if n % 160 == 0:
                    for r in town:
                        r.next = f.now
                if n % 40 == 0:  # somebody stands in the way of one of them
                    r = rng.choice(town)
                    spots = [q for q in r.waypoints[-2:] if clear(q, z, f.walls(0, z))]
                    if spots and math.dist(spots[-1], r.pos) > 30:
                        f.stop(n//40 % 2)
                        f.players[n//40 % 2]['pos'] = list(spots[-1])
                f.tick(.075)
                f.fights, f.panel = [None, None], [None, None]
                for r in town:
                    if r.z == z and r.moving:
                        moved += 1
                        self.assertTrue(clear(r.pos, z), (r.n, z, r.pos))
        self.assertGreater(moved, 5000)

    def test_round_the_partner_behind_a_trainer(self):
        f = self.field()
        x, y = self.row(f, 9)
        a, b = center(x+4, y-2), center(x+4, y)
        for k in range(25):
            f.players[0]['pos'] = [a[0], b[1]-k*2]
            f.tick(.075)
        heel = f.heels[0][0]
        self.assertAlmostEqual(HEELS, math.dist(heel, f.players[0]['pos']), delta=4)
        r = self.send(f, (x, y), (x+8, y))
        near, _ = self.run_(f, r, .075, 20, lambda: [heel, f.players[0]['pos']])
        self.assertEqual(center(x+8, y), r.pos)
        self.assertGreater(near, ROOM-2)

    def test_nobody_stops_inside_a_trainer(self):
        """They waited a little and then went on to their place, into whoever stood there."""
        f = self.field()
        x, y = self.row(f, 7)
        goal = center(x+5, y)
        f.players[0]['pos'] = list(goal)
        r = self.send(f, (x, y), (x+5, y))
        near = min(self.run_(f, r, .075, 1, lambda: [goal])[0] for _ in range(30))
        self.assertGreater(near, ROOM-2)
        f.players[0]['pos'] = center(3, 3)
        for _ in range(100):
            f.tick(.075)
        self.assertLess(math.dist(r.pos, goal), 1)

    def test_a_day_in_town(self):
        """Two trainers walk about for a while: everybody arrives, and hardly anybody touches."""
        rng = Random(3)
        for solo in (True, False):
            f, touched, seen = self.field(solo), 0, 0
            town = [r for r in f.life.residents if r.z == TOWN]
            for r in town:
                r.next = 0
            spots = [r.pos for r in town]
            for i in (0, 1):
                f.players[i]['pos'] = list(rng.choice(spots))
            for n in range(4000):
                for i in range(1 if solo else 2):
                    if n % 90 == 45*i:
                        q = rng.choice(spots)
                        q = [q[0]+rng.randint(-50, 50), q[1]+rng.randint(-50, 50)]
                        if clear(q, TOWN, f.walls(i, TOWN)):
                            f.act(i, 'move', [round(v) for v in q])
                f.tick(.075)
                f.fights, f.panel = [None, None], [None, None]
                for r in town:
                    if r.z == TOWN and r.moving:
                        seen += 1
                        touched += any(math.dist(r.pos, p['pos']) < 10 for p in f.players)
            self.assertGreater(seen, 2000)
            self.assertLess(touched, seen*.004)


if __name__ == '__main__':
    unittest.main()
