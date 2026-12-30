"""Story battles for two: the friend is asked, also when they stand there, and whoever stays outside does not go
on with the old talk.
"""
import unittest
from unittest import mock

from activities.gym_puzzles import GYM_ZONES
from battle import timing
from field.trails import TRAILS
from field.wild import Field
from stories.fog import LEAD, LEAD_REACH, ROUTE, START, STRAIGHT
from stories.lake import FIRST, NET
from stories.lake_stage import GIVEN_UP
from stories.ranch import CHOICE, EVIDENCE, FRAUD
from world.places import GYM_STAFF, SPOTS
from world.regions import Z, center


class Together(unittest.TestCase):
    def setUp(self):
        self.f = self.start()

    def start(self, solo=False):
        f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], solo, seed=3)
        f.tide_story['active'] = True
        f.flags.update({FIRST: '1', 'road': '1', CHOICE: 'refused', EVIDENCE: '1'})
        return f

    def stand(self, f, i, key, dy=1):
        s = SPOTS.get(key) or GYM_STAFF[key]
        f.players[i].update(region=s['z'], pos=center(s['x'], s['y']+dy))
        f.ticket += 1
        f.panel[i] = (key, f.ticket)

    def press(self, f, i, cmd):
        panel = f.actions(i)
        self.assertIn(cmd, [c for c, _ in panel['buttons']])
        f.act(i, 'resolve', [panel['ticket'], cmd])

    def test_friend_on_the_same_map_is_asked_runs_over_and_shares_what_follows(self):
        f = self.f
        for i in (0, 1):
            self.stand(f, i, NET)
        f.players[1]['pos'] = center(40, 40)
        self.press(f, 0, 'coop')
        # What both do, both decide: nothing begins before the friend said yes.
        self.assertEqual([None, None], f.fights)
        self.assertEqual((0, NET), (f.invite['host'], f.invite['id']))
        f.now += 1
        f.tick_invite()
        self.assertEqual(center(40, 40), f.players[1]['pos'])
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertIsNotNone(f.fights[0])
        self.assertIs(f.fights[0], f.fights[1])
        self.assertLess(abs(f.players[1]['pos'][0]-f.players[0]['pos'][0]), 80)
        f.finish(0, 'A')
        self.assertEqual([GIVEN_UP]*2, [r['lakeStory'] for r in f.results])
        # The men wait for the second of them, and both read it from the first page.
        f.close_result(0)
        self.assertEqual([None, None], f.panel)
        f.close_result(1)
        f.tick(.075)
        self.assertEqual([GIVEN_UP]*2, [f.point_of(i)['id'] for i in (0, 1)])

    def test_both_pressing_it_is_a_yes(self):
        f = self.f
        for i in (0, 1):
            self.stand(f, i, NET)
        self.press(f, 0, 'coop')
        self.stand(f, 1, NET)
        self.press(f, 1, 'coop')
        self.assertIsNotNone(f.fights[0])
        self.assertIs(f.fights[0], f.fights[1])

    def shared(self):
        """The first began the talk at the net, and the second reads along on the same page."""
        f = self.start()
        for i in (0, 1):
            self.stand(f, i, NET)
        f.panel[1] = None
        for _ in range(3):
            f.tick(.05)
        self.assertEqual(0, f.listen[1])
        return f, [f.panel[i][1] for i in (0, 1)]

    def test_both_pressing_it_in_the_same_moment_is_a_yes(self):
        for first in (0, 1):
            with self.subTest(first=first):
                f, page = self.shared()
                f.act(first, 'resolve', [page[first], 'coop'])
                self.assertEqual(first, f.invite['host'])
                f.act(1-first, 'resolve', [page[1-first], 'coop'])
                self.assertIsNotNone(f.fights[0])
                self.assertIs(f.fights[0], f.fights[1])
                self.assertIsNone(f.invite)

    def test_only_the_same_answer_on_the_same_page_in_that_moment_is_a_yes(self):
        for how in ('twice', 'other page', 'other answer', 'late'):
            with self.subTest(how):
                f, page = self.shared()
                f.act(0, 'resolve', [page[0], 'coop'])
                if how == 'late':
                    f.now += 3
                f.act(0 if how == 'twice' else 1, 'resolve',
                      [page[1]+(50 if how == 'other page' else 0), 'fight' if how == 'other answer' else 'coop'])
                self.assertEqual([None, None], f.fights)
                self.assertEqual(0, f.invite['host'])

    def test_after_a_no_only_a_battle_one_can_fight_alone_says_so(self):
        for key, site in SPOTS.items():
            if not (site.get('duo') or site.get('coop_only')) and key != NET:
                continue
            with self.subTest(key):
                f = self.start()
                f.gym_staff_remaining = lambda *a: []
                f.ch4_request_ok = f.ch4_team_ok = lambda *a: True
                self.stand(f, 0, key)
                f.players[1].update(region=f.players[0]['region'], pos=list(f.players[0]['pos']))
                f.request(0, key)
                f.act(1, 'reply', [f.invite['ticket'], False])
                self.assertEqual(key == NET, '自己上' in str(f.notices[0]), f.notices[0])

    def test_after_a_no_one_can_go_alone(self):
        for how in ('no', 'nothing'):
            with self.subTest(how):
                f = self.start()
                for i in (0, 1):
                    self.stand(f, i, NET)
                self.assertNotIn('fight', [c for c, _ in f.one_way(0, f.actions(0))['buttons']])
                self.press(f, 0, 'coop')
                if how == 'no':
                    f.act(1, 'reply', [f.invite['ticket'], False])
                else:
                    f.now = f.invite['until']+.1
                    f.tick_invite()
                self.assertIsNone(f.invite)
                self.stand(f, 0, NET)
                self.assertEqual(['coop', 'fight'], sorted(
                    c for c, _ in f.one_way(0, f.actions(0))['buttons'] if c in ('coop', 'fight')))
                self.press(f, 0, 'fight')
                self.assertIsNotNone(f.fights[0])
                self.assertIsNone(f.fights[1])

    def test_whoever_takes_the_question_back_can_go_alone(self):
        f = self.f
        for i in (0, 1):
            self.stand(f, i, NET)
        self.press(f, 0, 'coop')
        f.act(0, 'reply', [f.invite['ticket'], False])
        self.assertIsNone(f.invite)
        self.stand(f, 0, NET)
        self.press(f, 0, 'fight')
        self.assertIsNotNone(f.fights[0])
        self.assertIsNone(f.fights[1])

    def test_nobody_waits_whatever_the_friend_does(self):
        """In front of a boss of the story and of a gym: together, or alone at once, or a word on why not."""
        result = dict(outcome='胜利', title='', text='')
        states = dict(
            far=lambda f: f.players[1].update(pos=center(40, 40)),
            menu=lambda f: f.act(1, 'here', ['menu', True]),
            talk=lambda f: f.panel.__setitem__(1, ('somebody', 99)),
            elsewhere=lambda f: f.players[1].update(region=Z('ranch'), pos=center(20, 20)),
            offline=lambda f: f.offline.__setitem__(1, True),
            idle=lambda f: f.pressed_at.__setitem__(1, f.now-100),
            result=lambda f: f.results.__setitem__(1, dict(result)))
        for key in (NET, 'tide'):
            for state, enter in states.items():
                with self.subTest(key, state=state):
                    f = self.start()
                    f.now = 1000
                    f.pressed_at = [f.now, f.now]
                    f.gym_staff_remaining = lambda *a: []
                    self.stand(f, 0, key)
                    f.players[1].update(region=f.players[0]['region'], pos=list(f.players[0]['pos']))
                    enter(f)
                    page = f.keep_places(0, f.one_way(0, f.actions(0)))
                    ways = {c for c, _ in page['buttons']}-set(page.get('shut', ()))
                    self.assertTrue(ways & {'coop', 'fight'}, page)
                    f.notices = [None, None]
                    f.act(0, 'resolve', [page['ticket'], 'coop' if 'coop' in ways else 'fight'])
                    if f.invite:
                        # Asked: at the latest when the question lapses one can go alone, or take it back before.
                        f.act(0, 'reply', [f.invite['ticket'], False])
                        self.stand(f, 0, key)
                        self.press(f, 0, 'fight')
                        self.assertIsNotNone(f.fights[0])
                    else:
                        self.assertTrue(f.fights[0] or f.notices[0] or f.panel[0], 'no answer at all')

    def result_page(self, key):
        """1P stands at a battle; 2P, on the same map, has just finished one and still looks at the result."""
        f = self.start()
        f.now = 1000
        f.pressed_at = [f.now, f.now]
        f.gym_staff_remaining = lambda *a: []
        self.stand(f, 0, key)
        f.players[1].update(region=f.players[0]['region'], pos=list(f.players[0]['pos']))
        f.results[1] = dict(kind='wildResult', result='victory', key='magikarp')
        f.notices = [None, None]
        return f

    def test_a_finished_battle_keeps_nobody_waiting(self):
        """The friend looked at the result for 100 seconds: one could neither ask, nor go alone, nor set out."""
        for key in (NET, 'tide'):
            with self.subTest(key):
                f = self.result_page(key)
                self.assertFalse(f.mate_fights(0))
                self.assertLessEqual({'coop', 'fight'}, {c for c, _ in f.actions(0)['buttons']})
                self.press(f, 0, 'fight')
                self.assertIsNotNone(f.fights[0])
                self.assertIsNotNone(f.results[1])
                # Asked: the page of the result says so, the time stands, and they answer as soon as it is closed.
                f = self.result_page(key)
                self.press(f, 0, 'coop')
                self.assertEqual(0, f.invite['host'])
                self.assertIn(f.invite['name'].split(' ')[-1], str(f.view(1)['asked']))
                left = f.invite['until']-f.now
                for _ in range(100):
                    f.now += 1
                    f.tick_invite()
                self.assertGreaterEqual(f.invite['until']-f.now, left-1)
                f.close_result(1)
                f.act(1, 'reply', [f.invite['ticket'], True])
                self.assertTrue(all(f.fights))

    def test_a_battle_only_two_can_fight_begins_with_a_friend_who_put_the_controller_down(self):
        """At the twin gym of Maple Bridge one could only ask again and again: nobody answered, and there is no other way."""
        needs = [k for k, s in SPOTS.items() if s.get('duo') or s.get('coop_only')]
        self.assertIn('maple', needs)
        for key in needs:
            for state in ('stands', 'reads', 'result', 'elsewhere', 'rides', 'offline', 'awake'):
                with self.subTest(key, state=state):
                    f = self.start()
                    f.now = 1000
                    f.pressed_at = [f.now, f.now-(0 if state == 'awake' else 100)]
                    f.gym_staff_remaining = lambda *a: []
                    f.ch4_request_ok = f.ch4_team_ok = lambda *a: True
                    self.stand(f, 0, key)
                    f.players[1].update(region=f.players[0]['region'], pos=list(f.players[0]['pos']))
                    if state in ('elsewhere', 'awake'):
                        f.players[1].update(region=0, pos=center(32, 24))
                    if state == 'rides':
                        f.players[1]['ride'] = dict(ph='on')
                    f.offline[1] = state == 'offline'
                    where = f.players[1]['region'], list(f.players[1]['pos'])
                    if state == 'reads':
                        f.panel[1] = ('somebody', 99)
                    if state == 'result':
                        f.results[1] = dict(kind='wildResult', result='victory', key='magikarp')
                    f.story_fight(0, key)
                    if state == 'awake':
                        self.assertEqual([None, None], f.fights)  # asked, as before
                        self.assertEqual(key, f.invite['id'])
                    else:
                        self.assertIsNotNone(f.fights[0])
                        self.assertIs(f.fights[0], f.fights[1])
                        self.assertIsNone(f.panel[1] or f.results[1] or f.invite)
                        self.assertEqual(where, (f.players[1]['region'], list(f.players[1]['pos'])))
                        # Nobody is asked to press for the one who is not there, until they touch anything.
                        for touched, asked in ((False, [True, False]), (True, [True, True])):
                            for action in ('load', 'mount') + ('here',) * touched:
                                f.act(1, action, None)
                            timing.prepare(f, f.fights[0])
                            f.now += .1
                            order = [f.fights[0].seats.index(i) for i in (0, 1)]
                            self.assertEqual(asked, [f.fights[0].game.timing[n] is not None for n in order], touched)

    def test_at_an_opponent_just_beaten_one_reads_that_the_story_waits(self):
        """Weezing was still drawn there while its talk said that the place was empty."""
        for result, waits in (('victory', True), ('loss', False)):
            f = self.result_page(LEAD)
            f.panel[0] = None
            f.results[1].update(result=result, site=LEAD, fogStory=LEAD)
            f.act(0, 'site', LEAD)
            self.assertEqual(waits, '看完战果' in str(f.notices[0]), result)

    def test_the_question_stays_while_the_friend_talks_and_they_read_when_one_went_alone(self):
        f = self.result_page(NET)
        f.results[1], f.panel[1] = None, ('somebody', 99)
        self.press(f, 0, 'coop')
        for _ in range(60):
            f.now += 1
            f.tick_invite()
        self.assertGreaterEqual(f.invite['until']-f.now, 30)
        self.stand(f, 0, NET)
        self.press(f, 0, 'fight')
        self.assertIsNone(f.invite)
        self.assertEqual('甲自己先上了。', f.notices[1][1])
        f.finish(0, 'retreat')
        self.assertEqual('先不打了，你回到了原处。', f.notices[0][1])

    def test_a_leader_does_not_tell_everything_again_after_the_friend_said_no(self):
        f = self.result_page('tide')
        f.results[1] = None
        long = f.actions(0)['dialogue'] if 'dialogue' in f.actions(0) else f.actions(0)['text']
        self.press(f, 0, 'coop')
        f.act(1, 'reply', [f.invite['ticket'], False])
        self.stand(f, 0, 'tide')
        page = f.actions(0)
        self.assertIn('想好了，就下场吧', str(page))
        self.assertLess(len(str(page.get('dialogue', page.get('text')))), len(str(long)))

    def test_nobody_waits_for_a_friend_who_put_the_controller_down(self):
        f = self.f
        f.now = f.pressed_at[0] = 1000
        for i in (0, 1):
            self.stand(f, i, NET)
        f.panel[1] = None
        self.assertFalse(f.side_by_side(0, NET))
        self.press(f, 0, 'fight')
        self.assertIsNotNone(f.fights[0])
        self.assertIsNone(f.fights[1])

    def test_a_large_opponent_is_as_far_for_the_answer_as_for_the_question(self):
        """Weezing is spoken to from three cells away; a yes was told that whoever asked had left."""
        for away, fought in ((LEAD_REACH-2, True), (LEAD_REACH+60, False)):
            with self.subTest(away):
                f = self.start()
                f.flags.update({START: '1', ROUTE: STRAIGHT})
                s = SPOTS[LEAD]
                x, y = center(s['x'], s['y'])
                for i in (0, 1):
                    f.players[i].update(region=s['z'], pos=[x, y+away])
                with mock.patch.object(f, 'begin_trial') as begins:
                    f.invite = dict(host=0, id=LEAD, ticket=9, until=f.now+30, name='x')
                    f.reply(1, [9, True])
                    self.assertEqual(fought, begins.called)

    def test_staff_who_walk_up_to_one_pull_nobody_else_in(self):
        f = self.f
        key, s = next((k, s) for k, s in GYM_STAFF.items() if s['z'] not in GYM_ZONES)
        for i in (0, 1):
            f.players[i].update(region=s['z'], pos=center(s['x'], s['y']+1))
        self.assertTrue(f.side_by_side(0, key))
        f.staff_approach[0] = (key, f.now)
        f.start_gym_staff(0, key)
        self.assertEqual([None, None], f.fights)
        self.assertEqual((0, key), (f.invite['host'], f.invite['id']))
        f.tick_gym_staff(0, f.players[0])
        self.assertIsNone(f.staff_approach[0])  # waits for the answer
        f.act(1, 'reply', [f.invite['ticket'], False])
        f.staff_approach[0] = (key, f.now)
        f.start_gym_staff(0, key)
        self.assertIsNotNone(f.fights[0])
        self.assertIsNone(f.fights[1])

    def test_the_invitation_names_whom_one_fights(self):
        f = self.f
        for i in (0, 1):
            self.stand(f, i, NET)
        self.press(f, 0, 'coop')
        self.assertIn('黑衣人', str(f.invite['name']))

    def test_too_few_along_with_others_at_home(self):
        """With five in the box "catch two more" was wrong."""
        f = self.f
        site = dict(SPOTS[NET], level=1)
        f.books[0][:] = [dict(f.books[0][0]) for _ in range(6)]
        f.party[0] = [0]
        self.assertIn('队伍', str(f.after_loss(0, site)))
        self.assertNotIn('抓', str(f.after_loss(0, site)))
        f.books[0][1:] = []
        self.assertIn('再抓', str(f.after_loss(0, site)))

    def test_a_busy_or_distant_friend_is_invited(self):
        for setup in (lambda f: f.players[1].update(region=Z('tide_town')),
                      lambda f: f.tide_open(1, 'tide_departure')):
            f = self.start()
            self.stand(f, 1, NET)
            f.panel[1] = None
            setup(f)
            self.stand(f, 0, NET)
            self.press(f, 0, 'coop')
            self.assertEqual([None, None], f.fights)
            self.assertEqual(NET, f.invite['id'])

    def test_outside_the_old_talk_does_not_go_on(self):
        f = self.f
        for i in (0, 1):
            self.stand(f, i, FRAUD)
        self.press(f, 0, 'fight')
        self.assertIsNone(f.fights[1])
        self.assertIsNone(f.panel[1])
        self.assertIn('甲', f.notices[1][1])
        self.stand(f, 1, FRAUD)
        panel = f.actions(1)
        self.assertEqual([], panel['buttons'])
        self.assertIn('正在这里对战', panel['text'])
        # Beaten for both, with the story told to both.
        f.finish(0, 'A')
        self.assertIn(FRAUD, f.flags)
        self.assertEqual(['胜利']*2, [row[FRAUD] for row in f.seen])

    def test_in_solo_play_the_companion_helps(self):
        f = self.start(solo=True)
        self.stand(f, 0, FRAUD)
        self.press(f, 0, 'coop')
        self.assertEqual([0, 1], f.fights[0].seats)

    def test_an_elite_beaten_together_joins_both_once_a_week(self):
        f = self.f
        key = 'elite9'
        s = SPOTS[key]
        f.seen[0]['trail:'+key] = 4
        f.players[0].update(region=s['z'], pos=center(*[(s['x']), s['y']+1]))
        self.assertIn('coop', [c for c, _ in f.battle_buttons(0, s)])
        f.begin_trial(0, key, True)
        self.assertEqual([0, 1], f.fights[0].seats)
        before = [len(book) for book in f.books]
        f.finish(0, 'A')
        self.assertEqual([n+1 for n in before], [len(book) for book in f.books])
        self.assertEqual([s['form']]*2, [r['joinedCard'][2] for r in f.results])
        for i in (0, 1):
            f.close_result(i)
            self.assertEqual(s['form'], f.gains[i][2])
        self.assertTrue(f.elite_captured_this_week(key))
        f.begin_trial(1, key, True)
        self.assertEqual([None, None], f.fights)

    def test_a_stand_in_for_an_absent_friend_catches_no_elite(self):
        f = self.f
        f.offline[1] = True
        s = SPOTS['elite9']
        f.players[0].update(region=s['z'], pos=center(s['x'], s['y']+1))
        f.begin_trial(0, 'elite9', True)
        before = [len(book) for book in f.books]
        f.finish(0, 'A')
        self.assertEqual([before[0]+1, before[1]], [len(book) for book in f.books])

    def test_a_gym_leader_is_heard_and_fought_by_both(self):
        f = self.f
        for staff in ('gym_staff:tide:0',):
            f.mark(0, staff, '胜利')
        self.stand(f, 0, 'tide')
        self.stand(f, 1, 'tide', dy=3)
        f.panel[1] = None
        f.inspect(0, 'tide')
        f.tick(.05)
        mine, other = f.point_of(0), f.point_of(1)
        self.assertEqual(mine['dialogue'], other['dialogue'])
        self.assertEqual('海音', mine['dialogue'][0]['speaker'])
        self.assertIn('落败会扣除', mine['dialogue'][-1]['text'])
        self.assertEqual(['coop', 'fight'], [cmd for cmd, _ in mine['buttons']])
        coins = f.life.coins[:]
        f.act(1, 'resolve', [other['ticket'], 'coop'])  # the friend may answer
        # Whoever pressed it asks; nobody is pulled along, and nobody has to say yes to themselves.
        self.assertEqual([None, None], f.fights)
        self.assertEqual(1, f.invite['host'])
        f.now += 1
        f.tick_invite()
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertEqual([None, None], f.fights)
        f.act(0, 'reply', [f.invite['ticket'], True])
        self.assertIsNotNone(f.fights[0])
        self.assertIs(f.fights[0], f.fights[1])
        self.assertIsNone(f.invite)
        f.finish(0, 'A')
        prize = SPOTS['tide'].get('prize', 18)
        self.assertEqual([n+prize for n in coins], f.life.coins)
        self.assertEqual([1, 1], [f.badge_count(i) for i in (0, 1)])
        self.assertTrue(all(r['gained'] > 0 for r in f.results))

    def test_a_leader_far_from_the_friend_is_still_invited_to(self):
        f = self.f
        f.mark(0, 'gym_staff:tide:0', '胜利')
        self.stand(f, 0, 'tide')
        self.press(f, 0, 'coop')
        self.assertEqual('tide', f.invite['id'])
        self.assertEqual([None, None], f.fights)

    def test_both_wait_at_the_den_and_see_it_come_out(self):
        f = self.f
        key = 'elite9'
        for row in f.seen:
            row['trail:'+key] = 3
        den = center(*TRAILS[key][2])
        for i in (0, 1):
            f.players[i].update(region=SPOTS[key]['z'], pos=[den[0]+24*i, den[1]])
        f.trail_wait(0, key)
        self.assertEqual([key]*2, [wait[0] for wait in f.lurk])
        f.now += 8
        f.tick_lurk()
        self.assertEqual([None, None], f.lurk)
        self.assertEqual(4, f.trail_stage(1, key))
        self.assertTrue(all(n[1] == f.notices[0][1] for n in f.notices))
        f.tick_dialogue()
        self.assertEqual([key]*2, [p[0] for p in f.panel])

    def test_solo_play_keeps_the_order_of_the_choices(self):
        f = self.start(solo=True)
        self.assertEqual([['fight', '独自挑战'], ['coop', '邀请同伴']],
                         f.battle_buttons(0, SPOTS['suicune']))

    def test_gym_students_take_on_both(self):
        f = self.f
        key = 'gym_staff:tide:0'
        for i in (0, 1):
            self.stand(f, i, key)
        self.press(f, 0, 'coop')
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertIsNotNone(f.fights[0])
        self.assertIs(f.fights[0], f.fights[1])

    def test_a_gym_student_asks_the_friend_again_after_a_no(self):
        f = self.f
        key = 'gym_staff:tide:0'
        for i in (0, 1):
            self.stand(f, i, key)
        self.press(f, 0, 'coop')
        f.act(1, 'reply', [f.invite['ticket'], False])
        f.now += 1
        self.stand(f, 0, key)
        self.press(f, 0, 'coop')
        self.assertEqual((0, key), (f.invite['host'], f.invite['id']))
        self.assertNotIn('不在这间道馆', str(f.notices[0]))


if __name__ == '__main__':
    unittest.main()
