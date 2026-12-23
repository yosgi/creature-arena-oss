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
  tapIf: () => false, engine: {}, document: {body: {dataset: {}}}, watchPadMenu() {}, pad: {clear() {}},
  padBadges() {}, padHint() {}, padMenu: root => calls.push(root === card ? 'card' : 'other menu'),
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


if __name__ == '__main__':
    unittest.main()
