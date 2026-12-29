"""The two trainers with each other: exchanges on the road, shared meals, gifts, high fives, pokes
and races. Goods must move exactly once whatever the messages do.
"""
import itertools
import re
import unittest
from dataclasses import replace
from math import dist
from types import SimpleNamespace
from unittest import mock

from activities import bond, elbow_room, map_play
from activities.bond_lines import EXCHANGES
from activities.life import HOUR, ITEMS
from field.wild import Field
from rooms import rewind
from rooms.session import Adventure
from stories import registry
from world.regions import OUTDOORS, REGION_IDS, TILE, Z, cell, center, route
from world.sky import RAIN_TURN, SKY

OPEN = Z('white_sand')


def field(solo=False):
    f = Field([dict(partner=0, name='小北'), dict(partner=1, name='阿南')], solo, seed=3)
    f.wild_days = {}
    side_by_side(f)
    return f


def side_by_side(f, gap=30, z=OPEN):
    at = center(32, 30)
    for i, p in enumerate(f.players):
        p.update(region=z, pos=[at[0]+i*gap, at[1]])
        f.title_seen[i].update(REGION_IDS)
        f.title_until[i] = 0
        f.grace[i] = f.now+1e6
    for z in range(len(f.local)):  # nobody attacks in these tests
        for k in list(f.local[z]):
            f.wild.pop(k, None)
        f.local[z].clear()


def run(f, seconds, step=.05):
    for _ in range(round(seconds/step)):
        f.tick(step)


def look(f, i=0):
    return f.view(i)['trip']['bond']


def act(f, i, *value):
    f.act(i, 'bond', list(value))


def give(f, i, item, qty, ticket=None):
    act(f, i, 'give', f.bond_ticket[i] if ticket is None else ticket, item, qty)


def total(f):
    return (sum(f.life.coins), {k: sum(b.get(k, 0) for b in f.life.bags) for k in ITEMS})


def listen(f, seconds):
    """Everything said in this time: [(when, seat, text)]."""
    out, seen = [], set()
    for _ in range(round(seconds/.1)):
        f.tick(.1)
        for i, s in enumerate(f.speech):
            if s and s[1] not in seen:
                seen.add(s[1])
                out.append((f.now, i, s[0]))
    return out


def ask(f, i=0):
    """Asks for a race; the friend hears of it once there is a place to run."""
    act(f, i, 'race')
    while f.race_ask:
        assert not f.offer
        run(f, .02, .02)


class Lines(unittest.TestCase):
    def test_enough_short_exchanges(self):
        self.assertGreaterEqual(len(EXCHANGES), 60)
        for name, (when, rows) in EXCHANGES.items():
            with self.subTest(name):
                self.assertTrue(2 <= len(rows) <= 5)
                self.assertEqual({'A', 'B'}, {who for who, _ in rows})
                self.assertTrue(all(len(text) <= 24 for _, text in rows))
                self.assertFalse(re.search('[他她]|哥|姐|弟|妹|先生|小姐', ''.join(t for _, t in rows)))

    def test_every_tag_can_become_true(self):
        known = (bond.EVENTS | bond.CHAPTERS | bond.TIMES | {'mount_both', 'coast'}
                 | set(REGION_IDS))
        for name, (when, _) in EXCHANGES.items():
            self.assertEqual(set(), set(when)-known, name)
        self.assertIn('雷雨', SKY)
        self.assertIn('小雨', RAIN_TURN)


