"""One battle at a time: a friend who fights is helped first. And a duel settles a quarrel."""
import unittest

from field.dialogue import HOLD
from field.settle import SETTLE
from field.together import HELP
from field.wild import Field
from stories.ranch import CHOICE
from test_mounts import put, run
from world.places import SPOTS
from world.regions import Z, center

RANCH = Z('ranch')


def game():
    f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], False, seed=5)
    put(f, 0, RANCH, 30, 24)
    put(f, 1, RANCH, 32, 24)  # with open ground beside each of them (meet)
    f.tick(.05)
    return f


def wild(f):
    return next(m for m in f.local[RANCH].values() if not m.get('water') and not m['down'])


def meet(f, i):
    m = wild(f)
    x, y = f.players[i]['pos']
    m.update(pos=[x+40, y], velocity=(0, 0), next=f.now+99)
    f.cooldown[i] = 0
    return m


class FriendFirst(unittest.TestCase):
    def fight(self, i=0):
        f = game()
        f.act(i, 'challenge', meet(f, i)['id'])
        self.assertTrue(f.fights[i])
        return f

    def test_a_second_battle_becomes_help_for_the_first(self):
        f = self.fight()
        m = meet(f, 1)
        f.act(1, 'challenge', m['id'])
        self.assertIsNone(f.fights[1])
        self.assertIn(m['id'], f.local[RANCH])
        self.assertEqual(HELP, f.panel[1][0])
        self.assertIn('我去帮忙', f.point_of(1)['text'])
        f.trip_action(1, 'resolve', [f.panel[1][1], 'help'])
        self.assertIs(f.fights[0], f.fights[1])
        self.assertIsNone(f.panel[1])

    def test_far_away_on_the_same_map_the_friend_runs_over(self):
        f = self.fight()
        put(f, 1, RANCH, 50, 24)
        f.act(1, 'challenge', meet(f, 1)['id'])
        f.trip_action(1, 'resolve', [f.panel[1][1], 'help'])
        self.assertIs(f.fights[0], f.fights[1])
        a, b = (p['pos'] for p in f.players)
        self.assertLess(abs(a[0]-b[0])+abs(a[1]-b[1]), 80)

    def test_talks_wait(self):
        f = self.fight()
        for action, value in (('site', 'ranch'), ('interact', {'talk': 0}), ('duel', None)):
            f.panel[1] = None
            f.act(1, action, value)
            self.assertEqual(HELP, f.panel[1][0], action)
        f.trip_action(1, 'dismiss', None)
        self.assertIsNone(f.panel[1])
        f.act(1, 'axis', [1, 0])
        self.assertTrue(f.axis[1], 'walking goes on')

    def test_nothing_attacks_and_no_scene_opens_meanwhile(self):
        f = self.fight()
        f.engage(1, meet(f, 1))
        self.assertIsNone(f.fights[1])
        f.tell(1, (('旁白', '有新消息。'),), both=False)
        f.tick(.05)
        self.assertIsNone(f.panel[1])
        f.fights[0] = None
        f.players[0]['battling'] = False
        f.tick(.05)
        self.assertIsNotNone(f.panel[1])

    def test_the_thought_goes_when_the_battle_ends(self):
        f = self.fight()
        f.act(1, 'challenge', meet(f, 1)['id'])
        f.fights[0] = None
        f.players[0]['battling'] = False
        f.tick(.05)
        self.assertIsNone(f.panel[1])

    def test_with_a_friend_at_hand_a_story_battle_is_shared(self):
        f = game()
        point = dict(buttons=[['coop', ''], ['fight', ''], ['later', '']])
        f.panel[0] = ('ranch_fraud', 1)
        self.assertEqual(['coop', 'later'], [b[0] for b in f.one_way(0, point)['buttons']])
        f.offline[1] = True
        self.assertEqual(3, len(f.one_way(0, point)['buttons']))

    def test_an_answer_keeps_its_place_while_the_page_is_open(self):
        """The friend came near: "alone" became "later" under the finger, and "later" became "back"."""
        f = game()
        three = [['coop', '一起'], ['fight', '自己'], ['later', '再说']]
        show = lambda i, rows, ticket=5: f.keep_places(i, dict(ticket=ticket, buttons=[r for r in three if r[0] in rows]))
        self.assertEqual(three, show(0, ('coop', 'fight', 'later'))['buttons'])
        near = show(0, ('coop', 'later'))
        self.assertEqual((three, ['fight']), (near['buttons'], list(near['shut'])))
        self.assertEqual(near, dict(show(1, ('coop', 'later')), shut=near['shut']))  # the reader sees the same rows
        self.assertNotIn('shut', show(0, ('coop', 'fight', 'later')))
        # On a new page only what goes is offered; what becomes possible later comes last.
        self.assertEqual(['coop', 'later'], [b[0] for b in show(0, ('coop', 'later'), 6)['buttons']])
        self.assertEqual(['coop', 'later', 'fight'], [b[0] for b in show(0, ('coop', 'fight', 'later'), 6)['buttons']])
        other = dict(ticket=7, buttons=[['yes', ''], ['no', '']])
        self.assertIs(other, f.keep_places(0, other))

    def test_a_press_from_the_page_before_does_not_close_the_talk(self):
        s = SPOTS['tide']
        f = game()
        for i in (0, 1):
            x, y = center(s['x'], s['y'])
            f.players[i].update(region=s['z'], pos=[x+20*i, y+24])
        f.inspect(0, 'tide')
        f.tick_dialogue()
        pages, ticket = list(f.panel), f.panel[1][1]
        self.assertEqual([None, 0], f.listen)
        # Neither an old number nor a button that is not on the page: "alone" is not offered here.
        self.assertNotIn('fight', [b[0] for b in f.one_way(1, f.point_of(1))['buttons']])
        for seat in (1, 0):
            for value in ([ticket-1, 'fight'], [ticket-1, 'coop'], [ticket, 'nothing'],
                          *([[ticket, 'fight']] if seat else [])):  # a reader never sends the friend in
                f.act(seat, 'resolve', value)
                self.assertEqual((pages, [None, None], [None, 0]), (f.panel, f.fights, f.listen))

    def test_an_absent_friend_holds_nobody_up(self):
        f = self.fight()
        f.offline[0] = True
        f.act(1, 'challenge', meet(f, 1)['id'])
        self.assertTrue(f.fights[1])


