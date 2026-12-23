"""Pushing straight into a corner slides around it (field.movement.round_corner), so the stepped
boardwalk does not keep stopping the walker.
"""
import json
import math
import random
import re
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

from field.movement import round_corner, step_player
from rooms.session import Adventure
from world.regions import MAPS, PASSABLE, Z, clear

LAKE = Z('starfall_lake')


def steps(rows):
    """The steps of the boardwalk: free underfoot, water to the right, and free again diagonally
    below. Returns (column, row).
    """
    for y in range(1, len(rows)-2):
        for x in range(1, len(rows[0])-2):
            ok = lambda i, j: rows[j][i] in PASSABLE
            if ok(x, y) and not ok(x+1, y) and ok(x, y+1) and ok(x+1, y+1) and not ok(x, y-1):
                yield x, y


class RoundCorner(unittest.TestCase):
    def setUp(self):
        self.x, self.y = next(steps(MAPS[LAKE]['rows']))
        self.spot = [self.x*24+22, self.y*24+12]

    def test_slides_towards_the_open_side(self):
        x, y = self.spot
        self.assertGreater(round_corner(x, y, 5, 0, LAKE, ()), 0)
        # One step never moves farther than its own length, and nothing is changed when the way
        # ahead is free or the push is diagonal.
        self.assertLessEqual(round_corner(x, y, 5, 0, LAKE, ()), 5)
        self.assertEqual(0, round_corner(x-10, y, 5, 0, LAKE, ()))
        self.assertEqual(0, round_corner(x, y, 4, 4, LAKE, ()))
        self.assertEqual(0, round_corner(x, y, 0, 0, LAKE, ()))

    def test_never_leaves_the_walkable_ground(self):
        for z in (LAKE, Z('ranch'), Z('tide_town')):
            rows = MAPS[z]['rows']
            for j in range(len(rows)):
                for i in range(len(rows[0])):
                    if rows[j][i] not in PASSABLE: continue
                    for px, py in ((1, 1), (22, 22)):
                        x, y = i*24+px, j*24+py
                        for dx, dy in ((5, 0), (-5, 0), (0, 5), (0, -5)):
                            k = round_corner(x, y, dx, dy, z, ())
                            if k: self.assertTrue(clear([x, y+k] if dx else [x+k, y], z), (z, i, j, dx, dy))

    def test_walks_past_a_step_with_the_stick_only(self):
        game = Adventure()
        game.open_picker()
        game.choose(0, [0])
        game.choose(1, [1])
        f = game.field
        for i in (0, 1):
            f.act(i, 'dismiss', None)
        p = f.players[0]
        p.update(region=LAKE, pos=self.spot.copy())
        for _ in range(12):
            f.act(0, 'axis', [1, 0])
            f.tick(.05)
        self.assertGreater(p['pos'][0], (self.x+1)*24)
        self.assertTrue(clear(p['pos'], LAKE))


    def test_tilted_stick_is_never_pinned_beside_a_gap(self):
        # A touch stick is rarely pushed quite straight. Even a push tilted away from the gap has
        # to get through instead of stopping.
        rng = random.Random(3)
        for z in (LAKE, Z('ranch'), Z('tide_town'), Z('fog_harbor')):
            rows = MAPS[z]['rows']
            cells = [(i, j) for j, r in enumerate(rows) for i, t in enumerate(r) if t in PASSABLE]
            for tilt in (0, 6, 10, 15, 22.5):
                for _ in range(40):
                    i, j = rng.choice(cells)
                    x, y = i*24+rng.random()*23, j*24+rng.random()*23
                    a = math.radians(rng.choice((0, 90, 180, 270))+rng.choice((-1, 1))*tilt)
                    dx, dy, trail, slid = 6*math.cos(a), 6*math.sin(a), [], []
                    for _ in range(150):
                        slip = round_corner(x, y, dx, dy, z, ())
                        x, y = step_player(x, y, dx, dy, z, (), slip, True)
                        self.assertTrue(clear([x, y], z))
                        trail.append((x, y))
                        slid.append(bool(slip))
                    # Stopping is fine when there is no way on, but not sliding on the spot.
                    if math.dist(trail[-1], trail[-20]) < 3:
                        self.assertFalse(any(slid[-20:]), (z, i, j, tilt, trail[-1]))

    def test_pad_direction_step_is_covered(self):
        # A pad snaps to steps of 22.5 degrees. A slightly tilted push is one step off and has to
        # slide too.
        x, y = self.spot
        self.assertGreater(round_corner(x, y, 5*.92, 5*.38, LAKE, ()), 0)

    def test_tick_tells_the_stick_from_a_path(self):
        game = Adventure()
        game.open_picker()
        game.choose(0, [0])
        game.choose(1, [1])
        f = game.field
        for i in (0, 1):
            f.act(i, 'dismiss', None)
        f.players[0].update(region=LAKE, pos=self.spot.copy())
        with patch('field.walking.step_player', wraps=step_player) as step:
            f.act(0, 'axis', [1, 0])
            f.tick(.075)
            self.assertTrue(step.call_args.args[6])   # slip
            self.assertTrue(step.call_args.args[7])   # steering
            f.act(0, 'axis', [0, 0])
            x, y = f.players[0]['pos']
            f.paths[0] = [[x, y+20]]
            f.tick(.075)
            self.assertFalse(step.call_args.args[7])

    def test_facing_a_single_obstacle_stays_in_front_of_it(self):
        rows = MAPS[LAKE]['rows']
        i, j = next((i, j) for j in range(2, len(rows)-2) for i in range(2, len(rows[0])-2)
                    if all(rows[j+b][i+a] in PASSABLE for a in (-1, 0, 1) for b in (-1, 0, 1)))
        self.assertEqual(0, round_corner((i-1)*24+22, j*24+12, 5, 0, LAKE, {(i, j)}))


class TerrainWatchdog(unittest.TestCase):
    """The thread that draws terrain in the background is only given up when it really does not
    answer, not after the computer was asleep. Runs the original function from world.js.
    """
    def run_js(self, body):
        text = (Path(__file__).parents[1]/'web/world/terrain_chunks.js').read_text().replace('export ', '')
        parts = [re.search(p, text, re.S).group(0) for p in (r"function quitBakery.*?\n}\n", r"function askChunk.*?\n}\n", r"let frameAt=0\nfunction wakeBakery.*?\n}\n")]
        js = """let clock=0;const performance={now:()=>clock};console.warn=()=>{}
const side=8,recipe=()=>({}),posted=[],detail={forget(){}};let bakeId=0,baker={postMessage:m=>posted.push(m),terminate(){}}
const R={z:1,map:{rows:[]},asked:new Map()},regions=new Map([[1,R]])
""" + ''.join(parts) + body
        out = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    def test_silent_worker_is_dropped(self):
        r = self.run_js("for(clock=1;clock<7000;clock+=16){wakeBakery();if(baker)askChunk(R,0,0)}console.log(JSON.stringify([!!baker,posted.length,R.asked.size]))")
        self.assertEqual([False, 1, 0], r)

    def test_waking_from_sleep_keeps_it(self):
        r = self.run_js("clock=1;wakeBakery();askChunk(R,0,0);clock=60000;wakeBakery();askChunk(R,0,0);console.log(JSON.stringify([!!baker,posted.length]))")
        self.assertEqual([True, 1], r)


if __name__ == '__main__':
    unittest.main()