class Banter(unittest.TestCase):
    def test_spaced_and_not_repeated(self):
        f = field()
        heard = listen(f, 1800)  # in one go: a line on the screen between two of them would count twice
        firsts = {name: str(rows[0][1]) for name, (_, rows) in EXCHANGES.items()}
        starts = [(t, name) for t, _, text in heard for name, first in firsts.items()
                  if text == first]
        self.assertGreater(len(starts), 8)
        self.assertEqual(len(starts), len({n for _, n in starts}))
        gaps = [b[0]-a[0] for a, b in zip(starts, starts[1:])]
        self.assertGreaterEqual(min(gaps), 74)

    def test_both_screens_show_the_same(self):
        f = field()
        while not any(f.speech):
            f.tick(.1)
        self.assertEqual(look(f, 0)['say'], look(f, 1)['say'])

    def test_lines_answer_each_other(self):
        f = field()
        f.bond_event('lost', 1)
        f.bond_rng.random = lambda: 0  # the first one that fits
        said = listen(f, 60)
        self.assertEqual([1, 0, 1], [i for _, i, _ in said])
        self.assertEqual('刚才那是风太大。', said[0][2])
        self.assertNotIn('lost', f.happened)

    def test_silent_while_something_goes_on(self):
        blocks = dict(
            panel=lambda f: f.panel.__setitem__(1, ('word', 1)),
            title=lambda f: f.title_until.__setitem__(0, f.now+1e6),
            fishing=lambda f: f.life.cast(f, 0, OPEN, 30, 30),
            far=lambda f: f.players[1]['pos'].__setitem__(0, 1200),
            elsewhere=lambda f: f.players[1].update(region=Z('tide_town')),
            offline=lambda f: f.set_presence([False, True]),
            battle=lambda f: f.players[1].update(battling=True))
        for name, block in blocks.items():
            with self.subTest(name):
                f = field()
                block(f)
                keep = f.panel[1]
                f.tick_words = lambda: None
                for _ in range(300):
                    if name == 'panel':
                        f.panel[1] = keep
                    if name == 'fishing' and not f.life.lines[0]:
                        block(f)
                    if name == 'offline':
                        f.players[1]['pos'] = [*f.players[0]['pos']]
                    f.tick(.5)
                    self.assertEqual([None, None], f.speech)

    def test_nobody_jokes_on_a_sad_day(self):
        """A few seconds after an old woman had died the friend began a guessing game beside her."""
        f = field(solo=True)
        z = f.players[0]['region']
        while not any(f.speech):
            f.tick(.1)
        f.mourn(z)
        self.assertEqual(([None, None], []), (f.speech, f.banter))
        for _ in range(300):
            f.tick(.5)
            self.assertEqual([None, None], f.speech)
        self.assertEqual([True, False], [f.mourning(z), f.mourning(z+1)])  # only there
        f.now += 24*HOUR
        self.assertFalse(f.mourning(z))  # and until the next sunrise
        f.banter_from = f.now
        for _ in range(300):
            f.tick(.5)
            if any(f.speech):
                break
        self.assertTrue(any(f.speech))

    def test_nobody_chats_into_a_scene(self):
        """Small talk came up in the middle of a scene that runs by itself, and over what the story said."""
        on = [False]
        rows = tuple(replace(e, playing=lambda f: on[0] and (OPEN,), hush=None) if e.name == 'school' else e
                     for e in registry.EPISODES)
        with mock.patch.object(registry, 'EPISODES', rows):
            f = field()
            while not any(f.speech):
                f.tick(.1)
            seat = next(i for i in (0, 1) if f.speech[i])
            f.speak_up(1-seat, '故事里的话。')
            on[0] = True
            f.tick(.05)
            self.assertEqual([None, '故事里的话。'], [f.speech[i] and f.speech[i][0] for i in (seat, 1-seat)])
            f.banter_from = f.now
            for _ in range(200):
                f.tick(.1)
                self.assertFalse(f.banter or any(f.speech[i] and f.speech[i][0] != '故事里的话。' for i in (0, 1)))
            on[0] = False
            f.banter_from = f.now
            for _ in range(200):
                f.tick(.1)
                if any(f.speech):
                    break
            self.assertTrue(any(f.speech), 'they chat again afterwards')

    def test_nobody_chats_over_the_doves_or_the_old_driver(self):
        for started in ('doves', 'train'):
            with self.subTest(started):
                f = field()
                while not any(f.speech):
                    f.tick(.1)
                f.banter = []  # the last line of a chat is still in the air
                seat = next(i for i in (0, 1) if f.speech[i])
                f.speak_up(1-seat, '车上的话。')
                if started == 'train':
                    for p in f.players:
                        p.update(region=Z('maple_bridge'), pos=center(27, 18))
                    f.town_ride[0] = dict(car=2, since=f.now)
                else:
                    f.play_at[next(k for k, s in map_play.SPOTS.items() if s['z'] == f.players[0]['region'])] = f.now
                f.banter_from = f.now
                for _ in range(48):
                    f.tick(.1)
                    self.assertFalse(f.banter or any(q and q[0] != '车上的话。' for q in f.speech), f.speech)
                f.town_ride[0] = None
                side_by_side(f)
                f.banter_from = f.now
                for _ in range(200):
                    f.tick(.1)
                    if any(f.speech):
                        break
                self.assertTrue(any(f.speech), 'they chat again afterwards')

    def test_it_ends_when_one_of_them_falls_asleep_over_it(self):
        for seat in (0, 1):
            f = field()
            f.now = 1000
            f.pressed_at = [f.now, f.now]
            while not f.banter:
                f.tick(.1)
                f.pressed_at = [f.now, f.now]
            f.pressed_at[seat] = f.now-100
            f.tick(.1)
            self.assertEqual(([None, None], []), (f.speech, f.banter))

    def test_a_dialogue_ends_it(self):
        f = field()
        while not any(f.speech):
            f.tick(.1)
        f.tell(0, (('旁白', '……'),))
        run(f, .2)
        self.assertEqual(([None, None], []), (f.speech, f.banter))

    def test_tags_follow_what_happened(self):
        f = field()
        run(f, 1)
        self.assertNotIn('behind', f.bond_tags())
        f.players[1]['pos'] = [f.players[0]['pos'][0]+20*TILE, f.players[0]['pos'][1]]
        run(f, 8)
        f.players[1].update(pos=[f.players[0]['pos'][0]+30, f.players[0]['pos'][1]])
        run(f, 1)
        self.assertIn('behind', f.bond_tags())
        for i, result in enumerate(('victory', 'loss')):
            f.results[i] = dict(result=result)
        f.bond_watch()
        self.assertEqual((0, 1), (f.bond_tags()['won'], f.bond_tags()['lost']))
        f.life.bags[1]['balls'] = 1
        self.assertEqual(1, f.bond_tags()['lowballs'])
        f.now += bond.EVENT+1
        self.assertNotIn('won', f.bond_tags())

    def test_solo_news_are_the_players(self):
        f = field(True)
        f.bond_watch()
        f.results = [dict(result='loss'), dict(result='loss')]
        f.bond_watch()
        self.assertEqual(0, f.happened['lost'][1])


