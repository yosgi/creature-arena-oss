"""What two testers stumbled over in Maple Bridge: a key that is held, a page without words, the friend's team changed,
a duel that one of them began, a lift without a cursor, things to do hidden behind things to look at."""
import importlib.util
import json
import shutil
import subprocess
import unittest
from math import dist
from pathlib import Path
from types import SimpleNamespace

import test_friend_first as friends
from activities.life import HOUR
from creatures.field_data import FORMS
from field.settle import SETTLE
from stories import bay_data, registry, lamplight, maple_eggs, maple_town as mt, meadow as meadow_road, sprout
from stories.meadow_data import MEADOW
from stories.ranch import FRAUD
from test_chapter4_world import field
from test_maple_town import Town
from test_shown_is_done import Page
from world.places import SPOTS
from world.regions import MAPS, SIGNS, Z, center, clear

WEB = Path(__file__).resolve().parents[1]/'web'


def node(code):
    done = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=30, cwd=WEB)
    if done.returncode:
        raise AssertionError(done.stderr[-2000:])
    return json.loads(done.stdout)


class Letters(Town):
    def test_every_page_of_the_letters_has_words(self):
        f = self.f
        f.players[0].update(region=sprout.ARCHIVE, pos=center(15, 6))
        for n in range(len(sprout.LETTERS)):
            f.sprout_page = n
            f.sprout_panel_open(0, sprout.LETTER)
            rows = f.actions(0)['dialogue']
            self.assertGreater(len(rows), 1)
            self.assertTrue(all(str(row['text']).strip() for row in rows), rows)


class HeldKeys(unittest.TestCase):
    def test_nothing_turns_a_page_while_a_key_is_only_held(self):
        for name in ('game/keyboard.js', 'game/controller.js', 'field/dialogue.js'):
            self.assertNotIn('readsOn', (WEB/name).read_text(encoding='utf-8'), name)

    def test_the_page_offers_every_function_that_the_keys_ask_for(self):
        """A missing one breaks the input of the whole page at the first press."""
        import re
        field = (WEB/'field.js').read_text(encoding='utf-8')
        offered = set(re.findall(r'\w+', ' '.join(re.findall(r'^export (?:const|function|let) .*|^export \{[^}]*\}', field, re.M))))
        for name in ('game/keyboard.js', 'game/controller.js'):
            asked = set(re.findall(r'\bfield\.(\w+)', (WEB/name).read_text(encoding='utf-8')))
            self.assertEqual(set(), asked-offered-{'js'}, name)

    def test_a_direction_let_go_does_not_count_when_the_same_sheet_opens_again(self):
        source = (WEB/'game/keyboard.js').read_text(encoding='utf-8')
        part = source[source.index('const ARROWS'):source.index('// The rows of a talk are held')]
        at = source.index('window.onkeyup')
        up = source[at:source.index('\n}\n', at)+3]
        got = node('''
          let moved = 0
          const window = {}, sheet = {tagName: 'DIALOG', contains: () => true}, map = {tagName: 'DIV', contains: () => true}
          const $ = () => ({}), state = {}, document = {}, beep = () => {}, sideways = () => 0, pressed = {}, steer = () => {}
          const couchHost = () => null, talkHold = () => {}
          const pad = {candidates: () => [{matches: () => false}], marked: () => null, preferred: l => l[0], mark: () => moved++}
          const field = {menuPage: () => false, scrollGuide: () => false}
          %s
          %s
          const k = (root, repeat) => { const m = moved; menuKey({repeat}, 's', root); return moved - m }
          const out = [k(sheet, false), k(sheet, true)]
          window.onkeyup({key: 'S'})
          k(map, false)
          out.push(k(sheet, true), k(sheet, true), k(sheet, false))
          console.log(JSON.stringify(out))''' % (part, up))
        self.assertEqual([1, 1, 0, 0, 1], got)

    def test_a_direction_held_from_before_moves_no_cursor(self):
        source = (WEB/'game/controller.js').read_text(encoding='utf-8')
        at = source.index('let pageWas')
        part = source[at:source.index('\n}\n', at)+3]
        got = node('''
          let page = null
          const state = {fight: null}, sharedHand = {next: {match: ''}}
          const ui = {querySelectorAll: () => []}, field = {storyActive: () => page !== null, storyTicket: () => page}
          %s
          const nav = (x, dir) => freshNav({x, y: 0, nav: dir}).nav, out = []
          out.push(nav(1, 'right'))   // walking
          page = 7
          out.push(nav(1, 'right'), nav(1, 'right'), nav(0, ''), nav(1, 'right'), nav(1, 'right'))
          page = 8                    // the next page: the same push does not count there either
          out.push(nav(1, 'right'), nav(0, ''), nav(-1, 'left'))
          console.log(JSON.stringify(out))''' % part)
        self.assertEqual(['right', '', '', '', 'right', 'right', '', '', 'left'], got)

    def test_a_stick_held_into_a_battle_picks_nobody_to_come_in_next(self):
        """What was picked that way counted as the choice of the player."""
        source = (WEB/'game/controller.js').read_text(encoding='utf-8')
        at = source.index('let pageWas')
        part = source[at:source.index('\n}\n', at)+3]
        got = node('''
          globalThis.addEventListener = () => {}; globalThis.window = globalThis; globalThis.localStorage = {getItem: () => null, setItem() {}}
          globalThis.document = {documentElement: {lang: 'zh', dataset: {}, hasAttribute: () => false}, addEventListener() {}, querySelectorAll: () => []}
          const pad = await import('./pad.js')
          const state = {fight: null}, sharedHand = {next: {match: ''}}
          const ui = {querySelectorAll: () => []}, field = {storyActive: () => false, storyTicket: () => null}
          %s
          const s = pad.inputState(), out = []
          let now = 0
          // One second with the stick there, as the controller is read: every direction that arrives.
          const hold = x => { const got = []; for (let n = 0; n < 60; n++) { now += 16; const { nav } = freshNav(pad.sample(s, {x, y: 0, stick: true, held: {}}, now)); if (nav) got.push(nav) } out.push(got.length ? got[0] : '') }
          hold(1)                                  // walking
          state.fight = {id: 'b1'}; hold(1)        // the battle begins
          sharedHand.next.match = 'b1'; hold(1)    // and brings the hand
          hold(0); hold(1); hold(0); hold(-1)      // pushed anew, as often as one likes
          state.fight = {id: 'b2'}; hold(0); hold(1)
          sharedHand.next.match = 'b2'; hold(1); hold(0); hold(1)   // pushed while there was no hand yet
          console.log(JSON.stringify(out)); process.exit(0)''' % part)
        self.assertEqual(['right', '', '', '', 'right', '', 'left', '', 'right', '', '', 'right'], got)

    def test_a_shop_opens_on_the_way_out_and_swallows_the_presses_of_the_talk(self):
        got = node('''
          let now = 1000; performance.now = () => now
          globalThis.addEventListener = () => {}; globalThis.window = globalThis; globalThis.localStorage = {getItem: () => null, setItem() {}}
          const kinds = new Set(), sheet = {open: true, classList: {add: k => kinds.add(k), remove: k => kinds.delete(k), contains: k => kinds.has(k)}}
          globalThis.document = {documentElement: {lang: 'zh', dataset: {}, hasAttribute: () => false}, addEventListener() {}, querySelector: () => null,
            querySelectorAll: () => [], getElementById: id => id === 'fieldSheet' ? sheet : null}
          const shop = await import('./shop.js'), out = []
          out.push(shop.shopRests())
          shop.shopOpens(sheet)
          for (const ms of [200, 300, 400, 700]) { now += ms; out.push(shop.shopRests()) }
          console.log(JSON.stringify(out)); process.exit(0)''')
        self.assertEqual([False, True, True, True, False], got)


