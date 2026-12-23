"""Timed presses: what the server accepts from a page, and what it remembers of a trainer.
The rules themselves are tested in tests/battle/test_timed_press.gd.
"""
import unittest

from battle import timing
from battle.bridge import Match
from field.wild import Field
from stories import registry  # noqa: F401  (registers the places of the stories)
from world.regions import HOME


def fight(solo=False):
    field = Field([dict(partner=0), dict(partner=1)], solo, seed=7)
    for i in range(2):
        field.players[i].update(pos=HOME.copy(), slot=0)
    target = field.spawn(field.players[0]['region'], HOME.copy(), 'mareep')
    field.start(0, target)
    return field, field.fights[0]


class Press(unittest.TestCase):
    def test_only_a_well_formed_press_is_passed_on(self):
        self.assertEqual(dict(prompt=3, off=-.05), timing.clean(dict(prompt=3, off=-.05, more=1)))
        for value in (None, 3, 'x', [], {}, dict(prompt=3), dict(off=0), dict(prompt='3', off=0),
                      dict(prompt=True, off=0), dict(prompt=0, off=0), dict(prompt=1 << 40, off=0),
                      dict(prompt=3, off='0'), dict(prompt=3, off=float('nan')),
                      dict(prompt=3, off=float('inf')), dict(prompt=3, off=11),
                      dict(prompt=3, off=False)):
            self.assertIsNone(timing.clean(value), value)

    def test_one_press_per_seat_and_step_and_none_before_or_after_the_battle(self):
        match = Match([['charmander'], ['squirtle']], False, opponents=[], gates=[[], []])
        press = dict(prompt=1, off=0)
        match.action(0, 'timing', press)
        self.assertEqual([], match.presses)
        match.meta['count'] = 0
        for _ in range(3):
            match.action(0, 'timing', press)
        match.action(1, 'timing', press)
        self.assertEqual([dict(seat=0, prompt=1, off=0), dict(seat=1, prompt=1, off=0)],
                         match.presses)
        self.assertEqual([], match.inbox)
        match.presses = []
        match.winner = 'A'
        match.action(0, 'timing', press)
        self.assertEqual([], match.presses)

    def test_a_battle_passes_presses_to_its_own_seat(self):
        field, battle = fight()
        battle.game.meta['count'] = 0
        field.act(0, 'timing', dict(prompt=1, off=.01))
        self.assertEqual([dict(seat=0, prompt=1, off=.01)], battle.game.presses)
        field.act(1, 'timing', dict(prompt=1, off=.01))
        self.assertEqual(1, len(battle.game.presses))


class Trainer(unittest.TestCase):
    def test_setting_and_experience_reach_the_referee(self):
        field, battle = fight()
        timing.prepare(field, battle)
        self.assertEqual(dict(mode='on', known=False), battle.game.timing[0])
        field.act(0, 'timingMode', 'wide')
        battle.game.timed = [0]
        timing.settle(field, battle)
        self.assertTrue(field.want_save)
        timing.prepare(field, battle)
        self.assertEqual(dict(mode='wide', known=True), battle.game.timing[0])
        self.assertNotIn('timed', field.players[1])

    def test_unknown_settings_are_ignored(self):
        field, _ = fight()
        for value in ('fast', None, 1, ['on']):
            field.act(0, 'timingMode', value)
        self.assertNotIn('timing', field.players[0])

    def test_a_report_for_an_empty_seat_is_ignored(self):
        field, battle = fight()
        battle.game.timed = [1]
        timing.settle(field, battle)
        self.assertNotIn('timed', field.players[1])


if __name__ == '__main__':
    unittest.main()
