"""After the wind badge Lingye mentions the smell from the lake, once, and both hear it."""
import unittest

from test_pair_play import game
from stories.home_gyms import WIND_AFTER


class Site:
    def __init__(self, key, seats):
        self.site, self.seats = {'id': key}, seats


class WindAfter(unittest.TestCase):
    def test_told_once_and_only_after_a_win(self):
        from stories.home_gyms import after_battle
        f = game()
        for key, outcome in (('tide', 'A'), ('wind', 'B')):
            after_battle(f, Site(key, [0]), outcome)
            self.assertNotIn(WIND_AFTER, f.flags)
        f.results[0] = {'coins': 0}
        after_battle(f, Site('wind', [0]), 'A')
        self.assertTrue(f.results[0]['windStory'])
        self.assertTrue(all('不肯往东走' in str(f.log[i]) for i in (0, 1)))
        f.results[0] = None
        f.tide_open(0, WIND_AFTER)
        self.assertEqual('铃野', f.actions(0)['dialogue'][0]['speaker'])
        self.assertIn('味道不对', f.actions(0)['text'])
        f.results[0] = {'coins': 0}
        after_battle(f, Site('wind', [0]), 'A')
        self.assertNotIn('windStory', f.results[0])


if __name__ == '__main__':
    unittest.main()
