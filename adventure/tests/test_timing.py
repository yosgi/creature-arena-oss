"""Timed presses: what the server accepts from a page, and what it remembers of a trainer.
The rules themselves are tested in tests/battle/test_timed_press.gd.
"""
import json
import re
import subprocess
import unittest
from pathlib import Path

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


class Words(unittest.TestCase):
    """A press charges and softens a hit; it never makes a move stronger (timed_press.gd)."""

    def test_the_setting_promises_only_what_a_press_gives(self):
        root = Path(__file__).resolve().parents[1]
        row = re.search(r"id=\"prefTiming\".*", (root/'web/game/settings.js').read_text()).group()
        chinese = re.findall(r"tr\('([^']+)'\)", row)[0]
        entry = 'msgid "%s"\nmsgstr "' % chinese
        english = (root/'i18n/en/interface.po').read_text().split(entry)[1].split('"')[0]
        for word in ('绝招', '能量', '轻'):
            self.assertIn(word, chinese)
        for word in ('ultimate', 'energy', 'hurts less'):
            self.assertIn(word, english)
        self.assertNotIn('更强', chinese)
        self.assertNotIn('stronger', english)


class Page(unittest.TestCase):
    """The page tells how far from the moment its player pressed. The clock of this page is in the test."""

    def presses(self, *messages, at):
        """What a press at this time says after these messages: (arrival, time of the state, events)."""
        source = (Path(__file__).resolve().parents[1]/'web/game/timing.js').read_text()
        script = """let now=0; const performance={now:()=>now*1000}, sent=[]
          const tr=x=>x, pad={}, couchSeat=1, couchHost=()=>null, state=null, me=0, beep=()=>{}, send=(n,v)=>sent.push(v)
          """+re.sub(r'^(import .*|export )', '', source, flags=re.M)+"""
          for (const [t,elapsed,events] of %s) { now=t; read({side:'a',state:{elapsed},events}) }
          now=%s; press(); console.log(JSON.stringify(sent))""" % (json.dumps(messages), at)
        run = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, check=True)
        return [p['off'] for p in json.loads(run.stdout)]

    def event(self, kind='open', **more):
        return dict(dict(type='timing_'+kind, side='a', prompt=1, time=5, left=.8), **more)

    def test_a_press_at_the_hit_is_in_time_however_late_the_event_came(self):
        for late in (0, .1, .2, .5, 1):
            with self.subTest(late=late):
                self.assertEqual([0], self.presses([late, 5+late, [self.event()]], at=.8))
                # The same while every state in between arrives at once.
                states = [[late, 5+n/20, [] if n else [self.event()]] for n in range(int(late*20)+1)]
                self.assertEqual([0], self.presses(*states, at=.8))

    def test_a_state_that_took_longer_changes_nothing(self):
        self.assertEqual([.1], self.presses([0, 5, [self.event()]], [.4, 5.1, []], at=.9))

    def test_a_moved_and_a_closed_prompt(self):
        moved = self.event('moved', time=5.2, left=.7)
        self.assertEqual([0], self.presses([0, 5, [self.event()]], [.5, 5.5, [moved]], at=.9))
        self.assertEqual([], self.presses([0, 5, [self.event()]], [.5, 5.5, [self.event('closed')]], at=.8))


if __name__ == '__main__':
    unittest.main()