class Quarrel(unittest.TestCase):
    PAIR = ('sleep', 'awake')

    def setUp(self):
        self.f = f = game()
        self.assertTrue(f.ask_rest(0, 20))

    def hold(self, a, b, seconds=HOLD+.3):
        f = self.f
        for n in range(int(seconds/.1)):
            for i, cmd in enumerate((a, b)):
                if f.panel[i]:
                    f.act(i, 'pledge', [f.panel[i][1], cmd])
            f.tick(.1)

    def quarrel(self):
        self.hold(*self.PAIR)
        self.assertNotEqual(SETTLE, self.f.panel[0][0])
        self.hold(*self.PAIR)  # still the same press: does not count twice
        self.assertNotEqual(SETTLE, self.f.panel[0][0])
        self.hold(None, None, .2)
        self.hold(*self.PAIR)
        self.assertEqual([SETTLE]*2, [p[0] for p in self.f.panel])

    def duel(self, outcome):
        f = self.f
        f.trip_action(1, 'resolve', [f.panel[1][1], 'go'])
        trial = f.fights[0]
        self.assertTrue(trial.duel and trial is f.fights[1])
        self.assertEqual(1, trial.host)
        f.finish_trial(trial, outcome)
        f.tick(.05)
        self.assertEqual([None, None], f.panel, 'the result is read first')
        for i in (0, 1):
            if f.results[i]:
                f.act(i, 'ok', None)
        f.tick(.05)

    def test_the_winner_of_the_duel_decides(self):
        self.quarrel()
        self.duel('A')  # the host, seat 1, wins
        f = self.f
        self.assertEqual(1, f.joint_view(0)['chief'])
        self.hold('sleep', None)
        self.assertIsNotNone(f.panel[0], 'the loser cannot decide')
        self.hold('sleep', 'awake')
        self.assertEqual([None, None], f.panel)
        self.assertIsNone(f.decider)

    def test_after_the_duel_the_talk_goes_on_where_it_was(self):
        f = self.f = game()
        f.tide_story.update(active=True, accepted=True, met=True, heard=True)
        f.life.bags[0]['bread'] = 3
        s = SPOTS['lamplight']
        for i, p in enumerate(f.players):
            p.update(region=s['z'], pos=[center(s['x'], s['y'])[0]+(48*i-24), center(s['x'], s['y'])[1]])
        f.inspect(0, 'lamplight')
        f.tick_dialogue()
        self.assertEqual(['lamplight']*2, [p and p[0] for p in f.panel])
        self.assertFalse(any(f.actions(i).get('on') for i in (0, 1)))
        for _ in range(2):
            self.hold('give_bread', 'keep_bread')
            self.hold(None, None, .2)
        self.assertEqual([SETTLE]*2, [p[0] for p in f.panel])
        for i in (0, 1):
            self.assertNotIn('on', f.actions(i))
        self.duel('A')
        f.tick_dialogue()
        self.assertEqual(['lamplight']*2, [p and p[0] for p in f.panel])
        for i in (0, 1):
            self.assertEqual('end', f.actions(i)['on'])
        self.assertEqual(1, f.joint_view(0)['chief'])

    def test_giving_way_needs_no_duel(self):
        self.quarrel()
        f = self.f
        f.trip_action(0, 'resolve', [f.panel[0][1], 'yield'])
        self.assertEqual(1, f.joint_view(0)['chief'])

    def test_without_a_winner_both_talk_again(self):
        self.quarrel()
        self.duel('retreat')
        self.assertIsNone(self.f.settling)
        self.assertIsNone(self.f.decider)

    def test_walking_away_or_a_lost_connection_ends_it(self):
        self.quarrel()
        self.f.trip_action(0, 'dismiss', None)
        self.f.tick(.05)
        self.assertEqual([None, None], self.f.panel)
        self.assertIsNone(self.f.settling)

    def test_agreeing_after_one_quarrel_starts_from_zero(self):
        self.hold(*self.PAIR)
        self.hold(None, None, .2)
        self.hold('awake', 'awake')
        self.assertEqual([None, None], self.f.panel)
        self.assertEqual([None, 0], self.f.split)


if __name__ == '__main__':
    unittest.main()
