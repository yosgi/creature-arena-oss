"""Buttons never reach a page the player cannot see (web/game/controller.js)."""
import json
import subprocess
import unittest
from pathlib import Path

SOURCE = Path(__file__).parents[1]/'web/game/controller.js'
RUN = """
const {body, modal, choosing, key} = JSON.parse(process.argv[1]), calls = []
const log = n => () => { calls.push(n) }, card = {open: modal}
const field = {rewardOpen: () => true, dismissReward: () => { calls.push('close card'); return true },
  titleSkip: () => false, choosing: () => choosing, choiceKeys: log('hidden choice'), storyActive: () => true,
  talkNext: () => ({click: log('hidden page')}), readsOn: () => false, talkHeld: () => false}
const env = {field, ui: {querySelector: () => modal ? card : null, querySelectorAll: () => modal ? [card] : []},
  present() {}, couchSeat: 0, enabled: false, ceremony: {active: () => false},
  state: {scene: {kind: 'field'}, ready: [false, false]}, me: 0, pause: {hidden: true}, padSneakOff() {},
  tapIf: () => false, inTheDark: () => false, engine: {}, document: {body: {dataset: {}}}, watchPadMenu() {}, pad: {clear() {}},
  padBadges() {}, padHint() {}, walkHint() {}, padMenu: root => calls.push(root === card ? 'card' : 'other menu'),
  $: id => id === 'catchReward' ? card : null, setStick() {}, padWalking: false, padArenaHint: ''}
new Function(...Object.keys(env), 'p', body + ';padInput(p)')(...Object.values(env), {held: {[key]: true}, press: {[key]: true}, nav: ''})
console.log(JSON.stringify(calls))
"""


class CoveredDialogue(unittest.TestCase):
    def press(self, **case):
        source = SOURCE.read_text(encoding='utf-8')
        start = source.index('function padInput(p)')
        body = source[start:source.index('\n}\n', start)+2]
        done = subprocess.run(['node', '-e', RUN, json.dumps(dict(case, body=body))],
                              capture_output=True, text=True, timeout=30)
        self.assertEqual('', done.stderr)
        return json.loads(done.stdout)

    def test_a_card_with_choices_takes_every_button(self):
        for choosing in (False, True):
            for key in 'abxy':
                self.assertEqual(['card'], self.press(modal=True, choosing=choosing, key=key))

    def test_a_plain_card_closes_with_a_and_swallows_the_rest(self):
        self.assertEqual(['close card'], self.press(modal=False, choosing=True, key='a'))
        for key in 'bxy':
            self.assertEqual([], self.press(modal=False, choosing=True, key=key))

    def part(self, file, start, end, run):
        source = (SOURCE.parents[1]/file).read_text(encoding='utf-8')
        at = source.index(start)
        code = source[at:source.index(end, at)+len(end)].replace('export ', '')
        done = subprocess.run(['node', '-e', code+run], capture_output=True, text=True, timeout=30)
        self.assertEqual('', done.stderr)
        return json.loads(done.stdout)

    def test_a_card_that_appears_ends_a_choice_being_held(self):
        # The own card, or the one of the friend that a talk for both waits for.
        for own, friend in ((True, False), (False, True)):
            self.assertEqual([None, None, False], self.part('field/dialogue.js', 'export const choosing', '\n}\n', '''
              let shown=%s, waits=%s, armed=true, holding={at:0}, picks={box:{isConnected:true,hidden:false}}
              const $=()=>({open:true,classList:{contains:()=>shown}})
              console.log(JSON.stringify([choosing(),holding,armed]))''' % (json.dumps(own), json.dumps(friend))))

    def test_keys_stay_on_the_card(self):
        self.assertEqual(['one', 'two', 'two', 'close'], self.part('game/keyboard.js', 'export function cardKey', '\n}\n', '''
          const calls=[], document={activeElement:null}
          const field={dismissReward:()=>calls.push('close')}
          const button=name=>{const b={click:()=>calls.push(name),focus:()=>{document.activeElement=b}};return b}
          const list=[button('one'),button('two')], card={open:true,querySelectorAll:()=>list}
          for(const k of ['q','y','f','e','arrowright','e','q','enter','escape'])cardKey(card,k)
          console.log(JSON.stringify(calls))'''))


if __name__ == '__main__':
    unittest.main()
