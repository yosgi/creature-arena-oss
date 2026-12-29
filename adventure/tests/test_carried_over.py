"""What two players met at the end of the second batch: a throw that a talk took away, words that were not true yet,
an answer that was dropped without a word, and a page of a sleeping friend that counted as read."""
import unittest
from types import SimpleNamespace
from unittest import mock

import test_north_story as north
import test_school_story as school
import test_valley_story as valley
import test_bay_story as bay_story
import test_fog_story as fog_story
import test_together as together
from field.both import THROW_NEAR
from field.staging import HIGH, OPEN, fits, from_exits, union
from stories.bay_data import AGAIN_LINES, BAY, DOWN, GYARADOS, READY_LINES
from stories.fog_data import BRIDGE, STRAIGHT
from stories.north_data import BIRD
from world.places import GYM_STAFF, TRACKS, TRACK_ENDS
from stories.school import GHOST
from stories import school as S, valley as V
from world import north_map as nm
from world.regions import TILE, TOWN, Z, center, clear

STEP = .075


def run_for(f, seconds):
    end = f.now+seconds
    while f.now < end:
        f.tick(STEP)


class Throw(bay_story.BayStoryTest):
    """The page of a victory promises 20 seconds to throw. A talk that was still to be read took the winner away."""

    def beaten(self, near=0):
        self.enter(0, 1)
        self.calm()
        f = self.f
        f.panel, f.unread, f.listen, f.mirror = [None, None], [[], []], [None, None], [None, None]
        f.seen[1].pop('once:'+DOWN, None)
        f.note_read(0, DOWN)
        a, b, c, d = union(f.bay_cast(DOWN))
        self.put(1, *max((q for q in from_exits(BAY) if clear(center(q[0]-2, q[1]), BAY) and 4 < q[1] < 30), key=lambda q: abs(q[0]*TILE-(a+c)/2)))
        at = f.players[1]['pos']
        m = f.spawn(BAY, [at[0]-40, at[1]], 'pidgey')
        f.knock_down(1, m)
        f.results[1] = dict(kind='wildResult', result='victory', key='pidgey', down=20, downId=m['id'])
        f.owe_talk(1, DOWN)
        f.close_result(1)
        f.pressed_at = [f.now, f.now]
        return f, m, list(at)

    def test_the_ball_comes_first_and_the_talk_afterwards(self):
        for how in ('caught', 'gets up', 'walks away', 'no balls'):
            with self.subTest(how):
                self.tearDown()
                self.setUp()
                f, m, at = self.beaten()
                if how == 'no balls':
                    f.life.bags[1]['balls'] = 0
                run_for(f, .5)
                if how != 'no balls':
                    self.assertIsNone(f.panel[1])
                    self.assertEqual(at, f.players[1]['pos'])
                    self.assertTrue(f.capture(1, m).down)
                if how == 'caught':
                    with mock.patch.object(f.rng, 'randrange', return_value=0):
                        f.act(1, 'throw', m['id'])
                    self.assertNotIn(m['id'], f.wild)
                elif how == 'gets up':
                    run_for(f, 20)
                elif how == 'walks away':
                    f.players[1]['pos'] = [at[0]+THROW_NEAR, at[1]]
                run_for(f, 1)
                self.assertEqual(DOWN, (f.panel[1] or [None])[0])
                self.assertNotEqual(at, f.players[1]['pos'])  # over to the pier

    def test_a_friend_with_other_things_to_do_is_not_held_up(self):
        f, m, _ = self.beaten()
        self.assertTrue(f.may_throw(1))
        self.assertFalse(f.may_throw(0))
        self.put(0, 36, 31, z=TOWN)
        self.assertTrue(f.hands_free(0))


class Gyarados(bay_story.BayStoryTest):
    def test_again_is_only_said_after_a_battle(self):
        self.enter(0, 1)
        for key in bay_story.SITES:
            self.rescue(0, key)
        f = self.f
        said = lambda: [r[1] for r in READY_LINES if r[1] in f.actions(0)['text']]
        self.open(0, GYARADOS)
        self.assertEqual(3, len(said()))
        self.choose(0, 'coop')  # and the friend says no
        self.assertIsNone(f.fights[0])
        f.act(1, 'reply', [f.invite['ticket'], False])
        f.panel = [None, None]
        self.open(0, GYARADOS)
        self.assertEqual([READY_LINES[-1][1]], said())
        self.assertNotIn(AGAIN_LINES[0][1], f.actions(0)['text'])
        self.choose(0, 'fight')
        f.finish_trial(f.fights[0], 'B')
        f.close_result(0)
        f.panel = [None, None]
        self.open(0, GYARADOS)
        self.assertIn(AGAIN_LINES[0][1], f.actions(0)['text'])