class Gifts(unittest.TestCase):
    def test_items_and_coins_change_hands_and_both_are_told(self):
        f = field()
        before = total(f)
        give(f, 0, 'balls', 3)
        self.assertEqual([7, 13], [b['balls'] for b in f.life.bags])
        self.assertTrue(f.want_save)
        for i in range(2):
            rows = [r['text'] for r in f.view(i)['trip']['point']['dialogue']]
            self.assertIn('小北把 精灵球 ×3 送给了阿南。小北还有 7，阿南现在有 13。', rows)
            f.act(i, 'dismiss', None)
        give(f, 1, 'coins', 30)
        self.assertEqual([60, 0], f.life.coins)
        self.assertEqual(before, total(f))

    def test_a_replay_does_nothing(self):
        f = field()
        old = f.bond_ticket[0]
        for _ in range(3):
            give(f, 0, 'balls', 2, old)
        self.assertEqual([8, 12], [b['balls'] for b in f.life.bags])

    def test_a_late_message_of_an_old_screen_is_refused(self):
        a = Adventure()
        a.field = field()
        a.kind = 'field'
        msg = dict(rev=a.revision_for(0), action='bond',
                   value=['give', a.field.bond_ticket[0], 'balls', 2])
        a.act(0, msg)
        a.act(0, msg)
        self.assertEqual([8, 12], [b['balls'] for b in a.field.life.bags])

    def test_both_at_the_same_time(self):
        f = field()
        before = total(f)
        act(f, 0, 'choose', True)
        act(f, 1, 'choose', True)
        give(f, 0, 'balls', 4)
        self.assertIsNone(f.panel[1])  # the friend still chooses
        give(f, 1, 'balls', 4)
        self.assertEqual([10, 10], [b['balls'] for b in f.life.bags])
        self.assertEqual(before, total(f))
        for i in range(2):
            for _ in range(2):  # both gifts are told, one after the other
                self.assertEqual('word', f.panel[i][0])
                f.act(i, 'dismiss', None)
            self.assertIsNone(f.panel[i])

    def test_limits_and_bad_input(self):
        f = field()
        f.life.bags[0].update(balls=20, bait=3)
        f.life.bags[1].update(balls=25, bait=9)
        before = total(f), [dict(b) for b in f.life.bags], list(f.life.coins)
        bad = [('balls', 6), ('bait', 1), ('balls', 21), ('balls', 0), ('balls', -3), ('coins', 31),
               ('coins', True), ('coins', 1.0), ('coins', '5'), ('trainer', 1), ('autoBait', 1),
               (['balls'], 1), (None, 1), ('balls', None), ('bread', 1), ('ball_dream', 1)]
        for item, qty in bad:
            with self.subTest(item=item, qty=qty):
                give(f, 0, item, qty)
                self.assertEqual(before, (total(f), [dict(b) for b in f.life.bags],
                                          list(f.life.coins)))
        for value in (None, 'give', [], ['give'], ['give', 1], [['give']], [None], {'a': 1},
                      ['give', True, 'balls', 1], ['yes', None], ['yes'], ['choose', 1], ['nothing']):
            f.act(0, 'bond', value)
        self.assertEqual(before[0], total(f))
        give(f, 0, 'balls', 5)
        self.assertEqual([15, 30], [b['balls'] for b in f.life.bags])

    def test_not_from_afar_or_to_somebody_absent(self):
        for change in (lambda f: f.players[1]['pos'].__setitem__(0, 1100),
                       lambda f: f.set_presence([False, True]),
                       lambda f: f.players[1].update(region=Z('tide_town'))):
            f = field()
            change(f)
            give(f, 0, 'coins', 5)
            self.assertEqual([30, 30], f.life.coins)
            self.assertNotIn('near', look(f))

    def test_no_balls_on_a_held_day(self):
        f = field()
        f.ch4_shop_ok = lambda i, item: not (i == 1 and item == 'balls')
        self.assertEqual(0, look(f)['room']['balls'])
        give(f, 0, 'balls', 1)
        self.assertEqual([10, 10], [b['balls'] for b in f.life.bags])

    def test_saved_together(self):
        a = Adventure()
        for i in range(2):
            a.act(i, dict(action='ok', rev=a.revision, value=dict(name='甲乙'[i], look=i)))
        for i in range(2):
            a.act(i, dict(action='ok', rev=a.revision, value=[i]))
        side_by_side(a.field)
        give(a.field, 0, 'coins', 12)
        entry = a.field.save_bond()
        self.assertEqual([18, 42], a.field.life.coins)
        f = field()
        f.load_bond(entry)
        for broken in (None, [], {'said': 3, 'meals': 'x', 'treat': {}}, {'said': {'any_map': 'x'}}):
            f.load_bond(broken)
        self.assertEqual({}, f.said)


