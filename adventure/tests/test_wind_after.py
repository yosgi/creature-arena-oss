"""After the wind badge Lingye mentions the smell from the lake: once to each trainer, whatever
happened to the result of the battle, and also to those who won long ago.
"""
import tempfile
import unittest
from pathlib import Path

from rooms import saves
from rooms.room import Room
from stories.home_gyms import WIND_AFTER
from stories.ranch import FRAUD, RANCH
from test_pair_play import game
from world.regions import Z, center

WIND_GYM = Z('room.wind_gym')


class WindAfter(unittest.TestCase):
    def setUp(self):
        self.f = game()
        self.free()

    def free(self):
        f = self.f
        f.panel, f.words, f.listen = [None, None], [[], []], [None, None]
        f.results, f.gains, f.title_until = [None, None], [None, None], [0, 0]

    def stand(self, zone, *cells):
        for p, at in zip(self.f.players, cells):
            p.update(region=zone, pos=center(*at))

    def pass_time(self, n=4):
        for _ in range(n):
            self.f.tick(.05)

    def heard(self, i):
        panel = self.f.panel[i]
        return bool(panel and panel[0] == WIND_AFTER)

    def test_not_before_the_badge(self):
        self.stand(WIND_GYM, (12, 15), (13, 15))
        self.pass_time()
        self.assertFalse(self.heard(0))

    def test_both_hear_it_once(self):
        self.stand(WIND_GYM, (12, 15), (13, 15))
        for row in self.f.seen:
            row['wind'] = '胜利'
        self.pass_time()
        self.assertTrue(self.heard(0) and self.heard(1))
        self.assertEqual('铃野', self.f.actions(0)['dialogue'][0]['speaker'])
        self.assertIn('味道不对', self.f.actions(0)['text'])
        for i in (0, 1):
            self.f.act(i, 'dismiss', None)
            self.assertEqual(1, sum('不肯往东走' in str(row) for row in self.f.log[i]))
        self.pass_time()
        self.assertFalse(self.heard(0) or self.heard(1))

    def test_a_friend_who_was_offline_hears_it_later(self):
        self.stand(WIND_GYM, (12, 15), (13, 15))
        for row in self.f.seen:
            row['wind'] = '胜利'
        self.f.offline[1] = True
        self.pass_time()
        self.assertTrue(self.heard(0))
        self.assertFalse(self.heard(1))
        self.f.act(0, 'dismiss', None)
        self.f.offline[1] = False
        self.pass_time()
        self.assertTrue(self.heard(1))

    def test_a_restart_and_an_old_badge(self):
        """The result was never closed, or the badge is older than the scene: outside the door."""
        for row in self.f.seen:
            row['wind'] = '胜利'
        self.stand(RANCH, (40, 24), (41, 24))
        self.pass_time()
        self.assertFalse(self.heard(0))
        with tempfile.TemporaryDirectory() as folder:
            old = Room()
            old.path, old.tokens = Path(folder)/'ABCDEFGH.gz', ['a', 'b']
            old.game.open_picker()
            old.game.choose(0, [0])
            old.game.choose(1, [1])
            old.game.field.seen[0]['wind'] = old.game.field.seen[1]['wind'] = '胜利'
            old.game.field.tide_story.update(opening=[True, True], departure=[True, True])
            saves.checkpoint(old)
            new = Room()
            new.path = old.path
            self.assertTrue(saves.restore(new, 'b'))
        self.f = new.game.field
        self.free()
        self.stand(RANCH, (24, 13), (25, 13))
        self.pass_time(60)  # after the name of the map
        self.assertTrue(self.heard(0))
        # She waits in the yard to teach them riding, so her voice comes from there.
        self.assertIn('在山坡下的马场', self.f.actions(0)['text'])
        for row in self.f.seen:
            row['reins'] = '收到了'
        self.assertIn('从里头追了出来', self.f.actions(0)['text'])

    def test_the_way_on_depends_on_the_lamb(self):
        self.stand(WIND_GYM, (12, 15), (13, 15))
        for row in self.f.seen:
            row['wind'] = '胜利'
        self.pass_time()
        self.assertIn('小羊', self.f.actions(0)['text'])
        self.f.flags[FRAUD] = '1'
        self.assertNotIn('小羊', self.f.actions(0)['text'])

    def test_too_late_once_the_lake_is_well(self):
        self.stand(WIND_GYM, (12, 15), (13, 15))
        for row in self.f.seen:
            row['wind'] = '胜利'
        self.f.flags['lake_net'] = '1'
        self.pass_time()
        self.assertFalse(self.heard(0))


if __name__ == '__main__':
    unittest.main()
