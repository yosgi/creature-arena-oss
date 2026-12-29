"""Both ultimates at once (scripts/battle/tandem.gd): what the hand of the page does with the offer, and one whole
exchange with the real engine.
"""
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from real_battle import started
from test_shared_hand import WhoComesNext

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'tools'))
import try_battles  # noqa: E402

HAND = """
const show=(tandem,{ok=false,playable=true}={})=>hand.update({id:'f',controls:{active:'a',energy:3,maxEnergy:5,roster:[mon('a',{active:true}),mon('b')],tandem,
  cards:[{id:'u',kind:'signature',title:'ULT',cost:0,charge:{percent:ok?100:40},targets:[{ok,reason:ok?'':'not_charged',target:{unit_id:'a'},name:'Na'}]}]}},playable,{appendChild(){}})
const ult=()=>hand.root.all().find(n=>n.dataset.kind==='signature')
const lb=()=>{ sent.length=0; hand.input({lb:true}); return sent.length }
"""


class Hand(unittest.TestCase):
    page = WhoComesNext.page

    def test_an_uncharged_ultimate_goes_only_with_the_offer_and_only_once(self):
        self.assertEqual([0, 1, 1, 0, 0, 0, 1], self.page(HAND+"""const out=[]
          show({on:false,first:'',left:0}); out.push(lb())
          show({on:true,first:'',left:0}); out.push(lb())
          show({on:true,first:'friend',left:.5}); out.push(lb())
          show({on:true,first:'me',left:.5},{ok:true}); out.push(lb())
          show({on:true,first:'',left:0},{playable:false}); out.push(lb())
          show(undefined); out.push(lb())
          show(undefined,{ok:true}); out.push(lb())
          console.log(JSON.stringify(out))"""))

    def test_the_card_says_what_to_do_and_goes_dark_again(self):
        said = self.page(HAND+"""const out=[]
          for(const t of [{on:true,first:'',left:0},{on:true,first:'me',left:.45},{on:true,first:'friend',left:.9},{on:false,first:'',left:0}]){ show(t); out.push([ult().dataset.tandem||'',ult().text]) }
          console.log(JSON.stringify(out))""")
        self.assertEqual(['both', 'me', 'friend', ''], [row[0] for row in said])
        for (_, text), word in zip(said, ('两边一起按', '等队友', '队友在等你')):
            self.assertIn(word, text)
        self.assertNotIn('一起', said[3][1])


class Engine(unittest.IsolatedAsyncioTestCase):
    async def test_two_presses_set_both_off_once(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.dict(os.environ):
            stage, _ = try_battles.make(folder)['try']
            f = try_battles.ready(stage, False)
            for seat, team in enumerate((('blastoise', 'venusaur'), ('charizard', 'raichu'))):
                for form in reversed(team):
                    stage.lead(form, 24, seat)
            f.begin_trial(0, 'canyon_gym', True)
            game = f.fights[0].game
            for seat in (0, 1):
                f.act(seat, 'load', None)
            await started(self, f, 0, game)
            for seat in (0, 1):
                f.act(seat, 'mount', game.id)
            game.meta['count'] = 0
            seen = {'tandem_waiting': 0, 'tandem_started': 0}

            async def step():
                await f.advance(0)
                self.assertEqual('', game.failure)
                for event in game.frames[0]['events']:
                    if event['type'] in seen:
                        seen[event['type']] += 1
                return [game.frames[i]['controls'] for i in (0, 1)]

            def press(seat, controls):
                card = next(c for c in controls[seat]['cards'] if c['kind'] == 'signature')
                f.act(seat, 'card', dict(card_id=card['id'], target=card['targets'][0]['target']))

            controls = await step()
            for _ in range(1500):
                if controls[0]['tandem']['on'] or game.winner:
                    break
                controls = await step()
            self.assertTrue(controls[0]['tandem']['on'], game.winner)
            self.assertTrue(controls[1]['tandem']['on'])
            press(0, controls)
            for _ in range(5):
                controls = await step()
            self.assertEqual(('me', 'friend'), tuple(c['tandem']['first'] for c in controls))
            self.assertEqual({'tandem_waiting': 1, 'tandem_started': 0}, seen)
            for seat in (0, 1, 1, 0):
                press(seat, controls)
            for _ in range(8):
                controls = await step()
            self.assertEqual({'tandem_waiting': 1, 'tandem_started': 1}, seen)
            self.assertFalse(controls[0]['tandem']['on'])


class Referee(unittest.IsolatedAsyncioTestCase):
    """What the battle engine does with a trainer who switched timed cards off, or who went away."""

    async def battle(self, folder):
        stage, _ = try_battles.make(folder)['try']
        f = try_battles.ready(stage, False)
        for seat, team in enumerate((('blastoise', 'venusaur', 'raichu'), ('charizard', 'raichu'))):
            for form in reversed(team):
                stage.lead(form, 24, seat)
        f.begin_trial(0, 'canyon_gym', True)
        game = f.fights[0].game
        for seat in (0, 1):
            f.act(seat, 'load', None)
        await started(self, f, 0, game)
        return game

    async def ask(self, game, times=1):
        for _ in range(times):
            packets = await game.ask(.075)
        return [packet['controls'] for packet in packets['packets']]

    async def test_no_offer_for_somebody_who_switched_timed_cards_off(self):
        lit = {}
        for second in ('on', 'off'):
            with tempfile.TemporaryDirectory() as folder, mock.patch.dict(os.environ):
                game = await self.battle(folder)
                game.assist = [False, False]
                game.timing = [dict(mode='on', known=True), dict(mode=second, known=True)]
                lit[second] = 0
                for _ in range(400):
                    lit[second] += (await self.ask(game))[0]['tandem']['on']
                game.close()
        self.assertGreater(lit['on'], 0)
        self.assertEqual(0, lit['off'])

    async def test_the_choice_of_somebody_who_went_away_steers_nobody(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.dict(os.environ):
            game = await self.battle(folder)
            game.assist = [False, False]
            controls = await self.ask(game)
            last = controls[0]['roster'][-1]['id']
            game.next_up = {0: dict(seat=0, unit=last, n=1)}
            self.assertEqual(last, (await self.ask(game))[0]['next']['unit'])
            game.assist = [True, False]
            self.assertEqual('', (await self.ask(game))[0]['next']['unit'])
            game.assist = [False, False]
            self.assertEqual('', (await self.ask(game))[0]['next']['unit'])
            game.close()


if __name__ == '__main__':
    unittest.main()
