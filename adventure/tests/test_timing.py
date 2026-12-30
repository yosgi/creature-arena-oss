"""Cards played at the right moment: what the server accepts from a page, and what it remembers of a trainer.
The rules themselves are tested in tests/battle/test_timed_press.gd.
"""
import json
import re
import subprocess
import unittest
from pathlib import Path
from unittest import mock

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


class Card(unittest.TestCase):
    def test_only_a_well_formed_word_about_the_moment_goes_along(self):
        card = dict(card_id='a1_shield', target={})
        self.assertIs(card, timing.clean(card))
        self.assertEqual(dict(card, timed=dict(prompt=3, off=-.05)), timing.clean(dict(card, timed=dict(prompt=3, off=-.05, more=1))))
        for value in (None, 3, 'x', [], {}, dict(prompt=3), dict(off=0), dict(prompt='3', off=0),
                      dict(prompt=True, off=0), dict(prompt=0, off=0), dict(prompt=1 << 40, off=0),
                      dict(prompt=3, off='0'), dict(prompt=3, off=11), dict(prompt=3, off=False)):
            self.assertEqual(card, timing.clean(dict(card, timed=value)), value)

    def test_the_card_is_played_whatever_it_says(self):
        match = Match([['charmander'], ['squirtle']], False, opponents=[], gates=[[], []])
        match.meta['count'] = 0
        match.action(0, 'card', dict(card_id='s', target={}, timed=dict(prompt=1, off=0)))
        match.action(1, 'card', dict(card_id='s', target={}, timed='now'))
        match.action(1, 'timing', dict(prompt=1, off=0))
        self.assertEqual([dict(seat=0, card=dict(card_id='s', target={}, timed=dict(prompt=1, off=0))),
                          dict(seat=1, card=dict(card_id='s', target={}))], match.inbox)


class NoPress(unittest.TestCase):
    def test_a_seat_speaks_for_itself_and_for_this_battle_only(self):
        match = Match([['charmander'], ['squirtle']], False, opponents=[], gates=[[], []])
        match.action(1, 'pass', dict(fight=match.id, prompt=4, seat=0, side='a1'))
        self.assertEqual({1: dict(seat=1, prompt=4)}, match.passes)
        for value in (None, 4, dict(prompt=5), dict(fight='another', prompt=5), dict(fight=match.id, prompt='5'), dict(fight=match.id, prompt=True),
                      dict(fight=match.id, prompt=0), dict(fight=match.id, prompt=1 << 40)):
            match.action(0, 'pass', value)
        self.assertEqual({1: dict(seat=1, prompt=4)}, match.passes)

    def test_it_reaches_the_battle_and_is_no_sign_of_a_hand(self):
        for solo in (True, False):
            field, battle = fight(solo)
            field.now, field.pressed_at = 100, [3, 3]
            field.act(0, 'pass', dict(fight=battle.game.id, prompt=2))
            self.assertEqual({0: dict(seat=0, prompt=2)}, battle.game.passes)
            self.assertEqual([3, 3], field.pressed_at)

    def test_after_the_battle_it_changes_nothing_on_the_map(self):
        # It may arrive when the battle is over: on the result, in a talk, in a scene, or on the way somewhere.
        def quiet(field, name):
            before = field.panel[:], field.notices[:], field.on_way[:], field.results[:], [p[:] for p in field.paths], field.by_hand
            with mock.patch.object(type(field), 'trip_action', side_effect=AssertionError(name)):
                field.act(0, 'pass', dict(fight='gone', prompt=2))
            self.assertEqual(before, (field.panel[:], field.notices[:], field.on_way[:], field.results[:],
                                      [p[:] for p in field.paths], field.by_hand), name)
        for solo in (True, False):
            field, _ = fight(solo)
            field.fights = [None, None]
            quiet(field, 'walking about')
            field.on_way[0], field.paths[0] = ('goal', 1), [field.players[0]['pos'][:]]
            quiet(field, 'on the way')
            field.on_way[0], field.panel[0] = None, ('sign', 1)
            quiet(field, 'reading')
            field.panel[0], field.results[0] = None, dict(outcome='won')
            quiet(field, 'the result')
            field.results[0] = None
            with mock.patch('field.wild.scenes.refuses', side_effect=AssertionError('asked a scene')):
                quiet(field, 'a scene')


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
    """A card in time blocks more and gives energy back; it never makes a move stronger (timed_press.gd)."""

    def test_the_setting_promises_only_what_a_press_gives(self):
        root = Path(__file__).resolve().parents[1]
        row = re.search(r"id=\"prefTiming\".*", (root/'web/game/settings.js').read_text()).group()
        chinese = re.findall(r"tr\('([^']+)'\)", row)[0]
        entry = 'msgid "%s"\nmsgstr "' % chinese
        english = (root/'i18n/en/interface.po').read_text().split(entry)[1].split('"')[0]
        for word in ('挡得更多', '能量'):
            self.assertIn(word, chinese)
        for word in ('blocks more', 'energy'):
            self.assertIn(word, english)
        self.assertNotIn('更强', chinese)
        self.assertNotIn('stronger', english)


