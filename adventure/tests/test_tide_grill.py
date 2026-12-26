"""Easter egg 1, the skewer stall on the quay of Tide town (stories/tide_grill.py)."""
import re
import unittest
from math import dist
from pathlib import Path
from unittest import mock

from activities.life import HOUR
from stories import eggs, tide_grill
from stories.tide_folk import fire
from stories.tide_grill import COOK, EGG, EGGS, STALL
from test_eggs import EggCase
from world.places import SPOTS
from world.regions import TILE, TOWN, center, clear


# Where the page draws the skewers of the big one (web/maps/tide_town_grill.js).
NEAR = [int(x) for x in re.search(r'const NEAR = \[(.*)\]', (Path(__file__).parents[1]/'web/maps/tide_town_grill.js').read_text(encoding='utf-8'))[1].split(',')]


class Grill(EggCase):
    egg = EGGS[0]

    def settle(self, f):
        super().settle(f)
        for i in (0, 1):
            f.players[i].update(region=TOWN, pos=center(32+i, 35), face=2)
        self.calm(f)

    def spot(self, seat=0):
        return next(s for s in self.f.view(seat)['trip']['spots'] if s['id'] == COOK)

    def begin(self, form):
        self.give(form)
        self.calm(self.f, 8)  # a new partner has just arrived
        self.press()
        self.assertIsNotNone(self.f.egg_scene, form)

    def test_without_fire_the_owner_only_complains(self):
        self.assertNotEqual('借个火', self.spot().get('verb'))
        self.press()
        self.assertIsNone(self.f.egg_scene)
        self.assertEqual(['摊主'], [row['speaker'] for row in self.f.actions(0)['dialogue']])

    def test_every_stage_has_its_own_scene(self):
        for form, take in (('charmander', 'small'), ('charmeleon', 'middle'), ('charizard', 'big')):
            with self.subTest(form):
                self.begin(form)
                self.assertEqual(take, self.f.egg_scene['take'])
                self.play(45)
                self.assertTrue(self.f.egg_seen(EGG, take))
                self.assertEqual('lit', self.f.egg_props['skewers.grill'][0])
                self.clear(self.f)
        self.assertEqual('hung', self.f.egg_props['skewers.apron'][0], 'the apron waits there')

    def test_the_button_asks_for_fire_when_a_partner_suits(self):
        self.give('charmander')
        self.calm(self.f, 8)
        self.assertEqual(('烤串摊', '借个火'), (self.spot()['label'], self.spot()['verb']))

    def test_the_whole_front_of_the_stall_is_in_reach(self):
        self.give('charmander')
        for x in (31, 32):
            with self.subTest(x=x):
                self.f.players[0]['pos'] = center(x, 35)
                self.calm(self.f, 8)
                self.press()
                self.assertIsNotNone(self.f.egg_scene)
                self.f.egg_scene = None

    def test_the_owner_remembers(self):
        def said():
            self.clear(self.f)
            self.calm(self.f, .2)
            self.f.party[0] = [0]
            self.f.sync_lead(0)
            self.f.players[0]['pos'] = center(31, 35)  # they step aside to watch; now up to the owner again
            self.press()
            words = self.f.actions(0)['dialogue'][0]['text']
            self.clear(self.f)
            return words
        lines = [said()]
        for form in ('charmander', 'charmeleon', 'charizard'):
            self.begin(form)
            self.play(45)
            lines.append(said())
        self.assertEqual(4, len(set(lines)), lines)

    def test_any_other_fire_partner_can_light_it_for_the_day(self):
        f = self.f
        f.players[0]['pos'] = center(31, 35)
        lit = lambda: ['light', '让伙伴点上'] in f.actions(0)['buttons']
        self.press()
        self.assertFalse(lit())  # Squirtle and the like only hear the complaint
        self.clear(f)
        self.give('growlithe')
        f.sky = '小雨'
        self.press()
        f.sky = '小雨'
        self.assertFalse(lit())
        self.clear(f)
        f.sky = '晴'
        self.press()
        f.sky = '晴'
        self.assertTrue(lit())
        had = f.life.bags[0].get('skewer', 0)
        f.act(0, 'resolve', [f.panel[0][1], 'light'])
        self.assertTrue(fire(f))
        self.assertEqual(had+1, f.life.bags[0]['skewer'])
        self.assertFalse(f.egg_seen(EGG), 'the scene with Charmander is still to come')
        self.clear(f)
        self.press()
        self.assertFalse(lit())
        self.assertIn('火旺着', f.actions(0)['dialogue'][0]['text'])
        f.life.offset += 24*HOUR
        self.assertFalse(fire(f), 'the wind of the next day')

    def test_a_charmander_is_not_asked_to_light_it_only(self):
        """The scene at the grill is its own: the button would only get in the way of it."""
        for form in ('charmander', 'charmeleon', 'charizard'):
            self.give('growlithe')
            f = self.f
            f.books[0][f.players[0]['slot']]['form'] = 'growlithe'
            self.assertTrue(tide_grill.can_light(f, 0))
            f.books[0][f.players[0]['slot']]['form'] = form
            self.assertFalse(tide_grill.can_light(f, 0), form)

    def test_the_owner_stands_at_the_fire(self):
        x, y = STALL
        self.assertEqual((TOWN, x-1, y), tuple(SPOTS[COOK][k] for k in 'zxy'))
        self.assertEqual((x-1, y), EGGS[0].local_at)
        self.assertEqual('east', EGGS[0].cast['cook'].face)
        self.assertEqual((x+.5, y), tuple(self.spot()['mark']), 'the outline lies on the grill')
        self.assertTrue(clear(center(x-1, y), TOWN))

    def test_charizard_turns_the_skewers_with_its_own_claw(self):
        """Straight from behind its wings hide the claws; each skewer is within reach of its arm."""
        for steps in (EGGS[0].takes['big'].steps, EGGS[0].takes['big'].short):
            faces, turned, at = '', 0, 0
            for step in eggs.flat(steps):
                at = step[2] if step[:2] == ('go', 'partner') else at
                faces = step[2] if step[:2] == ('face', 'partner') else faces
                if step[0] == 'prop' and step[2] in ('first', 'second', 'done'):
                    self.assertEqual('northeast', faces)
                    self.assertEqual(NEAR[turned], round(at*24+12)+14)
                    turned += 1
            self.assertEqual(3, turned)

    def make_room(self, *cells):
        """Both stand on these cells and the first one presses. Returns where they stand afterwards."""
        f = self.f
        f.egg_scene = None
        self.give('charizard')
        self.calm(f, 8)
        for n, spot in enumerate(cells):
            f.players[n].update(pos=center(*spot), face=4)
            f.paths[n] = []
        f.egg_log[EGG] = {}
        f.egg_days.clear()
        f.act(0, 'site', self.egg.key)
        self.assertIsNotNone(f.egg_scene)
        last = [p['pos'] for p in f.players]
        for _ in range(60):
            self.calm(f, .05)
            now = [p['pos'] for p in f.players]
            for a, b in zip(last, now):
                self.assertLess(dist(a, b), 12, 'they walk')
                self.assertTrue(clear(b, TOWN))
            last = now
        self.calm(f, 6)
        self.assertEqual(last, [p['pos'] for p in f.players], 'they stay there')
        return last

    def assertRoom(self, places):
        left, top, right, bottom = (v*TILE+TILE/2 for v in EGGS[0].front)
        for x, y in places:
            self.assertFalse(left <= x <= right and top <= y <= bottom, (x, y))
        self.assertGreater(dist(*places), TILE, 'side by side')

    def test_whoever_stands_in_front_steps_aside(self):
        for cells in (((31, 35), (32, 35)), ((32, 35), (31, 35)), ((32, 35), (33, 35)), ((30, 35), (31, 35)),
                      ((31, 35), (31, 35)), ((31, 35), (33, 35)), ((31, 35), (34, 35)), ((33, 35), (31, 35)),
                      ((30, 34), (32, 35))):
            with self.subTest(cells):
                self.assertRoom(self.make_room(*cells))

    def test_nobody_moves_who_is_not_in_the_way(self):
        cells = (33, 35), (34.2, 35)
        self.assertEqual([center(*q) for q in cells], self.make_room(*cells))

    def test_a_closed_side_leaves_the_other(self):
        shut = {(33, 35), (34, 35), (35, 35)}
        with mock.patch.object(type(self.f), 'walls', lambda f, i, z: shut):
            places = self.make_room((31, 35), (32, 35))
        self.assertRoom(places)
        self.assertLess(max(x for x, y in places), center(30, 35)[0])

    def test_a_resident_on_one_side_sends_them_to_the_other(self):
        resident = mock.Mock(z=TOWN, pos=center(34, 35))
        with mock.patch.object(self.f.life, 'residents', [resident]), mock.patch.object(self.f.life, 'tick'):
            self.f.players[0]['pos'], self.f.players[1]['pos'] = center(31, 35), center(32, 35)
            self.give('charizard')
            self.f.egg_begin(EGGS[0], 'big', 0, 0)
        self.assertEqual({tuple(center(29, 36)), tuple(center(28, 35))},
                         set(map(tuple, self.f.egg_scene['aside'].values())))

    def test_with_no_room_at_all_the_scene_plays_anyway(self):
        shut = {(33, 35), (28, 35), (29, 36)}
        with mock.patch.object(type(self.f), 'walls', lambda f, i, z: shut):
            self.make_room((31, 35), (32, 35))
        self.play(45)
        self.assertTrue(self.f.egg_seen(EGG, 'big'))

    def test_steering_is_stronger_than_making_room(self):
        self.give('charizard')
        self.calm(self.f, 8)
        self.f.players[0]['pos'] = center(31, 35)
        self.f.act(0, 'site', self.egg.key)
        for _ in range(8):
            self.f.act(0, 'axis', [-1, 0])
            self.calm(self.f, .1)
        self.assertLess(self.f.players[0]['pos'][0], center(31, 35)[0])
        self.assertNotIn(0, self.f.egg_scene['aside'])

    def walk_past(self, start, goal, before=0):
        """The friend walks by a tap on the ground while the first one presses. Returns the end of the way."""
        f = self.f
        self.give('charizard')
        self.calm(f, 8)
        for n, spot in ((0, (31, 35)), (1, start)):
            f.players[n]['pos'] = center(*spot)
            f.paths[n].clear()
        if before:  # already making room
            f.act(0, 'site', self.egg.key)
            self.calm(f, before)
            self.assertIn(1, f.egg_scene['aside'])
        f.act(1, 'move', list(center(*goal)))
        self.assertTrue(f.paths[1])
        if not before:
            self.calm(f, .1)
            f.act(0, 'site', self.egg.key)
        self.assertIsNotNone(f.egg_scene)
        self.calm(f, 6)
        return f.players[1]['pos']

    def test_a_friend_on_the_way_elsewhere_goes_on(self):
        if self.solo:
            self.skipTest('the companion only follows')
        for start, before in (((30, 35), 0), ((32, 35), .1)):
            with self.subTest(start):
                self.clear(self.f)
                self.f.egg_scene = None
                self.assertLess(dist(self.walk_past(start, (38, 35), before), center(38, 35)), 2)
                self.assertIsNotNone(self.f.egg_scene)
                self.assertNotIn(1, self.f.egg_scene['aside'])

    def test_a_friend_whose_way_ends_in_front_steps_aside(self):
        if self.solo:
            self.skipTest('the companion only follows')
        end = self.walk_past((30, 35), (32, 35))
        self.assertRoom([self.f.players[0]['pos'], end])

    def test_an_absent_friend_makes_room_as_well(self):
        if self.solo:
            self.skipTest('needs a friend')
        self.f.offline[1] = True
        for cells in (((32, 35), (31, 35)), ((31, 35), (32, 35)), ((33, 35), (31, 35)), ((30, 35), (31, 35))):
            with self.subTest(cells):
                self.assertRoom(self.make_room(*cells))

    def test_repeats_are_short(self):
        for take in EGGS[0].takes.values():
            self.assertLess(len(list(eggs.flat(take.short))), len(list(eggs.flat(take.steps))))


class GrillAlone(Grill):
    solo = True


if __name__ == '__main__':
    unittest.main()
