"""Starfall Lake when one of the two is not there: nobody holds the story up by putting the controller down or
losing the connection, whoever was away hears later what they missed, and nobody absent speaks
(field/awake.py, stories/lake_stage.py)."""
import itertools
import unittest

import lake_steps
from activities.life import HOUR
from activities.map_play import LOOK_LINES, SEAT_LINES
from battle.encounter import member
from field.awake import awake, waits_for
from field.together import AWAY
from stories import eggs
from stories.lake import ISLAND, LAPRAS, SHORE, WELCOME
from stories.lake_carp import CARP, DEEP
from stories.lake_data import BOARDWALK, COVE, FRONT, LAKE, LATE, NET_SPOT, TIES
from stories.lake_folk import BOBBER, DAYS, DIPPER, LEAPT, MEET, MEET_AFTER, SINKER, SPOKEN
from stories.lake_stage import (AFTER, AFTERMATH, ASKED, CAME, FIRST, FREED, GAIT, GIVEN_UP, HEAR, HEARD, KNOT, LEFT,
                                NET, POCKET, RESCUE, SEEN, SWUM, WONDER, along)
from test_lake_carp import CLEAR
from test_lake_walks import MET, field
from world.regions import MAPS, Z, cell, center

STEP = .075
TALKS = (AFTERMATH, POCKET, HEAR, GIVEN_UP, FREED, RESCUE, WONDER)
DONE = {**MET, **dict.fromkeys(AFTER, '1'), HEARD: '1'}


class Player:
    """Plays one seat through both scenes and reads what comes, with a press every .6 seconds."""

    def __init__(self, f, i, acts=True):
        self.f, self.i, self.acts, self.heard, self.said, self.next = f, i, acts, [], [], 0

    def press(self):
        f, i = self.f, self.i
        if f.now < self.next:
            return
        self.next = f.now+.6
        f.pressed_at[i] = f.now
        if f.fights[i]:
            return f.finish_trial(f.fights[i], 'A')
        if f.results[i]:
            return f.close_result(i)
        if f.panel[i]:
            page = f.actions(i)
            self.heard.append(page['id'])
            self.said += page['text'].split('\n')
            commands = [b[0] for b in page['buttons']]
            now = next((c for c in ('accept', 'fight', 'join') if c in commands), None)
            if now and (now != 'join' or self.acts):
                return f.act(i, 'resolve', [page['ticket'], now])
            return f.act(i, 'dismiss', None)
        if f.invite and f.invite['host'] != i:  # asked to come along
            return f.act(i, 'reply', [f.invite['ticket'], True])
        if f.held(i) or not self.acts:
            return
        if SEEN in f.flags and FIRST not in f.flags and not f.invite and self.heard:
            return f.act(i, 'site', FIRST)  # nobody answered: once more, alone
        if HEARD in f.flags and f.flags.get(CAME) is None:
            f.players[i]['pos'] = center(*NET_SPOT)
        for key in KNOT:
            if KNOT.index(key) in f.lake_knots() and not any(f.lake_ties):
                return f.act(i, 'site', key)


def play(f, player, done, minutes=6, each=lambda: None):
    end = f.now+minutes*60
    while not done():
        if f.now > end:
            raise AssertionError(('stopped', sorted(k for k in f.flags if k.startswith('lake')), f.flags.get(CAME),
                                  f.lake_scene, f.panel, f.unread, player.heard))
        each()
        player.press()
        f.sky = '晴'
        f.tick(STEP)


def away(f, j, how):
    """The friend is not there, in one of the ways that the story must not wait for."""
    f.pressed_at[j] = f.now-AWAY-1
    if how == 'offline':
        f.offline[j] = True
    if how == 'menu':
        f.menus[j] = f.now
    if how == 'result' and not f.fights[j]:
        f.results[j] = f.results[j] or dict(kind='wildResult', result='victory')


