"""Everything the map of the Misty Woods offers to press answers, at every hour and in every weather.
The people and scenes of the woods are pressed in test_fog_woods_presses.py."""
import unittest

from presses import press_all
from stories.fog import WOODS
from world.regions import Z
from test_fog_story import ready
from test_meadow_story import game


class EveryPress(unittest.TestCase):
    def test_after_the_story(self):
        def make(solo):
            f = game(solo)
            ready(f)
            f.flags.update(fog_started='1', fog_heard_lead='0', fog_heard_granny='1', fog_thinned='1',
                           fog_route='detour', fog_found0='1', fog_found1='1', fog_fox='0', fog_end='detour')
            return f
        press_all(self, make, (WOODS, Z('room.fog_halt')), tour=(4, 8, 12, 15, 19, 22))


if __name__ == '__main__':
    unittest.main()
