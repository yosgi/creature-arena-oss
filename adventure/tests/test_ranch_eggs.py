"""Easter eggs 3 and 4 on the ranch (stories/ranch_eggs.py), played to their end."""
import unittest

from activities.life import HOUR
from stories import eggs
from stories.ranch_life import (COUNTED, DOG, DOG_HOME, EGGS, EWE, FLOWN, KITE, KITE_KID, LETTER,
                                RANCH, REPLY, ROPE)
from test_eggs import EggCase
from world.places import SPOTS
from world.regions import center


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
        for hour, on in ((12, False), (17.2, True)):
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

    def test_beside_baitang_there_are_twelve(self):
        self.give('growlithe')
        self.f.flags.update({ROPE: '1', COUNTED: '1'})
        self.stand(DOG_HOME[0], DOG_HOME[1])
        self.assertIn('十二只，一只不少。', self.scene(DOG))
        self.assertTrue(self.f.egg_seen('count_sheep_home'))
        self.assertIsNotNone(self.f.nearest(0, EWE))

    def test_a_flying_partner_takes_the_letter(self):
        self.give('pidgeot')
        self.stand(39, 17)
        self.f.act(0, 'site', KITE_KID)  # without the letter there is nothing to carry
        self.assertIsNone(self.f.egg_scene)
        self.clear(self.f)
        self.f.flags[KITE] = '1'
        self.calm(self.f)
        self.scene(KITE_KID)
        self.assertTrue(self.f.flags[LETTER].startswith('bird:'))
        self.assertEqual('pidgeot', self.f.flags[FLOWN])
        # It is away: somebody else walks in front.
        self.assertNotEqual('pidgeot', self.f.players[0]['lead'])

    def test_a_later_letter_can_still_fly(self):
        self.give('pidgeot')
        self.f.flags.update({KITE: '1', LETTER: 'mail:%d' % self.f.life.day(self.f.now)})
        self.stand(39, 17)
        self.assertFalse(self.f.egg_open(eggs.TABLE['letter_bird']))  # the first is still on its way
        self.f.flags[REPLY] = '1'
        self.scene(KITE_KID)
        self.assertTrue(self.f.flags[LETTER].startswith('bird:'))
        self.assertNotIn(REPLY, self.f.flags)
        self.assertFalse(self.f.egg_open(eggs.TABLE['letter_bird']))

    def test_who_only_swims_or_runs_cannot_carry_it(self):
        who = eggs.TABLE['letter_bird'].who
        self.assertFalse({'gyarados', 'doduo', 'squirtle'} & set(who))
        self.assertIn('charizard', who)


if __name__ == '__main__':
    unittest.main()
