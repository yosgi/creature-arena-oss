"""Easter eggs 3 and 4 on the ranch (stories/ranch_eggs.py), played to their end."""
import unittest

from activities.life import HOUR
from stories import eggs
from stories.ranch_life import COUNTED, DOG, DOG_HOME, EGGS, EWE, RANCH, ROPE
from test_eggs import EggCase
from world.places import SPOTS
from world.regions import Z, center


class RanchEggs(EggCase):
    def setUp(self):
        super().setUp()
        eggs.TABLE.clear()
        eggs.TABLE.update({egg.id: egg for egg in EGGS})

    def stand(self, x, y):
        for i in (0, 1):
            self.f.players[i].update(region=RANCH, pos=center(x-i, y+1))
        self.calm(self.f)

    def scene(self, key):
        """Press at the place and watch to the end. Returns every line that was said."""
        f, said = self.f, []
        f.act(0, 'site', key)
        self.assertIsNotNone(f.egg_scene, key)
        for _ in range(1200):
            if not f.egg_scene:
                return said
            said += [w['text'] for w in f.egg_scene['says'] if w.get('text') and w['text'] not in said]
            self.calm(f, .05)
        self.fail('The scene does not end')

    def test_two_heads_count_to_twelve(self):
        spot = SPOTS[DOG]
        for form, take in (('growlithe', 'small'), ('arcanine', 'big')):
            self.give(form)
            self.stand(spot['x'], spot['y'])
            self.assertIn('……十二。', self.scene(DOG))
            self.assertTrue(self.f.egg_seen('count_sheep', take))
            self.clear(self.f)
        self.assertNotIn(COUNTED, self.f.flags)  # the story itself is still open

    def test_they_count_again_every_evening_but_not_at_noon(self):
        self.give('growlithe')
        self.stand(13, 25)
        self.scene(DOG)
        egg = eggs.TABLE['count_sheep']
        for hour, on in ((12, False), (2, False), (17.2, True)):
            now = (self.f.life.offset+self.f.now)/HOUR
            self.f.life.offset += ((hour-now) % 24+24)*HOUR
            self.assertEqual(on, self.f.egg_open(egg), hour)

    def test_with_the_strap_in_the_bag_the_story_goes_first(self):
        self.give('growlithe')
        self.f.flags[ROPE] = '1'
        self.stand(13, 25)
        self.f.act(0, 'site', DOG)
        self.assertIsNone(self.f.egg_scene)
        self.assertEqual(DOG, self.f.panel[0][0])

    def test_nobody_counts_when_no_sheep_goes_by(self):
        self.give('growlithe')
        self.stand(13, 25)
        for flags in ({}, {ROPE: '1', COUNTED: '1'}):
            self.f.flags.update(flags)
            egg = eggs.TABLE['count_sheep_home' if flags else 'count_sheep']
            for hour, on in ((2, False), (12, True)):
                self.f.life.offset += (hour-self.f.life.hour(self.f.now)) % 24*HOUR
                self.assertEqual(on, self.f.egg_open(egg), (hour, flags))

    def test_a_friend_elsewhere_does_not_bring_the_counting_back(self):
        self.give('growlithe')
        self.stand(13, 25)
        self.scene(DOG)
        self.clear(self.f)
        self.give('arcanine', seat=1)
        self.assertTrue(self.f.egg_open(eggs.TABLE['count_sheep']))  # the big one has not counted yet
        self.f.players[1]['region'] = Z('tide_town')
        self.assertFalse(self.f.egg_open(eggs.TABLE['count_sheep']))

    def test_beside_baitang_there_are_twelve(self):
        self.give('growlithe')
        self.f.flags.update({ROPE: '1', COUNTED: '1'})
        self.stand(DOG_HOME[0], DOG_HOME[1])
        self.assertIn('十二只，一只不少。', self.scene(DOG))
        self.assertTrue(self.f.egg_seen('count_sheep_home'))
        self.assertIsNotNone(self.f.nearest(0, EWE))

    def test_who_only_swims_or_runs_cannot_carry_it(self):
        who = eggs.TABLE['letter_bird'].who
        self.assertFalse({'gyarados', 'doduo', 'squirtle'} & set(who))
        self.assertIn('charizard', who)


if __name__ == '__main__':
    unittest.main()