def leads_a_carp(f):
    f.life.offset += (10-f.life.hour(f.now)) % 24*HOUR
    f.lake_folk.clear()
    f.add_mon(0, member('magikarp', 8, LAKE))
    f.manage(0, ['lead', next(n for n, m in enumerate(f.books[0]) if m['form'] == 'magikarp')])


class NobodyHoldsItUp(unittest.TestCase):
    def test_the_rule(self):
        f = field()
        self.assertTrue(awake(f, 0) and waits_for(f, 0) and waits_for(f, 1))
        f.pressed_at[1] = f.now-AWAY
        self.assertFalse(waits_for(f, 1))
        f.pressed_at[0] = f.now-AWAY
        self.assertTrue(waits_for(f, 1), 'with nobody awake there is no hurry')
        f.pressed_at[0] = f.now
        f.players[0]['region'] = Z('ranch')
        self.assertTrue(waits_for(f, 1), 'nobody here is held up')
        f.offline[1] = True
        self.assertFalse(waits_for(f, 1))
        self.assertFalse(waits_for(field(solo=True), 1))

    def test_the_whole_story_for_every_kind_of_absence_and_both_seats(self):
        """From the first step on the boardwalk to the last talk, with the friend beside them."""
        for how in ('offline', 'standing', 'menu', 'result'):
            for i in (0, 1):
                with self.subTest(how, awake=i):
                    f, j = field(), 1-i
                    player = Player(f, i)
                    play(f, player, lambda: ASKED in f.flags and WONDER in player.heard, each=lambda: away(f, j, how))
                    for talk in TALKS:
                        self.assertIn(talk, player.heard)
                    self.back(f, j)

    def back(self, f, j):
        """The friend comes back and reads all of it, each once."""
        f.offline[j], f.menus[j], f.results[j], f.pressed_at[j] = False, None, None, f.now
        f.players[j]['pos'] = center(26, 36)
        f.unseen[j] = 0
        friend, owed = Player(f, j, acts=False), {row[0] for row in f.unread[j]}
        play(f, friend, lambda: not f.unread[j] and not f.panel[j])
        self.assertEqual(len(friend.heard), len(set(friend.heard)), friend.heard)
        self.assertLessEqual(owed, set(friend.heard))
        for talk in TALKS:
            self.assertTrue(f.has_read(j, talk), talk)

    def test_asleep_from_every_step_on(self):
        """The friend plays along and puts the controller down in the middle, at each step of the story."""
        for flag in (SEEN, FIRST, LEFT, HEARD, CAME, KNOT[0], NET, SWUM):
            for menu in (False, True):
                with self.subTest(flag, menu=menu):
                    f, asleep = field(), []
                    one, two = Player(f, 0), Player(f, 1, acts=False)

                    def each():
                        if not asleep and flag in f.flags:
                            asleep.append(f.now)
                        if not asleep:
                            two.press()
                        elif menu:
                            f.menus[1] = f.now
                    play(f, one, lambda: ASKED in f.flags and not f.panel[0], minutes=14, each=each)
                    self.assertTrue(asleep)

    def test_whoever_comes_back_reads_what_happened(self):
        f = field()
        f.players[0]['name'], f.players[1]['name'] = 'ONE', 'TWO'
        one = Player(f, 0)
        play(f, one, lambda: ASKED in f.flags and WONDER in one.heard, each=lambda: away(f, 1, 'offline'))
        f.offline[1], f.unseen[1], f.pressed_at[1] = False, 0, f.now
        f.players[1]['pos'], f.players[0]['pos'] = center(26, 36), center(50, 40)
        two = Player(f, 1, acts=False)
        play(f, two, lambda: not f.unread[1] and not f.panel[1])
        said = '\n'.join(two.said)
        for key in ('aftermath', 'light', 'hear', 'give_up', 'loose'):
            self.assertIn(LATE[key], said)
        self.assertNotIn('ONE', said)

    def test_the_card_of_lapras_waits_for_them(self):
        f = field()
        play(f, Player(f, 0), lambda: ASKED in f.flags, each=lambda: away(f, 1, 'offline'))
        self.assertTrue(any(m.get('bond') == LAPRAS for m in f.books[1]))
        self.assertIn('card:'+LAPRAS, f.seen[1])
        f.offline[1], f.unseen[1] = False, 0
        f.tick(STEP)
        self.assertEqual('lapras', f.gains[1][2])


