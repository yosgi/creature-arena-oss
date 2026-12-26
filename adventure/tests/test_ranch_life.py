"""Everyday stories on the ranch: all three can be finished, each gift is given once, saves
continue, and the main story about Axiang is untouched.
"""
import json
import math
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from activities.life import HOUR
from reading import answer
from rooms import saves
from rooms.room import Room
from stories import people, ranch_stage, scenes
from stories.ranch import CALL, LOST, SHEEP
from stories.ranch_life import (
    CARDS,
    BLANKET, BOARD, CARRY, COUNTED, DAIRYMAID, DOG, DOG_HOME, EWE, HEARD, KITE, KITE_KID, LETTER,
    DOG_POST, DOG_TIME, FLOWN, LOOKS, RANCH, REPLY, ROPE, SCENERY, SHEPHERD, STORY, WEAVER, WOOL,
)
from world.places import SPOTS
from world.regions import MAPS, TILE, TOWN, Z, center, clear

WEB = Path(__file__).resolve().parents[1]/'web'


class RanchLifeTests(unittest.TestCase):
    def setUp(self):
        folder = self.enterContext(tempfile.TemporaryDirectory())
        self.room = Room()
        self.room.path = Path(folder) / 'ABCDEFGH.gz'
        self.room.tokens = ['a', 'b']
        game = self.room.game
        game.solo = False
        game.players[0]['name'], game.players[1]['name'] = '甲', '乙'
        game.open_picker()
        game.choose(0, [0])
        game.choose(1, [1])
        self.f = game.field
        for seat in (0, 1):
            self.f.act(seat, 'resolve', [self.f.actions(seat)['ticket'], 'continue'])

    def hear(self, key, i=0):
        """A talk read to its last page."""
        self.f.act(i, 'heard', self.talk(key, i=i)['ticket'])
        self.f.panel[:] = [None, None]

    def talk(self, key, cmd=None, i=0):
        s = next(p for p in self.f.locations(SPOTS[key]['z']) if p['id'] == key)
        self.f.players[i].update(region=s['z'], pos=center(s['x'], s['y']))
        self.f.inspect(i, key)
        point = self.f.actions(i)
        if cmd:
            self.assertIn(cmd, [b[0] for b in point['buttons']], key)
            answer(self.f, i, cmd)
        return point

    def test_nobody_tells_the_same_long_story_twice(self):
        for key in (WEAVER, KITE_KID):
            # The other trainer is away: a friend beside who has not heard it makes it long again.
            self.f.players[1].update(region=TOWN, pos=center(20, 20))
            first = self.talk(key)
            self.close()
            self.assertEqual(first['dialogue'], self.talk(key)['dialogue'])  # closed at once
            self.f.act(0, 'heard', self.f.panel[0][1])
            self.f.panel[:] = [None, None]
            self.f.players[0].update(region=TOWN, pos=center(20, 20))
            self.assertEqual(len(first['dialogue']), len(self.talk(key, i=1)['dialogue']))
            self.f.panel[:] = [None, None]
            self.f.players[1].update(region=TOWN, pos=center(20, 20))
            again = self.talk(key)
            self.assertLess(len(again['dialogue']), len(first['dialogue']), key)
            self.assertNotEqual(first['dialogue'][0], again['dialogue'][0])
            self.f.panel[:] = [None, None]

    def test_people_are_talked_to(self):
        self.f.seen[0]['wind'] = '胜利'
        self.assertEqual('对话', self.spot('farm_reins')['verb'])
        for key in LOOKS:
            self.assertEqual('对话', self.spot(key)['verb'])

    def pass_time(self, seconds):
        self.f.now += seconds
        self.f.tick(.05)

    def spot(self, key):
        return next((p for p in self.f.locations(SPOTS[key]['z']) if p['id'] == key), None)

    def test_every_panel_opens_with_a_line_and_known_speakers(self):
        speakers = {'旁白', '棉婆婆', '老杜', '团嫂', '小豆', *(p.get('name') for p in self.f.players), '主角 A', '主角 B'}
        self.f.seen[0]['wind'] = '胜利'  # from then on two of the flock stop on the road to the lake
        for key in STORY:
            point = self.talk(key)
            self.assertTrue(point['dialogue'], key)
            self.assertLessEqual({r['speaker'] for r in point['dialogue']}, speakers, key)
        for key in SCENERY:
            self.assertEqual([], self.talk(key)['buttons'])

    def test_blanket_needs_three_tufts_and_pays_both_players_once(self):
        self.assertEqual([], self.talk(WEAVER)['buttons'])
        for key in WOOL:
            self.talk(key, 'take')
            self.assertIsNone(self.spot(key))
        before = [b.get('snack', 0) for b in self.f.life.bags]
        self.talk(WEAVER, 'ewe', i=1)
        self.assertIn('替我盖上去', self.f.actions(1)['text'])
        self.assertEqual('ewe:1', self.f.flags[CARRY])
        self.assertEqual([n+2 for n in before], [b.get('snack', 0) for b in self.f.life.bags])
        self.assertFalse(self.spot(EWE)['blanket'])
        self.assertEqual([], self.talk(WEAVER)['buttons'])
        self.assertEqual([n+2 for n in before], [b.get('snack', 0) for b in self.f.life.bags])

    def carry(self, whom='lamb', seat=0):
        f = self.f
        f.flags.update({k: '1' for k in WOOL}, **{CARRY: f'{whom}:{seat}'})
        s = self.spot(SHEEP if whom == 'lamb' else EWE)
        for i in (0, 1):
            f.players[i].update(region=RANCH, pos=center(s['x']-1+2*i, s['y']))
            f.seen[i][CALL] = 1
        self.close()
        f.tick(.05)
        return s

    def test_the_blanket_lies_there_only_when_somebody_has_laid_it_on(self):
        for whom, key in (('lamb', SHEEP), ('ewe', EWE)):
            for seat in (0, 1):
                self.setUp()
                self.carry(whom)
                f, s = self.f, self.spot(key)
                self.assertEqual((True, '盖上毯子', False), (s['call'], s['verb'], s['blanket']))
                self.assertNotIn('call', self.spot(EWE if key == SHEEP else SHEEP))
                self.assertIn('毯子', f.notices[1][1])  # both hear where it goes
                cards = lambda: [n for k, n in people.met(f, 0).items() if k in (WEAVER, EWE)]
                before = cards()
                f.inspect(seat, key)
                self.assertIsNone(f.panel[seat])  # no words
                self.assertEqual(whom, f.flags[BLANKET])
                self.assertNotIn(CARRY, f.flags)
                self.assertTrue(self.spot(key)['blanket'])
                self.assertNotEqual(before, cards())
                self.assertEqual([True, True], f.ranch_acts['blanket']['seats'])
                self.assertTrue(all(scenes.hushed(f, i) for i in (0, 1)))
                for i in (0, 1):
                    self.assertEqual(1, sum('轻轻盖' in str(row) for row in f.log[i]))
                f.inspect(1-seat, key)  # the friend pressed as well: it looks at the sheep now
                self.assertEqual(1, sum('轻轻盖' in str(row) for row in f.log[0]))
                self.close()
                self.pass_time(7)
                self.assertEqual('', scenes.hushed(f, 0))
                self.assertIn('闭上了眼睛' if whom == 'ewe' else '睡得更沉', f.notices[1-seat][1])
                self.assertIn('正合适', self.talk(WEAVER)['text'])

    def test_the_blanket_is_not_lost_on_the_way(self):
        self.carry()
        f = self.f
        self.assertEqual(0, f.farm_bearer())
        f.offline[0] = True
        self.assertEqual(1, f.farm_bearer())  # the friend has it
        f.offline[0] = False
        f.players[0]['region'] = Z('tide_town')
        self.assertEqual(1, f.farm_bearer())
        f.players[1]['region'] = Z('tide_town')
        self.assertEqual(0, f.farm_bearer())
        f.tick(.05)
        f.notices[0] = None
        f.players[0].update(region=RANCH, pos=center(30, 33))
        f.tick(.05)
        self.assertIn('南边草地', f.notices[0][1])
        f.notices[0] = None
        f.tick(.05)
        self.assertIsNone(f.notices[0])  # once
        self.reload()
        self.assertEqual(('lamb', None), (self.f.farm_carried(), self.f.flags.get(BLANKET)))
        self.hear(WEAVER)
        self.assertIn('还抱着', self.talk(WEAVER)['text'])
        self.close()
        self.assertIsNone(self.spot(WOOL[0]))
        self.assertNotIn('捡到羊毛', self.talk(BOARD)['text'])

    def test_nobody_covers_a_lamb_that_is_awake(self):
        self.carry()
        f = self.f
        f.flags[LOST] = '1'
        self.assertNotIn('call', self.spot(SHEEP))
        f.inspect(0, SHEEP)
        self.assertIn('醒着', f.actions(0)['text'])
        self.assertIn(CARRY, f.flags)

    def test_nothing_else_is_done_with_both_hands_at_the_blanket(self):
        s = self.carry('ewe')
        f = self.f
        f.inspect(0, EWE)
        tries = [('site', KITE_KID), ('interact', dict(play='ranch_stones')), ('interact', dict(ride='on')),
                 ('interact', dict(talk=0)), ('interact', dict(skill='x')), ('rest', 20), ('buy', ['bread', 1]),
                 ('skill', 'x'), ('use', 'bread'), ('sign', 1), ('search', None), ('fish', [1, 1]),
                 ('bond', ['poke']), ('bond', ['five']), ('egg', ['ball', 1]), ('duel', None), ('throw', None)]
        for i in (0, 1):
            self.assertTrue(f.trip_view(i)['hands'])
            # Their partners keep out of the way of the sheep.
            self.assertEqual(list(center(s['x'], s['y'])), f.attention(i))
            for action, value in tries:
                f.notices[i] = None
                f.act(i, action, value)
                self.assertEqual('嘘，先等它睡稳。', f.notices[i] and f.notices[i][1], (i, action, value))
                self.assertIsNone(f.panel[i])
                self.assertIsNone(f.rest[i])
        # A step away lets go, for that one alone.
        self.assertEqual('', scenes.refuses(f, 0, 'axis', [1, 0]))
        f.players[0]['pos'][0] += 12
        f.tick(.05)
        self.assertEqual([False, True], [f.trip_view(i)['hands'] for i in (0, 1)])
        self.assertEqual('', scenes.refuses(f, 0, 'interact', dict(play='ranch_stones')))
        self.assertEqual(scenes.BUSY, scenes.refuses(f, 0, 'rest', 20))  # the hour would change for both
        self.pass_time(7)
        self.assertFalse(f.trip_view(1)['hands'])
        self.assertEqual('', scenes.refuses(f, 1, 'site', KITE_KID))
        self.assertTrue(s)

    def test_the_blanket_has_to_be_brought_to_the_sheep(self):
        for seat in (0, 1):
            self.setUp()
            s = self.carry('ewe', seat)
            f, other = self.f, 1-seat
            self.assertIn('抱好了', f.notices[seat][1])
            self.assertIn('怀里', f.notices[other][1])
            f.players[seat]['pos'] = center(26, 33)
            f.tick(.05)
            verb = lambda i: next(p for p in f.trip_view(i)['spots'] if p['id'] == EWE)['verb']
            self.assertEqual(('盖上毯子', '等好友抱毯子来'), (verb(seat), verb(other)))
            f.notices[:] = [None, None]
            f.inspect(other, EWE)
            self.assertIn(CARRY, f.flags)
            self.assertIsNone(f.panel[other])
            self.assertIn('抱过来', f.notices[other][1])
            self.assertIn('白糖身边等着', f.notices[seat][1])
            f.notices[seat] = None
            f.inspect(other, EWE)
            self.assertIsNone(f.notices[seat])  # not at every press
            # In the shed it is on its way as well.
            f.players[seat]['region'] = SPOTS[WEAVER]['z']
            f.inspect(other, EWE)
            self.assertIn(CARRY, f.flags)
            # Beside the sheep, but in a talk.
            f.players[seat].update(region=RANCH, pos=center(s['x'], s['y']))
            f.panel[seat] = (BOARD, 1)
            f.inspect(other, EWE)
            self.assertEqual(scenes.BUSY, f.notices[other][1])
            f.panel[seat] = None
            self.assertEqual('盖上毯子', verb(other))
            f.inspect(other, EWE)
            self.assertEqual([True, True], f.ranch_acts['blanket']['seats'])

    def test_one_who_is_busy_beside_the_sheep_hears_what_to_do(self):
        def ride(f):
            f.players[0]['ride'] = dict(form='rapidash')
        def fish(f):
            f.life.lines[0] = dict(phase='wait')
        def sit(f):
            f.rest[0] = dict(id='x', seat=0, at=0)
        def read(f):
            f.panel[0] = (BOARD, 1)
        for busy, words in ((ride, '下马来'), (fish, '收了鱼竿'), (sit, '起来吧'), (read, '说完了')):
            self.setUp()
            self.carry('ewe')
            f = self.f
            busy(f)
            f.notices[:] = [None, None]
            f.inspect(1, EWE)
            self.assertEqual(scenes.BUSY, f.notices[1][1])
            self.assertIn(words, f.notices[0][1])
            f.notices[0] = None
            f.now += 5
            f.inspect(1, EWE)
            self.assertIsNone(f.notices[0])
            f.now += 6
            f.inspect(1, EWE)
            self.assertIn(words, f.notices[0][1])
            self.assertIn(CARRY, f.flags)

    def test_nobody_waits_for_ever_for_the_blanket(self):
        for seat in (0, 1):
            for near in (False, True):  # somewhere on the ranch, or beside the sheep with a page open
                self.setUp()
                s = self.carry('ewe', seat)
                f, other = self.f, 1-seat
                if near:
                    f.panel[seat] = (BOARD, 1)
                else:
                    f.players[seat]['pos'] = center(26, 33)
                self.pass_time(70)
                self.assertEqual(seat, f.farm_bearer())  # nobody has called yet
                f.inspect(other, EWE)
                self.pass_time(50)
                f.inspect(other, EWE)  # another press does not start the wait anew
                self.assertEqual(seat, f.farm_bearer())
                f.panel[other] = None  # had listened to what the other one reads, and put it away
                f.tick(.05)
                f.notices[:] = [None, None]
                self.pass_time(11)
                self.assertEqual(other, f.farm_bearer())
                self.assertIn('驮过来了', f.notices[other][1])
                self.assertIn('送过去了', f.notices[seat][1])
                f.notices[:] = [None, None]
                f.tick(.05)
                self.assertEqual([None, None], f.notices)  # said once
                f.inspect(other, EWE)
                self.assertEqual('ewe', f.flags[BLANKET])
                self.assertTrue(s)

    def test_the_wait_ends_when_one_leaves_or_the_other_comes(self):
        for who, back in ((0, (43, 29)), (1, (26, 33))):
            self.setUp()
            s = self.carry('ewe')
            f = self.f
            f.players[0]['pos'] = center(26, 33)
            f.inspect(1, EWE)
            self.pass_time(50)
            f.players[who]['pos'] = center(*back)
            f.tick(.05)
            f.players[0]['pos'], f.players[1]['pos'] = center(26, 33), center(s['x']+1, s['y'])
            self.pass_time(30)
            self.assertEqual(0, f.farm_bearer())

    def test_the_friend_goes_on_with_the_blanket(self):
        self.carry('ewe')
        f = self.f
        f.offline[0] = True
        f.notices[1] = None
        f.tick(.05)
        self.assertIn('抱好了', f.notices[1][1])
        f.inspect(1, EWE)
        self.assertEqual([False, True], f.ranch_acts['blanket']['seats'])

    def test_the_weaver_knows_which_sheep_and_whether_it_sleeps(self):
        for whom, lost, words, wrong in (('ewe', False, '白糖总在', '小卷'), ('lamb', False, '小卷睡得沉', '醒着'),
                                         ('lamb', True, '小卷这会儿醒着', '打盹，'), ('ewe', True, '白糖总在', '小卷')):
            self.setUp()
            self.carry(whom)
            if lost:
                self.f.flags[LOST] = 'lost'
                self.f.notices[0] = None
                self.f.tick(.05)
                self.assertEqual(whom == 'lamb', bool(self.f.notices[0]))
            self.hear(WEAVER)
            text = self.talk(WEAVER)['text']
            self.assertIn(words, text)
            self.assertNotIn(wrong, text)

    def test_a_blanket_from_before_lies_there_already(self):
        self.f.flags[BLANKET] = 'lamb'
        self.assertTrue(self.spot(SHEEP)['blanket'])
        self.assertIsNone(self.f.farm_bearer())
        self.assertIn('正合适', self.talk(WEAVER)['text'])

    def test_one_who_walks_alone_lays_it_on_alone(self):
        s = self.carry('ewe', 1)
        self.f.players[1].update(region=Z('tide_town'))
        self.f.inspect(0, EWE)
        self.assertEqual([True, False], self.f.ranch_acts['blanket']['seats'])
        self.assertEqual([[s['x'], s['y']]], [self.f.ranch_acts['blanket']['spot']])

    def test_the_hands_with_the_blanket_are_no_longer_than_arms(self):
        script = f'''
          const B = await import({json.dumps((WEB/'ranch_blanket.js').as_uri())}), bad = [], art = {{ rect() {{}} }}
          const check = (id, hands) => {{ for (const h of hands) if (h && (Math.abs(h[0]) > 13 || h[1] < -24 || h[1] > 0 || h[1] < -10.5 && Math.abs(h[0]) < 8)) bad.push([id, ...h]) }}
          for (let face = 0; face < 8; face++) for (const step of [null, 0, 1, 2, 3, 4, 5]) for (const bearer of [0, 1]) for (const dx of [-400, -30, 30]) for (const i of [0, 1]) {{
            const q = B.carrying({{ ranch: {{ bearer }} }}, i, [[100, 100], [100 + dx, 100]], face, step)
            if (!q) {{ if (i === bearer || Math.abs(dx) < 40) bad.push(['none', face, dx, i]); continue }}
            check('carry', q.hands); q.under?.(art); q.over?.(art)
          }}
          console.log(JSON.stringify([bad.slice(0, 4), B.carrying({{ ranch: {{ bearer: 0 }} }}, 0, [null, [1, 1]], 0, null), B.carrying({{ ranch: {{ bearer: null }} }}, 0, [[1, 1], null], 0, null)]))'''
        run = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual(('', [[], None, None]), (run.stderr, json.loads(run.stdout or 'null')))

    def test_dog_counts_the_twelfth_sheep(self):
        self.assertEqual([], self.talk(DOG)['buttons'])
        self.assertEqual([], self.talk(EWE)['buttons'])  # has not heard it from Old Du yet
        self.talk(SHEPHERD)
        self.assertIn(HEARD, self.f.flags)
        self.talk(EWE, 'take')
        self.assertIn(ROPE, self.f.flags)
        self.assertTrue(self.spot(DOG)['call'])
        charm = [b.get('charm', 0) for b in self.f.life.bags]
        self.talk(DOG, 'give')
        self.pass_time(DOG_TIME+2)
        self.assertIn(COUNTED, self.f.flags)
        self.assertEqual([n+1 for n in charm], [b.get('charm', 0) for b in self.f.life.bags])
        dog = self.spot(DOG)
        self.assertEqual(DOG_HOME, (dog['x'], dog['y']))
        self.assertTrue(clear(center(*DOG_HOME), RANCH))
        self.assertEqual([], self.talk(DOG)['buttons'])  # can still be visited after it moved

    def test_the_strap_needs_no_words(self):
        """He sniffs, nods and runs: no panel, and the thanks wait until he has arrived."""
        self.f.flags.update({HEARD: '1', ROPE: '1'})
        self.talk(DOG, 'give')
        self.f.tick(.05)
        self.assertEqual([None, None], self.f.panel)
        run = self.f.trip_story(0)['ranch']['acts']['strap']
        self.assertEqual([list(DOG_POST), list(DOG_HOME)], [run['path'][0], run['path'][-1]])
        for a, b in zip(run['path'], run['path'][1:]):
            self.assertLessEqual(max(abs(a[0]-b[0]), abs(a[1]-b[1])), 40)
        self.assertFalse(self.f.notices[0] and '老杜' in self.f.notices[0][1])
        self.pass_time(DOG_TIME+2)
        self.assertIn('老杜的谢礼', self.f.notices[0][1])
        self.assertIn('老杜的谢礼', self.f.notices[1][1])

    def test_nothing_wild_comes_between_while_he_runs(self):
        """Until he is home; also when everybody leaves, goes offline or loads the game."""
        def start():
            self.setUp()
            self.f.flags.update({HEARD: '1', ROPE: '1'})
            self.assertFalse(self.f.occupied(1))
            self.talk(DOG, 'give')
            self.close()
            self.assertTrue(self.f.egg_stage())
            self.assertTrue(self.f.occupied(0))
        start()
        self.pass_time(DOG_TIME+2)  # the view stays with the two for a moment
        self.assertTrue(self.f.egg_stage())
        self.pass_time(2)
        self.assertFalse(self.f.egg_stage())
        start()
        for p in self.f.players:
            p.update(region=SPOTS['bay']['z'], pos=[300, 300])
        self.assertFalse(self.f.egg_stage())
        start()
        self.f.players[1].update(region=SPOTS['bay']['z'], pos=[300, 300])
        self.assertTrue(self.f.egg_stage())
        self.f.offline[0] = True
        self.assertFalse(self.f.egg_stage())
        start()
        self.reload()
        self.assertFalse(self.f.egg_stage())

    def test_only_those_near_the_scene_are_hushed(self):
        """Near Damai as he runs, not near where he began; whoever gave the strap always is."""
        f = self.f
        far = center(58, 8)
        x, y = center(*DOG_POST)
        f.flags.update({HEARD: '1', ROPE: '1'})
        self.talk(DOG, 'give')
        self.close()
        f.players[1].update(region=RANCH, pos=[x+2*TILE, y])
        self.assertTrue(scenes.hushed(f, 1))
        f.players[1]['pos'] = far
        self.assertEqual('', scenes.hushed(f, 1))
        self.assertEqual('', scenes.refuses(f, 1, 'throw', None))
        f.now += DOG_TIME-.1
        self.assertTrue(scenes.hushed(f, 0))  # he has left the one who gave it far behind
        f.players[1]['pos'] = [x+2*TILE, y]
        self.assertEqual('', scenes.hushed(f, 1))
        f.players[1]['pos'] = center(*DOG_HOME)
        self.assertTrue(scenes.hushed(f, 1))
        f.players[1].update(region=SPOTS['bay']['z'])
        self.assertEqual('', scenes.hushed(f, 1))
        f.now += 4
        self.assertEqual('', scenes.hushed(f, 0))

    def test_whose_view_runs_along_watches_until_they_take_a_step(self):
        f = self.f
        x, y = center(*DOG_POST)
        for step in (0, 20):
            self.setUp()
            f = self.f
            f.flags.update({HEARD: '1', ROPE: '1'})
            f.players[1].update(region=RANCH, pos=[x-4*TILE, y])
            self.talk(DOG, 'give')
            self.close()
            f.now += DOG_TIME-.5
            f.players[1]['pos'][0] += step
            f.tick(.05)
            f.players[1]['pos'][0] -= step  # coming back does not turn the view again
            self.assertEqual(not step, bool(scenes.hushed(f, 1)))
            self.assertEqual(not step, f.trip_view(1)['hush'][1])
            f.now += 5
            self.assertEqual('', scenes.hushed(f, 1))

    def test_the_view_runs_along_by_the_same_numbers_as_on_the_page(self):
        code = (WEB/'ranch_people.js').read_text(encoding='utf-8')
        code = code[code.index('export function camera('):]
        code = code[:code.index('\n}')]
        for text in (f'< {ranch_stage.ALONG} }}', f'> {ranch_stage.STEP})', f'end + {ranch_stage.LINGERS}'):
            self.assertIn(text, code)

    def test_the_edge_of_a_scene_does_not_flicker(self):
        f = self.f
        far = lambda cells, start=1: scenes.watches(f, 'x', start, 0, cells*TILE)
        self.assertEqual([False, True, True, False, False, True],
                         [far(n) for n in (10, 8.9, 10.9, 11.1, 10, 8)])
        self.assertFalse(far(10, start=2))  # a new scene is judged anew

    def test_the_short_acts_hush_only_those_near(self):
        f = self.f
        for name, place in ranch_stage.PLACES.items():
            with self.subTest(name):
                spot = SPOTS[place]
                f.players[1].update(region=RANCH, pos=center(spot['x'], spot['y']+2))
                f.players[0].update(region=RANCH, pos=center(4, 30))
                f.ranch_acts = {}
                ranch_stage.perform(f, name, **(dict(seats=[True, False]) if name in ('pay', 'refund') else dict(seat=0)))
                self.assertTrue(scenes.hushed(f, 0))  # takes part
                self.assertTrue(scenes.hushed(f, 1))
                f.players[1]['pos'] = center(spot['x'], spot['y']+(-12 if spot['y'] > 20 else 12))
                self.assertEqual('', scenes.hushed(f, 1))
                f.now += ranch_stage.SHOWS[name]
                self.assertEqual('', scenes.hushed(f, 0))

    def test_only_an_egg_on_the_ranch_keeps_the_scene_quiet(self):
        f = self.f
        f.flags.update({HEARD: '1', ROPE: '1'})
        self.talk(DOG, 'give')
        self.close()
        for z, playing in ((SPOTS['bay']['z'], (RANCH,)), (RANCH, ())):
            with mock.patch.object(f, 'egg_scene', dict(egg=mock.Mock(z=z))):
                self.assertEqual(playing, ranch_stage.playing(f))

    def hour(self, hour):
        life = self.f.life
        life.offset += (hour-life.hour(self.f.now)) % 24*HOUR

    def close(self):
        for i in (0, 1):
            self.f.panel[i] = self.f.listen[i] = self.f.mirror[i] = self.f.leftover[i] = None
            self.f.words[i] = []
            self.f.life.talk[i] = None

    def reload(self):
        saves.checkpoint(self.room)
        room = Room()
        room.path = self.room.path
        self.assertTrue(saves.restore(room, 'b'))
        self.room, self.f = room, room.game.field
        self.close()

    def test_it_counts_when_he_is_there_and_not_before(self):
        from activities.life import PEOPLE
        qinghe = next(n for n, p in enumerate(PEOPLE) if p[0] == '青禾')
        self.hour(10)
        self.f.flags.update({HEARD: '1', ROPE: '1'})
        self.talk(DOG, 'give')
        self.f.tick(.05)
        self.assertNotIn(COUNTED, self.f.flags)
        self.assertNotIn('蹭一蹭', self.talk(EWE, i=1)['text'])  # he is still on his way
        self.close()
        self.f.players[0].update(region=RANCH, pos=center(DOG_HOME[0], DOG_HOME[1]+1))
        self.assertTrue(self.spot(DOG).get('flee'))  # no prompt from somebody who is not there yet
        self.f.act(0, 'site', DOG)
        self.assertIsNone(self.f.panel[0])
        self.assertEqual(0, sum('跑到白糖' in str(row) for row in self.f.log[0]))
        self.pass_time(DOG_TIME+2)
        self.assertIn(COUNTED, self.f.flags)
        self.assertNotIn('flee', self.spot(DOG))
        self.assertEqual('陪它坐坐', self.spot(DOG)['verb'])
        # The neighbours know on the next morning.
        self.assertIn('窗口', self.talk(SHEPHERD)['text'])
        self.close()
        self.f.life.speak(self.f, 0, qinghe, False)
        self.assertNotIn('七步', str(self.f.words[0]))
        self.close()
        self.f.life.offset += 24*HOUR
        self.assertIn('两只碗', self.talk(SHEPHERD)['text'])
        self.close()
        self.f.life.speak(self.f, 0, qinghe, False)
        self.assertIn('七步', str(self.f.words[0]))

    def test_a_restart_while_he_runs_loses_nothing(self):
        self.f.flags.update({HEARD: '1', ROPE: '1'})
        charm = [b.get('charm', 0) for b in self.f.life.bags]
        self.talk(DOG, 'give')
        self.f.tick(.05)
        self.reload()
        self.f.tick(.05)
        self.assertIn(COUNTED, self.f.flags)
        self.assertEqual([n+1 for n in charm], [b.get('charm', 0) for b in self.f.life.bags])
        self.assertIn('老杜的谢礼', self.f.notices[0][1])
        self.f.tick(.05)
        self.assertEqual([n+1 for n in charm], [b.get('charm', 0) for b in self.f.life.bags])

    def test_the_card_of_old_du_agrees_with_him(self):
        """He says himself that Damai does not come home any more."""
        self.f.flags[COUNTED] = '1'
        self.assertIn('家也不回了', self.talk(SHEPHERD)['text'])
        card = ' '.join(row[-1] for row in CARDS[SHEPHERD]['moments'])
        self.assertNotIn('回家吃饭', card)
        self.assertIn('两只碗', card)

    def test_the_old_dog_says_what_the_flock_does(self):
        for hour, words in ((17.8, '正往圈里走'), (18.1, '都进圈了'), (18.6, '圈里的羊都睡了'), (2, '圈里的羊都睡了'), (17.5, '往回走')):
            self.hour(hour)
            self.assertIn(words, self.talk(DOG)['text'], hour)
            self.close()

    def test_old_du_tells_it_once(self):
        self.hour(10)
        first = self.talk(SHEPHERD)['text']
        self.assertNotIn('数到一半就停了', first)  # they have not met the dog
        self.close()
        self.assertEqual(first, self.talk(SHEPHERD)['text'])
        self.f.act(0, 'heard', self.f.panel[0][1])
        self.close()
        again = self.talk(SHEPHERD)
        self.assertNotEqual(first, again['text'])
        self.assertLess(len(again['dialogue']), 4)
        self.assertIn('草药房', again['text'])
        self.close()
        self.setUp()
        self.hour(10)
        self.talk(DOG)
        self.close()
        self.assertIn('数到一半就停了', self.talk(SHEPHERD)['text'])

    def test_the_board_knows_that_the_kite_is_found(self):
        self.assertIn('找风筝！！', self.talk(BOARD)['text'])
        self.close()
        self.f.flags[KITE] = '1'
        self.assertNotIn('找风筝！！', self.talk(BOARD)['text'])

    def test_the_dog_and_the_child_know_the_time_of_day(self):
        said = {}
        for hour in (10, 17.5, 22):
            now = (self.f.life.offset+self.f.now)/HOUR
            self.f.life.offset += ((hour-now) % 24)*HOUR
            said[hour] = (self.talk(DOG)['text'], self.talk(KITE_KID)['text'])
        self.assertEqual(3, len({dog for dog, _ in said.values()}))
        self.assertNotEqual(said[10][1], said[22][1])
        self.assertIn('蓝色', said[22][1])  # at night too one learns what to look for, and where
        self.assertIn('东南边', said[22][1])

    def test_gestures_go_with_their_line(self):
        point = self.talk(KITE_KID)
        self.assertEqual('kid:point', next(r['act'] for r in point['dialogue'] if '东南' in r['text']))

    def test_an_answer_carried_by_a_partner(self):
        """Easter egg 4: asleep at the dairy in the morning, and a button from a sailor's coat."""
        self.f.flags.update({KITE: '1', LETTER: 'bird:%d' % self.f.life.day(self.f.now), FLOWN: 'pidgeot'})
        self.assertIn('认得路', self.talk(KITE_KID)['text'])
        self.assertNotIn('bird', self.spot(KITE_KID))
        self.f.life.offset += 24*HOUR
        self.assertEqual('pidgeot', self.spot(KITE_KID)['bird'])
        self.assertIn('左边袖子', self.talk(KITE_KID)['text'])
        self.assertIn('bird', self.spot(KITE_KID))  # still there while Bean tells
        self.f.act(0, 'heard', self.f.panel[0][1])
        self.f.act(0, 'dismiss', None)
        self.f.act(1, 'dismiss', None)
        kid = self.spot(KITE_KID)
        self.assertTrue(kid['button'])
        self.assertNotIn('bird', kid)
        self.assertIn('缝在', self.talk(KITE_KID)['text'])

    def test_kite_letter_is_answered_the_next_day(self):
        for how in ('fly', 'mail'):
            with self.subTest(how):
                self.setUp()
                self.assertTrue(self.spot(KITE_KID)['call'])
                self.assertEqual([], self.talk(KITE_KID)['buttons'])
                self.assertNotIn('call', self.spot(KITE_KID))
                self.talk(KITE, 'take')
                self.assertIsNone(self.spot(KITE))
                bait = [b['bait'] for b in self.f.life.bags]
                self.talk(KITE_KID, how)
                self.assertEqual([n+3 for n in bait], [b['bait'] for b in self.f.life.bags])
                self.assertEqual(how == 'fly', self.spot(KITE_KID)['kite'])
                same_day = self.talk(KITE_KID)['text']
                self.assertNotIn(REPLY, self.f.flags)
                self.f.life.offset += 24*HOUR
                self.assertTrue(self.spot(KITE_KID)['call'])
                self.assertNotEqual(same_day, self.talk(KITE_KID)['text'])
                self.assertIn(REPLY, self.f.flags)
                self.assertNotIn('call', self.spot(KITE_KID))
                self.talk(DAIRYMAID)

    def test_far_or_stale_choices_do_nothing(self):
        self.talk(KITE, 'take')
        point = self.talk(KITE_KID)
        answer(self.f, 0, 'mail')
        flags = dict(self.f.flags)
        coins, bags = list(self.f.life.coins), json.dumps(self.f.life.bags)
        self.f.resolve(0, [point['ticket'], 'mail'])  # send the same panel again
        self.f.farm_resolve(0, KITE_KID, 'fly')
        self.assertEqual((flags, coins, bags), (self.f.flags, self.f.life.coins, json.dumps(self.f.life.bags)))
        self.f.players[0]['pos'] = center(5, 40)
        self.f.farm_resolve(0, WOOL[0], 'take')
        self.assertNotIn(WOOL[0], self.f.flags)

    def test_progress_survives_a_save(self):
        self.talk(WOOL[1], 'take')
        self.talk(KITE, 'take')
        self.talk(KITE_KID, 'fly')
        saves.checkpoint(self.room)
        room = Room()
        room.path = self.room.path
        self.assertTrue(saves.restore(room, 'b'))
        self.f = room.game.field
        self.assertIsNone(self.spot(WOOL[1]))
        self.assertIsNone(self.spot(KITE))
        self.assertTrue(self.spot(KITE_KID)['kite'])

    def test_board_drops_finished_notes(self):
        self.assertEqual(3, len(self.talk(BOARD)['dialogue']))
        self.f.flags.update({BLANKET: 'lamb', COUNTED: '1', LETTER: 'mail:0'})
        self.assertEqual(1, len(self.talk(BOARD)['dialogue']))

    def test_buildings_stand_beside_a_road(self):
        rows = MAPS[RANCH]['rows']
        for x, y in ((9, 21), (54, 21), (42, 13)):
            self.assertIn(rows[y][x], '=+')

    def test_portraits_wear_the_same_clothes_as_the_people(self):
        source=(Path(__file__).resolve().parents[1]/'web/speakers.js').read_text(encoding='utf-8')
        for key,(look,outfit) in LOOKS.items():
            self.assertRegex(source,r"%s: \{[^}]*look: \[%d, '%s'\]" % (SPOTS[key]['name'],look,outfit))

    def test_the_kite_is_reached_from_every_side(self):
        s = next(s for s in self.f.spots_for(0, RANCH) if s['id'] == KITE)
        rows, reached = MAPS[RANCH]['rows'], 0
        for x in range(56, 62):
            for y in range(29, 34):
                if rows[y][x] not in '.=+,' or math.dist(center(x, y), center(s['x'], s['y'])) > s['reach']-4:
                    continue
                self.f.flags.pop(KITE, None)
                self.f.players[0].update(region=RANCH, pos=center(x, y))
                self.f.farm_resolve(0, KITE, 'take')
                self.assertIn(KITE, self.f.flags, (x, y))
                reached += 1
        self.assertGreaterEqual(reached, 14)

    def test_whoever_brings_wool_first_is_told_who_she_is(self):
        self.f.flags[WOOL[0]] = '1'
        self.assertIn('大伙儿叫我棉婆婆', self.talk(WEAVER)['text'])
        self.f.flags[WOOL[1]] = '1'

    def test_nobody_stands_in_a_trainer_who_walks_right_onto_them(self):
        """Every place of one trainer and of two, beside and between them."""
        out = subprocess.run(['node', '--input-type=module', '-e', f'''
          const R = await import({json.dumps((WEB / 'ranch_people.js').as_uri())}), near = [], shake = [], away = []
          let t = 0
          const put = (id, y, ...at) => {{ const seen = []; for (let n = 0; n < 75; n++) {{ const x = R.stepAside(id, 500, 300, at.map(a => ({{ pos: [500 + a, y], region: 6 }})), 6, t += .02); if (n > 60) seen.push(x) }}
            if (new Set(seen).size > 1) shake.push([id, at]); return seen.at(-1) }}
          for (const [id, room] of Object.entries(R.ROOM)) {{
            const look = (...at) => {{ if (put(id, 300) !== 0) away.push([id, at]); const x = put(id, 300, ...at)
              if (x < room.from || x > room.to) away.push([id, at, x])
              if (Math.min(...at.flatMap(p => room.bodies.map(a => Math.abs(a + x - p)))) < 13) near.push([id, at, x]) }}
            for (let p = -60; p <= 90; p++) look(p)
            for (let p = -60; p <= 90; p += 3) for (let q = p; q <= 90; q += 3) look(p, q)
          }}
          for (let p = -30; p <= 30; p++) {{ let x; for (let n = 0; n < 75; n++) x = R.residentAside('someone', 500, 300, [{{ pos: [500 + p, 300], region: 6 }}], 6, t += .02); if (Math.abs(x - p) < 13) near.push(['resident', p, x]) }}
          const below = [put('farm_kid', 330, 0), put('farm_dog', 300, 0)]
          console.log(JSON.stringify([near, shake, away, below, R.ROOM]))'''], capture_output=True, text=True, timeout=60)
        self.assertEqual('', out.stderr)
        near, shake, away, below, room = json.loads(out.stdout)
        self.assertEqual([[], [], [], [0, 0]], [near[:5], shake[:5], away[:5], below])
        for key, own in room.items():
            s = SPOTS[key]
            for x in range(own['from']-8, own['to']+max(own['bodies'])+9):
                self.assertIn(MAPS[RANCH]['rows'][s['y']][int((center(s['x'], s['y'])[0]+x)//TILE)], '.=+,', (key, x))


if __name__ == '__main__':
    unittest.main()