class Meals(unittest.TestCase):
    def meal(self, f):
        act(f, 0, 'eat')
        act(f, 1, 'yes', f.offer['id'])

    def test_one_bread_for_two(self):
        f = field()
        f.life.bags[0]['bread'] = 1
        self.meal(f)
        self.assertEqual(0, f.life.bags[0]['bread'])
        self.assertTrue(all(t > f.now+80 for t in f.life.sprint))
        run(f, 1.5)
        self.assertTrue(all(look(f)['eat']))
        run(f, 8)
        self.assertNotIn('eat', look(f))
        self.assertIn('分着吃完', f.notices[0][1])

    def test_two_a_day_and_no_bread_is_lost(self):
        f = field()
        for _ in range(2):
            f.life.bags[1]['bread'] = 1
            self.meal(f)
            run(f, 10)
        f.life.bags[0]['bread'] = 2
        act(f, 0, 'eat')
        self.assertIsNone(f.offer)
        self.assertEqual(2, f.life.bags[0]['bread'])
        f.life.rest(f, 0, 8, agreed=True)  # sleeping is no new day for this
        self.assertEqual(0, f.meals_left())
        f.now += 24*HOUR
        self.assertEqual(2, f.meals_left())

    def test_bread_gone_before_the_answer(self):
        f = field()
        f.life.bags[0]['bread'] = 1
        act(f, 0, 'eat')
        f.life.bags[0]['bread'] = 0
        act(f, 1, 'yes', f.offer['id'])
        self.assertIsNone(f.meal)
        self.assertEqual([0, 0], f.meals if f.meals[0] == 0 else [0, 0])

    def test_answer_twice(self):
        f = field()
        f.life.bags[0]['bread'] = 3
        act(f, 0, 'eat')
        n = f.offer['id']
        act(f, 0, 'yes', n)  # nobody accepts their own invitation
        self.assertIsNone(f.meal)
        act(f, 1, 'yes', n)
        act(f, 1, 'yes', n)
        self.assertEqual(2, f.life.bags[0]['bread'])

    def test_walking_away_ends_it(self):
        f = field()
        f.life.bags[0]['bread'] = 1
        self.meal(f)
        run(f, 2)
        x = f.players[0]['pos'][0]
        for _ in range(20):
            f.act(0, 'axis', [-1, 0])
            f.tick(.05)
        self.assertLess(f.players[0]['pos'][0], x-20)
        self.assertIsNone(look(f)['eat'][0])
        self.assertIsNotNone(look(f)['eat'][1])


