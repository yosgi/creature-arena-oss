"""Around everything on the first six maps that is painted larger than its cell: whoever stands right in front of
the picture and looks at it has a button, a press at it is answered, and it takes no button from somebody or
something nearer. The code of the page and the host together, in the scenes of the stage (tools/stage)."""
import importlib.util
import math
import pickle
import shutil
import unittest
from pathlib import Path

from presses import FULL
from test_fog_weezing_presses import STEP, run, signs
from test_mounts import give
from test_shown_is_done import Page
from world.regions import MAPS, center, clear, route

SERVER = Path(__file__).resolve().parents[1]/'tools/stage/server.py'
PLAIN = ('fish', 'tree', 'rock', 'lava')  # never instead of somebody one looks at
NEAR = 18  # pixels between the feet and the picture
WIDE = {'boss': 50, 'legend': 50}  # how wide they are painted (web/world/place_size.js), others 34
OWN = {'bay': 128, 'fog_lead': 50}
SCENES = {
    'snorlax': ('road',), 'snorlax_met': ('road',), 'after_fight': ('road',), 'after_bread': ('road',),
    'after_flute': ('road',), 'up_fight': ('road',), 'up_bread': ('road',), 'up_flute': ('road',),
    'bay-refuge': ('bay_west', 'bay_mast', 'bay_east'), 'bay-ready': ('bay',), 'bay-evening': ('bay', 'bay_carp'),
    'fog-boss': ('fog_lead',), 'fog-hollow': ('fog_hollow',),
    'island': ('suicune',),
    'ranch-expose': ('ranch_sheep', 'farm_dog', 'farm_ewe'), 'tide-morning': ('lamplight',),
}


def stage(name):
    spec = importlib.util.spec_from_file_location('stage_server', SERVER)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    s = module.Stage(dict(rooms={}))
    s.new()
    if name == 'island':
        s.scene('lake_free')
        s.f.flags['lake_lapras'] = '1'
        s.f.sky = '小雨'
        for i in (0, 1):  # without Lapras nobody stays there
            give(s.f, i, 'lapras')
        s.at('starfall_lake', 33, 14)
    else:
        s.scene(name)
    s.quiet()
    run(s.f, 9 if name.startswith('tide') else .5)  # they write their letters first
    s.quiet()
    s.f.title_until = [0, 0]
    for z, near in enumerate(s.f.local):  # a wild one that happens to be there would take the key
        for k in list(near):
            s.f.wild.pop(k, None)
        s.f.local[z].clear()
    return s.f


# Swims off the shore on purpose, so nobody stands close to it: how far away its button still has to be there.
AFLOAT = {'bay_carp': 72}


def box(s):
    """Where it is painted, on the ground."""
    if s.get('body'):
        return s['body']
    x, y = center(s['x'], s['y'])
    x, y, half = s.get('px') or x, s.get('py') or y, OWN.get(s['id'], WIDE.get(s['kind'], 34))/2
    return [x-half, y-12, x+half, y+2]


def looks(at, face, target):
    dx, dy = target[0]-at[0], target[1]-at[1]
    d, a = math.hypot(dx, dy), face*math.pi/4
    return d > 2 and (-math.sin(a)*dx+math.cos(a)*dy)/d >= .64


def before(f, z, body, near=None):
    """(place, face, whether it is right in front) all around it, wherever one can walk to."""
    start, reached = f.players[0]['pos'], {}
    walls, (a, b, c, d) = f.walls(0, z), body
    rows = MAPS[z]['rows']
    for y in range(max(0, int(b//24)-3), min(len(rows), int(d//24)+4)):
        for x in range(max(0, int(a//24)-3), min(len(rows[0]), int(c//24)+4)):
            for dx, dy in ((0, 0), (-11, 0), (11, 0), (0, -11), (0, 11)):
                at = [center(x, y)[0]+dx, center(x, y)[1]+dy]
                if not clear(at, z, walls):
                    continue
                if (x, y) not in reached:
                    reached[x, y] = math.dist(start, at) < 24 or bool(route(start, at, z, travel=True, blocked=walls))
                if not reached[x, y]:
                    continue
                edge = [min(max(at[0], a), c), min(max(at[1], b), d)]
                gap = math.dist(at, edge)
                for face in (0, 2, 4, 6):
                    # Both the edge before the feet and its middle: at a corner one may look past it.
                    yield at, face, 2 < gap < (near or NEAR) and looks(at, face, edge) and looks(at, face, [(a+c)/2, (b+d)/2])


@unittest.skipUnless(shutil.which('node'), 'runs the code of the page, which needs node')
class BigOnes(unittest.TestCase):
    maxDiff = None

    def test_a_button_right_in_front(self):
        page = Page()
        self.addCleanup(page.close)
        n_case = tried = 0
        seen = {}
        bare, silent, taken = [], [], []
        for name, keys in SCENES.items():
            f = stage(name)
            z = f.players[0]['region']
            if name == 'island':
                f.players[0]['pos'] = list(center(33, 14))
            away = list(f.players[0]['pos'])
            blob = pickle.dumps(f, -1)
            for key in keys:
                spot = next((s for s in f.spots_for(0, z) if s['id'] == key), None)
                self.assertIsNotNone(spot, (name, key))
                for at, face, right in list(before(f, z, box(spot), AFLOAT.get(key))):
                    n_case += 1
                    if not FULL and not right and n_case % 5:
                        continue
                    f.players[1]['pos'] = list(away)
                    f.players[0].update(pos=list(at), face=face)
                    now = self.look(page, f, away)
                    case = name, key, [round(v/24, 1) for v in at], face
                    if right:
                        tried += 1
                        seen[name, key] = seen.get((name, key), 0)+1
                        if now['primary'] not in ('interact', 'challenge') or now['kind'] in PLAIN and now['primary'] == 'interact':
                            bare.append((*case, now['primary'], now['kind']))
                    if spot.get('body'):
                        self.nothing_lost(page, f, away, now, case, taken)
                    if right and now['sent'] == ['site', key] and (FULL or tried % 3 == 0):
                        g = pickle.loads(blob)
                        g.players[0].update(pos=list(at), face=face)
                        g.players[1]['pos'] = list(away)
                        g.tick(STEP)
                        was = signs(g, 0)
                        g.act(0, *now['sent'])
                        if signs(g, 0) == was and not run(g, 3, lambda: signs(g, 0) != was):
                            silent.append(case)
        self.assertEqual([], bare[:20])
        self.assertEqual([], silent[:20])
        self.assertEqual([], taken[:20])
        self.assertGreater(tried, 200)
        self.assertEqual([], [(n, k) for n, keys in SCENES.items() for k in keys if seen.get((n, k), 0) < 4])

    def look(self, page, f, away):
        """First from elsewhere, so that the key keeps nothing from the place before."""
        here, f.players[0]['pos'] = f.players[0]['pos'], list(away)
        page.look(f, 0)
        f.players[0]['pos'] = here
        return page.look(f, 0)

    def nothing_lost(self, page, f, away, now, case, taken):
        """Without its size the key showed something else that is there to be used: it still does."""
        real = f.spots_for
        f.spots_for = lambda i, z: [{k: v for k, v in s.items() if k != 'body'} for s in real(i, z)]
        try:
            was = self.look(page, f, away)
        finally:
            del f.spots_for
        if was['primary'] == 'interact' and was['kind'] not in PLAIN and was['sent'] != now['sent']:
            taken.append((*case, was['sent'], now['sent']))


if __name__ == '__main__':
    unittest.main()
