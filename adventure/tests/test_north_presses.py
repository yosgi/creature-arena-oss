"""North Wind Mountain and its two rooms: whatever one can press answers, at every hour and in every weather."""
import unittest

from presses import press_all
from stories.north_data import MATERIALS
from test_north_story import WIND, finish_gather, make
from world.regions import Z

ROOMS = Z('room.north_shed'), Z('room.north_home')
PLANS = (2, 7, 10, 15, 17, 19, 22)  # one hour of every plan of the day
DONE = {'north_met': 1, 'north_nest': 1, 'bridge': '1', 'north_choice': 'stay', 'north_told': 1, 'north_day': 0,
        'north_step': 'done'}


class EveryPress(unittest.TestCase):
    """Before a merge run it with PRESSES=full."""

    def press(self, change, tour=PLANS):
        def fresh(solo):
            f = make(solo)
            change(f)
            return f
        return press_all(self, fresh, (WIND, *ROOMS), tour=tour)

    def test_before_the_bridge(self):
        self.press(lambda f: None)

    def test_with_everything_at_the_bridge(self):
        self.press(finish_gather, tour=(9, 22))

    def test_afterwards(self):
        def after(f):
            finish_gather(f)
            f.flags.update(DONE)
        opened = self.press(after, tour=range(24))
        for who in ('north_mubo', 'north_tang', 'north_mom', *MATERIALS):
            self.assertTrue(opened[who], f'{who} never spoke')


if __name__ == '__main__':
    unittest.main()
