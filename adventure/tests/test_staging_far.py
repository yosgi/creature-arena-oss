"""Both trainers are at the other end of the map when a scene of the story begins: they come over all the same, on foot,
riding, alone and for two, and one picture holds them with everybody who matters (field/staging.py)."""
import importlib.util
import json
import subprocess
import unittest
from math import dist
from pathlib import Path

from field.staging import fits, from_exits, main_part, union
from stories.bay_data import BAY, DOWN, FAREWELL, PARTING, RAINED
from stories.bay_scenes import STANDS
from stories.fog import FADE_CAST, HOME_CAST
from stories.lake import HER_BANK, HER_SHORE, LARGE, NETTED, TALL
from stories.lake_data import DRAGON_SPOT, DRAGON_SPOTS, MEN, NET_CELL
from world import north_map as nm
from world.boxes import creature, person
from world.regions import GATES, LAKE_ISLAND_CELLS, MAPS, TILE, cell, center, clear, neighbours, Z

SERVER = Path(__file__).resolve().parents[1]/'tools/stage/server.py'
STEP = .05
AFTERMATH_PAGES = DOWN, RAINED, PARTING, FAREWELL
NORTH = 32, 5  # where one comes back to the bay from the lake
# A scene of tools/stage -> what is shown on its map, whatever the story does before.
SCENES = {
    'bay-down': lambda f: {str(key): f.bay_cast(key) for key in STANDS},
    'lake_part': lambda f: {f'ampharos {at}': [creature(*at, *TALL)] for at in {DRAGON_SPOT, *DRAGON_SPOTS.values()}},
    'lake_men': lambda f: {'gives up': [creature(*NET_CELL, *NETTED), *(person(*at) for at in MEN)],
                           'net': [creature(*NET_CELL, *LARGE)], 'bank': [creature(*HER_BANK, *LARGE)],
                           'shore': [creature(*HER_SHORE, *LARGE)]},
    'fog-home1': lambda f: {'home': HOME_CAST},
    'fog-boss': lambda f: {'fade': FADE_CAST},
}


def stage(name, solo=False):
    spec = importlib.util.spec_from_file_location('stage_server', SERVER)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    s = module.Stage(dict(rooms={}))
    s.new(solo)
    s.scene(name)
    s.f.grace = [1e9, 1e9]
    return s.f


def ground(f, z):
    """All cells to which one can walk from an exit of the map."""
    walls, found = f.walls(0, z), []
    for g in GATES[z]:
        found += [q for q in neighbours(g['x'], g['y']) if clear(center(*q), z, walls)]
    seen = set(found)
    for node in found:
        for q in neighbours(*node):
            if q not in seen and clear(center(*q), z, walls):
                seen.add(q)
                found.append(q)
    return seen


def ends(cells):
    """The outermost of them in eight directions."""
    return {max(sorted(cells), key=lambda q: q[0]*a+q[1]*b) for a in (-1, 0, 1) for b in (-1, 0, 1) if a or b}


