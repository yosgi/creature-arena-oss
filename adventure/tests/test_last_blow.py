"""The last blow, the fall and the cheer are seen before a battle closes, in the field as in a gym."""
import re
import unittest
from unittest import mock

from battle.bridge import ENDING, PROJECT, Match
from battle.encounter import Encounter, member
from battle.trials import Trial
from creatures.field_data import unit
from field.wild import Field
from world.places import SPOTS

STEP = .075


def over(winner, reason):
    """The last step of a match, as the referee reports it."""
    async def advance(match):
        match.take(dict(winner=winner, packets=[dict(
            side='player', events=[dict(type='battle_ended', reason=reason)],
            state=dict(active={}, units={}, terrain='neutral'))]))
    return mock.patch.object(Match, 'advance', advance)


class LastBlow(unittest.IsolatedAsyncioTestCase):
    def wild(self):
        partner = member('charmander', 5, 0)
        return Encounter(partner, member('pidgey', 5, 0), [unit(partner)])

    def trial(self):
        field = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], True, seed=5)
        return Trial(field, 0, SPOTS['bay'], False)

    async def seconds(self, fight, winner, reason, press=False):
        fight.game.meta.update(loaded=[True, True], mounted=[True, True])
        with over(winner, reason):
            for n in range(200):
                outcome = await fight.tick(None)
                if outcome:
                    return outcome, n * STEP
                if press:
                    fight.act(0, 'retreat', None)
        self.fail('The battle never closed')

    async def test_a_knockout_is_seen_to_the_end(self):
        for fight, winner, outcome in ((self.wild(), 'A', 'victory'), (self.wild(), 'B', 'loss'),
                                       (self.trial(), 'A', 'A'), (self.trial(), 'B', 'B')):
            with self.subTest(fight=type(fight).__name__, winner=winner):
                told, after = await self.seconds(fight, winner, 'knockout')
                self.assertEqual(outcome, told)
                self.assertAlmostEqual(ENDING, after, delta=STEP)

    async def test_nobody_leaves_a_battle_that_is_decided(self):
        for fight, outcome in ((self.wild(), 'loss'), (self.trial(), 'B')):
            with self.subTest(fight=type(fight).__name__):
                self.assertEqual(outcome, (await self.seconds(fight, 'B', 'knockout', press=True))[0])

    async def test_other_ends_do_not_wait_for_a_fall(self):
        for fight in (self.wild(), self.trial()):
            with self.subTest(fight=type(fight).__name__):
                self.assertLess((await self.seconds(fight, 'A', 'time_limit'))[1], .6)

    def test_the_page_has_time_for_the_whole_ending(self):
        ending = (PROJECT / 'scripts/view/arena_ending.gd').read_text()
        cheer = float(re.search(r'CHEER_AT := ([\d.]+)', ending)[1])
        self.assertGreaterEqual(ENDING, cheer + 1)


if __name__ == '__main__':
    unittest.main()
