"""The words of an open panel stay as they are while the hour or the weather changes."""
import unittest
from unittest import mock

from activities.life import HOUR
from stories.lake import FIRST, LAPRAS, NET, SHORE
from stories.lake_stage import SWUM
from stories.ranch_life import DOG, KITE_KID, RANCH
from test_pair_play import game
from world.places import SPOTS
from world.regions import center


class PanelClock(unittest.TestCase):
    def setUp(self):
        self.f = game()
        self.f.panel = [None, None]
        self.f.words = [[], []]

    def hour(self, hour):
        life = self.f.life
        life.offset += (hour-life.hour(self.f.now)) % 24*HOUR

    def open(self, key):
        s = SPOTS[key]
        for i in (0, 1):
            self.f.players[i].update(region=RANCH, pos=center(s['x']-i, s['y']+1))
        self.f.act(0, 'site', key)
        for _ in range(40):
            if self.f.panel[0]:
                break
            self.f.tick(.05)
        self.assertEqual(key, self.f.panel[0][0])
        return self.f.point_of(0)

    def close(self):
        for i in (0, 1):
            self.f.act(i, 'dismiss', None)

    def test_the_hour_changes_while_somebody_reads(self):
        self.hour(16.99)
        first = self.open(DOG)
        self.f.tick(.05)
        for _ in range(20):
            self.f.tick(.05)
        self.assertGreater(self.f.life.hour(self.f.now), 17)  # the world goes on
        self.assertEqual(first['text'], self.f.point_of(0)['text'])
        self.assertEqual(first['text'], self.f.point_of(1)['text'])
        self.close()
        self.assertNotEqual(first['text'], self.open(DOG)['text'])

    def test_it_begins_to_rain_while_somebody_reads(self):
        self.hour(10)
        first = self.open(KITE_KID)
        self.f.sky = '小雨'
        self.assertEqual(first['text'], self.f.point_of(0)['text'])
        self.assertEqual('小雨', self.f.sky)
        self.close()
        self.f.sky = '小雨'
        self.assertNotEqual(first['text'], self.open(KITE_KID)['text'])

    def stand(self, key, hour, sky):
        s = SPOTS[key]
        self.f.players[0].update(region=s['z'], pos=center(s['x'], s['y']+1))
        self.f.players[1].update(region=RANCH)
        self.hour(hour)
        self.f.sky, self.f.notices[0] = sky, None
        self.f.inspect(0, key)
        self.assertEqual(key, self.f.panel[0] and self.f.panel[0][0])
        return self.f.actions(0)

    def press(self, cmd):
        self.f.act(0, 'resolve', [self.f.panel[0][1], cmd])
        self.assertIsNone(self.f.panel[0])
        return self.f.notices[0] and self.f.notices[0][1]

    def lapras_waits(self):
        """Lapras at the boardwalk, before it travels with the team."""
        self.f.tide_story['active'] = True
        self.f.flags.update({FIRST: '1', NET: '1', SWUM: '1', LAPRAS: '1'})
        self.enterContext(mock.patch.object(type(self.f), 'lake_sails', lambda f: False))

    def test_the_rain_stops_before_the_ride_is_pressed(self):
        self.lapras_waits()
        self.assertIn('ride', dict(self.stand(SHORE, 12, '小雨')['buttons']))
        self.f.sky = '晴'
        self.assertIn('ride', dict(self.f.actions(0)['buttons']))  # it still stands on the screen
        self.assertIn('雨停了', self.press('ride'))
        self.assertIsNone(self.f.lake_rides[0])
        self.stand(SHORE, 12, '小雨')
        self.press('ride')
        self.assertTrue(self.f.lake_rides[0])

    def test_every_button_that_goes_by_hour_or_sky_says_why_it_is_gone(self):
        f = self.f
        f.tide_story['active'] = True
        f.flags.update({FIRST: '1', NET: '1', LAPRAS: '1', 'school': '1', 'spring': '1', 'bay': '1', 'road': '1'})
        for key, cmd, before, after, why in (
                ('mew', 'fight', (1, '晴'), (8, '晴'), '天亮了'),
                ('ho-oh', 'fight', (8, '晴'), (13, '晴'), '时间过了')):
            with self.subTest(key):
                buttons = dict(self.stand(key, *before)['buttons'])
                self.assertIn(cmd, buttons)
                f.sky = after[1]
                self.hour(after[0])
                self.assertIn(why, self.press(cmd))
                self.assertIsNone(f.fights[0])

    def test_suicune_stays_when_the_rain_stops(self):
        """It stands on its island until it comes along (lake_visible), so the button still does what it says."""
        f = self.f
        f.tide_story['active'] = True
        f.flags.update({FIRST: '1', NET: '1', LAPRAS: '1'})
        self.assertIn('fight', dict(self.stand('suicune', 12, '小雨')['buttons']))
        f.sky = '晴'
        self.assertIsNone(self.press('fight'))
        self.assertTrue(f.fights[0])

    def test_a_place_that_is_gone_says_so_too(self):
        """The faceless one keeps its button in the panel, but it only stands there in the mist."""
        f = self.f
        self.hour(12)
        f.sky = '薄雾'
        key = f.ch4_face_now()
        with mock.patch.object(type(f), 'nearest', lambda f, i, k: k == key == f.ch4_face_now() and SPOTS[k] or None):
            f.players[0].update(region=SPOTS[key]['z'], pos=center(SPOTS[key]['x'], SPOTS[key]['y']+1))
            f.tide_open(0, key)
            self.assertIn('watch', dict(f.actions(0)['buttons']))
            f.sky = '晴'
            self.assertIn('雾散了', self.press('watch'))

    def test_the_friend_who_listens_hears_why(self):
        f = self.f
        self.lapras_waits()
        self.stand(SHORE, 12, '小雨')
        f.players[1].update(region=f.players[0]['region'], pos=list(f.players[0]['pos']))
        f.tick_dialogue()
        self.assertEqual(0, f.listen[1])
        f.sky, f.notices[1] = '晴', None
        f.act(1, 'resolve', [f.panel[1][1], 'ride'])
        self.assertIn('雨停了', f.notices[1][1])


if __name__ == '__main__':
    unittest.main()
