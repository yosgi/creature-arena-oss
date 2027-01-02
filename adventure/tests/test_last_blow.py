"""The last blow, the fall and the cheer are seen before a battle closes, in the field as in a gym."""
import re
from types import SimpleNamespace
import unittest
from unittest import mock

from battle.bridge import ENDING, PROJECT, Match
from battle.encounter import Encounter, member
from battle.trials import Trial
from creatures.field_data import unit
from field.wild import Field
from rooms.room import Room
from world.places import SPOTS

STEP = .075


def over(winner, reason):
    """The last step of a match, as the referee reports it."""
    async def advance(match):
        match.take(dict(winner=winner, packets=[dict(
            side=side, events=[dict(type='battle_ended', reason=reason)],
            state=dict(active={}, units={}, terrain='neutral')) for side in ('a1', 'a2')]))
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

    async def test_a_retreat_during_the_deciding_step_comes_too_late(self):
        for fight, outcome in ((self.wild(), 'victory'), (self.trial(), 'A')):
            with self.subTest(fight=type(fight).__name__):
                fight.game.meta.update(loaded=[True, True], mounted=[True, True])
                with over('A', 'knockout'):
                    decide = Match.advance

                    async def pressed(match):
                        fight.act(0, 'retreat', None)
                        match.closed = False
                        await decide(match)
                    with mock.patch.object(Match, 'advance', pressed):
                        await fight.tick(None)
                    told = [await fight.tick(None) for _ in range(60)]
                self.assertEqual(outcome, next(filter(None, told)))

    def decided_duel(self):
        room = Room()
        game = room.game
        for i in (0, 1):
            game.act(i, dict(rev=game.revision, action='ok', value=dict(name='小'+str(i), look=i)))
        for i in (0, 1):
            game.choose(i, [i])
        room.clients = [SimpleNamespace(closed=False)] * 2
        game.field.act(0, 'duel', None)
        game.field.act(1, 'reply', [game.field.invite['ticket'], True])
        duel = game.field.fights[0]
        duel.outcome, duel.delay = 'A', ENDING
        return room, duel

    def test_the_winner_keeps_the_win_when_the_loser_leaves(self):
        for how in ('waits', 'retreats', 'server stops'):
            with self.subTest(how):
                room, duel = self.decided_duel()
                field = room.game.field
                with mock.patch.object(field, 'finish_trial', wraps=field.finish_trial) as finish:
                    room.clients = [room.clients[0], None]
                    if how == 'retreats':
                        room.act(0, dict(action='retreat'))
                    elif how == 'server stops':
                        room.shut()
                    else:
                        self.assertTrue(room.settle_decided())
                    self.assertFalse(room.settle_decided())
                finish.assert_called_once_with(duel, 'A')
                self.assertEqual([None, None], field.fights)
                self.assertTrue(all(field.results))

    async def test_both_keep_the_memory_of_a_win_together_when_they_leave_during_the_ending(self):
        field = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], False, seed=5)
        trial = field.fights[0] = field.fights[1] = Trial(field, 0, SPOTS['maple'], True)
        trial.game.meta.update(loaded=[True, True], mounted=[True, True])
        with over('A', 'knockout'):
            await field.advance(0)
        self.assertEqual('A', trial.outcome)
        field.offline = [True, True]
        field.finish(0, trial.outcome)
        for seat in (0, 1):
            self.assertTrue(field.keepsake(seat, 'maple_badge'))

    def test_half_a_result_is_not_saved_when_the_server_stops(self):
        room, _ = self.decided_duel()
        with mock.patch.object(room.game.field, 'finish', side_effect=ValueError), \
                mock.patch.object(room, 'save') as save, self.assertLogs(level='ERROR'):
            room.shut()
        save.assert_not_called()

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
