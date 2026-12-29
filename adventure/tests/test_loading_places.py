"""Maps and rooms are redrawn, and saves are older than that: whoever was saved where something stands now can walk out
after loading, alone and for two, outdoors and in rooms (skills.py unstick). No map is named: a new one is in it at once."""
import tempfile
import unittest
from unittest import mock

from field.wild import Field
from presses import FULL
from stories import school as sc
from test_saves import read, restored, room, write
from test_story_goes_on import COURSES
from world.regions import GATES, MAPS, OUTDOORS, REGION_IDS, Z, cell, center

EVERY = 1 if FULL else 5  # outdoors one cell of so many that have no way out; in rooms each of them


def shut_in(z, free):
    """Cells of this map without a way out, walls included."""
    cells = [(x, y) for y, row in enumerate(MAPS[z]['rows']) for x in range(len(row)) if (x, y) not in free]
    return cells[::EVERY if z < OUTDOORS else 1]


class Cells(unittest.TestCase):
    def frees(self, f, z):
        for p in f.players:
            p.update(region=z, pos=[0, 0])
            p.pop('ride', None)
        free, doors = f.way_out(0, z), {(g['x'], g['y']) for g in GATES[z]}
        with mock.patch.object(type(f), 'way_out', lambda *a: free):  # the same for all these cells
            for at in shut_in(z, free):
                for p in f.players:
                    p['pos'] = list(center(*at))
                f.unstick()
                here = {cell(p['pos']) for p in f.players}
                self.assertEqual(2, len(here), at)
                self.assertLessEqual(here, free-doors, at)

    def test_every_map_and_room_of_a_new_game(self):
        f = Field([dict(partner=0, name='a'), dict(partner=1, name='b')], False, seed=1)
        for z in range(len(MAPS)):
            with self.subTest(REGION_IDS[z]):
                self.frees(f, z)

    def test_every_step_of_the_stories(self):
        """A story closes bridges, doors and fences."""
        for name, course in COURSES.items():
            for step, make in course.states.items():
                f = make(False)
                with self.subTest(name, step=step):
                    self.frees(f, f.players[0]['region'])

    def test_nobody_starts_inside_somebody(self):
        f, some = Field([dict(partner=0, name='a'), dict(partner=1, name='b')], False, seed=1), 0
        for z in range(len(MAPS)):
            for at in sorted(f.people_cells(z)):
                some += 1
                for p in f.players:
                    p.update(region=z, pos=list(center(*at)))
                f.unstick()
                here = [cell(p['pos']) for p in f.players]
                self.assertNotEqual(*here, (REGION_IDS[z], at))
                for i in (0, 1):
                    self.assertNotIn(here[i], f.people_cells(z), (REGION_IDS[z], at))
                    self.assertIn(here[i], f.way_out(i, z), (REGION_IDS[z], at))
        self.assertGreater(some, 10)

    def test_whoever_can_walk_out_stays_where_they_were(self):
        f = Field([dict(partner=0, name='a'), dict(partner=1, name='b')], False, seed=1)
        for z in range(len(MAPS)):
            for at in sorted(f.way_out(0, z)-f.people_cells(z))[::40]:
                pos = [v+3.5 for v in center(*at)]
                for p in f.players:
                    p.update(region=z, pos=list(pos))
                f.unstick()
                self.assertEqual([pos, pos], [p['pos'] for p in f.players], REGION_IDS[z])


class Saves(unittest.TestCase):
    def loads(self, region, *cells, solo=False, **more):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            r.save()
            v = read(r.path)
            v['solo'] = solo
            for p, at in zip(v['players'], cells):
                p.update(region=region, pos=list(center(*at)), **more)
            write(r.path, v)
            return restored(r.path).game.field

    def test_the_old_school_with_its_new_furniture(self):
        z = Z('room.old_school')
        for solo in (True, False):
            for at in ((8, 14), *sorted(sc.FURNITURE)[::9]):
                with self.subTest(solo=solo, at=at):
                    f = self.loads('room.old_school', at, at, solo=solo)
                    here = [cell(p['pos']) for p in f.players]
                    self.assertNotEqual(*here)
                    for i in (0, 1):
                        self.assertEqual(z, f.players[i]['region'])
                        self.assertIn(here[i], f.way_out(i, z))
                        self.assertLess(max(abs(a-b) for a, b in zip(here[i], at)), 6, 'not far away')

    def test_by_board_into_something_new(self):
        """A ride on land is not on the water: it does not stay in a wall, and one gets off."""
        z = Z('mist_pines')
        f = Field([dict(partner=0, name='a'), dict(partner=1, name='b')], False, seed=1)
        at = next(q for q in shut_in(z, f.way_out(0, z)) if min(q) > 8)
        for p in f.players:
            p.update(region=z, pos=list(center(*at)))
        f.players[0]['ride'] = dict(kind='board', at=list(center(*at)), seat=0)
        with mock.patch.object(type(f), 'steed_kind', lambda self, ride: bool(ride)):
            f.unstick()
        self.assertNotIn('ride', f.players[0])
        self.assertIn(cell(f.players[0]['pos']), f.way_out(0, z))


if __name__ == '__main__':
    unittest.main()