class OwnTeam(Town):
    def talk(self):
        """Seat 0 began the talk with the twins, seat 1 reads along."""
        f, s = self.f, SPOTS['maple']
        for i in (0, 1):
            f.players[i].update(region=s['z'], pos=[center(s['x'], s['y'])[0]+20*i, center(s['x'], s['y'])[1]+24])
            f.stop(i)
        for i in (0, 1):
            for form in ('charizard', 'blastoise'):
                f.add_mon(i, dict(f.books[i][0], form=form, key=form, level=30+i), card=False)
            f.party[i][:] = [0]
            f.manage(i, ['lead', 0])
        f.panel[0] = ('maple', f.ticket)
        f.panel[1], f.listen[1], f.mirror[1] = f.panel[0], 0, f.panel[0]

    def test_a_page_from_before_that_asks_for_the_suggested_team_changes_nothing(self):
        """The button is gone. An old page, or the same request twice, is turned down without a word."""
        for seat in (0, 1):
            with self.subTest(seat=seat):
                self.setUp()
                self.talk()
                f = self.f
                self.assertEqual(['coop'], [cmd for cmd, _ in f.point_of(seat)['buttons']])
                before = [list(p) for p in f.party], [p['lead'] for p in f.players], list(f.panel), list(f.notices)
                for _ in range(2):
                    f.act(seat, 'resolve', [f.panel[seat][1], 'recommend'])
                self.assertEqual(before, ([list(p) for p in f.party], [p['lead'] for p in f.players], list(f.panel), list(f.notices)))

    def test_the_team_can_be_changed_by_hand_before_a_battle(self):
        """Leave the talk, change it in the menu, and she goes on where she was."""
        self.talk()
        f = self.f
        f.act(0, 'dismiss', None)
        f.act(0, 'team', ['in', 2])
        f.act(0, 'team', ['lead', 2])
        self.assertEqual(2, f.party[0][0])
        f.act(0, 'site', 'maple')
        f.tick(.05)
        self.assertEqual('maple', f.panel[0] and f.panel[0][0])
        self.assertIn('coop', [cmd for cmd, _ in f.point_of(0)['buttons']])

    def test_the_ball_of_whoever_asks_is_spent(self):
        self.talk()
        f, s = self.f, SPOTS['maple']
        f.life.bags[0]['balls'] = f.life.bags[1]['balls'] = 3
        f.join_team = lambda *a, **k: True
        f.pressing = 1
        try:
            f.befriend(0, 'maple', dict(s, no_catch=False))
        finally:
            f.pressing = None
        self.assertEqual([3, 2], [bag['balls'] for bag in f.life.bags])


    def test_who_asked_reads_that_no_ball_is_left_and_whose_was_used(self):
        for mine, theirs, asked, told in ((0, 0, '还差一个精灵球。', None), (2, 0, '用的是', '用的是你的精灵球。')):
            with self.subTest(balls=(mine, theirs)):
                self.setUp()
                self.talk()
                f, s = self.f, SPOTS['maple']
                f.life.bags[0]['balls'], f.life.bags[1]['balls'] = mine, theirs
                f.join_team = lambda *a, **k: True
                f.notices, f.pressing = [None, None], 1
                try:
                    f.befriend(0, 'maple', dict(s, no_catch=False))
                finally:
                    f.pressing = None
                self.assertIn(asked, str(f.notices[1][1]))
                self.assertEqual(max(0, mine-1), f.life.bags[0]['balls'])
                if told:
                    self.assertIn(told, str(f.notices[0][1]))
                    self.assertNotIn('你的', str(f.notices[1][1]))
                else:
                    self.assertIsNone(f.notices[0])


