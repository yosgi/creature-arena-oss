"""Easter eggs in unusual situations: who stands where, who is missing, damaged or future saves."""
import dataclasses
import unittest
from unittest import mock

from sample_egg import SAMPLE
from stories import eggs
from test_eggs import MEADOW, X, Y, EggCase
from world.regions import Z, center


class Start(EggCase):
    def test_trainers_who_never_moved_have_no_direction_yet(self):
        mates = dataclasses.replace(SAMPLE, start='near', takes={**SAMPLE.takes, 'small': dataclasses.replace(
            SAMPLE.takes['small'], steps=(eggs.pose('mate', 'hop'), *SAMPLE.takes['small'].steps))})
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: mates}):
            self.give('charmander')
            self.f.egg_end() if self.f.egg_scene else None
            self.f.egg_near = [None, None]
            for p in self.f.players:
                p.pop('face', None)
            self.calm(self.f, 2)
            self.assertIn('mate', self.f.egg_scene['cast'])


class ByItself(EggCase):
    egg = dataclasses.replace(SAMPLE, start='near')

    def start(self, egg, *spots):
        self.enterContext(mock.patch.dict(eggs.TABLE, {SAMPLE.id: egg}))
        for p, at in zip(self.f.players, spots):
            p['pos'] = center(*at)
        self.f.egg_near = [None, None]

    def test_the_friends_partner_does_not_count_for_an_egg_of_ones_own(self):
        self.start(dataclasses.replace(self.egg, both=False), (X, Y+1), (X+3, Y+1))
        self.give('charmander', seat=1)
        self.assertIsNotNone(self.f.egg_hint[1])
        self.calm(self.f, 4)
        self.assertIsNone(self.f.egg_scene)
        self.assertIsNone(self.f.point_of(0))

    def test_a_friend_far_away_does_not_open_the_ordinary_dialogue(self):
        self.start(dataclasses.replace(self.egg, hint=14), (X, Y+1), (X+12, Y+1))
        self.give('charmander', seat=1)
        self.assertIsNotNone(self.f.egg_hint[1])
        self.calm(self.f, 4)
        self.assertIsNone(self.f.egg_scene)
        self.assertIsNone(self.f.point_of(0))


if __name__ == '__main__':
    unittest.main()