class Page(unittest.TestCase):
    """The page tells how far from the moment its player pressed. The clock of this page is in the test."""

    def page(self, script, seat=1, device='keys', stored=None):
        """Runs game/timing.js with the clock, the storage and the timers of this test. The script sets now,
        calls the module and reads played and store; what it returns comes back.
        """
        source = (Path(__file__).resolve().parents[1]/'web/game/timing.js').read_text()
        head = """let now=0; const performance={now:()=>now*1000}, sent=[], played=[], store=%s, timers=[]
          const tr=x=>x, pad={fingers:()=>%s}, couchSeat=%d, couchHost=()=>null, state=null, me=0
          const field={formName:x=>x}, document={documentElement:{hasAttribute:()=>%s},querySelectorAll:()=>[]}
          const setTimeout=(fn,ms)=>timers.push({fn,at:now+ms/1000}), clearTimeout=n=>{timers[n-1]=null}
          const told=[], beep=n=>played.push(n), send=(a,v)=>told.push([a,v,Math.round(now*1000)/1000]), press=()=>{const a=answer('shield'); if(a) sent.push(a.claim); return a}, safeGet=k=>store[k]??null, remember=(k,v)=>{store[k]=v}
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
            read({side:'a',state:{elapsed:n*10},events:[{type:'timing_open',card:'shield',side:'a',prompt:n+1,time:n*10,left:.8}]})
            now=n*10+.8+off; press() }
          return {told:sent.map(p=>p.off), store}""" % json.dumps(offs), **how)

    def test_a_new_battle_knows_nothing_of_the_last_ring(self):
        """The state without a battle may be lost on a slow line, and prompts are numbered anew in every battle."""
        self.assertEqual([[], ['timingLead', 'timingLead']], self.page("""battle('one'); now=0
          read({side:'a',state:{elapsed:5},events:[{type:'timing_open',card:'shield',side:'a',prompt:1,time:5,left:.8}]})
          battle('one'); run(.45); const first=[...played]; battle('two'); run(.9); const ring=press(); return [sent.concat(ring||[]),played.slice(0,2)]"""))

    def event(self, kind='open', **more):
        return dict(dict(type='timing_'+kind, card='shield', side='a', prompt=1, time=5, left=.8), **more)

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

    def test_the_card_takes_its_moment_along_once(self):
        opened = json.dumps(self.event(foe='x'))
        self.assertEqual([None, dict(claim=dict(prompt=1, off=-.05), ring=dict(side='a', prompt=1)), None, None], self.page("""
          read({side:'a',state:{elapsed:5,units:{x:{form:'geodude'}}},events:[%s]}); now=.75
          return [answer('swap'), answer('shield'), answer('shield'), lit()]""" % opened))

    def test_the_hand_hears_what_is_lit_until_its_time_is_over(self):
        self.assertEqual([['shield', 'geodude', .8], True, True, False], self.page("""
          read({side:'a',state:{elapsed:5,units:{x:{form:'geodude'}}},events:[%s]}); const l=lit(), out=[[l.card,l.foe,Math.round(l.moment*1e6)/1e6]]
          for (const t of [.5,.95,1]) { now=t; out.push(!!lit()) } return out""" % json.dumps(self.event(foe='x'))))

    def test_only_a_good_moment_makes_a_sound_of_its_own(self):
        for grade, sounds in (('perfect', ['timingPerfect']), ('good', ['timingGood']), ('early', []), ('late', [])):
            self.assertEqual(sounds, self.page("""read({side:'a',state:{elapsed:5},events:[%s]}); now=.1; press()
              read({side:'a',state:{elapsed:5.4},events:[{type:'timing_result',side:'a',prompt:1,grade:'%s'}]})
              return played""" % (json.dumps(self.event()), grade)))

    def test_a_field_that_stands_still_says_nothing_new(self):
        """The clock stops while a partner evolves (N11): the same state again must not move the moment."""
        still = [[.8+n/10, 5.8, []] for n in range(8)]
        self.assertEqual([.1], self.presses([0, 5, [self.event()]], [.8, 5.8, []], *still[:1], at=.9))
        self.assertEqual([], self.presses([0, 5, [self.event()]], *still, at=1.5))

    def test_three_notes_lead_to_the_moment_and_follow_it(self):
        script = """const heard=[]; const step=to=>{ const n=played.length; run(to); if (played.length>n) heard.push(Math.round(to*100)/100) }
          read({side:'a',state:{elapsed:5},events:[%s]}); for (let t=.01;t<1.2;t+=.01) { if (Math.abs(t-.3)<.001 && %s) read({side:'a',state:{elapsed:5.3},events:[%s]}); step(t) }
          return heard"""
        def near(want, got):
            self.assertEqual(len(want), len(got), got)
            for a, b in zip(want, got):
                self.assertAlmostEqual(a, b, delta=.021)
        opened = json.dumps(self.event())
        near([.05, .4, .64], self.page(script % (opened, 'false', '0')))
        moved = json.dumps(self.event('moved', time=5.3, left=.7))
        near([.05, .6, .84], self.page(script % (opened, 'true', moved)))
        closed = json.dumps(self.event('closed'))
        near([.05], self.page(script % (opened, 'true', closed)))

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

    def test_the_page_says_once_when_nobody_pressed_in_time(self):
        opened = json.dumps(self.event())
        start = "battle('f'); read({side:'a',state:{elapsed:5},events:[%s]});" % opened
        # The battle goes on: a state every 75 ms, as from the referee, until the prompt is closed.
        steps = "let k=0; for (let t=.01;t<2;t+=.01) { run(t); if (t>=(k+1)*.075) read({side:'a',state:{elapsed:5+.075*++k},events:[]}); %s }"
        said = lambda extra='', **how: self.page(start+steps % extra+' return told', **how)
        (action, value, at), = said()
        self.assertEqual(['pass', dict(fight='f', prompt=1)], [action, value])
        self.assertTrue(.99 <= at <= 1.03, at)
        # Pressed, taken back, or a battle that is over: no word.
        self.assertEqual([], said("if (Math.abs(t-.9)<.001) press()"))
        self.assertEqual([], said("if (Math.abs(t-.5)<.001) read({side:'a',state:{elapsed:5.5},events:[%s]})" % json.dumps(self.event('closed'))))
        self.assertEqual([], said("if (Math.abs(t-.9)<.001) forget()"))
        # A press that the learned delay still makes good is waited for.
        late = said(stored={'timing.pad': '{"last":[],"shift":0.12}'})[0][2]
        self.assertTrue(1.11 <= late <= 1.15, late)
        # A moment that moves takes the word along.
        moved = said("if (Math.abs(t-.3)<.001) read({side:'a',state:{elapsed:5.3},events:[%s]})" % json.dumps(self.event('moved', time=5.3, left=.7)))
        self.assertEqual(1, len(moved))
        self.assertTrue(1.19 <= moved[0][2] <= 1.23, moved)

    def test_a_blow_that_waits_for_the_press_hears_it_in_time(self):
        """The clock of the battle stands just before the blow: that is not the server being held up."""
        script = """battle('f'); read({side:'a',state:{elapsed:5},events:[%s]}); let k=0
          for (let t=.01;t<2;t+=.01) { run(t); if (t<.8 && t>=(k+1)*.075) read({side:'a',state:{elapsed:5+.075*++k},events:[]})
            if (Math.abs(t-%s)<.001) read({side:'a',state:{elapsed:5.75},events:[%s]}) } return told.map(row=>row[2])"""
        for at, low, high in ((.8, .99, 1.03), (1.2, 1.19, 1.21)):  # also when the news comes late
            told = self.page(script % (json.dumps(self.event()), at, json.dumps(self.event('held'))))
            self.assertEqual(1, len(told), told)
            self.assertTrue(low <= told[0] <= high, told)

    def test_while_the_server_is_held_up_nobody_has_missed_anything(self):
        """The states stop for a while, and the blow comes that much later. Said by the clock of the screen, "nobody
        pressed" would come before the blow, and the card that lights up again could not be played in time any more."""
        script = """battle('f'); const left=%s, from=%s, gap=%s, hit=left+gap, press_it=%s
          const ref=t=>t<from?t:t<from+gap?from:t-gap; let next=0, claim=null
          for (let t=0;t<hit+1;t+=.005) { run(t)
            if (t>=next && !(t>=from && t<from+gap)) { next=t+.075; read({side:'a',state:{elapsed:5+ref(t)},events:t?[]:[{type:'timing_open',card:'shield',side:'a',prompt:1,time:5,left}]}) }
            if (press_it && claim===null && t>=hit-.001) claim=press()?.claim||'none' }
          return [claim, told.map(row=>row[2]-hit)]"""
        for left in (.6, .9):
            for start in (.1, .3):
                for gap in (.2, .4, .6, .8, 1.2):
                    with self.subTest(left=left, start=start, gap=gap):
                        claim, told = self.page(script % (left, start, gap, 'true'))
                        self.assertEqual([], told)
                        # Too few states since to know the new moment: the card goes without a word, and its arrival counts.
                        if claim != 'none' or start+gap+4*.075 < left+gap:
                            self.assertAlmostEqual(0, claim['off'], delta=.08)
                        _, told = self.page(script % (left, start, gap, 'false'))
                        self.assertEqual(1, len(told), told)
                        self.assertTrue(.09 <= told[0] <= .3, told)

    def test_the_call_of_a_friend_is_heard_when_the_hand_shows_it(self):
        busy = dict(on=True, first='friend', left=.9, busy=True)
        call = dict(busy, busy=False)
        off = dict(on=False, first='', left=0, busy=False)
        for rows, heard in (([call, call, call], [1, 0, 0]), ([busy, busy, call, call], [0, 0, 1, 0]), ([call, busy, call], [1, 0, 1]),
                            ([dict(call, first='me')], [0]), ([call, off, call], [1, 0, 1]), ([None], [0])):
            self.assertEqual(heard, self.page("""return %s.map((tandem,n)=>{ played.length=0
              read({side:'a',state:{elapsed:5+n},events:[{type:'tandem_waiting',side:'b'}],controls:tandem?{tandem}:undefined}); return played.length })""" % json.dumps(rows)), rows)

    def test_a_shared_moment_sounds_once_for_a_couch(self):
        for seat, sounds in ((1, 1), (2, 0)):
            self.assertEqual(sounds, len(self.page(
                "read({side:'a',state:{elapsed:5},events:[{type:'timing_together',sides:['a','b']}]}); return played", seat=seat)))


