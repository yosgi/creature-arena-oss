"""Before a key moment trainers and partners walk aside (field/beside.py, web/world/aside.js)."""
import dataclasses
import json
import shutil
import subprocess
import unittest
from math import dist
from pathlib import Path
from unittest import mock

from field.beside import MOVES, PATIENCE, covers, in_way
from stories import registry
from test_story_for_both import Two
from world.boxes import Aside, person, way
from world.regions import MAPS, OUTDOORS, TILE, cell, center, clear

WEB = Path(__file__).resolve().parents[1]/'web'
KEY = next(k for k, once in registry.ONCE.items() if once.both and k == 'tide_departure')
STEP = .05


def open_ground():
    """(map, cell) with free ground for four cells around it."""
    return next((z, x, y) for z in range(OUTDOORS) for y in range(6, len(MAPS[z]['rows'])-6)
                for x in range(6, len(MAPS[z]['rows'][0])-6)
                if all(clear(center(x+a, y+b), z) for a in range(-4, 5) for b in range(-4, 5)))


PLAIN, X, Y = open_ground()
ELSEWHERE = next(z for z in range(OUTDOORS) if z != PLAIN)


class Moving(Two):
    def setUp(self):
        self.start()
        self.x, self.y = X, Y

    def put(self, *places):
        for i, (a, b) in enumerate(places):
            self.f.players[i].update(region=PLAIN, pos=list(center(self.x+a, self.y+b)), moving=False)
            self.f.paths[i], self.f.turn[i], self.f.stood[i] = [], None, ([0, 0], 0)
            self.f.players[i].pop('ride', None)
        self.f.asides, self.f.sides, self.f.sent = {}, {}, {}

    def at(self, i):
        a, b = cell(self.f.players[i]['pos'])
        return a-self.x, b-self.y

    def scene(self, aside, seconds=PATIENCE+1):
        """Asks in every step, as a scene does; the seconds until it could go on."""
        for n in range(round(seconds/STEP)):
            if self.f.make_way('scene', PLAIN, aside):
                return n*STEP
            self.f.tick(STEP)
        self.fail('it waits for ever')