class Scenes(unittest.TestCase):
    def test_the_key_is_not_the_friends_during_a_scene_nor_just_after(self):
        """Pressing on through a scene opens no menu for the friend and claps no hands: they are offered
        again a moment after it, and an invitation from before does not wait on the key."""
        for solo in (False, True):
            f = field(solo)
            on = [False]
            near = lambda: bool(f.bond_view(0, OPEN)['bond'].get('near'))
            rows = tuple(replace(e, playing=lambda f: on[0] and (OPEN,), hush=None) if e.name == 'school' else e
                         for e in registry.EPISODES)
            with self.subTest(solo=solo), mock.patch.object(registry, 'EPISODES', rows):
                self.assertTrue(near())
                f.bond_offer(1, 'five')
                on[0] = True
                f.tick_bond()
                self.assertIsNone(f.offer)
                self.assertFalse(near())
                on[0] = False
                f.now += 1
                self.assertFalse(near())
                f.now += 2
                self.assertTrue(near())


class OneBox(unittest.TestCase):
    def test_nobody_is_asked_to_play_while_choosing_a_gift(self):
        f = field()
        act(f, 1, 'choose', True)
        self.assertTrue(f.bond_choosing(1))
        self.assertFalse(f.ask_together(0, '投圈', lambda joined: None))
        self.assertEqual([None, None], f.panel)
        act(f, 1, 'choose', False)
        self.assertTrue(f.ask_together(0, '投圈', lambda joined: None))
        # And with that question open nothing of the road starts.
        self.assertFalse(f.bond_idle())

    def test_nothing_while_the_friend_fights(self):
        f = field()
        f.life.bags[1]['potion'] = 3
        f.fights[0] = object()
        self.assertTrue(f.mate_fights(1))
        before = total(f)
        act(f, 1, 'choose', True)
        for word in ('five', 'poke', 'eat', 'race'):
            act(f, 1, word)
        give(f, 1, 'potion', 1)
        self.assertEqual(before, total(f))
        self.assertFalse(f.bond_choosing(1) or f.five or f.race or f.meal)