class Watching(unittest.TestCase):
    """Whoever has put the controller down before a battle gets no prompts until they take it up again."""

    def begin(self, idle, friend=0, solo=False):
        """A battle for two that starts after trainer 1 pressed nothing for idle seconds."""
        field, battle = fight(solo)
        if not solo:
            battle.seats = [0, 1]
        field.now = 1000
        field.pressed_at = [field.now-friend, field.now-idle]
        timing.prepare(field, battle)
        return field, battle

    def asked(self, field, battle):
        timing.prepare(field, battle)
        return [row is not None for row in battle.game.timing]

    def test_no_prompts_for_a_controller_that_lies_there(self):
        field, battle = self.begin(idle=61)
        self.assertEqual([True, False], self.asked(field, battle))
        # The page loads the arena by itself: that is nobody's hand.
        for action in ('load', 'mount'):
            field.act(1, action, battle.id if hasattr(battle, 'id') else None)
        field.act(1, 'timingMode', 'on')
        self.assertEqual([True, False], self.asked(field, battle))

    def test_the_first_touch_brings_them_back_at_once(self):
        for action, value in (('here', None), ('timing', dict(prompt=1, off=0)), ('card', {})):
            field, battle = self.begin(idle=61)
            field.now += .1
            field.act(1, action, value)
            self.assertEqual([True, True], self.asked(field, battle), action)
            field.now += 300  # and then they may just watch
            self.assertEqual([True, True], self.asked(field, battle), action)

    def test_watching_a_battle_is_not_going_away(self):
        field, battle = self.begin(idle=5)
        field.now += 300
        field.pressed_at[0] = field.now
        self.assertEqual([True, True], self.asked(field, battle))

    def test_nobody_is_taken_for_gone_when_both_rest_or_one_plays_alone(self):
        self.assertEqual([True, True], self.asked(*self.begin(idle=500, friend=500)))
        field, battle = self.begin(idle=500, solo=True)
        self.assertTrue(self.asked(field, battle)[0])

    def test_any_key_of_this_seat_tells_the_server_in_a_battle(self):
        web = Path(__file__).resolve().parents[1]/'web/game'
        source = (web/'session.js').read_text('utf-8')
        body = source[source.index('let seenAt = 0'):source.index('export function send(')].replace('export ', '')
        script = """let now=0, state=null; const sent=[], performance={now:()=>now}, send=a=>sent.push(now)
          %s
          const go=(kind,...at)=>{ state={scene:{kind}}; sent.length=0; for(const t of at){ now=t; present() } return [...sent] }
          console.log(JSON.stringify([go('wildFight',100000,101000,110000), go('field',200000), go('lobby',300000)]))""" % body
        done = subprocess.run(['node', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', done.stderr)
        self.assertEqual([[100000, 110000], [200000], []], json.loads(done.stdout))
        # A held stick or button counts as well: the press that wakes a controller is taken by the couch page.
        pad = re.search(r"\n  if \((.*)\) present\(\)", (web/'controller.js').read_text('utf-8'))[1]
        touched = lambda p: json.loads(subprocess.run(['node', '-e', 'const p=%s; console.log(!!(%s))' % (json.dumps(p), pad)],
                                                      capture_output=True, text=True).stdout)
        self.assertTrue(touched(dict(x=0, y=0, held=dict(rb=True), press={})))
        self.assertTrue(touched(dict(x=.9, y=0, held={}, press={})))
        self.assertFalse(touched(dict(x=.05, y=-.1, held=dict(rb=False), press={})))


class OneFrameToTheArena(unittest.TestCase):
    """What engine.sync does with a frame, run from the lines of game/arena.js: a quiet ending mutes the music before
    the arena hears of the ending, and in couch play the arena's page lets the friend's card lift its dark."""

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
