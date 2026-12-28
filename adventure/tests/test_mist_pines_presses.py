"""The Mist Pines and the old school: whatever one can press answers, at every hour and at each step of the story."""
import unittest

from presses import press_all
from stories.pines_folk import SHAN
from stories.school import (COUNTED, DONE, END, END_DAY, FOREST, FOUND, NORTH, NOTE, PLAYED, SCHOOL, START, STAY,
                            TOGETHER, TREE)
from test_meadow_story import game

FOUND_ALL = {START: '1', **dict.fromkeys(FOUND, '0')}
OVER = {**FOUND_ALL, PLAYED: 'A', COUNTED: '1', DONE: NOTE, END_DAY: -3}
STATES = {'quiet': {}, 'found': FOUND_ALL, 'together': {**OVER, END: TOGETHER, NORTH: '1'}, 'stay': {**OVER, END: STAY, NORTH: '1'}}
PLANS = (4, 7, 10, 12, 15, 18, 21)  # one hour of every plan of the day


class EveryPress(unittest.TestCase):
    """Before a merge run it with PRESSES=full."""

    def press(self, way, zones=(FOREST, SCHOOL), **how):
        def make(solo):
            f = game(solo)
            f.flags.update(STATES[way])
            return f
        return press_all(self, make, zones, tour=PLANS, **how)

    def test_after_the_three_finds(self):
        self.assertTrue(self.press('found')[SHAN])

    def test_going_home_together(self):
        self.assertTrue(self.press('together')[SHAN])

    def test_with_the_caretaker_and_the_children(self):
        opened = self.press('stay')
        self.assertTrue(opened[SHAN] and opened[TREE])


if __name__ == '__main__':
    unittest.main()
