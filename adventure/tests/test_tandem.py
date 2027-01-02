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
const show=(tandem,{ok=false,playable=true,active='a'}={})=>hand.update({id:'f',controls:{active,energy:3,maxEnergy:5,roster:[mon('a',{active:active==='a'}),mon('b',{active:active==='b'})],tandem,
  cards:[{id:'u',kind:'signature',title:'ULT',cost:0,charge:{percent:ok?100:40},targets:[{ok,reason:ok?'':'not_charged',target:{unit_id:active},name:'N'+active}]}]}},playable,{appendChild(){}})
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


    def test_a_lit_card_comes_first_and_a_press_counts_all_the_same(self):
        said = self.page(HAND+"""const out=[]
          for(const t of [{on:true,first:'friend',left:.9,busy:true},{on:true,first:'',left:0,busy:true},{on:true,first:'me',left:.9,busy:true},{on:true,first:'friend',left:.9,busy:false}]){
            show(t); out.push([ult().dataset.tandem||'',ult().text,lb()]) }
          console.log(JSON.stringify(out))""")
        self.assertEqual(['', '', 'me', 'friend'], [row[0] for row in said])
        self.assertEqual([1, 1, 0, 1], [row[2] for row in said])
        for _, text, _ in said[:2]:
            self.assertNotIn('一起', text)
            self.assertNotIn('等你', text)


    def test_who_waits_may_press_again_only_for_another_creature(self):
        self.assertEqual([1, 0, 1, 0, 1, 0], self.page(HAND+"""const out=[], me={on:true,first:'me',left:.9}
          show({on:true,first:'',left:0},{ok:true}); out.push(lb())
          show(me,{ok:true}); out.push(lb())
          show(me,{ok:true,active:'b'}); out.push(lb()); show(me,{ok:true,active:'b'}); out.push(lb())
          show(me,{active:'a'}); out.push(lb()); show(me,{active:'a'}); out.push(lb())
          console.log(JSON.stringify(out))"""))


    def test_an_ultimate_pressed_too_early_shakes_in_a_battle_for_two(self):
        self.assertEqual([[0, True], [0, False], [1, False], [1, False], [0, False]], self.page("""Object.defineProperty(Node.prototype,'offsetWidth',{get(){return 1}})
          """+HAND+"""hand.root.querySelector=q=>hand.root.all().find(n=>q.includes('"'+n.dataset.kind+'"')); const out=[]
          for(const [t,how] of [[{on:false,first:'',left:0,pair:true}],[{on:false,first:'',left:0,pair:false}],[{on:true,first:'',left:0,pair:true}],[{on:false,first:'',left:0,pair:true},{ok:true}],[{on:true,first:'me',left:.5,pair:true}]]){
            show(t,how); hand.root.all().forEach(n=>{n.className=(n.className||'').replace(/ ?refused/g,'')}); const n=lb(); out.push([n,/refused/.test(ult().className)]) }
          console.log(JSON.stringify(out))"""))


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
            for party in game.spec['parties'][:2]:  # one that faints in these few steps ends the offer
                for mon in party:
                    mon['health'] *= 5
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
            for _ in range(60):  # a card of theirs that is lit just now comes first
                if seen['tandem_started']:
                    break
                controls = await step()
            controls = await step()
            self.assertEqual({'tandem_waiting': 1, 'tandem_started': 1}, seen)
            self.assertFalse(controls[0]['tandem']['on'])


class Referee(unittest.IsolatedAsyncioTestCase):
    """What the battle engine does with a trainer who switched timed cards off, or who went away."""

    async def battle(self, folder, health=1, kind='canyon_gym'):
        stage, _ = try_battles.make(folder)['try']
        f = try_battles.ready(stage, False)
        for seat, team in enumerate((('blastoise', 'venusaur', 'raichu'), ('charizard', 'raichu'))):
            for form in reversed(team):
                stage.lead(form, 24, seat)
        f.begin_trial(0, kind, True)
        game = f.fights[0].game
        for party in game.spec['parties'][:2]:
            for mon in party:
                mon['health'] = health
        for seat in (0, 1):
            f.act(seat, 'load', None)
        await started(self, f, 0, game)
        return game

    async def ask(self, game, times=1):
        for _ in range(times):
            packets = await game.ask(.075)
        return [packet['controls'] for packet in packets['packets']]

    async def test_a_card_for_a_creature_that_has_fallen_is_refused(self):
        """It costs nothing and does not shield whoever came in; the word "no press" ends the standstill of that seat."""
        seen = dict(refused=0, waited={True: [], False: []})
        for n in range(12):  # until both kinds have happened; the battles are drawn anew each time
            word = n % 2 == 1
            if seen['refused'] and all(seen['waited'].values()):
                break
            with tempfile.TemporaryDirectory() as folder, mock.patch.dict(os.environ):
                game = await self.battle(folder, health=.2, kind='wind_rematch')
                game.assist = [False, False]
                game.timing = [dict(mode='on', known=True)]*2
                lit, held, last = {}, {}, -1
                for _ in range(900):
                    out = await game.ask(.075)
                    packets = {packet['side']: packet for packet in out['packets']}
                    state = packets['a1']['state']
                    for event in packets['a1']['events']:
                        side = event.get('side')
                        if event['type'] == 'timing_held':
                            held[side] = 1
                            lit[side] = event['prompt']
                        if event['type'] == 'unit_fainted' and side in held:
                            seen['waited'][word].append(held.pop(side))
                    if state['elapsed'] == last:
                        held = {side: n+1 for side, n in held.items()}
                        for side in held:
                            # Its page says so when the time for a press is over. A blow can come early in that time, and
                            # the referee does not hear a word that comes too soon, so it is said until the wait ends.
                            if word and held[side] >= 4:
                                seat = ('a1', 'a2').index(side)
                                game.passes[seat] = dict(seat=seat, prompt=lit[side])
                    last = state['elapsed']
                    for side in list(lit):
                        controls = packets[side]['controls']
                        shield = next((c for c in controls['cards'] if c['kind'] == 'shield' and c['targets'] and c['targets'][0]['ok']), None)
                        if side in held or not shield or not controls['active']:
                            continue
                        seat, energy = ('a1', 'a2').index(side), controls['energy']
                        game.inbox.append(dict(seat=seat, card=dict(card_id=shield['id'], target=shield['targets'][0]['target'],
                                                                    timed=dict(prompt=lit.pop(side), off=0))))
                        after = (await game.ask(.075))['packets'][seat]
                        self.assertIn(('card_rejected', 'target_fainted'), [(e['type'], e.get('reason')) for e in after['events']])
                        self.assertGreaterEqual(after['controls']['energy'], energy)
                        self.assertFalse([e for e in after['events'] if e['type'] == 'shield_applied' and e.get('side') == side])
                        seen['refused'] += 1
                    if out['winner']:
                        break
                game.close()
        self.assertGreater(seen['refused'], 0, seen)
        self.assertTrue(all(seen['waited'].values()), seen)
        self.assertLess(max(seen['waited'][True]), max(seen['waited'][False]), seen)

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