class TheEndOfTheFight(unittest.TestCase):
    def test_nobody_stayed_but_the_words_are_not_lost(self):
        f = field(NET_SPOT, **MET)
        one, two = Player(f, 0, acts=False), Player(f, 1, acts=False)
        play(f, one, lambda: all(f.has_read(i, HEAR) for i in (0, 1)), each=two.press)
        for i in (0, 1):
            for talk in (AFTERMATH, POCKET, HEAR):
                self.assertTrue(f.has_read(i, talk), (i, talk))

    def test_the_friend_at_the_spring_reads_it_too(self):
        f = field(FRONT, **MET)
        f.players[1]['pos'] = center(27, 37)
        one, two, scenes = Player(f, 0, acts=False), Player(f, 1, acts=False), set()

        def each():
            two.press()
            scenes.add(f.lake_scene and f.lake_scene['kind'])
        play(f, one, lambda: all(f.has_read(i, HEAR) for i in (0, 1)), each=each)
        self.assertLessEqual({'part', 'near'}, scenes)
        for i in (0, 1):
            for talk in (AFTERMATH, POCKET):
                self.assertTrue(f.has_read(i, talk), (i, talk))

    def test_the_men_are_never_gone_before_their_eyes(self):
        """Watched from the net, or followed all the way: they walk on by themselves and are
        gone only out of sight or beyond the edge of the map, and nobody has to look away for that."""
        for how in ('net', 'follow'):
            with self.subTest(how):
                f = field(NET_SPOT, **{**DONE, CAME: 'beaten'})
                lake_steps.wait(f, lambda: f.lake_off)
                begun = f.now
                off = f.lake_off
                at = [way[0] for way in off['paths']]
                while f.lake_off:
                    if how != 'net':
                        for p in f.players:
                            p['pos'] = [min(at[0][0], 57*24), at[0][1]]
                    f.tick(STEP)
                    at = [along(way, f.now-off['at'], GAIT['off'])[0] for way in off['paths']]
                    self.assertLess(f.now-begun, 20)
                self.assertTrue(all(f.lake_unseen(q) or q[0] > 64*24+18 for q in at), at)
                if how == 'follow':
                    self.assertTrue(all(q[0] > 64*24+18 for q in at), at)
                self.assertEqual([0, 1], list(f.lake_knots()))

    def test_the_men_leave_with_dry_feet(self):
        f = field(NET_SPOT, **{**DONE, CAME: 'beaten'})
        lake_steps.wait(f, lambda: f.lake_off)
        rows = MAPS[LAKE]['rows']
        for n, way in enumerate(f.lake_off['paths']):
            for step in range(400):
                x, y = cell(along(way, step*.05, GAIT['off'])[0])
                if x < len(rows[0]):
                    self.assertNotEqual('~', rows[y][x], (n, x, y))


class Riders(unittest.TestCase):
    def test_both_get_down_and_it_comes(self):
        for who in ((0,), (1,), (0, 1)):
            with self.subTest(who):
                f, down = field((18, 24)), []
                for i in who:
                    f.players[i]['ride'] = dict(form='rapidash', seat=0, z=LAKE, ph='ride', v=0)
                f.mount_off = lambda i: (down.append(i), f.players[i].update(ride=None))
                f.lake_next()
                self.assertEqual(list(who), down)
                f.lake_next()
                self.assertEqual('come', f.lake_scene['kind'])
                self.assertEqual([0, 1], f.lake_scene['seats'])