class BothWantTheDuel(unittest.TestCase):
    setUp, hold, quarrel, PAIR = friends.Quarrel.setUp, friends.Quarrel.hold, friends.Quarrel.quarrel, friends.Quarrel.PAIR

    def test_one_alone_begins_no_duel(self):
        self.quarrel()
        f = self.f
        self.hold(None, None, .2)
        self.hold('go', None, 4)
        self.assertEqual([None, None], f.fights)
        self.assertEqual([SETTLE]*2, [p[0] for p in f.panel])
        f.act(0, 'resolve', [f.panel[0][1], 'go'])  # nor does a plain press
        self.assertEqual([None, None], f.fights)

    def alone(self, cmd):
        """Seat 0 holds it, and nothing at all comes from the other one."""
        f = self.f
        for _ in range(20):
            if f.panel[0]:
                f.act(0, 'pledge', [f.panel[0][1], cmd])
            f.tick(.1)

    def test_nobody_fights_a_friend_who_is_not_there(self):
        """The creature of the friend fought by itself, won, and then the page said that the loser had the say."""
        for there in (0, 1):
            for when in ('at once', 'later'):
                with self.subTest(there=there, when=when):
                    self.setUp()
                    self.quarrel()
                    f = self.f
                    self.hold(None, None, .2)
                    if when == 'later':
                        self.hold('go' if there == 0 else None, 'go' if there else None, 3)
                    f.pressed_at[there], f.pressed_at[1-there] = f.now, -999
                    f.tick(.1)
                    self.assertEqual([None, None], f.fights)
                    self.assertNotEqual(SETTLE, f.panel[there][0])
                    view = f.joint_view(there)
                    self.assertEqual((there, 'away'), (view['chief'], view['gone']))
                    for _ in range(20):
                        if f.panel[there]:
                            f.act(there, 'pledge', [f.panel[there][1], 'sleep'])
                        f.tick(.1)
                    self.assertEqual(([None, None], [None, None]), (f.panel, f.fights))

    def test_the_words_change_when_the_friend_is_back(self):
        self.quarrel()
        f = self.f
        self.hold(None, None, .2)
        f.pressed_at[0], f.pressed_at[1] = f.now, -999
        f.tick(.1)
        self.assertEqual('away', f.joint_view(0)['gone'])
        f.act(1, 'move', [1, 0])
        self.assertEqual('', f.joint_view(0)['gone'])

    def test_nobody_decides_alone_about_the_coins_of_both(self):
        f = self.f
        self.assertTrue(f.costs(FRAUD))
        self.assertFalse(f.costs(SETTLE))
        f.settling = dict(key=FRAUD, host=0, hour=None, duel=None)
        f.choose_alone(0, True, 'away')
        self.assertIsNone(f.decider)

    def test_the_small_print_says_what_happened(self):
        words = node('''
          globalThis.addEventListener = () => {}; globalThis.window = globalThis; globalThis.localStorage = {getItem: () => null, setItem() {}}
          globalThis.matchMedia = () => ({matches: false, addEventListener() {}})
          globalThis.document = {documentElement: {lang: 'zh', dataset: {}, hasAttribute: () => false}, addEventListener() {}, querySelector: () => null, querySelectorAll: () => [], getElementById: () => null}
          const { jointHint } = await import('./choices.js')
          console.log(JSON.stringify(['away', 'won'].map(gone => jointHint({here: true, chief: 0, gave: true, gone}, [], ['甲', '乙'])))); process.exit(0)''')
        self.assertEqual(['乙这会儿不在，这次甲来定', '乙赢了，可是这会儿不在，这次甲来定'], words)

    def test_a_friend_who_is_back_for_the_result_closes_it_and_decides_when_they_won(self):
        for outcome in ('A', 'B', 'draw', 'error'):
            for first in (0, 1):  # who closes their page first
                with self.subTest(outcome=outcome, first=first):
                    self.setUp()
                    self.quarrel()
                    f = self.f
                    self.hold(None, None, .2)
                    self.hold('go', 'go')
                    f.pressed_at[1] = -999  # gone during the duel
                    f.finish_trial(f.fights[0], outcome)
                    f.tick(.1)
                    f.act(1, 'move', [1, 0])  # back, and not on the button yet
                    f.act(1, 'move', [0, 0])
                    f.tick(.1)
                    f.act(first, 'ok', None)
                    for _ in range(20):
                        f.tick(.1)
                    self.assertEqual([first == 0, first == 1], [r is None for r in f.results])
                    self.assertEqual([None, None], f.panel)
                    f.act(1-first, 'ok', None)
                    f.tick(.1)
                    self.assertEqual([None, None], f.results)
                    if outcome in ('draw', 'error'):
                        self.assertEqual((None, [None, None]), (f.settling, f.panel))
                    else:
                        winner = 'AB'.index(outcome)
                        self.assertEqual((winner, False), (f.joint_view(0)['chief'], f.joint_view(0)['gave']))

    def test_a_duel_that_breaks_off_leaves_no_page_of_who_is_not_there(self):
        """Their open page kept both from ever sleeping again. Every end without a winner, and gone before or after it."""
        for outcome, there in ((o, t) for o in ('draw', 'error', 'retreat') for t in (False, True)):
            with self.subTest(outcome=outcome, there=there):
                self.setUp()
                self.quarrel()
                f = self.f
                self.hold(None, None, .2)
                self.hold('go', 'go')
                if not there:
                    f.pressed_at[1] = -999
                f.finish_trial(f.fights[0], outcome)
                f.act(0, 'ok', None)
                for _ in range(700):  # who fought and then went counts as gone after a minute
                    f.pressed_at[0] = f.now
                    f.tick(.1)
                self.assertEqual(([None, None], None, [None, 0]), (f.results, f.settling, f.split))
                before = f.life.offset
                f.life.rest(f, 0, 20)
                for _ in range(700):  # the friend counts as gone a minute after the battle
                    if f.panel[0]:
                        f.pressed_at[0] = f.now
                        f.act(0, 'pledge', [f.panel[0][1], 'sleep'])
                    f.tick(.1)
                self.assertNotEqual(before, f.life.offset)

    def test_a_winner_who_puts_the_controller_down_holds_nobody_up(self):
        self.quarrel()
        f = self.f
        self.hold(None, None, .2)
        self.hold('go', 'go')
        f.finish_trial(f.fights[0], 'B')
        f.act(0, 'ok', None)
        for _ in range(700):
            f.pressed_at[0] = f.now
            f.tick(.1)
        self.assertIsNone(f.results[1])
        self.assertIsNotNone(f.panel[0])
        self.assertEqual((0, 'won'), (f.joint_view(0)['chief'], f.joint_view(0)['gone']))
        self.alone('sleep')
        self.assertEqual([None, None], f.panel)

    def test_giving_way_counts_at_once_and_nobody_is_said_to_have_won(self):
        self.quarrel()
        f = self.f
        self.hold(None, None, .2)
        self.hold('go', 'yield')
        self.assertEqual([None, None], f.fights)
        view = f.joint_view(1)
        self.assertEqual((0, True), (view['chief'], view['gave']))
        words = node('''
          globalThis.addEventListener = () => {}; globalThis.window = globalThis; globalThis.localStorage = {getItem: () => null, setItem() {}}
          globalThis.matchMedia = () => ({matches: false, addEventListener() {}})
          globalThis.document = {documentElement: {lang: 'zh', dataset: {}, hasAttribute: () => false}, addEventListener() {}, querySelector: () => null, querySelectorAll: () => [], getElementById: () => null}
          const { jointHint } = await import('./choices.js')
          console.log(JSON.stringify([jointHint({here: true, chief: 0, gave: true}, [], ['甲', '乙']), jointHint({here: true, chief: 0, gave: false}, [], ['甲', '乙'])])); process.exit(0)''')
        self.assertNotIn('赢', words[0])
        self.assertIn('赢', words[1])