class FarAway(unittest.TestCase):
    maxDiff = None

    @staticmethod
    def beside(at, boxes):
        """Not at the edge of the picture: a camera that follows the creature alone still shows them."""
        a, b, c, d = union(boxes)
        return max(a-at[0], at[0]-c, b-at[1], at[1]-d) < 6*TILE

    def test_every_scene_with_a_place_fetches_them_from_everywhere(self):
        """No place in sight was found when both came from far: only the 700 cells next to them were looked at."""
        missing, tried = [], 0
        for name, casts in SCENES.items():
            for solo in (False, True):
                f = stage(name, solo)
                z, seats = f.players[0]['region'], (0,) if solo else (0, 1)
                land, rows = ground(f, z), MAPS[z]['rows']
                water = {(x, y) for y in range(1, len(rows)-1) for x in range(1, len(rows[0])-1)
                         if all(rows[y+b][x+a] == '~' for a in (-1, 0, 1) for b in (-1, 0, 1))}
                starts = [(at, None) for at in sorted(ends(land) | ({NORTH} if z == BAY else set()))]
                starts += [(at, 'rapidash') for at in sorted(ends(land))[:2]] + [(at, 'lapras') for at in sorted(ends(water))]
                for key, boxes in casts(f).items():
                    for at, form in starts:
                        for n in (0, 1):  # alone, the companion stands in the picture as well: she speaks
                            f.players[n].update(pos=[center(*at)[0]+4*n, center(*at)[1]], ride=form and dict(
                                form=form, seat=n, z=z, ph='ride', v=0, at=list(center(*at)), since=0))
                            if not form:
                                f.players[n].pop('ride')
                            f.panel[n] = None
                        if fits([*map(main_part, boxes), *map(f.hero_box, (0, 1))]):
                            continue  # in the picture already, so nobody is moved, nor taken off a mount
                        f.bring_all(seats, boxes)
                        tried += 1
                        where = [p['pos'] for p in f.players]
                        good = (fits([*map(main_part, boxes), *map(f.hero_box, (0, 1))])
                                and all(cell(p) in land and clear(p, z, f.walls(0, z)) for p in where)
                                and dist(*where) >= 24
                                and (dist(center(*at), where[0]) < 5*TILE or all(self.beside(p, boxes) for p in where))
                                and not any(p.get('ride') for p in f.players))
                        if not good:
                            missing.append((name, key, 'solo' if solo else 'two', at, form, [cell(p) for p in where]))
        self.assertGreater(tried, 300)
        self.assertEqual([], missing, f'{len(missing)} of {tried}')

    def test_nobody_is_set_down_where_they_cannot_walk_away(self):
        """One got off on the island in the lake: the friend who is fetched stays on the shore."""
        f = stage('lake_men')
        z = f.players[0]['region']
        home, tried = from_exits(z), 0
        isle = [at for at in sorted(LAKE_ISLAND_CELLS) if clear(center(*at), z, f.walls(0, z)) and at not in home]
        self.assertTrue(isle)
        for key, boxes in SCENES['lake_men'](f).items():
            for at in isle:
                for n in (0, 1):
                    f.players[n].update(pos=center(*at))
                    f.players[1-n].update(pos=center(34, 7))
                    f.panel = [None, None]
                    f.bring_all([0, 1], boxes)
                    self.assertTrue(cell(f.players[1-n]['pos']) in home, (key, at, n, cell(f.players[1-n]['pos'])))
                    tried += 1
        self.assertGreater(tried, 20)
        for at in isle:
            f.players[0]['pos'], f.players[1]['pos'] = center(*at), center(34, 7)
            f.come_over(0)
            self.assertTrue(cell(f.players[1]['pos']) in home, at)

    def test_after_a_battle_everybody_is_on_their_own_side_of_the_gorge(self):
        """The friend appeared on this side out of thin air. The way round is long, but there is one."""
        f = stage('lake_men')
        f.panel, z = [None, None], Z('north_wind')
        for i in (0, 1):
            for a, b in ((nm.SOUTH, nm.NORTH), (nm.NORTH, nm.SOUTH)):
                f.players[i].update(region=z, pos=center(*a))
                f.players[1-i].update(region=z, pos=center(*b))
                f.come_over(i)
                self.assertEqual(center(*b), list(f.players[1-i]['pos']))
        f.players[0]['pos'], f.players[1]['pos'] = center(*nm.SOUTH), center(32, 30)
        f.come_over(0)  # on the same side one comes, however far it is
        self.assertLess(dist(*(p['pos'] for p in f.players)), 4*TILE)

    def test_whoever_comes_does_not_stand_on_the_one_who_stays(self):
        f = stage('lake_men')
        z = f.players[0]['region']
        boxes = SCENES['lake_men'](f)['gives up']
        f.players[0]['pos'] = center(8, 24)
        f.bring_all([0], boxes)
        taken = list(f.players[0]['pos'])  # the place they are given when nobody else is there
        for first in (0, 1):
            f.players[first].update(region=z, pos=center(8, 24))
            f.players[1-first].update(region=z, pos=list(taken))
            f.bring(first, boxes)
            self.assertGreaterEqual(dist(f.players[0]['pos'], f.players[1]['pos']), 24, first)

    def test_the_end_of_the_bay_is_seen_from_its_north_entrance(self):
        """As it was played: both come back by the canal while Gyarados lies at the pier."""
        for solo in (False, True):
            with self.subTest(solo=solo):
                f = stage('bay-down', solo)
                seats = (0,) if solo else (0, 1)
                for n in (0, 1):
                    f.players[n]['pos'] = [center(*NORTH)[0]+4*n, center(*NORTH)[1]]
                seen, told = set(), [[], []]
                f.notice = lambda i, text, *a, real=f.notice, **k: (told[i].append(str(text)), real(i, text, *a, **k))[1]
                for _ in range(int(240/STEP)):
                    f.tick(STEP)
                    for n in seats:
                        f.pressed_at[n] = f.now
                        view, panel = f.stage_view(n), f.panel[n]
                        if view:
                            seen.add(panel[0] if panel else f.bay_scene['kind'])
                            self.assertTrue(fits([*map(main_part, view['boxes']), *map(f.hero_box, (0, 1))]),
                                            (panel, [cell(p['pos']) for p in f.players]))
                        if panel and panel[0] in AFTERMATH_PAGES[:-1]:
                            f.act(n, 'dismiss', panel[1])
                    if AFTERMATH_PAGES[-1] in seen:
                        break
                self.assertLessEqual({*AFTERMATH_PAGES, 'plank', 'part'}, seen)
                for n in seats:
                    self.assertTrue(any('赶' in text for text in told[n]), told)  # nobody is moved without a word


    def test_whoever_is_moved_far_sees_the_picture_fade_in(self):
        """All was painted there already, so it jumped from one place to the other without a word."""
        code = """
const A = await import('%s'), out = []
for (const seat of [0, 1]) A.curtain(seat, 'bay', 1, 0, false, 1)
out.push(A.curtain(0, 'bay', 1, 0, false, 9), A.curtain(1, 'bay', 1, 0, false, 9))
for (const t of [10, 10.16, 11]) for (const seat of [0, 1]) out.push(Math.round(A.curtain(seat, 'bay', 1, 10, false, t)*10)/10)
console.log(JSON.stringify(out))
""" % (SERVER.parents[2]/'web/world/arrival.js').as_uri()
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-1500:])
        self.assertEqual([0, 0, 1, 1, .5, .5, 0, 0], json.loads(out.stdout))


if __name__ == '__main__':
    unittest.main()