class Speaker(Moving):
    def setUp(self):
        super().setUp()
        self.aside = Aside(beside=person(self.x, self.y))
        once = dataclasses.replace(registry.ONCE[KEY], cast=None, first=None, still=None, near=None, aside=lambda f, i: self.aside)
        patch = mock.patch.dict(registry.ONCE, {KEY: once})
        patch.start()
        self.addCleanup(patch.stop)

    def opens(self, seconds=3):
        self.f.tide_open(0, KEY)
        self.tick(seconds, reads=())

    def well(self, i):
        self.assertFalse(in_way(self.f.players[i]['pos'], self.aside), self.at(i))
        self.assertLessEqual(abs(self.at(i)[1]), 1)

    def test_two_go_to_his_two_sides_and_the_page_stays_open(self):
        for places in (((0, 1), (0, 2)), ((1, 2), (0, 1)), ((0, 1), (-1, 1)), ((0, -1), (0, 1))):
            with self.subTest(places):
                self.again()
                self.put(*places)
                self.opens()
                self.assertEqual([KEY, KEY], [p and p[0] for p in self.f.panel])
                for i in (0, 1):
                    self.well(i)
                self.assertGreaterEqual(dist(*(p['pos'] for p in self.f.players)), TILE)
                self.assertIn(self.f.players[0]['face'], (1, 2, 3, 5, 6, 7), 'looks at him, from the side')

    def test_nobody_goes_where_the_friend_is_just_going(self):
        """Something else had sent the friend there: both ended on one cell."""
        self.put((1, 2), (0, 1))
        self.f.turn_aside(0, [center(self.x-1, self.y)], None)
        self.f.make_way(KEY, PLAIN, self.aside)
        for _ in range(60):
            self.f.tick(STEP)
            self.f.make_way(KEY, PLAIN, self.aside)
        self.assertEqual((-1, 0), self.at(0))
        self.well(1)
        self.assertGreaterEqual(dist(*(p['pos'] for p in self.f.players)), TILE)

    def test_whoever_stands_well_stays(self):
        self.put((-1, 0), (2, 1))
        self.opens()
        self.assertEqual([(-1, 0), (2, 1)], [self.at(0), self.at(1)])

    def test_alone_the_companion_walks_as_well_and_stays_there(self):
        self.f.solo = True
        self.put((0, 1), (0, 2))
        self.opens(4)
        for i in (0, 1):
            self.well(i)
        self.assertNotEqual(self.at(0), self.at(1))
        here = self.at(1)
        self.tick(2, reads=())
        self.assertEqual(here, self.at(1))

    def test_the_place_somebody_was_led_to_counts_only_on_that_map(self):
        self.put((0, 1), (0, 2))
        self.opens()
        self.assertTrue(self.f.led_by(0, KEY))
        self.f.players[0]['region'] = ELSEWHERE  # the same pixels on another map
        self.assertFalse(self.f.led_by(0, KEY))

    def test_nobody_is_sent_more_often_than_the_limit(self):
        self.put((0, 1), (0, 2))
        self.opens()
        for _ in range(MOVES+3):  # whatever puts them in the way again
            self.f.players[0]['pos'] = list(center(self.x, self.y+1))
            self.tick(2, reads=())
        self.assertEqual((0, 1), self.at(0), 'then they are left where they are')
        self.assertEqual(MOVES, self.f.sent[0, KEY][0])

    def test_a_friend_on_another_map_is_left_alone(self):
        self.put((0, 1), (0, 2))
        self.f.players[1].update(region=ELSEWHERE)
        was = list(self.f.players[1]['pos'])
        self.opens()
        self.well(0)
        self.assertEqual((ELSEWHERE, was), (self.f.players[1]['region'], self.f.players[1]['pos']))

    def test_a_friend_who_comes_back_on_the_way_reads_it_too(self):
        self.put((0, 1), (0, 2))
        self.f.set_presence([True, False])
        self.f.tide_open(0, KEY)
        self.tick(.5, reads=(0,))
        self.f.set_presence([False, False])
        self.tick(PATIENCE)
        self.assertEqual([1, 1], self.count(KEY))

    def test_no_free_place_changes_nothing(self):
        self.put((0, 1), (3, 0))
        around = frozenset((self.x+a, self.y+b) for a in range(-3, 4) for b in range(-3, 4))-{(self.x, self.y+1)}
        with mock.patch.object(type(self.f), 'walls', lambda *a: around):
            self.opens()
        self.assertEqual((0, 1), self.at(0))
        self.assertEqual(KEY, self.f.panel[0][0])