class Words(unittest.TestCase):
    def named(self, i, far=False, **flags):
        f = field(**flags)
        f.players[0]['name'], f.players[1]['name'] = 'ONE', 'TWO'
        f.offline[1-i] = not far
        f.players[1-i]['pos'] = center(50, 40)
        return f

    def test_no_absent_friend_speaks_anywhere(self):
        """Every page of the two scenes, read by either while the other is away or far off."""
        states = (({}, (FIRST,)), (MET, (AFTERMATH, POCKET, HEAR, NET)), ({**MET, 'tide_photo': '1'}, (POCKET,)),
                  ({**DONE, CAME: 'gone'}, (GIVEN_UP, FREED)),
                  ({**CLEAR, LAPRAS: 'yes'}, (RESCUE, SHORE, WONDER, WELCOME, 'lake_island', 'suicune', 'spring')))
        for i in (0, 1):
            for far in (False, True):
                for flags, keys in states:
                    f = self.named(i, far, **flags)
                    for sky in ('晴', '小雨'):
                        f.sky = sky
                        for key in keys:
                            f.ticket += 1
                            f.panel[i] = (key, f.ticket)
                            self.assertNotIn(('TWO', 'ONE')[i], str(f.lake_point(i, key, f.ticket)), (key, far))

    def test_the_people_are_not_answered_by_somebody_absent(self):
        rows = [*(r for key in DAYS for r in MEET[key].values()), *LEAPT.values(), *MEET_AFTER.values()]
        for i in (0, 1):
            f = self.named(i)
            for row in rows:
                f.ticket += 1
                f.panel[i] = (BOBBER, f.ticket)
                self.assertNotIn(('TWO', 'ONE')[i], str(f.lake_say(i, row)))

    def test_together_both_speak(self):
        f = field(**MET, **{LEFT: '1'})
        f.players[0]['name'], f.players[1]['name'] = 'ONE', 'TWO'
        f.lake_dragon = center(17, 24)
        f.ticket += 1
        f.panel[0] = (HEAR, f.ticket)
        text = str(f.lake_point(0, HEAR, f.ticket))
        self.assertTrue('ONE' in text and 'TWO' in text, text)

    def both_speak(self, f, key, spots, *want):
        """Read by either of the two at these places, the talk has a line of each of them."""
        f.players[0]['name'], f.players[1]['name'] = 'ONE', 'TWO'
        for i in (0, 1):
            for p, spot in zip(f.players, spots):
                p['pos'] = center(*spot)
            f.ticket += 1
            f.panel[i] = (key, f.ticket)
            text = str(f.lake_point(i, key, f.ticket))
            for name in want:
                self.assertIn(name, text, (key, spots))
            f.panel[i] = None

    def test_both_speak_at_every_place_the_scenes_give_them(self):
        """The two posts are eight cells apart, further than two who walk side by side."""
        f = field(**MET, **{LEFT: '1'})
        f.lake_dragon = center(17, 24)
        for spots in itertools.permutations(BOARDWALK, 2):
            self.both_speak(f, POCKET, spots, 'TWO')
            self.both_speak(f, HEAR, spots, 'ONE', 'TWO')
        f = field(**CLEAR)
        for spots in itertools.permutations(COVE, 2):
            for key, *want in ((WONDER, 'ONE', 'TWO'), (WELCOME, 'ONE', 'TWO')):
                self.both_speak(f, key, spots, *want)
        for spots in itertools.permutations(COVE, 2):
            f.players[0]['pos'], f.players[1]['pos'] = (center(*spot) for spot in spots)
            self.assertTrue(f.lake_together(0, NET) and f.lake_together(1, GIVEN_UP), spots)
        del f.flags[SWUM]  # said before she swims
        for spots in itertools.permutations(COVE, 2):
            self.both_speak(f, FREED, spots, 'TWO')

    def test_away_from_the_scene_is_away(self):
        f = field(**MET)
        for key, at, off in ((HEAR, FRONT, NET_SPOT), (HEAR, FRONT, (20, 35)), (FREED, TIES[0], FRONT),
                             (WONDER, TIES[1], (50, 40)), (RESCUE, TIES[0], (45, 25)), (ISLAND, (30, 14), (50, 25))):
            f.players[0]['pos'], f.players[1]['pos'] = center(*at), center(*off)
            for i in (0, 1):
                self.assertFalse(f.lake_together(i, key), (key, at, off))

    def test_the_knots_untied_by_one_each_as_it_is_meant(self):
        """From the knots to the welcome, played: neither answers their own question."""
        f = field(NET_SPOT, **{**DONE, CAME: 'gone'})
        f.players[0]['name'], f.players[1]['name'] = 'ONE', 'TWO'
        f.act(0, 'site', KNOT[0])
        f.act(1, 'site', KNOT[1])
        one, two = Player(f, 0), Player(f, 1, acts=False)
        play(f, one, lambda: f.has_read(0, WONDER) and f.has_read(1, WONDER), each=two.press)
        apart = abs(f.players[0]['pos'][0]-f.players[1]['pos'][0])/24
        self.assertGreater(apart, 7, 'they no longer stand at the two posts')
        for player in (one, two):
            said = '\n'.join(player.said)
            self.assertTrue('ONE' in said and 'TWO' in said, said)
            self.assertNotIn('走到水边骑上拉普拉斯就行', said)  # the words for one

    def test_the_spring_says_nothing_of_lapras(self):
        for flags in ({}, MET):
            self.assertNotIn('拉普拉斯', str(field(**flags).lake_point(0, 'spring', 'x')))

    def test_no_stars_in_black_water(self):
        f = field()
        f.life.offset += (23-f.life.hour(f.now)) % 24*HOUR
        for key in ('lake_boat', 'lake_log', 'lake_bench', 'lake_sluice'):
            lines = SEAT_LINES.get(key) or LOOK_LINES.get(key)
            self.assertEqual(lines['dark'], f.play_line(lines), key)
            f.flags[NET] = '1'
            self.assertEqual(lines['night'], f.play_line(lines), key)
            del f.flags[NET]


