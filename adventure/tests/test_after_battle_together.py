"""What the story does after a battle fought together begins when both have closed the result, also
while a partner of one of them still evolves (go_on_after_battle in field/encounters.py)."""
import unittest
from unittest import mock

from activities.gym_puzzles import LINES
from field.dialogue import WORD
from field.roads import inward
from field.together import AWAY
from field.wild import Field
from stories import lake, ranch, registry
from test_gyms import field as gym_field
from world.places import SPOTS
from world.regions import GATES, TOWN, Z, center

RANCH = Z('ranch')
TALKS = {'tideStory': (True, 'tide_reveal'), 'meadowStory': (True, 'meadow_result'),
         'lakeStory': (lake.AFTERMATH, lake.AFTERMATH)}


def result(**marks):
    return dict(kind='wildResult', result='victory', **marks)


class Together(unittest.TestCase):
    def setUp(self, solo=False):
        self.f = f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], solo, seed=5)
        f.tide_story['active'] = True
        f.tide_story['opening'] = [True, True]
        f.sky, f.start_weather, f.grace = '晴', lambda: None, [1e9, 1e9]
        for i, p in enumerate(f.players):
            p.update(region=TOWN, pos=center(30+i, 22))
        f.last_seen = [None, None]
        self.steps(.2)
        f.panel, f.listen = [None, None], [None, None]

    def steps(self, seconds):
        for _ in range(int(seconds/.075)+1):
            self.f.tick(.075)

    def won(self, **marks):
        self.f.results = [result(**marks), result(**marks)]
        self.f.pressed_at = [self.f.now]*2

    def keys(self):
        return [p and p[0] for p in self.f.panel]

    def heard_by_both(self, key):
        """One has it, and the other reads along from the same page."""
        f = self.f
        self.assertEqual([key, None], self.keys())
        f.tick(.075)
        self.assertEqual(0, f.listen[1])

    def test_the_talk_waits_for_whoever_still_looks_at_the_result(self):
        for first in (0, 1):
            for mark, (value, key) in TALKS.items():
                with self.subTest(mark, first=first):
                    self.setUp()
                    f = self.f
                    self.won(**{mark: value})
                    f.close_result(first)
                    self.steps(5)
                    self.assertEqual([None, None], self.keys())
                    f.close_result(1-first)
                    self.heard_by_both(key)

    def test_nobody_walks_out_of_the_talk(self):
        """The first to close the result goes on to an exit or a door. The page draws the talk a moment after
        it began, so the stick comes in a little longer."""
        for first, late, card in ((0, 0, 0), (0, .2, 0), (1, .2, 0), (0, .2, 1e9)):
            for kind in ('gate', 'door', 'open ground'):
                for mark, (value, key) in TALKS.items():
                    with self.subTest(kind, mark=mark, first=first, late=late, card=card):
                        self.setUp()
                        f = self.f
                        f.gate_open, f.road_blocked = lambda *a: True, lambda *a: False
                        f.title_until = [card, card]
                        n, g = next((n, g) for n, g in enumerate(GATES[TOWN])
                                    if g['kind'] == ('door' if kind == 'door' else 'gate') and not g.get('ferry'))
                        dx, dy = inward(TOWN, (g['x'], g['y'])) if kind == 'gate' else (0, 1)
                        if kind != 'open ground':
                            f.players[first]['pos'] = center(g['x']+2*dx, g['y']+2*dy)
                        self.won(**{mark: value})
                        f.close_result(first)
                        push = lambda: f.act(first, 'axis', [-dx, -dy])
                        for step in range(12):
                            if kind != 'door':
                                push()
                            elif step == 11:
                                f.act(first, 'interact', n)
                            f.tick(.05)
                        f.close_result(1-first)
                        for step in range(30):
                            if kind != 'door' and step*.05 < late:
                                push()
                            f.tick(.05)
                        self.assertEqual([key, key], self.keys())
                        self.assertEqual([TOWN, TOWN], [p['region'] for p in f.players])
                        self.assertIsNone(f.walk_to[first])

    def test_nobody_leaves_a_room_in_the_middle_of_a_talk(self):
        f = self.f
        room = next(g['to'] for g in GATES[TOWN] if g['kind'] == 'door')
        mat = next(g for g in GATES[room] if g['kind'] == 'exit')
        f.gate_open = lambda *a: True
        x, y = center(mat['x'], mat['y'])
        for talk in (False, True):
            f.players[0].update(region=room, pos=[x, y+6])
            f.arrived[0], f.held_in[0], f.held_way[0], f.mat_tried[0] = -9, room, None, False
            f.axis[0] = (0, 1, f.now+1)
            f.panel[0] = None
            f.life.talk[0] = dict(name='x') if talk else None
            with mock.patch.object(f, 'cross') as cross:
                f.push_out(0, room, f.players[0]['pos'])
            self.assertEqual(not talk, cross.called)

    def test_under_the_title_card_the_stick_goes_on(self):
        for card, walks in ((1e9, True), (0, False)):
            self.setUp()
            f = self.f
            f.title_until = [card, card]
            self.won(tideStory=True)
            f.close_result(0)
            f.act(0, 'axis', [1, 0])
            f.close_result(1)
            x = f.players[0]['pos'][0]
            for _ in range(20):
                f.act(0, 'axis', [1, 0])
                f.tick(.05)
            self.assertEqual(walks, f.players[0]['pos'][0]-x > 60)
            self.assertEqual('tide_reveal', self.keys()[0])

    def test_a_new_push_still_leaves_a_talk(self):
        f = self.f
        f.title_until = [0, 0]
        f.act(0, 'axis', [0, 0])
        self.won(tideStory=True)
        f.close_result(0)
        f.close_result(1)
        f.tick(.05)
        f.act(0, 'axis', [1, 0])
        self.assertEqual('tide_reveal', self.keys()[0])  # not before its last line was on the screen
        f.act(0, 'axis', [0, 0])
        f.last_line[0] = f.panel[0][1]
        f.act(0, 'axis', [1, 0])
        self.assertIsNone(f.panel[0])

    def test_the_gift_comes_after_the_thanks_and_not_into_a_talk(self):
        f = self.f
        self.on_the_ranch()
        f.close_result(0)
        f.life.talk[0] = own = dict(name='x')
        with mock.patch.object(f.life, 'tick'):
            self.steps(.5)
            f.close_result(1)
            self.steps(2)
        self.assertEqual(own, f.life.talk[0])
        self.assertIsNone(f.panel[0])
        self.assertTrue(f.words[0])
        f.life.talk[0] = None
        seen = []
        for _ in range(60):
            f.tick(.075)
            for i in (0, 1):
                if f.panel[i] and f.listen[i] is None:
                    if i == 0:
                        seen.append(f.panel[0][0])
                    f.act(i, 'dismiss', None)
        self.assertEqual([ranch.RETURN, WORD], seen[:2])
        self.assertEqual([], list(f.words[0]))

    def on_the_ranch(self):
        f = self.f
        f.flags.update({'road': '1', ranch.CHOICE: 'refused', ranch.EVIDENCE: '1', ranch.LEAD: '0'})
        for i, p in enumerate(f.players):
            p.update(region=RANCH, pos=center(31+i, 27))
            f.seen[i][ranch.CALL] = 1
        self.won()
        f.ranch_won((0, 1))

    def test_axiang_leaves_when_both_look(self):
        f = self.f
        self.on_the_ranch()
        f.close_result(1)
        self.steps(5)
        self.assertEqual([None, None], self.keys())
        self.assertIsNone(f.ranch_run['start'])
        self.assertTrue(f.ranch_winning())
        f.close_result(0)
        self.heard_by_both(ranch.RETURN)

    def test_the_leader_speaks_when_both_are_back_in_the_room(self):
        for after in ('lost', 'won'):
            with self.subTest(after):
                f, room = gym_field('tide', solo=False)
                f.gym_after = [('tide', after, 'tide_rematch', [0, 1])]*2
                f.results = [result(), result()]
                f.pressed_at = [f.now]*2
                f.close_result(0)
                f.tick(.05)
                self.assertNotEqual(after, room.stage['state'])
                f.close_result(1)
                self.assertEqual(after, room.stage['state'])
                self.assertEqual(LINES['tide'][after], room.stage['line'])

    def test_the_leader_speaks_once_to_a_battle_of_both(self):
        f, room = gym_field('tide', solo=False)
        f.begin_trial(0, 'tide', True)
        f.finish(0, 'B')
        self.assertIs(f.gym_after[0], f.gym_after[1])
        f.pressed_at = [f.now]*2
        with mock.patch.object(room, 'act_out') as said:
            f.close_result(0)
            f.panel[0] = ('farm_dog', 999)  # reads something while the other closes the result
            f.close_result(1)
            f.panel[0] = None
            for _ in range(200):
                f.tick(.05)
            self.assertEqual(1, said.call_count)

    def test_nobody_waits_for_somebody_who_is_gone(self):
        f = self.f
        for gone in ('offline', 'away', 'another battle'):
            with self.subTest(gone):
                self.setUp()
                f = self.f
                self.won(tideStory=True)
                if gone == 'offline':
                    f.offline[1] = True
                elif gone == 'another battle':
                    f.results[1] = result()
                f.close_result(0)
                if gone in ('away', 'another battle'):
                    self.steps(AWAY-3)
                    self.assertEqual([None, None], self.keys())
                    self.steps(5)
                self.assertEqual('tide_reveal', f.panel[0][0])

    def test_a_talk_of_their_own_is_read_first(self):
        for kind in ('panel', 'resident'):
            with self.subTest(kind):
                self.setUp()
                f = self.f
                self.won(tideStory=True)
                f.close_result(0)
                if kind == 'panel':
                    f.panel[0] = own = ('farm_dog', 999)
                else:
                    f.life.talk[0] = own = dict(name='x')
                f.close_result(1)
                with mock.patch.object(f.life, 'tick'):  # the resident of the test has no words to time
                    self.steps(2)
                self.assertEqual(own, f.panel[0] if kind == 'panel' else f.life.talk[0])
                self.assertIsNone(f.listen[0])
                self.assertNotEqual('tide_reveal', (f.panel[1] or [''])[0])  # it waits for both
                f.panel, f.listen, f.life.talk[0] = [None, None], [None, None], None
                self.steps(.3)
                self.assertIsNone(f.closed[0])
                self.assertEqual(['tide_reveal']*2, self.keys())

    def test_waiting_for_the_friend_is_no_talk(self):
        f = self.f
        self.won(tideStory=True)
        f.close_result(0)
        f.think_of_friend(0)
        f.close_result(1)
        self.heard_by_both('tide_reveal')

    def test_two_gyms_at_once_do_not_wait(self):
        f = self.f
        for other, waits in (('wind', False), ('tide', True)):
            f.closed, f.gym_after = [None, None], [('tide', 'lost', 'tide', [0]), (other, 'won', other, [1])]
            self.won()
            f.close_result(0)
            self.assertEqual(waits, f.closed[0] is not None)

    def test_whoever_plays_alone_never_waits(self):
        self.setUp(solo=True)
        f = self.f
        f.results[0] = result(tideStory=True)
        f.close_result(0)
        self.assertEqual('tide_reveal', f.panel[0][0])

    def test_a_break_while_waiting_loses_nothing(self):
        f = self.f
        self.won(tideStory=True)
        f.close_result(0)
        self.assertEqual([[('tide_reveal', TOWN, 0)]]*2, f.unread_talks())

    def test_the_next_battle_does_not_forget_the_talk(self):
        f = self.f
        self.won(tideStory=True)
        f.close_result(0)
        f.results[0] = result()
        f.close_result(0)
        self.assertTrue(f.closed[0]['tideStory'])

    def test_every_story_with_a_mark_waits(self):
        for mark in registry.RESULTS:
            with self.subTest(mark):
                self.setUp()
                told = []
                with mock.patch.dict(registry.RESULTS, {mark: lambda f, i, value: told.append((i, value))}):
                    self.won(**{mark: 1})
                    self.f.close_result(1)
                    self.steps(1)
                    self.assertEqual([], told)
                    self.f.close_result(0)
                self.assertEqual([(0, 1), (1, 1)], told)


if __name__ == '__main__':
    unittest.main()