class Playful(unittest.TestCase):
    def test_high_five(self):
        f = field()
        act(f, 0, 'five')
        self.assertEqual('five', look(f, 1)['offer']['kind'])
        act(f, 1, 'five')  # the same idea counts as an answer
        run(f, 1)
        self.assertEqual('five', look(f)['fx'][0])
        self.assertLess(abs(f.players[0]['pos'][0]-f.players[1]['pos'][0]), 30)

    def test_an_invitation_runs_out(self):
        f = field()
        act(f, 0, 'five')
        n = f.offer['id']
        run(f, 6.5)
        self.assertNotIn('offer', look(f, 1))
        act(f, 1, 'yes', n)
        run(f, .5)
        self.assertIsNone(f.five)

    def test_poke(self):
        f = field()
        act(f, 0, 'poke')
        self.assertIsNotNone(f.speech[1])
        first = f.speech[1][1]
        act(f, 0, 'poke')
        self.assertEqual(first, f.speech[1][1])

    def race(self, f=None):
        f = f or field()
        ask(f)
        act(f, 1, 'yes', f.offer['id'])
        self.agreed(f)
        return f

    def agreed(self, f):
        """Until the place to run is found."""
        while f.race_until:
            run(f, .02, .02)
        self.assertIsNotNone(f.race)

    def test_nobody_is_asked_where_there_is_no_place_to_run(self):
        f, told = field(), []
        f.notice = lambda i, text, *a: told.append((i, text))
        with mock.patch.object(bond, 'GOALS', ()):
            act(f, 0, 'race')
            for _ in range(20):
                run(f, .02, .02)
                self.assertIsNone(f.offer)
                self.assertIsNone(f.speech[0])
        self.assertEqual([(0, '这附近没有地方跑，换个宽敞点的地方吧。')], told)

    def test_both_ask_at_once(self):
        f = field()
        act(f, 0, 'race')
        act(f, 1, 'race')
        self.agreed(f)

    def test_the_search_never_holds_up_a_step(self):
        """When its share of a step is used up the search waits for the next one."""
        f = field()
        f.stopwatch = itertools.count().__next__  # a slow machine: every look at the watch a second later
        spots = [list(p['pos']) for p in f.players]
        with mock.patch.object(bond, 'route', side_effect=route) as ways:
            act(f, 0, 'race')
            while f.race_ask:
                before = ways.call_count
                run(f, .02, .02)
                self.assertLessEqual(ways.call_count-before, 1)
                self.assertEqual(spots, [p['pos'] for p in f.players])
            self.assertGreater(ways.call_count, 1)
        act(f, 1, 'yes', f.offer['id'])
        self.agreed(f)

    def test_the_room_can_go_back_at_any_moment_of_a_race(self):
        """rooms/rewind.py copies the whole game, also while a place to run is looked for."""
        def slow(f):
            f.stopwatch = itertools.count().__next__  # one way in each step
            return f

        def back(f):
            return slow(rewind.Copy(SimpleNamespace(field=f)).game().field)
        f = slow(field())
        act(f, 0, 'race')
        back(f)
        run(f, .02, .02)
        self.assertIsNone(f.race_plan.found)
        g = back(f)  # looking
        while g.race_ask:
            run(g, .02, .02)
        act(g, 1, 'yes', g.offer['id'])
        self.agreed(g)
        while f.race_ask:
            run(f, .02, .02)
        g = back(f)  # invited
        act(g, 1, 'yes', g.offer['id'])
        self.agreed(g)
        act(f, 1, 'yes', f.offer['id'])
        f.race_plan = None  # they stepped aside meanwhile
        run(f, .02, .02)
        self.assertTrue(f.race_until and f.race_plan.found is None)
        g = back(f)  # agreed, looking
        self.agreed(g)
        self.agreed(f)
        for part in ('goal', 'starts'):
            self.assertEqual(f.race[part], g.race[part])
        self.assertIsNotNone(back(f).race)  # it begins
        run(f, .2)
        self.assertIsNotNone(back(f).race)

    def test_nobody_is_moved_aside_in_a_race(self):
        """Right behind one another at the line, one who is late does not win a step by it."""
        f = self.race()
        self.to_the_word(f)
        run(f, .2)
        x, y = f.race['starts'][0]
        f.players[0]['pos'], f.players[1]['pos'] = [x, y], [x, y+10]
        self.assertTrue(f.crowded(0))
        run(f, 3)
        self.assertIsNotNone(f.race)
        self.assertEqual([[x, y], [x, y+10]], [p['pos'] for p in f.players])
        f.race = None
        run(f, 3)
        self.assertNotEqual([[x, y], [x, y+10]], [p['pos'] for p in f.players])  # as always

    def test_residents_stay_off_the_starting_line_during_the_count(self):
        f = field()
        for i, p in enumerate(f.players):
            p.update(region=Z('tide_town'), pos=center(32+i, 30))
        ask(f)
        act(f, 1, 'yes', f.offer['id'])
        self.agreed(f)
        z, starts, go = f.race['z'], f.race['starts'], f.race['go']
        folk = [r for r in f.life.residents if r.z == z][:2]
        # One stands in front of a starter, the other walks right through the two.
        folk[0].pos, folk[0].waypoints = [starts[0][0], starts[0][1]+TILE], []
        way = route(center(26, 30), starts[1], z)
        folk[1].pos, folk[1].waypoints = center(26, 30), way
        while f.now < go-.1:
            run(f, .05)
            for r in folk:
                if f.now > go-1:
                    self.assertFalse(any(abs(r.pos[0]-x) <= 20 and -8 <= r.pos[1]-y <= 36 for x, y in starts),
                                     (r.pos, starts))
        self.assertTrue(elbow_room.kept(f)[z])
        run(f, .3)
        self.assertFalse(elbow_room.kept(f).get(z))  # free again after the word

    def test_an_invitation_without_a_place_to_run_is_withdrawn(self):
        f = field()
        f.stopwatch = lambda: 0
        with mock.patch.object(bond, 'route', return_value=[]):
            ask(f)
            run(f, .2)
        self.assertIsNone(f.offer)
        self.assertIn('没有地方跑', str(f.notices[0]))
        self.assertNotIn('没有地方跑', str(f.notices[1]))

    def test_without_a_place_to_run_both_are_told(self):
        f = field()
        f.stopwatch = lambda: 0
        ask(f)
        with mock.patch.object(bond, 'route', return_value=[]):
            act(f, 1, 'yes', f.offer['id'])
            f.race_plan = None  # they walked on after the question
            run(f, bond.SEARCH+.2)
        self.assertIsNone(f.race)
        self.assertFalse(f.bond_seated(0))
        for note in f.notices:
            self.assertIn('没有地方跑', str(note))

    def to_the_word(self, f, press=(None, None)):
        """Until the last step before "go"; press: what each holds meanwhile."""
        while f.now < f.race['go']-.06:
            for i, axis in enumerate(press):
                if axis:
                    f.act(i, 'axis', axis)
            run(f, .05)

    def sprint(self, f, late=(0, 0)):
        """Both walk to the flag by themselves, each so many seconds after the word."""
        goal, z, go = f.race['goal'], f.race['z'], f.race['go']
        while f.race and f.now < go+20:
            for i in range(2):
                if f.now >= go+late[i] and not f.paths[i]:
                    f.paths[i] = route(f.players[i]['pos'], goal, z, True, f.walls(i, z))
            run(f, .05)

    def test_race(self):
        f = self.race()
        x, y, wait, a, b = look(f)['race']
        self.assertGreater(wait, 2)
        self.assertEqual([None, None], f.speech)  # nothing over the count
        self.to_the_word(f, ([1, 0], None))
        for p, spot in zip(f.players, (a, b)):
            self.assertEqual(spot, p['pos'])  # on the line, and nobody starts early
            self.assertGreater(abs(x-spot[0])+abs(y-spot[1]), 6*TILE)
        run(f, .2)
        f.players[1]['pos'] = [x, y]
        run(f, .1)
        self.assertEqual(['race', 1], [look(f)['fx'][0], look(f)['fx'][4]])
        for note in f.notices:
            self.assertIn('先到终点', str(note))
        self.assertIsNone(f.race)
        self.assertEqual([30, 30], f.life.coins)

    def test_running_by_the_flag_counts_like_standing_on_it(self):
        for aside, counts in ((1.8*TILE, True), (5*TILE, False)):
            with self.subTest(aside=aside):
                f = self.race()
                self.to_the_word(f)
                run(f, .2)
                (gx, gy), (a, b) = f.race['goal'], f.race['starts']
                sx, sy = (a[0]+b[0])/2, (a[1]+b[1])/2
                far = dist((gx, gy), (sx, sy))
                ux, uy = (gx-sx)/far, (gy-sy)/far
                spot = [gx+ux*8-uy*aside, gy+uy*8+ux*aside]
                f.players[1]['pos'] = [spot[0]-ux*20, spot[1]-uy*20]
                run(f, .05)
                self.assertIsNotNone(f.race)  # beside it, but not across the line yet
                f.players[1]['pos'] = spot
                run(f, .05)
                self.assertEqual(counts, f.race is None)

    def solo_race(self):
        """She has just stepped aside for the player, and he asks for a race."""
        f = field(True)
        f.players[1]['pos'] = [f.players[0]['pos'][0]+20, f.players[0]['pos'][1]]
        f.yielded[1] = list(f.players[0]['pos'])
        act(f, 0, 'race')
        while not f.race:
            run(f, .05)
        self.to_the_word(f)
        f.yielded[1] = list(f.players[0]['pos'])  # as after a step aside on the line itself
        return f

    def test_the_companion_runs_even_when_she_has_just_stepped_aside(self):
        """Every step of her way was cleared, as for somebody who stands aside, until the time was up."""
        f = self.solo_race()
        run(f, 10)
        self.assertIsNone(f.race)
        self.assertIn('先到终点', str(f.notices[0]))
        self.assertGreater(dist(f.players[1]['pos'], f.players[0]['pos']), 5*TILE)

    def test_somebody_on_the_finish_does_not_stop_the_race(self):
        """The way ends one step before whoever stands there; that is there, too."""
        for when in ('before', 'on the way'):
            with self.subTest(when):
                f = self.solo_race()
                f.yielded[1] = None
                run(f, .1 if when == 'before' else 1.2)
                goal, z = f.race['goal'], f.race['z']
                if when == 'before':
                    f.paths[1] = []
                there = cell(goal)
                real = f.walls
                with mock.patch.object(f, 'walls', lambda i, r: real(i, r) | ({there} if r == z else set())):
                    run(f, 12)
                self.assertIsNone(f.race)
                self.assertIn('先到终点', str(f.notices[0]))

    def test_a_race_that_breaks_off_says_so(self):
        for how in ('battle', 'map', 'offline'):
            with self.subTest(how):
                f = self.race()
                run(f, 1)
                if how == 'battle':
                    f.fights[1] = mock.Mock()
                elif how == 'map':
                    f.players[1]['region'] = Z('tide_town')
                else:
                    f.offline[1] = True
                f.tick_race()
                self.assertIsNone(f.race)
                self.assertIn('赛跑先停', str(f.notices[0]))

    def test_wherever_they_stand_both_run_equally_far(self):
        for z in (OPEN, Z('tide_town'), Z('ranch')):
            for at in ((32, 30), (30, 26), (24, 20)):
                for gap in ((30, 0), (0, 30), (-26, 20)):
                    f = field()
                    spot = center(*at)
                    for i, p in enumerate(f.players):
                        p.update(region=z, pos=[spot[0]+i*gap[0], spot[1]+i*gap[1]])
                    found, search = None, f.race_search()
                    while True:
                        try:
                            next(search)
                        except StopIteration as end:
                            found = end.value
                            break
                    if not found:
                        continue
                    goal, starts, ways = found
                    far = [bond.length(q, route(q, goal, z, blocked=f.walls(0, z))) for q in starts]
                    self.assertLessEqual(abs(far[0]-far[1]), bond.UNFAIR, (z, at, gap))
                    self.assertGreater(min(far), 5*TILE)
                    self.assertLessEqual(max(bond.length(p['pos'], way) for p, way in zip(f.players, ways)), bond.LINE_UP)

    def test_whoever_starts_first_wins(self):
        for late in ((.1, .5), (.5, .1)):
            f = self.race()
            f.players[late.index(.5)]['run'] = True  # what they wear, eat or have set changes nothing
            f.life.sprint[late.index(.5)] = f.now+60
            self.to_the_word(f)
            self.sprint(f, late)
            self.assertEqual(late.index(.1), look(f)['fx'][4])

    def test_too_early_costs_a_moment(self):
        f = self.race()
        x, y = f.race['goal']
        a, b = f.race['starts']
        push = [(x > a[0])-(x < a[0]), 0] if abs(x-a[0]) > abs(y-a[1]) else [0, (y > a[1])-(y < a[1])]
        self.to_the_word(f, (push, None))
        f.act(0, 'axis', push)
        run(f, .1)
        self.assertEqual([None, None], f.speech)  # not over the word
        f.act(0, 'axis', push)
        f.act(1, 'axis', push)
        run(f, .2)
        self.assertEqual(a, f.players[0]['pos'])
        self.assertNotEqual(b, f.players[1]['pos'])
        for _ in range(12):
            f.act(0, 'axis', push)
            run(f, .05)
        self.assertNotEqual(a, f.players[0]['pos'])
        run(f, .3)
        self.assertTrue(f.speech[0])  # says so
        self.assertIsNone(f.speech[1])

    def test_together_over_the_line_is_a_tie(self):
        f = self.race()
        self.to_the_word(f)
        run(f, .1)
        for p in f.players:
            p['pos'] = list(f.race['goal'])
        run(f, .05)
        self.assertIsNone(f.race)
        for note in f.notices:
            self.assertIn('平手', str(note))

    def test_race_ends_by_itself(self):
        f = self.race()
        run(f, f.race['go']-f.now+bond.RACE_TIME+.2)
        self.assertIsNone(f.race)
        for note in f.notices:
            self.assertIn('平手', str(note))

    def test_nobody_races_indoors(self):
        f = field()
        for p in f.players:
            p.update(region=OUTDOORS, pos=center(5, 5))
        ask(f)
        self.assertIsNone(f.offer)

    def test_leaving_ends_everything(self):
        f = field()
        ask(f)
        act(f, 1, 'yes', f.offer['id'])
        Playful.agreed(self, f)
        f.set_presence([False, True])
        run(f, .2)
        self.assertIsNone(f.race)
        self.assertFalse(f.bond_seated(0))