class TheHour(unittest.TestCase):
    def test_what_the_brothers_say_first_fits_where_they_are(self):
        for key in (BOBBER, SINKER):
            for doing in ('evening', 'door', 'walk'):
                self.assertNotIn('后头', str(MEET[key][doing]))

    def test_after_the_third_jump_nobody_is_silent_any_more(self):
        f = field(**CLEAR)
        f.flags['lake_leaps'] = '3'
        for key in (BOBBER, SINKER):
            self.assertEqual(MEET_AFTER[key], f.lake_folk_rows(0, key, 'meet', ''))
            for doing, lines in SPOKEN[key].items():
                f.lake_folk_of(key)['doing'] = doing
                self.assertEqual(list(lines), [f.lake_folk_rows(0, key, '', '')[0][1] for _ in lines])

    def test_nobody_hides_bobber(self):
        """Asked from right below him they step to his sides, whatever the length of a step."""
        for solo in (False, True):
            for step in (.075, 1/30, .025):
                with self.subTest(step, solo=solo):
                    f = field((40, 22), solo, **CLEAR, **{'lake_met:'+BOBBER: '1'})
                    f.life.offset += (10-f.life.hour(f.now)) % 24*HOUR
                    f.lake_folk.clear()
                    f.players[1]['pos'] = center(41, 22)
                    f.tick(step)
                    f.panel = [None, None]
                    f.tide_open(0, BOBBER)
                    for _ in range(int(4/step)):
                        f.sky = '晴'
                        f.tick(step)
                    self.assertTrue(f.panel[0] and f.panel[0][0] == BOBBER)
                    x, y = f.lake_folk_of(BOBBER)['pos']
                    for p in f.players:
                        self.assertFalse(abs(p['pos'][0]-x) < 18 and 4 < p['pos'][1]-y < 40, (p['pos'], (x, y)))


    def test_nobody_hides_dipper_at_night(self):
        for black in (True, False):
            for solo in (False, True):
                with self.subTest(black=black, solo=solo):
                    f = field((26, 23), solo, **({} if black else CLEAR), **{'lake_met:'+DIPPER: '1'})
                    f.life.offset += (22-f.life.hour(f.now)) % 24*HOUR
                    f.lake_folk.clear()
                    f.players[1]['pos'] = center(27, 23)
                    f.tick(STEP)
                    f.panel = [None, None]
                    f.tide_open(0, DIPPER)
                    for _ in range(50):
                        f.sky = '晴'
                        f.tick(STEP)
                    self.assertTrue(f.panel[0] and f.panel[0][0] == DIPPER)
                    x, y = f.lake_folk_of(DIPPER)['pos']
                    for p in f.players:
                        self.assertFalse(abs(p['pos'][0]-x) < 18 and 4 < p['pos'][1]-y < 40, (p['pos'], (x, y)))


