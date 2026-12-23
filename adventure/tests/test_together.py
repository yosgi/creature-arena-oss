"""Story battles for two: the friend nearby joins at once, and whoever stays outside does not go
on with the old talk.
"""
import unittest

from field.wild import Field
from stories.lake import FIRST, NET, RESCUE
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

    def test_friend_on_the_same_map_joins_at_once_and_shares_what_follows(self):
        f = self.f
        for i in (0, 1):
            self.stand(f, i, NET)
        f.players[1]['pos'] = center(40, 40)
        self.press(f, 0, 'coop')
        self.assertIsNotNone(f.fights[0])
        self.assertIs(f.fights[0], f.fights[1])
        self.assertLess(abs(f.players[1]['pos'][0]-f.players[0]['pos'][0]), 80)
        f.finish(0, 'A')
        self.assertEqual([RESCUE]*2, [r['lakeStory'] for r in f.results])
        for i in (0, 1):
            f.close_result(i)
            self.assertEqual(RESCUE, f.actions(i)['id'])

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

    def test_gym_students_take_on_both(self):
        f = self.f
        key = 'gym_staff:tide:0'
        for i in (0, 1):
            self.stand(f, i, key)
        self.press(f, 0, 'coop')
        self.assertIs(f.fights[0], f.fights[1])


if __name__ == '__main__':
    unittest.main()
