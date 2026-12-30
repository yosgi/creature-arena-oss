"""Easter eggs 11 and 12 on North Wind Mountain (stories/north_eggs.py), played to their end."""
import unittest
from math import dist

from activities.life import HOUR
from field.together import AWAY
from stories import eggs
from stories.north_data import CHOICE, MATERIALS, SNOW, STUMP, TANG, TOLD
from stories.north_eggs import ARMS, EGGS, SHINES, SHORT, SNOWMEN, STOOL
from test_eggs import EggCase
from world.places import SPOTS
from world.regions import TILE, Z, cell, center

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

    def stand(self, key):
        x, y = SPOTS[key]['x'], SPOTS[key]['y']
        for i in (0, 1):
            self.f.players[i].update(region=WIND, pos=center(x-i, y-1 if key == SNOW else y+1))
        self.calm(self.f)
        self.clear(self.f)  # the news about the road has been read

    def scene(self, key):
        f, said = self.f, []
        f.act(0, 'site', key)
        self.assertIsNotNone(f.egg_scene, key)
        for _ in range(1600):
            if not f.egg_scene:
                return said
            said += [w['text'] for w in f.egg_scene['says'] if w.get('text') and w['text'] not in said]
            for w in f.egg_scene['says']:
                if w['who'] == TANG:  # she is in the picture with them, and not across the yard
                    self.assertLess(dist(f.egg_scene['cast'][TANG]['pos'], f.players[0]['pos']), 6*TILE)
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

    def test_tang_walks_back_afterwards_and_does_not_jump(self):
        self.give('sneasel')
        self.stand(SNOW)
        self.scene(SNOW)
        self.assertLess(self.f.north_folk_of(TANG)['pos'][1], 9*TILE)
        self.assertGreater(self.f.north_folk_of(TANG)['pos'][0], 40*TILE)
        self.calm(self.f, 12)
        self.assertEqual(self.f.north_folk_of(TANG)['goal'], cell(self.f.north_folk_of(TANG)['pos']))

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
        self.f.sky = '阵雨'
        self.f.n_folk.clear()
        self.assertFalse(self.f.egg_open(egg))


class OneRope(EggCase):
    """From the throw to the knot both see the bridge in one picture (north_rope_shared)."""
    def setUp(self):
        super().setUp()
        f = self.f
        f.flags.update(north_met=1, north_step='rope', **{key: '1' for key in MATERIALS})
        for i, at in enumerate(((32, 14), (34, 7))):
            f.players[i].update(region=WIND, pos=center(*at))
        self.calm(f, .1)
        self.assertEqual('rope', f.north_step())
        self.clear(f)
        f.north_throw(True)

    def shared(self):
        return self.f.view(0)['trip']['north'].get('shared')

    def test_it_ends_by_itself_and_moves_nobody(self):
        before, seconds = [list(p['pos']) for p in self.f.players], 0
        self.assertTrue(self.shared())
        while self.shared():
            self.calm(self.f, .05)
            seconds += .05
            self.assertLess(seconds, 5.2)
        self.assertEqual(before, [list(p['pos']) for p in self.f.players])

    def test_it_ends_at_once_when_a_friend_leaves(self):
        self.f.offline[1] = True
        self.assertFalse(self.shared())

    def test_it_ends_when_a_friend_puts_the_controller_down(self):
        f = self.f
        f.pressed_at[:] = [f.now, f.now]
        self.assertTrue(self.shared())
        f.pressed_at[1] = f.now-AWAY-1
        self.assertFalse(self.shared())
        f.pressed_at[1] = f.now
        self.assertTrue(self.shared())


if __name__ == '__main__':
    unittest.main()