class TheEgg(unittest.TestCase):
    def test_both_speak_wherever_they_step_aside_to(self):
        """The two walk a few steps out of the way of the jump and still take part."""
        for spots in (((36, 22), (40, 22)), ((34, 23), (42, 22)), ((40, 22), (36, 22))):
            f = field((38, 22), **CLEAR)
            f.egg_scene = dict(egg=eggs.TABLE[CARP], says=[], cast={})
            for p, spot in zip(f.players, spots):
                p['pos'] = center(*spot)
            self.assertTrue(f.egg_there('A') and f.egg_there('B'), spots)
            f.egg_say('B', '他们说话了！', True)
            self.assertEqual('B', f.egg_scene['says'][0]['who'])

    def test_a_friend_who_dropped_out_neither_speaks_nor_keeps_the_visit(self):
        f = field((38, 22), **CLEAR, lake_leaps='2')
        leads_a_carp(f)
        f.offline[1] = True
        for _ in range(130):
            f.sky = '晴'
            f.tick(STEP)
            lake_steps.close(f)
        f.act(0, 'site', DEEP)
        said, end = [], f.now+60
        while f.now < end and (f.egg_scene or not said):
            f.sky = '晴'
            f.tick(STEP)
            said += [(w['who'], w.get('text')) for w in (f.egg_scene or dict(says=()))['says']]
        self.assertIn(('A', '他们说话了！'), said)
        self.assertNotIn('B', {who for who, _ in said})
        saved = f.lake_save()
        self.assertIsNotNone(saved['leapt'])
        f.players[0]['region'] = Z('ranch')
        f.tick(STEP)
        self.assertIsNone(f.lake_visit)
        f.lake_load(saved)
        self.assertEqual(saved['leapt'], f.lake_visit)

    def test_real_weather_with_and_without_lapras(self):
        """Nobody sets the sky here. Lapras is along, and Suicune still waits on its island."""
        for joined in (False, True):
            for solo in (False, True):
                with self.subTest(joined=joined, solo=solo):
                    f = field((38, 22), solo, **CLEAR)
                    f.__dict__.pop('start_weather', None)
                    leads_a_carp(f)
                    if joined:
                        f.join_team(0, LAPRAS)
                        f.flags[LAPRAS] = 'yes'
                    can = 0
                    for _ in range(4*72):
                        f.life.offset += HOUR/4
                        for i in (0, 1):
                            f.players[i].update(region=LAKE, pos=center(38-i, 22))
                        f.tick(STEP)
                        f.lake_folk.clear()
                        f.tick(STEP)
                        can += bool(eggs.TABLE[CARP].when(f))
                    self.assertGreater(can, 60)


if __name__ == '__main__':
    unittest.main()
