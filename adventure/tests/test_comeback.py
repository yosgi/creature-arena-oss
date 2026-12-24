"""Evolution during a battle: who may, what is stored, and that nothing is given twice."""
import asyncio
import json
import unittest

from battle.encounter import curve, member
from battle.trials import Trial
from creatures.field_data import LINES
from field.wild import Field
from real_battle import started
from stories import registry  # noqa: F401  (registers the places of the stories)
from world.places import SPOTS
from world.regions import HOME


def brink(key, level):
    """A partner one experience point below `level`."""
    mon = member(key, level-1, 0)
    return dict(mon, xp=curve(key)[level-1]-1)


def make(solo=False, books=(('charmander', 5), ('squirtle', 5)), level=5):
    field = Field([dict(partner=0), dict(partner=1)], solo, seed=7)
    for i, (key, to) in enumerate(books):
        field.books[i][0] = brink(key, to)
        field.players[i].update(pos=HOME.copy(), slot=0, lead=key)
    target = field.spawn(field.players[0]['region'], HOME.copy(), 'mareep')
    target['level'] = level
    return field, target


def entries(fight, side=0):
    return [m.get('comeback') for m in fight.game.spec['parties'][side]]


class Eligible(unittest.TestCase):
    def test_only_when_winning_this_battle_would_evolve_it(self):
        field, target = make()
        field.start(0, target)
        fight = field.fights[0]
        self.assertEqual({(0, 0): (0, 'charmeleon')}, fight.comebacks)
        self.assertEqual('charmander', entries(fight)[0]['family'])
        # The same partner at the start of its level is more than one battle away.
        field, target = make()
        field.books[0][0] = member('charmander', 3, 0)
        field.start(0, target)
        self.assertEqual({}, field.fights[0].comebacks)
        self.assertEqual([None], entries(field.fights[0]))

    def test_never_for_wild_or_companion_partners(self):
        field, target = make(solo=True)
        field.players[1]['region'] = field.players[0]['region']
        field.start(0, target)
        fight = field.fights[0]
        self.assertEqual([None], entries(fight, 1))
        for member_ in fight.game.join_party or []:
            self.assertNotIn('comeback', member_)
        self.assertTrue(all(side == 0 for side, _ in fight.comebacks))

    def test_not_where_winning_gives_no_experience(self):
        field, _ = make()
        gym = next(s for s in SPOTS.values() if s['kind'] == 'gym')
        self.assertTrue(Trial(field, 0, gym, False).comebacks)
        self.assertEqual({}, Trial(field, 0, dict(gym, kind='duel'), True).comebacks)
        self.assertEqual({}, Trial(field, 0, dict(gym, after='tide_nowhere'), False).comebacks)

    def test_final_forms_and_capped_partners_stay(self):
        field, target = make()
        field.books[0][0] = dict(member('charmander', 9, 0), form=LINES['charmander'][-1])
        field.start(0, target)
        self.assertEqual({}, field.fights[0].comebacks)


class Settled(unittest.TestCase):
    def evolve(self, field, target):
        field.start(0, target)
        fight = field.fights[0]
        fight.game.evolved = [[0, 0]]
        from battle import comeback
        comeback.settle(field, fight)
        return fight

    def test_kept_after_a_loss_without_experience(self):
        field, target = make()
        xp = field.books[0][0]['xp']
        self.evolve(field, target)
        self.assertTrue(field.want_save)
        field.finish(0, 'loss')
        mon, result = field.books[0][0], field.results[0]
        self.assertEqual(('charmeleon', xp, 4), (mon['form'], mon['xp'], mon['level']))
        self.assertEqual('charmeleon', field.players[0]['lead'])
        self.assertEqual([['charmander', 'charmeleon']], result['braved'])
        self.assertEqual([], result['growth'])

    def test_a_win_pays_once_and_has_no_second_ceremony(self):
        plain, target = make()
        plain.start(0, target)
        plain.finish(0, 'victory')
        field, target = make()
        self.evolve(field, target)
        field.finish(0, 'victory')
        row, usual = field.results[0]['growth'][0], plain.results[0]['growth'][0]
        self.assertTrue(usual['evolved'])
        self.assertFalse(row['evolved'])
        self.assertEqual((usual['gained'], usual['level'], usual['form']),
                         (row['gained'], row['level'], row['form']))
        self.assertEqual(plain.books[0][0]['xp'], field.books[0][0]['xp'])

    def test_repeated_or_forged_reports_change_nothing(self):
        from battle import comeback
        field, target = make()
        fight = self.evolve(field, target)
        once = dict(field.books[0][0])
        for report in ([[0, 0]], [[0, 0], [0, 0]], [[1, 0]], [[0, 5]], [[-1, 0]]):
            fight.game.evolved = report
            comeback.settle(field, fight)
        self.assertEqual(once, field.books[0][0])
        self.assertEqual(1, len(fight.evolved[0]))

    def test_retreat_and_lost_connection_keep_it_and_the_next_battle_offers_nothing(self):
        for outcome in ('retreat', 'error'):
            with self.subTest(outcome=outcome):
                field, target = make()
                self.evolve(field, target)
                field.finish(0, outcome)
                self.assertEqual('charmeleon', field.books[0][0]['form'])
                field.results[0] = None
                field.start(0, field.spawn(field.players[0]['region'], HOME.copy(), 'mareep'))
                self.assertEqual({}, field.fights[0].comebacks)


class Referee(unittest.IsolatedAsyncioTestCase):
    async def play(self, weak, offline=False):
        """A battle both players fight together; the opponent is strong enough to hurt them."""
        field, target = make()
        gym = next(s for s in SPOTS.values() if s['kind'] == 'gym')
        fight = Trial(field, 0, gym, True)
        for party in fight.game.spec['parties'][:2]:
            party[0]['health'] = weak
        fight.game.spec['parties'][2][0]['health'] = 9
        field.fights = [fight, fight]
        fight.game.meta.update(loaded=[True, True], mounted=[True, True], count=0)
        fight.game.assist = [False, offline]
        events = []
        try:
            await started(self, field, 0, fight.game)
            for _ in range(900):
                await field.advance(0)
                frame = fight.game.frame(0)
                events += [e for e in (frame or {}).get('events', [])
                           if e['type'] in ('comeback_started', 'evolved')]
                if field.fights[0] is not fight or len(fight.evolved) == 2:
                    break
        finally:
            fight.game.close()
            await asyncio.sleep(.2)  # lets the closed child process be reaped
        return field, fight, events

    async def test_both_players_at_once(self):
        # The referee rolls its own dice, and now and then one of the two is never hit in time.
        for _ in range(4):
            field, fight, events = await self.play(1.5)
            if len(fight.evolved) == 2:
                break
        self.assertEqual({0: [['charmander', 'charmeleon']], 1: [['squirtle', 'wartortle']]},
                         fight.evolved)
        self.assertEqual({'a1', 'a2'}, {e['side'] for e in events})
        self.assertEqual(['charmeleon', 'wartortle'], [b[0]['form'] for b in field.books])
        json.dumps(fight.game.frames)

    async def test_an_absent_player_keeps_the_moment(self):
        field, fight, _ = await self.play(1.5, offline=True)
        self.assertNotIn(1, fight.evolved)
        self.assertEqual('squirtle', field.books[1][0]['form'])