class Way(fog_story.Helpers):
    def test_the_page_says_when_one_may_decide_alone(self):
        self.part()
        self.look(0, BRIDGE)
        f = self.f
        f.tick_dialogue()
        f.pressed_at = [f.now, f.now]
        self.assertNotIn('own', f.trip_view(0)['point'])
        f.pressed_at[1] = f.now-61
        self.assertEqual(f.partner_name(0), f.trip_view(0)['point']['own'])
        for _ in range(15):
            f.act(0, 'pledge', [f.panel[0][1], STRAIGHT])
            f.pressed_at[1] = f.now-61
            f.tick(.1)
            if not f.panel[0]:
                break
        self.assertEqual(STRAIGHT, f.fog_route())


class Student(unittest.TestCase):
    def test_alone_works_while_the_question_is_open(self):
        """The page closed, no battle began and nothing was said."""
        one = together.Together()
        one.setUp()
        f, key = one.f, 'gym_staff:tide:0'
        for i in (0, 1):
            one.stand(f, i, key)
        one.press(f, 0, 'coop')
        self.assertTrue(f.invite)
        one.stand(f, 0, key)
        one.press(f, 0, 'fight')
        self.assertIsNotNone(f.fights[0])
        self.assertIsNone(f.fights[1])
        self.assertIsNone(f.invite)

    def test_whoever_cannot_fight_now_reads_so(self):
        one = together.Together()
        one.setUp()
        f, key = one.f, 'gym_staff:tide:0'
        one.stand(f, 0, key)
        f.players[1].update(region=GYM_STAFF[key]['z'], pos=center(GYM_STAFF[key]['x'], GYM_STAFF[key]['y']+1))
        ticket = f.actions(0)['ticket']
        f.mate_fights = lambda i: True
        f.act(0, 'resolve', [ticket, 'fight'])
        self.assertIsNone(f.fights[0])
        self.assertIn('现在还打不了', str(f.notices[0]))


class Kept(bay_story.BayStoryTest):
    """An answer that is still to come, when whoever began the talk has gone meanwhile."""

    def test_it_counts_or_one_reads_why_not(self):
        import test_couch_talk as couch
        for stands in (True, False):
            with self.subTest(stands=stands):
                fox = couch.Fox()
                fox.setUp()
                f, pages = fox.pages()
                ticket = f.panel[0][1]
                f.act(1, 'pledge', [ticket, 'join'])
                f.act(0, 'resolve', [ticket, 'pet'])
                f.tick(.05)
                self.assertTrue(f.panel[1])
                f.players[0].update(region=TOWN, pos=center(32, 30))
                if not stands:
                    f.players[1]['pos'] = [f.players[1]['pos'][0]+300, f.players[1]['pos'][1]]
                f.act(1, 'resolve', [ticket, 'join'])
                self.assertIsNone(f.panel[1])
                self.assertEqual(stands, bool(f.shared_story_claimed(couch.V.FOX)))
                if not stands:
                    self.assertIn('已经走开了', str(f.notices[1]))
                pages.close()
                fox.doCleanups()


class Asleep(bay_story.BayStoryTest):
    def test_the_page_of_a_sleeper_taken_into_a_battle_comes_back(self):
        self.enter(0, 1)
        self.calm()
        f = self.f
        f.panel = [None, None]
        f.seen[1].pop('once:'+DOWN, None)
        f.open_talk(1, DOWN)
        f.tick_reading()
        self.assertEqual(DOWN, f.panel[1][0])
        f.pressed_at = [f.now, f.now-61]
        self.assertTrue(f.wake(1))
        f.tick_reading()
        self.assertIsNone(f.panel[1])
        self.assertFalse(f.has_read(1, DOWN))
        self.assertTrue(f.owes(1, DOWN))
        f.pressed_at = [f.now, f.now]
        run_for(f, 1)
        self.assertEqual(DOWN, f.panel[1][0])


