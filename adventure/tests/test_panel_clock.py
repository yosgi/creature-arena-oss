"""The words of an open panel stay as they are while the hour or the weather changes."""
import unittest

from activities.life import HOUR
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


if __name__ == '__main__':
    unittest.main()