class InTheTown(Town):
    def test_a_ride_lights_the_stones_at_both_ends(self):
        f, tide = self.f, Z('tide_town')
        s = SPOTS['long_train']
        for i in (0, 1):
            f.players[i].update(region=s['z'], pos=center(s['x'], s['y']+1))
            f.signs[i].discard(mt.TOWN)
        f.signs[0].add(tide)
        f.signs[1].discard(tide)
        f.act(0, 'warp', tide)
        self.assertEqual(tide, f.players[0]['region'])
        for i in (0, 1):
            self.assertLessEqual({mt.TOWN, tide}, f.signs[i])
        for i in (0, 1, 0):  # there and back again, whoever chooses it
            for to in (mt.TOWN, tide):
                z = f.players[i]['region']
                f.players[i]['pos'] = center(*SIGNS[z][1:3])
                f.act(i, 'warp', to)
                self.assertEqual(to, f.players[i]['region'])

    def test_no_inner_mark_stands_behind_the_words_of_a_beaten_leader(self):
        f, s = self.f, SPOTS['maple']
        f.players[0].update(region=s['z'], pos=[center(s['x'], s['y'])[0], center(s['x'], s['y'])[1]+24])
        f.seen[0]['maple'] = '胜利'
        text, _ = f.challenge_panel(0, 'maple')
        self.assertNotIn('战胜', str(text))

    def test_one_press_more_on_the_last_page_begins_no_new_round(self):
        f = self.f
        f.players[1]['pos'] = center(50, 40)
        self.go(0, 'game_koi')
        self.assertIsNotNone(f.town_play[0])
        f.town_play[0].finish()
        self.run_for(3)
        self.tap(0, 'a')
        self.assertIsNone(f.town_play[0])
        f.act(0, 'site', 'game_koi')
        self.assertIsNone(f.town_play[0])
        self.run_for(1)
        f.act(0, 'site', 'game_koi')
        self.assertIsNotNone(f.town_play[0])

    def test_a_friend_far_away_gets_a_small_line_and_no_page(self):
        f = self.f
        s = SPOTS['game_koi']
        f.players[0].update(region=s['z'], pos=center(s['x'], s['y']))
        f.players[1]['pos'] = center(50, 40)
        f.act(0, 'site', 'game_koi')
        self.assertEqual([None, None], f.panel)
        self.assertEqual('koi', f.town_view(1)['invite']['kind'])
        self.assertIsNone(f.town_play[1])

    def test_the_fifth_stamp_leaves_the_headdress_on(self):
        f = self.f
        f.players[0]['accessories'] = {'head': 'goggles'}
        for kind, _ in mt.STAMPS[:5]:
            f.town_stamp(0, kind)
        self.assertIn(mt.CROWN, f.life.wardrobe[0])
        self.assertEqual('goggles', f.players[0]['accessories']['head'])

    def test_whoever_chose_the_floor_rides_along(self):
        f, s = self.f, SPOTS[mt.LIFT]
        f.players[0].update(region=s['z'], pos=center(s['x'], s['y']+1))
        f.players[1].update(region=s['z'], pos=center(s['x']+11, s['y']+4))
        f.panel[0] = (mt.LIFT, f.ticket)
        f.panel[1], f.listen[1], f.mirror[1] = f.panel[0], 0, f.panel[0]
        f.act(1, 'resolve', [f.panel[1][1], 'floor3'])
        self.assertEqual([mt.FLOORS[3]]*2, [p['region'] for p in f.players])