class Deciding(unittest.TestCase):
    """One question for both, and the friend has put the controller down somewhere else."""

    def test_the_fox_of_the_valley(self):
        for where, away in (('elsewhere', True), ('elsewhere', False), ('offline', True)):
            with self.subTest(where=where, away=away):
                v = valley.Village()
                v.setUp()
                v.to_choice()
                v.look(0)
                f = v.f
                f.panel[1] = None
                f.players[1].update(region=TOWN, pos=center(32, 30))
                f.pressed_at = [f.now, f.now-61*away]
                f.offline[1] = where == 'offline'
                self.assertEqual(away, 'own' in f.trip_view(0)['point'])
                v.pick(0, 'stop')
                self.assertEqual(away, f.valley_can_fight())

    def test_the_soup_and_the_shadow(self):
        for away in (True, False):
            f = north.make(solo=False)
            f.pressed_at = [f.now, f.now-61*away]
            f.players[1].update(region=TOWN)
            f.north_go('soup')
            f.north_vote(0, 'go')
            self.assertEqual(away, f.north_step() == 'done')
            s = school.Helpers()
            s.setUp()
            f = s.game().field
            f.pressed_at = [f.now, f.now-61*away]
            f.players[1].update(region=TOWN)
            f.school_choose(0, 'stay')
            self.assertEqual(away, S.END in f.flags)


class Stuck(unittest.TestCase):
    """Somebody asleep with a page open held up the village and the bridge for ever."""

    def test_the_farewell_of_the_valley(self):
        for state in ('reads', 'result', 'page'):
            for away in (True, False):
                with self.subTest(state=state, away=away):
                    v = valley.Village()
                    v.setUp()
                    v.to_choice()
                    v.win()
                    f = v.f
                    f.close_result(0)
                    if state != 'reads':
                        f.panel[1] = (V.GRAVE, 99999) if state == 'page' else None
                        f.results[1] = dict(kind='x', result='victory') if state == 'result' else None
                    gone = f.now-61
                    # A friend who is awake is waited for; without one the farewell opens and is read to its end.
                    for _ in range(10):
                        f.pressed_at = [f.now, gone if away else f.now]
                        v.run_for(.5)
                        if f.panel[0]:
                            f.act(0, 'dismiss', None)
                    self.assertEqual('fading' if away else 'farewell', f.valley_phase())

    def test_the_walk_over_the_bridge(self):
        for away in (True, False):
            f = north.make(solo=False)
            f.north_go('walk')
            for i in (0, 1):
                f.players[i].update(region=Z('north_wind'), pos=center(*nm.SOUTH))
            f.panel = [None, ('north_pets', 5)]
            for _ in range(50):  # they stand where he walks: that is waited for as well, but for four seconds at most
                f.now += .1
                f.pressed_at = [f.now, f.now-61*away]
                f.tick_north_walk(.1)
            self.assertEqual(away, f.n_walk > 0)


class Speaking(unittest.TestCase):
    def test_a_friend_who_is_not_there_says_nothing(self):
        v = valley.Village()
        v.setUp()
        v.to_choice()
        v.look(0)
        f = v.f
        a, b = names = '甲甲', '乙乙'
        for p, name in zip(f.players, names):
            p['name'] = name
        self.assertIn(b, f.actions(0)['text'])
        f.offline[1] = True
        self.assertIn(b, f.actions(0)['text'])  # nobody's page changes while they read it
        f.panel[0] = None
        v.look(0)
        text = f.actions(0)['text']
        self.assertIn(a, text)
        text = '\n'.join(line for line in text.split('\n') if '：「' in line)  # what is said, not what is told about them
        self.assertIn(a+'：「', text)  # the one who is there speaks, so there is something to look at
        self.assertNotIn(b, text)

    def test_who_joins_in(self):
        f = north.make(solo=False)
        for p in f.players:
            p.update(region=TOWN, pos=center(32, 30))
        rows, alone = (('A', '一'), ('B', '二')), (('*', '自己'), ('~', '好友'))
        f.pressed_at = [f.now, f.now]
        self.assertEqual(rows, f.cast_lines(1, rows, alone))
        for change in ('asleep', 'far', 'elsewhere', 'offline'):
            f.pressed_at, f.offline = [f.now, f.now], [False, False]
            f.players[0].update(region=TOWN, pos=center(32, 30))
            if change == 'asleep':
                f.pressed_at[0] = f.now-61
            elif change == 'offline':
                f.offline[0] = True
            else:
                f.players[0].update(region=TOWN if change == 'far' else 0, pos=center(12, 30))
            self.assertEqual((('B', '自己'), ('A', '好友')), f.cast_lines(1, rows, alone), change)
            self.assertEqual((('B', '一'), ('B', '二')), f.cast_lines(1, rows), change)



