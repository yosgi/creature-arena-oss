"""The misty woods: whatever the story and its people offer to press answers, in every state of scenes 12
and 13. The things of the map after the story are pressed in test_fog_woods_map_presses.py."""
import unittest

from presses import press_all
from stories.fog import BRIDGE, DITCH, HOLLOW, LEAD, PRINTS, WOODS
from stories.fog_data import TAG
from stories.fog_folk import FOLK
from test_fog_story import ready
from test_meadow_story import game

APART = dict(fog_started='1')
THIN = dict(APART, fog_heard_lead='0', fog_heard_granny='1', fog_thinned='1')
STATES = {
    'apart': (APART, ()),
    # (strays and tufts answer without a page: test_fog_apart.py)
    'waiting for the other': (dict(APART, fog_heard_lead='0'), ()),
    'waiting with a comb': (dict(APART, fog_heard_granny='0'), ()),
    'choice': (THIN, (BRIDGE,)),
    'straight on': (dict(THIN, fog_route='straight'), (LEAD,)),
    'the roots': (dict(THIN, fog_route='straight', fog_lead_gone='1'), (HOLLOW,)),
    'round about': (dict(THIN, fog_route='detour'), (PRINTS[0],)),
    'the ditch': (dict(THIN, fog_route='detour', fog_found0='1', fog_found1='1'), (DITCH,)),
    'first ending': (dict(THIN, fog_route='straight', fog_lead_gone='1', fog_fox='0', fog_combed='3', fog_end='straight'),
                     (LEAD, TAG, *FOLK)),
    'second ending': (dict(THIN, fog_route='detour', fog_found0='1', fog_found1='1', fog_fox='0', fog_combed='3',
                           fog_end='detour'), (BRIDGE, TAG, *FOLK)),
}


class EveryPress(unittest.TestCase):
    def test_every_state_of_the_story(self):
        for name, (flags, who) in STATES.items():
            with self.subTest(name):
                def make(solo):
                    f = game(solo)
                    ready(f)
                    f.flags.update(flags)
                    return f
                opened = press_all(self, make, (WOODS,), tour=(10, 22) if 'ending' in name else (10,))
                for key in who:
                    self.assertTrue(opened[key], f'{key} never answered')


if __name__ == '__main__':
    unittest.main()