@unittest.skipUnless(shutil.which('node'), 'runs the code of the page, which needs node')
class FirstWhatCanBeUsed(Town):
    def look(self, region, x, y, face=4, dx=0):
        f = self.f
        u, v = center(x, y)
        f.players[1].update(region=mt.TOWN, pos=center(50, 40))
        f.players[0].update(region=region, pos=[u+dx, v], face=face, moving=False)
        f.stop(0)
        page = Page()
        try:
            return page.look(f, 0)['sent']
        finally:
            page.close()

    def test_cabinet_table_and_board(self):
        for key, spots in {sprout.BOX: ((15, 6), (16, 6), (14, 6)), 'sprout_exam': ((9, 6), (8, 6), (10, 6))}.items():
            for x, y in spots:
                with self.subTest(key=key, at=(x, y)):
                    self.assertEqual(['site', key], self.look(SPOTS[key]['z'], x, y))
        for x in (28, 29):
            self.assertEqual(['site', mt.BOARD], self.look(mt.TOWN, x, 14))

    def test_the_egg_table_comes_before_the_girl_behind_it(self):
        sent = self.look(Z('room.maple_gym'), 8, 15)
        self.assertEqual('use', next(iter(sent[1])), sent)



class SaidOnce(Town):
    def evening(self, choice=('keep', 'keep')):
        f = self.f
        f.tide_story.update(active=True, met=True, heard=True, accepted=True, choice=list(choice))
        f.flags['lake_home'] = '1'
        f.finds[0].update(lamplight.LAMP_KEY)
        s = SPOTS['lamplight']
        for i, dx in ((0, -1), (1, 1)):
            f.players[i].update(region=s['z'], pos=center(s['x']+dx, s['y']+1))
        f.life.offset += (18.5-f.life.hour(f.now)) % 24*HOUR
        f.panel, f.words = [None, None], [[], []]
        f.act(0, 'site', 'lamplight')
        self.run_for(.3)

    def test_the_evening_with_ampharos_closes_the_page_and_ends_with_the_present(self):
        f = self.f
        self.evening()
        self.assertIn('stay', [b[0] for b in f.actions(0)['buttons']])
        coins = f.life.coins[0]
        f.act(0, 'resolve', [f.panel[0][1], 'stay'])
        self.run_for(.3)
        self.assertEqual('sit', f.tide_scene['kind'])
        self.assertIsNone(f.panel[0], 'the page it was chosen on is gone')
        self.assertEqual(coins, f.life.coins[0], 'nothing is given behind their back')
        self.run_for(9)
        self.assertIsNone(f.tide_scene)
        rows = [str(row['text']) for row in f.actions(0)['dialogue']]
        self.assertEqual([lamplight.LAMP_END, '乔叔送来 3 个精灵球和 20 金币。'], rows)
        self.assertEqual(coins+20, f.life.coins[0])
        self.assertEqual('done', f.seen[0]['lamplight'])

    def test_the_old_photo_is_what_the_journal_sends_them_with(self):
        f = self.f
        f.tide_story.update(active=True, met=True, heard=True, accepted=True, choice=['keep', 'keep'])
        self.assertIn('旧照', f.tide_goal_location(0, 'lamplight')['next'])
        f.tide_story['choice'] = [None, None]
        self.assertIn('面包', f.tide_goal_location(0, 'lamplight')['next'])