class Shared(unittest.TestCase):
    """What the maps of the third batch need."""

    def setUp(self):
        self.f = north.make(solo=False)

    def test_each_end_of_the_old_road_has_its_own_place(self):
        f = self.f
        f.open_track = lambda key: True
        k = next(n for n, row in enumerate(TRACKS) if row[0] == 'village')
        for z, to, at in (('mist_pines', 'red_rock_valley', (6, 32)), ('red_rock_valley', 'mist_pines', (32, 24))):
            f.players[0].update(region=Z(z), pos=center(32, 24))
            f.travel_track(0, k)
            self.assertEqual((Z(to), center(*at)), (f.players[0]['region'], f.players[0]['pos']))

    def test_every_landing_is_ground(self):
        for (key, zone), at in TRACK_ENDS.items():
            self.assertIn(Z(zone), next(row for row in TRACKS if row[0] == key))
            self.assertTrue(clear(center(*at), Z(zone)))

    def test_words_where_it_snows(self):
        from field.panels import sky_turned
        self.assertTrue(self.f.snows(0))
        self.f.players[0]['region'] = TOWN
        self.assertFalse(self.f.snows(0))
        self.assertIn('下雪了', sky_turned('晴', '雷雨', True))
        self.assertIn('雪停了', sky_turned('小雨', '薄雾', True))
        self.assertIn('下雨了', sky_turned('晴', '小雨'))
        self.f.sky = '小雨'
        self.assertEqual('雪', self.f.play_line(dict(day='晴', rain='雨', snow='雪')))
        self.assertEqual('雨', self.f.play_line(dict(day='晴', rain='雨')))

    def test_a_scene_without_a_dialogue_holds_two_banks(self):
        f, wind = self.f, Z('north_wind')
        banks = [(32*TILE, 7*TILE, 33*TILE, 8*TILE), (32*TILE, 15*TILE, 33*TILE, 16*TILE)]
        for high, moved in ((HIGH, False), (OPEN, True)):
            for i in (0, 1):
                f.players[i].update(region=wind, pos=center(32+i, 30))
            f.is_ready = lambda i: True
            self.assertEqual((0, 1), f.gather_scene(f'banks{high}', wind, banks, high))
            self.assertEqual(moved, f.players[0]['pos'] != center(32, 30))
        self.assertTrue(fits([*banks, *map(f.hero_box, (0, 1))], OPEN))

    def test_an_empty_line_is_not_said(self):
        self.f.speak_up(0, '')
        self.assertIsNone(self.f.speech[0])

    def test_nothing_cheers_when_the_fox_was_stopped(self):
        v = valley.Village()
        v.setUp()
        v.to_choice()
        self.assertFalse(v.f.quiet_day(0))
        v.vote('stop')
        self.assertFalse(v.f.quiet_day(0))  # a wild battle to practise is a victory like any other
        v.f.results[0] = dict(kind='wildResult', result='victory')
        self.assertFalse(v.f.quiet_day(0))
        v.f.results[0] = None
        v.pick(0, 'fight')
        self.assertTrue(v.f.quiet_day(0))
        v.f.finish_trial(v.f.fights[0], 'A')
        self.assertTrue(v.f.quiet_day(0))  # the page of the victory

    def test_who_was_calmed_or_comforted_was_not_beaten(self):
        f = self.f
        for site, quiet in ((BIRD, True), (GHOST, True), ('maple', False), (None, False)):
            f.results = [dict(kind='wildResult', result='victory', site=site), None]
            self.assertEqual([quiet, False], [f.quiet_day(0), f.quiet_day(1)], site)
            # The battle itself as well, or its last tune would ring out before that page.
            f.results, f.fights[0] = [None, None], SimpleNamespace(site=dict(id=site))
            self.assertEqual(quiet, f.quiet_day(0), site)
            f.fights[0] = None


if __name__ == '__main__':
    unittest.main()
