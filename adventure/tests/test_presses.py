"""The helper presses.py itself: a mistake put into the game on purpose has to be found, wherever it
is. Every one of these once stayed unseen. Windmill Meadow is only the example."""
import logging
import unittest
from unittest import mock

import presses
from presses import press_all
from stories.meadow_data import MEADOW
from test_meadow_story import game

FOUR = (9, 12, 15, 19)  # one round for each way to play, and for each sky
AWAKE = dict(road='1', road_method='flute', mead_flour='-5', mead_told='1')


def boom(*args, **kwargs):
    raise KeyError('mutant')


class Mistakes(unittest.TestCase):
    def setUp(self):
        self.enterContext(mock.patch.object(presses, 'FULL', False))

    def find(self, name, change=boom, flags=(), tour=FOUR, thing=None):
        """Press all with Field.<name> changed; the report has to name the thing pressed."""
        def make(solo):
            f = game(solo)
            f.flags.update(dict(flags), meadow_met='1')
            return f
        with mock.patch.object(type(game()), name, change):
            with self.assertRaises(AssertionError) as found:
                press_all(self, make, (MEADOW,), tour=tour)
        self.assertIn('mutant', str(found.exception))
        names = [key[0] for key in self.presses.broken]
        self.assertTrue(any(name.startswith(thing or '') for name in names), names)
        return self.presses

    def only(self, name, when):
        """The method as it was, broken only when when(field, ...) holds."""
        old = getattr(type(game()), name)
        return lambda f, *args: boom() if when(f, *args) else old(f, *args)

    # ---- The six of the review ----
    def test_a_button_inside_a_talk(self):
        self.find('folk_resolve', thing='mead_')

    def test_a_choice_of_a_story_page(self):
        self.find('road_solve', thing='road')

    def test_a_song_of_the_right_partner(self):
        self.find('sing', flags=AWAKE, thing='mead_sing')

    def test_what_comes_after_the_answer(self):
        self.find('mead_wear', thing='mead_')

    def test_words_of_one_weather(self):
        self.find('folk_rows', self.only('folk_rows', lambda f, *_: f.sky == '阵雨'), thing='mead_')

    def test_words_heard_only_alone(self):
        self.find('folk_rows', self.only('folk_rows', lambda f, *_: f.solo), thing='mead_')

    # ---- More places where one can hide ----
    def test_seconds_after_the_answer(self):
        def late(f, dt):
            """Breaks four seconds after somebody was given a sheaf or a bird."""
            if any(f.mead_head):
                f.mutant_since = getattr(f, 'mutant_since', f.now)
                if f.now > f.mutant_since+4:
                    boom()
            return old(f, dt)
        old = type(game()).tick_meadow
        self.find('tick_meadow', late, thing='mead_')

    def test_after_a_lost_battle(self):
        self.find('road_after_trial', self.only('road_after_trial', lambda f, trial, won: won == 'B'), thing='road')

    def test_the_last_page_of_a_talk(self):
        found = self.find('close_road_result', thing='road')
        self.assertTrue(any(len(where) > 2 for where, _ in found.first.values()))

    def test_a_mistake_that_the_server_only_logs(self):
        def quiet(f, *args):
            try:
                boom()
            except KeyError:
                logging.exception('hidden')
        self.find('_use_skill', quiet, tour=range(6), thing='skill:')

    def test_doors_water_rides_and_wild_partners(self):
        with mock.patch.multiple(type(game()), cross=boom, steed_up=boom, try_wild=boom):
            found = self.find('reply', tour=range(6), thing='duel')
        names = {name.split(':')[0] for name, _ in found.broken}
        self.assertLessEqual({'door', 'ride', 'wild', 'duel'}, names)


if __name__ == '__main__':
    unittest.main()