class Parcels(Town):
    def test_a_parcel_is_handed_over_wherever_the_wheel_can_be_ridden(self):
        f = self.f
        for x in (22, 23, 24):
            with self.subTest(x=x):
                f.town_job = None
                f.players[0].update(region=mt.TOWN, pos=center(54, 32))
                f.players[1].update(region=mt.TOWN, pos=center(50, 40))
                f.town_deliver(0)
                f.town_job['goals'] = {0: 3}
                f.players[0]['pos'] = center(x, 45)
                f.act(0, 'site', 'game_ferris')
                self.run_for(.2)
                f.act(0, 'site', 'game_ferris')
                self.assertEqual({0}, f.town_job['done'])
                self.assertIsNone(f.town_play[0])


    def test_after_a_restart_they_are_told_where_the_parcel_is(self):
        f = self.f
        f.town_deliver(0)
        f.want_save = False
        f.town_deliver(1)
        self.assertTrue(f.want_save)
        f.town_job['done'].add(1)
        saved = json.loads(json.dumps(registry.saved(f)))
        self.assertEqual([0], saved['maple_town'])
        self.setUp()
        self.f.words = [[], []]
        registry.load(self.f, saved)
        self.assertIsNone(self.f.town_job)
        self.assertEqual([1, 0], [len(row) for row in self.f.words])
        self.assertIn('送货站', str(self.f.words[0]))
        for old in (None, 'x', [7, True]):  # saves from before, and damaged ones
            registry.load(self.f, dict(saved, maple_town=old))
        self.assertEqual([1, 0], [len(row) for row in self.f.words])


class Taster(Town):
    def test_it_is_there_on_the_next_day_and_the_others_come_as_often_as_before(self):
        f = self.f
        f.flags[maple_eggs.WANTED] = '1'
        for i in (0, 1):
            f.players[i].update(region=MEADOW, pos=center(20+i, 24))
        self.run_for(.3)
        for _ in range(3):
            f.life.offset += 24*HOUR
            self.run_for(meadow_road.TASTER_BACK+1)
            self.assertGreaterEqual(len(self.wild()), 1)
        kinds = []
        for flag in (False, True):
            g = field()
            g.flags.pop(maple_eggs.WANTED, None)
            if flag:
                g.flags[maple_eggs.WANTED] = '1'
            g.rng.seed(4)
            g.eco.seed(4)
            for _ in range(20):
                for m in list(g.local[MEADOW].values()):
                    g.take(m)
                g.populate_wild_day(MEADOW)
                kinds.append([flag, [m['key'] for m in g.local[MEADOW].values()]])
        self.assertEqual([k for flag, k in kinds if not flag], [k for flag, k in kinds if flag])

    def wild(self):
        return [m for m in self.f.local[MEADOW].values() if m['key'] == 'snorlax']

    def test_nothing_hides_it(self):
        f = self.f
        f.flags[maple_eggs.WANTED] = '1'
        for i in (0, 1):
            f.players[i].update(region=MEADOW, pos=center(20+i, 24))
        self.run_for(.3)
        for by_itself in [None]*8+[(55, 6), (61, 43)]*2:  # in the corn; behind a sheaf and the trees
            for m in self.wild():
                f.take(m)
            if by_itself:
                f.spawn(MEADOW, list(center(*by_itself)), 'snorlax')
                self.assertTrue(f.mead_covered(self.wild()[0]['pos']))
            f.mead_taster_at = f.now
            self.run_for(.3)
            self.assertEqual(1, len(self.wild()))
            self.assertFalse(f.mead_covered(self.wild()[0]['pos']))
            self.assertGreater(min(dist(self.wild()[0]['pos'], p['pos']) for p in f.players), 435)
        for x in range(4, 60, 5):  # wherever they arrive there is a place
            for y in range(4, 44, 5):
                for i in (0, 1):
                    f.players[i]['pos'] = center(x+i, y)
                for m in self.wild():
                    f.take(m)
                f.mead_taster_at = f.now
                f.mead_taster()
                self.assertEqual(1, len(self.wild()), (x, y))

    def test_the_notice_brings_a_snorlax_until_one_is_caught(self):
        f = self.f
        for i in (0, 1):
            f.players[i].update(region=mt.GYM, pos=center(20+i, 16))
        self.run_for(.2)
        f.act(0, 'site', maple_eggs.TASTING)
        self.run_for(2)
        said = ''.join(str(row['text']) for row in f.actions(0)['dialogue'])
        self.assertIn('风车草原', said)
        f.panel = [None, None]
        for i in (0, 1):
            f.players[i].update(region=MEADOW, pos=center(20+i, 24))
        self.run_for(.3)
        for m in self.wild():
            f.take(m)
        self.run_for(meadow_road.TASTER_BACK+1)
        self.assertEqual(1, len(self.wild()))
        self.assertGreater(min(dist(self.wild()[0]['pos'], p['pos']) for p in f.players), 435)
        f.take(self.wild()[0])
        self.run_for(1)
        self.assertEqual([], self.wild())
        self.run_for(meadow_road.TASTER_BACK)
        self.assertEqual(1, len(self.wild()), 'one that got away comes back')
        f.take(self.wild()[0])
        f.books[1].append(dict(f.books[1][0], key='snorlax'))
        self.run_for(meadow_road.TASTER_BACK+2)
        self.assertEqual([], self.wild())


