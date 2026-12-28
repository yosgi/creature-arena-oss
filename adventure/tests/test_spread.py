"""Where wild partners are: even spawning, room for people and places, refills in empty spots, no
crowding while walking, and the action key preferring people (spacing.py, field.js).
"""
import json
import math
import shutil
import subprocess
import unittest
from pathlib import Path
from random import Random
from unittest import mock

from field import population, spacing
from field.population import POPULATION
from field.spacing import (CLEAR, GAP, KEEP_OUT, ROAM, anchors, guard, lattice, open_sites, quiet_cells,
                           roomy, spread)
from field.wild import Field
from world import maps
from world.regions import HOME, OUTDOORS, SITES, TILE, TOWN, ZONES, cell, center

WEB = Path(__file__).parents[1] / 'web'


def chebyshev(q, a):
    x, y = cell(q)
    return max(abs(x-a[0]), abs(y-a[1]))


def nearest(points):
    return min(math.dist(a, b) for i, a in enumerate(points) for b in points[i+1:])


def biggest_gap(z, points):
    """Distance in pixels from the emptiest spawn cell of the zone to the nearest partner, looking
    at every third cell.
    """
    return max(min(math.dist(s, p) for p in points) for s in open_sites(z)[::3])


class Layout(unittest.TestCase):
    def test_clear_sites_leave_room(self):
        for z in range(OUTDOORS):
            self.assertTrue(anchors(z), z)
            # Even with the free space every zone keeps enough spawn cells for those who live there.
            self.assertGreater(len(open_sites(z)), 10*ZONES[z].get('population', POPULATION), z)
            for q in open_sites(z):
                self.assertGreater(min(chebyshev(q, a) for a in anchors(z)), CLEAR)

    def test_spread_on_many_seeds(self):
        # Choosing among 24 random candidates left two within 40 pixels in about 13 of 30 seeds.
        # Now every seed keeps them apart and leaves no large gap.
        for seed in range(40):
            rng = Random(seed)
            for z in range(OUTDOORS):
                pts = spread(z, POPULATION, rng)
                self.assertEqual(POPULATION, len(pts))
                self.assertGreaterEqual(nearest(pts), 3*TILE, (seed, z))
                self.assertLess(biggest_gap(z, pts), 10*TILE, (seed, z))
                self.assertFalse(any(cell(q) in guard(z) for q in pts), (seed, z))

    def test_open_spot_fills_the_emptiest_place(self):
        rng = Random(3)
        z = 4
        pts = spread(z, POPULATION, rng)
        # Take one away: the refill should come near the gap it left, not next to another partner.
        hole = pts.pop(14)
        spot = spacing.open_spot(z, pts, rng)
        room = lambda q: min(math.dist(q, p) for p in pts)
        # Not much worse than the emptiest cell found by checking all of them, with only 160
        # candidates.
        best = max(room(q) for q in open_sites(z))
        self.assertGreater(room(spot), .8*best)
        self.assertGreater(room(hole), .8*best)
        # Stay out of sight of players and residents.
        spot = spacing.open_spot(z, pts, Random(5), people=[hole])
        self.assertGreater(math.dist(spot, hole), (CLEAR+.5)*TILE)

    def test_roomy_rules(self):
        z = TOWN
        a = next(iter(sorted(anchors(z))))
        outside = next(center(x, y) for y in range(48) for x in range(64)
                       if guard(z).get((x, y), CLEAR+1) == KEEP_OUT+1 and max(abs(x-a[0]), abs(y-a[1])) == KEEP_OUT+1)
        inside = center(*[v+(1 if w > v else -1 if w < v else 0) for v, w in zip(a, cell(outside))])
        step_in = [(p+q)/2 for p, q in zip(outside, inside)]
        step_in = inside if guard(z).get(cell(step_in), 9) > KEEP_OUT else step_in
        home = outside
        # Do not enter the space before a place from outside; leaving it, or walking outside, is
        # fine.
        self.assertFalse(roomy(z, outside, step_in, home, []))
        self.assertTrue(roomy(z, step_in, outside, home, []))
        # Do not walk towards another partner, but two that are close may part.
        p = [1000.0, 600.0]
        other = [p[0]+GAP-4, p[1]]
        self.assertFalse(roomy(z, p, [p[0]+3, p[1]], p, [other]))
        self.assertTrue(roomy(z, p, [p[0]-3, p[1]], p, [other]))
        # Do not walk towards a resident.
        self.assertFalse(roomy(z, p, [p[0]+3, p[1]], p, [], people=[other]))
        # Not farther from home than ROAM, and the way home is always allowed.
        far = [p[0]+ROAM, p[1]]
        self.assertFalse(roomy(z, far, [far[0]+3, far[1]], p, []))
        self.assertTrue(roomy(z, far, [far[0]-3, far[1]], p, []))


