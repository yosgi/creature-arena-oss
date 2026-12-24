"""Live support joins the original referee without recreating the encounter."""
import unittest

from battle.encounter import member
from field.wild import Field
from real_battle import started
from world.regions import HOME


class WildJoin(unittest.IsolatedAsyncioTestCase):
    async def test_join_both_directions_and_rewards(self):
        for host in (0, 1):
            with self.subTest(host=host):
                field = Field([dict(partner=0), dict(partner=1)], False, seed=7)
                ally = 1-host
                for player in field.players:
                    player['pos'] = HOME.copy()
                field.add_mon(ally, member('pichu', 4, field.players[ally]['region']))
                target = field.spawn(field.players[host]['region'], HOME.copy(), 'squirtle')
                field.start(host, target)
                fight = field.fights[host]
                fight.game.spec['parties'][1][0]['health'] = 5
                try:
                    field.act(host, 'load', None)
                    await started(self, field, host, fight.game)
                    self.assertIsNotNone(fight.game.frame(0))
                    field.act(host, 'mount', fight.game.id)
                    fight.game.meta['count'] = 0
                    for _ in range(240):
                        await field.advance(host)
                        foe = fight.game.frame(0)['state']['units']['opponent_0']
                        if foe['hp'] < foe['max_hp']:
                            break
                    self.assertLess(foe['hp'], foe['max_hp'])
                    before = fight.game.frame(0)['state']
                    process = fight.game.process
                    field.players[ally]['pos'] = [HOME[0]+240, HOME[1]]
                    self.assertIsNone(field.view(ally)['joinWild'])
                    field.act(ally, 'joinWild', fight.game.id)
                    self.assertIsNone(field.fights[ally])
                    field.players[ally]['pos'] = [HOME[0]+190, HOME[1]]
                    self.assertEqual(field.view(ally)['joinWild']['id'], fight.game.id)
                    field.act(ally, 'joinWild', fight.game.id)
                    self.assertIs(field.fights[ally], fight)
                    self.assertIsNone(fight.game.frame(1))
                    field.act(ally, 'load', None)
                    await field.advance(host)
                    self.assertIs(fight.game.process, process)
                    self.assertTrue(fight.game.joined)
                    after = fight.game.frame(0)['state']
                    self.assertEqual(before['tick'], after['tick'])
                    for uid in before['units']:
                        self.assertEqual(before['units'][uid]['hp'], after['units'][uid]['hp'])
                    self.assertEqual(fight.game.frame(1)['side'], 'a2')
                    self.assertEqual(len(after['teams']['a2']), 2)
                    field.act(ally, 'mount', fight.game.id)
                    for _ in range(12):
                        await field.advance(host)
                    field.act(ally, 'card', dict(card_id='a2_shield', target=dict(unit_id='a2_0')))
                    await field.advance(host)
                    self.assertTrue(any(e['type'] == 'card_played' and e.get('side') == 'a2'
                                        for e in fight.game.frame(1)['events']))
                    self.assertGreater(fight.game.frame(0)['state']['tick'], before['tick'])
                    field.finish(host, 'victory')
                    self.assertEqual(field.fights, [None, None])
                    self.assertTrue(all(field.results[i]['result'] == 'victory' for i in range(2)))
                    for i in range(2):
                        field.close_result(i)
                    field.players[ally]['pos'] = list(target['pos'])
                    self.assertFalse(field.capture(ally, target).reason)
                finally:
                    fight.game.close()
