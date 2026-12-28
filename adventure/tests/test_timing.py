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

    def page(self, script, seat=1, device='keys', stored=None):
        """Runs game/timing.js with the clock, the storage and the timers of this test. The script sets now,
        calls the module and reads sent, played and store; what it returns comes back.
        """
        source = (Path(__file__).resolve().parents[1]/'web/game/timing.js').read_text()
        head = """let now=0; const performance={now:()=>now*1000}, sent=[], played=[], store=%s, timers=[]
          const tr=x=>x, pad={fingers:()=>%s}, couchSeat=%d, couchHost=()=>null, state=null, me=0
          const document={documentElement:{hasAttribute:()=>%s},querySelectorAll:()=>[]}
          const setTimeout=(fn,ms)=>timers.push({fn,at:now+ms/1000}), clearTimeout=n=>{timers[n-1]=null}
          const beep=n=>played.push(n), send=(n,v)=>sent.push(v), safeGet=k=>store[k]??null, remember=(k,v)=>{store[k]=v}
          const run=to=>{ timers.filter(t=>t&&t.at<=to&&!t.done).forEach(t=>{t.done=true;t.fn()}); now=to }
          """ % (json.dumps(stored or {}), json.dumps(device == 'touch'), seat, json.dumps(device == 'pad'))
        body = re.sub(r'^(import .*|export )', '', source, flags=re.M)
        run = subprocess.run(['node', '--input-type=module', '-e', head+body+'\nconsole.log(JSON.stringify((()=>{%s})()))' % script],
                             capture_output=True, text=True, check=True)
        return json.loads(run.stdout)

    def presses(self, *messages, at):
        """What a press at this time says after these messages: (arrival, time of the state, events)."""
        sent = self.page("""for (const [t,elapsed,events] of %s) { now=t; read({side:'a',state:{elapsed},events}) }
          now=%s; press(); return sent""" % (json.dumps(messages), at))
        return [p['off'] for p in sent]

    def habit(self, offs, **how):
        """Presses these many seconds after the moment, one prompt after another: what was told each time."""
        return self.page("""for (const [n,off] of %s.entries()) { now=n*10
            read({side:'a',state:{elapsed:n*10},events:[{type:'timing_open',side:'a',prompt:n+1,time:n*10,left:.8}]})
            now=n*10+.8+off; press() }
          return {told:sent.map(p=>p.off), store}""" % json.dumps(offs), **how)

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

    def test_a_referee_that_stood_still_moves_the_moment(self):
        # Steps of 75 ms; after the third the referee loses 0.3 s and goes on in its old pace.
        states = [[n*.075+(.3 if n > 3 else 0), 5+n*.075, [] if n else [self.event()]] for n in range(10)]
        self.assertEqual([0], self.presses(*states, at=1.1))

    def test_a_moved_and_a_closed_prompt(self):
        moved = self.event('moved', time=5.2, left=.7)
        self.assertEqual([0], self.presses([0, 5, [self.event()]], [.5, 5.5, [moved]], at=.9))
        self.assertEqual([], self.presses([0, 5, [self.event()]], [.5, 5.5, [self.event('closed')]], at=.8))

    def test_a_prompt_whose_end_got_lost_is_dropped(self):
        # The moment is .8 s after the first state; the referee drops a prompt .17+.38 s after it.
        states = [[0, 5, [self.event()]]]
        self.assertEqual(1, len(self.presses(*states, at=1.3)))
        self.assertEqual([], self.presses(*states, at=1.4))
        self.assertEqual([], self.presses(*states, at=4))

    def test_a_press_is_answered_at_once_and_judged_later(self):
        opened = json.dumps(self.event())
        played, ring = self.page("""read({side:'a',state:{elapsed:5},events:[%s]}); now=.75; const ring=press()
          const at=[...played]; read({side:'a',state:{elapsed:5.8},events:[{type:'timing_result',side:'a',prompt:1,grade:'perfect'}]})
          return [[at,played],ring]""" % opened)
        self.assertEqual([['timingPress'], ['timingPress', 'timingPerfect']], played)
        self.assertEqual(dict(side='a', prompt=1, off=-.05), ring)

    def test_a_miss_makes_no_sound_of_its_own(self):
        self.assertEqual(['timingPress'], self.page("""read({side:'a',state:{elapsed:5},events:[%s]}); now=.3; press()
          read({side:'a',state:{elapsed:5.4},events:[{type:'timing_result',side:'a',prompt:1,grade:'early'}]})
          return played""" % json.dumps(self.event())))

    def test_two_ticks_lead_to_the_moment_and_follow_it(self):
        script = """const heard=[]; const step=to=>{ const n=played.length; run(to); if (played.length>n) heard.push(Math.round(to*100)/100) }
          read({side:'a',state:{elapsed:5},events:[%s]}); for (let t=.01;t<1.2;t+=.01) { if (Math.abs(t-.3)<.001 && %s) read({side:'a',state:{elapsed:5.3},events:[%s]}); step(t) }
          return heard"""
        opened = json.dumps(self.event())
        self.assertEqual([.4, .6], [round(t, 1) for t in self.page(script % (opened, 'false', '0'))])
        moved = json.dumps(self.event('moved', time=5.3, left=.7))
        self.assertEqual([.6, .8], [round(t, 1) for t in self.page(script % (opened, 'true', moved))])
        closed = json.dumps(self.event('closed'))
        self.assertEqual([], self.page(script % (opened, 'true', closed)))

    def test_a_constant_delay_is_learned_slowly_and_within_bounds(self):
        told = self.habit([.1]*20)['told']
        self.assertEqual([.1]*5, told[:5])
        self.assertTrue(all(0 <= a-b <= .0101 for a, b in zip(told, told[1:])))
        self.assertEqual(0, told[-1])
        self.assertEqual(.18, self.habit([.3]*30)['told'][-1])
        self.assertEqual(-.15, self.habit([-.2]*30)['told'][-1])
        self.assertEqual([.5]*9, self.habit([.5]*9)['told'])

    def test_each_seat_and_device_has_its_own_delay_on_this_device_only(self):
        stored = self.habit([.1]*20, device='pad')['store']
        self.assertEqual(['timing.pad'], list(stored))
        self.assertEqual(0, self.habit([.1], device='pad', stored=stored)['told'][0])
        self.assertEqual(.1, self.habit([.1], stored=stored)['told'][0])
        for broken in ('x', '3', 'null', '{"last":["a",null],"shift":"9"}', '[]'):
            self.assertEqual([.1], self.habit([.1], stored={'timing.keys': broken})['told'])
        self.assertEqual([.38], self.habit([.5], stored={'timing.keys': '{"last":[],"shift":9}'})['told'])

    def test_a_shared_moment_sounds_once_for_a_couch(self):
        for seat, sounds in ((1, 1), (2, 0)):
            self.assertEqual(sounds, len(self.page(
                "read({side:'a',state:{elapsed:5},events:[{type:'timing_together',sides:['a','b']}]}); return played", seat=seat)))


