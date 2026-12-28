"""Easter eggs 11 and 12 on North Wind Mountain (stories/north_eggs.py), played to their end."""
import unittest

from activities.life import HOUR
from stories import eggs
from stories.north_data import CHOICE, SNOW, STUMP, TOLD
from stories.north_eggs import ARMS, EGGS, SHINES, SHORT, SNOWMEN, STOOL
from test_eggs import EggCase
from world.places import SPOTS
from world.regions import Z, center

WIND = Z('north_wind')


class NorthEggs(EggCase):
    def setUp(self):
        super().setUp()
        eggs.TABLE.clear()
        eggs.TABLE.update({egg.id: egg for egg in EGGS})
        self.f.flags['north_met'] = 1

    def after(self, hour=15):
        self.f.flags.update({'bridge': '1', CHOICE: 'stay', TOLD: 1, 'north_step': 'done'})
        self.f.sky = '晴'
        self.f.life.offset += (hour-self.f.life.hour(self.f.now)) % 24*HOUR
        self.f.n_folk.clear()
        self.f.order_told = self.f.order_stage()  # the news about the road came before

    def stand(self, key):
        x, y = SPOTS[key]['x'], SPOTS[key]['y']
        for i in (0, 1):
            self.f.players[i].update(region=WIND, pos=center(x-i, y-1 if key == SNOW else y+1))
        self.calm(self.f)

    def scene(self, key):
        f, said = self.f, []
        f.act(0, 'site', key)
        self.assertIsNotNone(f.egg_scene, key)
        for _ in range(1600):
            if not f.egg_scene:
                return said
            said += [w['text'] for w in f.egg_scene['says'] if w.get('text') and w['text'] not in said]
            self.calm(f, .05)
        self.fail('The scene does not end')

    def test_fire_makes_one_shorter_until_the_next_morning(self):
        self.give('charmander')
        self.stand(SNOW)
        self.scene(SNOW)
        self.assertTrue(self.f.egg_seen(SNOWMEN, 'fire'))
        self.assertTrue(self.f.north_egg_view()['short'])
        self.f.life.offset += 24*HOUR
        self.assertFalse(self.f.north_egg_view()['short'])

    def test_ice_lets_one_shine_for_ever(self):
        self.give('sneasel')
        self.stand(SNOW)
        self.scene(SNOW)
        self.assertTrue(self.f.egg_seen(SNOWMEN, 'ice'))
        self.assertIn(SHINES, self.f.flags)
        self.f.life.offset += 72*HOUR
        self.assertTrue(self.f.north_egg_view()['shines'])
        self.assertNotIn(SHORT, self.f.flags)

    def test_the_three_of_the_family_at_the_stump(self):
        for form, take in (('machop', 'small'), ('machoke', 'middle'), ('machamp', 'big')):
            self.after()
            self.give(form)
            self.stand(STUMP)
            self.scene(STUMP)
            self.assertTrue(self.f.egg_seen(ARMS, take), form)
            self.assertEqual(take == 'big', STOOL in self.f.flags)
            self.assertNotIn('arms', self.f.north_egg_view())
            self.clear(self.f)

    def test_nobody_wrestles_before_the_bridge_at_night_or_in_the_snow(self):
        egg = eggs.TABLE[ARMS]
        self.assertFalse(self.f.egg_open(egg))
        self.after()
        self.assertTrue(self.f.egg_open(egg))
        self.after(22)
        self.assertFalse(self.f.egg_open(egg))
        self.after()
        self.f.sky = '大雨'
        self.f.n_folk.clear()
        self.assertFalse(self.f.egg_open(egg))


if __name__ == '__main__':
    unittest.main()