class StartingPoints(unittest.TestCase):
    def test_every_start_of_the_stage_is_a_story_that_is_really_over(self):
        path = WEB.parent/'tools/stage/server.py'
        spec = importlib.util.spec_from_file_location('stage_server', path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        for n in range(7):
            with self.subTest(n=n):
                f = field()
                f.flags.clear()
                module.Stage.station(SimpleNamespace(f=f, quiet=lambda: None), n)
                self.assertEqual(n+1, f.order_stage())
                self.assertFalse(f.lake_dragon_here())
                self.assertFalse(n >= 3 and (f.bay_legacy() or f.bay_phase() != 'calm'))
                goal = f.goal(0)
                # Only for the photo that is still theirs to give, never as if Ampharos were in need of help.
                self.assertFalse(goal and goal['id'] == 'lamplight' and not (n >= 3 and f.bay_photo_waits()), goal)
                self.assertNotIn(bay_data.GIVEN, f.flags)  # a scene to be played, not one that is over


class OldPhoto(Town):
    """Two rounds of play never got from the photo to the evening: here every step of it by the buttons."""

    def press(self, z, key, cmd, x=0, y=1):
        f, s = self.f, SPOTS[key]
        f.panel, f.words = [None, None], [[], []]
        for i in range(2):
            f.stop(i)
            f.players[i].update(region=z, pos=center(s['x']+x, s['y']+y))
        f.act(0, 'site', key)
        self.run_for(.3)
        self.assertIn(cmd, [b[0] for b in f.actions(0)['buttons']], key)
        f.act(0, 'resolve', [f.panel[0][1], cmd])
        self.run_for(.3)

    def dragon(self):
        f, s = self.f, SPOTS['lamplight']
        f.panel, f.words = [None, None], [[], []]
        for i in range(2):
            f.stop(i)
            f.players[i].update(region=s['z'], pos=center(s['x'], s['y']+1))
        f.act(0, 'site', 'lamplight')
        self.run_for(.3)
        return str(f.actions(0)['text'])

    def look_at(self, room):
        f, (x, y) = self.f, MAPS[room]['inspect']
        spot = next(center(x+a, y+b) for a, b in ((0, 1), (0, 2), (1, 1), (-1, 1), (1, 0), (-1, 0)) if clear(center(x+a, y+b), room))
        f.panel, f.words = [None, None], [[], []]
        for i in range(2):
            f.stop(i)
            f.players[i].update(region=room, pos=list(spot))
        self.run_for(.3)
        if f.panel[0] and f.panel[0][0] == bay_data.NORTH:  # what the photo means is said there first
            for i in range(2):
                f.act(i, 'dismiss', None)
        f.act(0, 'interact', 'inspect')
        self.run_for(1.5)
        self.assertIn(room, f.finds[0], f.panel)

    def test_from_the_hold_to_the_evening_beside_ampharos(self):
        path = WEB.parent/'tools/stage/server.py'
        spec = importlib.util.spec_from_file_location('stage_server', path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        # As the story leaves it, and from the starting point the players used; with a friend, and alone.
        for played, solo in ((True, False), (False, False), (True, True), (False, True)):
            with self.subTest(played=played, solo=solo):
                self.setUp()
                f = self.f
                f.solo = solo
                f.tide_story['letters'] = None
                module.Stage.station(SimpleNamespace(f=f, quiet=lambda: None), 3)
                if played:
                    del f.flags[bay_data.PHOTO]
                    self.assertEqual(bay_data.BOX, f.bay_goal()['id'])  # the journal leads there
                    self.press(bay_data.HOLD, bay_data.BOX, 'lift')
                self.assertIn(bay_data.PHOTO, f.flags)
                self.assertTrue(f.keepsake(0, 'bay_photo'))
                self.assertIn('旧照', f.tide_goal_location(0, 'lamplight')['next'])
                self.press(Z('tide_town'), 'lamplight', 'give_photo')
                self.assertIn(bay_data.GIVEN, f.flags)
                self.assertEqual(bay_data.LAMP, f.panel[0][0])
                words = [str(row['text']) for row in f.actions(0)['dialogue']]
                self.assertIn('电龙的旧底片', words[-1], 'the next step is said at once')
                self.assertNotIn('傍晚', words[-1])
                self.assertIn('电龙的旧底片', self.dragon())  # and it says so again itself
                self.assertEqual(['灯塔里小桌上的「电龙的旧照片」', '照相馆柜台右端的「电龙的旧底片」'], self.open_things(0))
                self.look_at(Z('room.photo_studio'))
                self.press(Z('room.lighthouse'), 'old_photo', 'continue')
                self.assertEqual([], self.open_things(0))
                f.life.offset += (12-f.life.hour(f.now)) % 24*HOUR
                self.assertIn('傍晚六点到九点', self.aside(0))
                self.assertIn('傍晚六点到九点', self.dragon())
                self.assertNotIn('stay', [b[0] for b in f.actions(0)['buttons']])
                f.life.offset += (18.5-f.life.hour(f.now)) % 24*HOUR
                self.assertIn('太阳正在落山', self.aside(0))
                self.press(Z('tide_town'), 'lamplight', 'stay')
                self.run_for(11)
                self.assertEqual('done', f.seen[0]['lamplight'])
                self.assertIsNone(self.aside(0))

    # ---- The second entry of the journal ----
    def aside(self, i):
        lamp = self.f.trip_view(i).get('lamp', {})
        return str(lamp['aside']['hint']) if 'aside' in lamp else None

    def open_things(self, i):
        return [thing for thing in ('灯塔里小桌上的「电龙的旧照片」', '照相馆柜台右端的「电龙的旧底片」', '沉船底舱墙上的「黄铜铭牌」')
                if thing in self.aside(i)]

    def given(self, hour=10):
        f = self.f
        f.tide_story.update(active=True, met=True, heard=True, accepted=True, choice=['keep', 'keep'], letters=None)
        f.flags.update({'lake_home': '1', bay_data.PHOTO: '1', bay_data.GIVEN: '1', 'tide_photo': '1'})
        f.life.offset += (hour-f.life.hour(f.now)) % 24*HOUR

    def dragon_spot(self, i):
        f = self.f
        f.players[i].update(region=Z('tide_town'))
        return next(s for s in f.trip_view(i)['spots'] if s['id'] == 'lamplight')

    def test_each_of_the_two_looks_at_one_thing_and_it_counts_for_both(self):
        f = self.f
        self.given()
        goal = f.goal(0)
        self.assertNotEqual('lamplight', goal and goal['id'], 'the main road goes on beside it')
        self.assertFalse(self.dragon_spot(0)['done'], 'not ticked before the evening')
        studio, light = Z('room.photo_studio'), Z('room.lighthouse')
        x, y = MAPS[studio]['inspect']
        f.players[1].update(region=studio, pos=center(x, y+1))
        self.assertEqual(([[x, y]], '电龙的旧底片'), tuple(f.trip_view(1)['lamp'][k] for k in ('at', 'item')))
        s = SPOTS['old_photo']
        f.players[0].update(region=light, pos=center(s['x'], s['y']+1))
        self.assertEqual('电龙的旧照片', next(str(q['name']) for q in f.trip_view(0)['spots'] if q['id'] == 'old_photo'))
        self.assertTrue(next(q for q in f.trip_view(0)['spots'] if q['id'] == 'old_photo')['first'], 'before the stove')
        f.act(1, 'interact', 'inspect')
        self.run_for(1)
        for i in range(2):
            self.assertEqual(['灯塔里小桌上的「电龙的旧照片」'], self.open_things(i))
        self.assertNotIn('at', f.trip_view(1)['lamp'])
        f.panel = [None, None]
        f.act(0, 'site', 'old_photo')
        self.run_for(1)
        for i in range(2):
            self.assertIn('傍晚六点到九点', self.aside(i))

    def test_whoever_sits_there_may_get_up_earlier(self):
        f = self.f
        self.given(18.5)
        f.finds[1].update(lamplight.LAMP_KEY)  # an older save, looked at by the friend alone
        self.dragon()
        f.act(0, 'resolve', [f.panel[0][1], 'stay'])
        self.run_for(.3)
        scene = f.tide_scene
        self.assertTrue(f.trip_view(0)['tide']['scene']['dusk'])
        rise = lambda i: any(s['id'] == lamplight.RISE for s in f.spots_for(i, Z('tide_town')))
        f.act(1, 'site', lamplight.RISE)
        self.assertIs(scene, f.tide_scene, 'not by the press that began it')
        self.run_for(scene['at']+6.5-f.now)
        self.assertIs(scene, f.tide_scene, 'time for the sea')
        self.assertTrue(rise(0) and rise(1))
        f.act(1, 'site', lamplight.RISE)
        self.assertIsNone(f.tide_scene)
        self.assertIn(lamplight.LAMP_END, [str(row['text']) for row in f.actions(0)['dialogue']])
        self.assertFalse(rise(0))

    def test_an_older_save_goes_on_and_gives_nothing_twice(self):
        f = self.f
        self.given(18.5)
        f.finds[0].add(Z('room.photo_studio'))
        f.seen[1]['old_photo'] = '小桌上的旧照片'
        self.assertTrue(f.lamp_ready(0) and f.lamp_ready(1))
        f.seen[0]['lamplight'] = 'done'
        coins = list(f.life.coins)
        f.lamp_answer(0)
        f.lamp_answer(1)
        f.lamp_answer(1)
        self.assertEqual([coins[0], coins[1]+20], f.life.coins)
        self.assertTrue(self.dragon_spot(0)['done'])

    def test_the_photo_in_the_bag_comes_before_the_evening(self):
        f = self.f
        self.given(18.5)
        del f.flags[bay_data.GIVEN]
        for finds in f.finds:
            finds.update(lamplight.LAMP_KEY)
        self.assertFalse(f.lamp_ready(0))
        self.dragon()
        self.assertIn('give_photo', [b[0] for b in f.actions(0)['buttons']])
        f.act(0, 'resolve', [f.panel[0][1], 'give_photo'])
        self.run_for(.3)
        self.assertIn('太阳正在落山', str(f.actions(0)['dialogue'][-1]['text']))
        self.dragon()
        self.assertIn('stay', [b[0] for b in f.actions(0)['buttons']])


class Reeds(Town):
    def test_who_lacks_the_partner_hears_that_the_friend_has_one(self):
        f = self.f
        from creatures.field_data import ability
        key, tag = 'reed', '寻物'
        mon = next(k for k in FORMS if ability(k) == tag)
        for book in f.books:
            for m in book:
                m['form'] = next(k for k in FORMS if ability(k) != tag)
        self.assertIn('先记着', str(f.clue_panel(0, key)[0]))
        f.books[1][f.party[1][0]]['form'] = mon
        said = str(f.clue_panel(0, key)[0])
        self.assertIn('队里的', said)
        self.assertIn(str(FORMS[mon]), said)


if __name__ == '__main__':
    unittest.main()
