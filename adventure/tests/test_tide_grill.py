"""Easter egg 1, the skewer stall on the quay of Tide town (stories/tide_grill.py)."""
import re
import unittest
from pathlib import Path

from stories import eggs
from stories.tide_grill import COOK, EGG, EGGS, STALL
from test_eggs import EggCase
from world.places import SPOTS
from world.regions import TOWN, center, clear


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

    def test_repeats_are_short(self):
        for take in EGGS[0].takes.values():
            self.assertLess(len(list(eggs.flat(take.short))), len(list(eggs.flat(take.steps))))


class GrillAlone(Grill):
    solo = True


if __name__ == '__main__':
    unittest.main()