class OneFrameToTheArena(unittest.TestCase):
    """What engine.sync does with a frame, run from the lines of game/arena.js: a quiet ending mutes the music before
    the arena hears of the ending, and in couch play the arena's page lets the friend's press stop its ring."""

    def test_quiet_first_then_the_frame_and_the_ring_of_a_friend(self):
        source = (Path(__file__).resolve().parents[1] / 'web/game/arena.js').read_text('utf-8')
        start = source.index('      if (endsQuietly(frame, state.quiet)) {')
        block = source[start:source.index('    if (this.controlOnly && this.lastFrame?.id', start)].rsplit('}', 1)[0]
        script = """
          const run = (quiet, controlOnly, couch) => {
            const did = [], host = couch ? {} : null, frame = { id: 7 }, state = { quiet }, fight = { id: 7 }
            const endsQuietly = (f, q) => q, couchHost = () => host
            const engine = { controlOnly, endedQuietly: null, mixAudio() { did.push('mix' + this.endedQuietly) }, push(x) { did.push(x === frame ? 'frame' : 'ring' + x.ring) } }
            ;(function () { %s }).call(engine)
            host?.stopRing?.(3)
            return did
          }
          console.log(JSON.stringify([run(true, false, true), run(false, false, true), run(true, true, true), run(true, false, false)]))""" % block
        done = subprocess.run(['node', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', done.stderr)
        self.assertEqual([['mix7', 'frame', 'ring3'], ['frame', 'ring3'], ['mix7'], ['mix7', 'frame']], json.loads(done.stdout))


if __name__ == '__main__':
    unittest.main()