class Solo(unittest.TestCase):
    def test_the_companion_accepts(self):
        f = field(True)
        for kind, sign in (('five', 'fx'), ('race', 'race')):
            act(f, 0, kind)
            run(f, 2)
            self.assertIn(sign, look(f), kind)
            run(f, 40)
        f.life.bags[0]['bread'] = 1
        act(f, 0, 'eat')
        run(f, 3)
        self.assertIn('eat', look(f))

    def test_gifts_go_into_a_real_bag(self):
        f = field(True)
        before = total(f)
        give(f, 0, 'coins', 5)
        self.assertEqual([25, 35], f.life.coins)
        self.assertEqual(before, total(f))
        self.assertIsNone(f.panel[1])

    def test_she_races_to_the_flag(self):
        f = field(True)
        ask(f)
        run(f, 30)
        self.assertIsNone(f.race)
        self.assertEqual(1, next(i for i, p in enumerate(f.players) if p['pos'] != center(32, 30)
                                 and i))

    def test_she_offers_balls_once_a_day(self):
        f = field(True)
        f.life.bags[0]['balls'] = 0
        before = total(f)
        while not f.offer:
            f.tick(.1)
        self.assertEqual((1, 'gift', 'balls'), (f.offer['by'], f.offer['kind'], f.offer['item']))
        n = f.offer['id']
        act(f, 0, 'yes', n)
        act(f, 0, 'yes', n)
        self.assertEqual([3, 7], [b['balls'] for b in f.life.bags])
        self.assertEqual(before, total(f))
        f.act(0, 'dismiss', None)
        f.life.bags[0]['balls'] = 0
        for _ in range(600):
            f.tick(.1)
            self.assertFalse(f.offer and f.offer['kind'] == 'gift')

    def test_the_second_seat_cannot_act(self):
        f = field(True)
        give(f, 1, 'balls', 5)
        self.assertEqual([10, 10], [b['balls'] for b in f.life.bags])


if __name__ == '__main__':
    unittest.main()