class Ways(Moving):
    def setUp(self):
        super().setUp()
        x, y = self.x, self.y
        self.aside = Aside(ways=[way((x, y-3), (x, y+3))])

    def test_both_leave_the_way_and_the_scene_waits_for_them(self):
        self.put((0, 0), (0, 1))
        self.assertGreater(self.scene(self.aside), .1)
        for i in (0, 1):
            self.assertFalse(in_way(self.f.players[i]['pos'], self.aside))

    def test_it_goes_on_at_once_when_nobody_is_there(self):
        self.put((2, 0), (-2, 1))
        self.assertEqual(0, self.scene(self.aside))
        self.assertEqual([(2, 0), (-2, 1)], [self.at(0), self.at(1)])

    def test_a_rider_gets_off_and_walks(self):
        self.put((0, 0), (3, 1))
        self.f.players[0]['ride'] = dict(kind='board')
        with mock.patch.object(type(self.f), 'steed_kind', lambda *a: None):
            self.scene(self.aside)
        self.assertFalse(self.f.players[0].get('ride'))
        self.assertFalse(in_way(self.f.players[0]['pos'], self.aside))

    def test_whoever_walks_by_themselves_or_reads_something_is_left_alone(self):
        for busy in ('stick', 'page', 'result'):
            with self.subTest(busy):
                self.put((0, 0), (3, 1))
                self.f.axis[0] = [0, 0, 1e9] if busy == 'stick' else None
                self.f.panel[0] = ('other', 99) if busy == 'page' else None
                self.f.results[0] = dict(id=1) if busy == 'result' else None
                self.assertEqual(0, self.scene(self.aside))
                self.assertFalse(self.f.turn[0])
                self.f.panel[0] = self.f.results[0] = self.f.axis[0] = None

    def test_nobody_can_hold_it_up_for_ever(self):
        self.put((0, 0), (3, 1))
        with mock.patch.object(type(self.f), 'tick_players', lambda *a: None):
            self.assertLessEqual(self.scene(self.aside, PATIENCE+2), PATIENCE+.1)

    def test_the_page_hears_what_to_keep_free_and_only_so_long(self):
        self.put((0, 0), (3, 1))
        self.f.make_way('scene', PLAIN, self.aside)
        self.f.tick(STEP)
        self.assertEqual(1, len(self.f.trip_view(0)['clear'][1]))
        self.f.players[1]['region'] = ELSEWHERE
        self.assertIsNone(self.f.trip_view(1)['clear'])
        json.dumps(self.f.trip_view(0)['clear'])
        self.f.now += 2
        self.f.tick(STEP)
        self.assertIsNone(self.f.trip_view(0)['clear'])


class Faces(unittest.TestCase):
    def test_who_hides_whom(self):
        him = person(10, 10)
        for at, hides in (((10, 11), True), ((10, 10), True), ((9, 10), False), ((11, 10), False), ((10, 12), False), ((11, 11), False)):
            self.assertEqual(hides, covers(center(*at), him), at)

    def test_a_hat_hides_from_the_lower_edge_of_a_cell_as_well(self):
        """People do not stop in the middle of cells. One 13 pixels lower still has their hat in the face of the other."""
        him, (x, y) = person(10, 10), center(10, 10)
        self.assertEqual([True, True, True, False, False], [covers([x, y+low], him) for low in (11, 24, 37, 46, 48)])

    def test_everybody_still_finds_a_place_in_every_scene(self):
        """What a head hides grew; the place in the cell two below somebody is as good as before."""
        for u in range(5, 9):
            self.assertFalse(covers(center(u, 12), person(u, 10)))


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class Partners(unittest.TestCase):
    def test_they_leave_the_face_and_the_way(self):
        done = subprocess.run(['node', '--input-type=module', '-e', """
          const m=await import(%s), out=[], free=()=>true, owner=[228,252], him=[238,218,266,260]
          const walker=pos=>({pos,trail:[[...owner]],length:20,face:0,walkPhase:0,idlePhase:0,wide:0})
          const run=(seat,clear,from)=>{ const k=m.kept(clear,owner); let f=walker(from)
            for(let n=0;n<240;n++) f=m.step(seat,k.at,owner,false,f,[],k.near,free,1/60)||f
            return f.pos }
          const face=run(0,[[him],[]],[252,270]), line=run(1,[[],[[[252,120],[252,360]]]],[252,262])
          console.log(JSON.stringify([face,line,m.kept(null,owner),m.kept([[[900,900,930,940]],[]],owner)]))""" % json.dumps(
            (WEB/'world/aside.js').as_uri())], capture_output=True, text=True, timeout=60)
        self.assertEqual('', done.stderr)
        face, line, nothing, far = json.loads(done.stdout)
        self.assertGreaterEqual(abs(face[0]-252), 22, face)
        self.assertGreaterEqual(abs(line[0]-252), 18, line)
        self.assertEqual([None, None], [nothing, far])


if __name__ == '__main__':
    unittest.main()