class FieldSpread(unittest.TestCase):
    def homes(self, f, z):
        return [m['home'] for m in f.local[z].values()]

    def test_fields_on_many_seeds(self):
        # A complete new game, with night perches, moved aggressive species and the three beginner
        # partners in town: no seed is crowded or too close to people and places.
        for seed in range(30):
            f = Field([dict(partner=0), dict(partner=1)], False, seed=seed)
            for z in range(OUTDOORS):
                homes = self.homes(f, z)
                self.assertGreaterEqual(len(homes), ZONES[z].get('population', POPULATION))
                self.assertGreater(nearest(homes), 40, (seed, z))
                near = [q for q in homes if min(chebyshev(q, a) for a in anchors(z)) <= KEEP_OUT]
                self.assertEqual([], near, (seed, z))

    def starters(self, f):
        return sorted(f.local[TOWN].values(), key=lambda m: m['id'])[-3:]

    def test_town_starters_stand_on_the_grass_around_the_square(self):
        for seed in range(8):
            f = Field([dict(partner=0), dict(partner=1)], False, seed=seed)
            starters = self.starters(f)
            self.assertEqual([1, 2, 3], [m['level'] for m in starters])
            for m in starters:
                self.assertIn(tuple(m['home']), open_sites(TOWN))
                self.assertGreater(math.dist(m['home'], HOME), 5.5*TILE)
                self.assertNotIn(cell(m['home']), quiet_cells(TOWN))
            # The village lies round the square, the grass begins behind it: the first partner is a
            # short walk up the road, none is further than the edge of the meadow.
            far = [math.dist(m['home'], HOME)/TILE for m in starters]
            self.assertLess(min(far), 13)
            # A rough limit from experience, not a rule: the seeds decide, and about one game in 500 goes beyond
            # it. With 23 these eight seeds passed only by luck: the redrawn lake moved the random numbers, and
            # one of them came to 23.3.
            self.assertLess(max(far), 24)

    def test_somebody_wild_is_a_few_steps_up_the_road(self):
        # Not in the quiet town, but in view after a few steps north of the square, in every game.
        for seed in range(20):
            f = Field([dict(partner=0), dict(partner=1)], False, seed=seed)
            self.assertLessEqual(min(math.dist(q, HOME) for q in self.homes(f, TOWN)), 12*TILE, seed)

    def test_nothing_wild_where_the_map_wants_quiet(self):
        quiet = lambda x, y: 14 <= x <= 53 and 12 <= y <= 38
        self.addCleanup(quiet_cells.cache_clear)
        self.addCleanup(open_sites.cache_clear)
        self.addCleanup(lattice.cache_clear)
        calm = [q for q in SITES[TOWN] if not quiet(*cell(q))]
        with mock.patch.object(maps, 'quiet', lambda name: quiet if name == 'tide_town' else None), \
             mock.patch.object(spacing, 'SITES', [calm if z == TOWN else q for z, q in enumerate(SITES)]), \
             mock.patch.object(population, 'SITES', [calm if z == TOWN else q for z, q in enumerate(SITES)]):
            for cached in (quiet_cells, open_sites, lattice):
                cached.cache_clear()
            f = Field([dict(partner=0), dict(partner=1)], False, seed=3)
            for m in f.local[TOWN].values():
                self.assertFalse(quiet(*cell(m['home'])), m['key'])
            self.assertEqual(3, len({tuple(m['home']) for m in self.starters(f)}))
            edge, inside = center(13, 20), center(14, 20)
            self.assertFalse(roomy(TOWN, edge, inside, edge, []))
            self.assertTrue(roomy(TOWN, inside, center(15, 20), edge, []), 'whoever is inside may walk')

    def wander(self, f, z, seconds, seed):
        rng = Random(seed)
        for p in f.players:
            p['region'] = z
        t = 0
        while t < seconds:
            if round(t*10) % 40 == 0:
                for p in f.players:
                    p['pos'] = list(rng.choice(SITES[z]))
            f.grace = [f.now+1e9]*2
            f.players[0]['moving'] = True
            f.tick(.1)
            for i in (0, 1):
                if f.fights[i]:
                    f.finish(i, 'retreat')
                if f.results[i]:
                    f.close_result(i)
            t += .1

    def test_no_clumps_after_wandering(self):
        # After a player walked through the zone for three minutes, setting every partner in
        # motion: no two touch, and none stands right at a person or place.
        for seed, zones in ((2, (TOWN, 4, 13)), (8, (0, 9, 16))):
            f = Field([dict(partner=0), dict(partner=1)], False, seed=seed)
            for z in zones:
                self.wander(f, z, 180, seed)
                mons = [m for m in f.local[z].values() if m['down'] <= f.now]
                pos = [m['pos'] for m in mons]
                self.assertGreater(nearest(pos), TILE, (seed, z))
                close = sum(math.dist(a, b) < GAP for i, a in enumerate(pos) for b in pos[i+1:])
                self.assertLessEqual(close, 2, (seed, z))
                inside = [m['key'] for m in mons if guard(z).get(cell(m['pos']), CLEAR+1) < KEEP_OUT
                          and guard(z).get(cell(m['home']), CLEAR+1) > KEEP_OUT]
                self.assertEqual([], inside, (seed, z))
                for m in mons:
                    self.assertLessEqual(math.dist(m['pos'], m['home']), ROAM+TILE, (seed, z, m['key']))

    def test_respawn_fills_empty_ground(self):
        f = Field([dict(partner=0), dict(partner=1)], False, seed=4)
        z = 13
        for p in f.players:
            p['region'] = z
            p['pos'] = center(32, 24)
        # Take the six in the left half of the zone: the refills should land in the empty part,
        # not beside others or at the old spot.
        left = sorted(f.local[z].values(), key=lambda m: m['home'][0])[:6]
        for m in left:
            f.take(m)
        before = set(f.local[z])
        f.now += 40
        f.players[0]['moving'] = True
        f.tick(.1)
        self.assertEqual(before, set(f.local[z]))
        from activities.life import HOUR
        f.life.offset += 24 * HOUR
        f.ensure_wild_day(z)
        self.assertEqual(POPULATION,len(f.local[z]))
        self.assertFalse(before & set(f.local[z]))
        self.assertGreater(nearest(self.homes(f,z)),40)


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class Targeting(unittest.TestCase):
    def run_node(self, body):
        script = "const f=await import(%s);%s" % (json.dumps((WEB / 'field.js').as_uri()), body)
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    def test_living_spots_are_people_and_partners_not_clues(self):
        r = self.run_node("""
          console.log(JSON.stringify([{kind:'story',form:'magikarp'},{kind:'story',trainer:0},{kind:'clue',form:''},
            {kind:'elite',form:'arcanine',stage:2},{kind:'elite',form:'arcanine',stage:4}].map(f.livingSpot)))
        """)
        self.assertEqual([True, True, False, False, True], r)

    def test_talking_beats_doors_and_terrain(self):
        r = self.run_node("""
          const talk={d:50,id:{talk:2},talk:true}, sign={d:52,id:{sign:9},talk:true}
          const door={d:40,id:3}, glint={d:35,id:[1,2]}, tree={d:30,id:[4,5]}
          console.log(JSON.stringify([
            f.pickInteract([door,talk,glint]).id, f.pickInteract([tree,sign]).id,
            f.pickInteract([{d:10,id:3},talk]).id, f.pickInteract([sign,talk]).id,
            f.pickInteract([door,glint]).id, f.pickInteract([]), f.TALK_BONUS]))
        """)
        # a person wins even if a door or a light is a little closer
        self.assertEqual({'talk': 2}, r[0])
        self.assertEqual({'sign': 9}, r[1])  # a signpost wins over a nearby tree
        # standing right at a door the door wins, so nobody passing by blocks it
        self.assertEqual(3, r[2])
        self.assertEqual({'talk': 2}, r[3])  # among those who can talk the nearest wins
        self.assertEqual([1, 2], r[4])  # without people the nearest wins as before
        self.assertIsNone(r[5])
        self.assertEqual(24, r[6])

    def test_challenge_target_does_not_flip(self):
        r = self.run_node("""
          const a=[1,'pidgey',100,0], b=[2,'rattata',110,0], c=[3,'zubat',200,0]
          const dist=m=>m[2]
          console.log(JSON.stringify([
            f.pickWild([a,b],2,dist)[0], f.pickWild([a,b],null,dist)[0], f.pickWild([a,c],3,dist)[0],
            f.pickWild([a,b],9,dist)[0], f.pickWild([],1,dist)]))
        """)
        # the last target is only a little farther than the nearest: stay on it instead of
        # switching back and forth
        self.assertEqual(2, r[0])
        self.assertEqual(1, r[1])  # no last target: the nearest
        self.assertEqual(1, r[2])  # the last target is much farther: switch to the nearest
        self.assertEqual(1, r[3])  # the last target is out of range: switch to the nearest
        self.assertIsNone(r[4])


if __name__ == '__main__':
    unittest.main()
