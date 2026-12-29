"""Saves from the middle of Maple Town, written before the town had a story, go on with it from where they stand.

fixtures/maple_before_story.json was written by the code of 68824bb1 with two made-up trainers: just arrived, with a
stamp card, on the train, in the gym, after the badge, on the roof, after the tour of the tower, with their wristbands,
each alone and for two. Their wild creatures were left out, they come back by themselves.
"""
import gzip
import json
import tempfile
import unittest
from pathlib import Path

from rooms import saves
from rooms.room import Room
from stories import maple_story as ms, maple_town as mt
from world.places import SPOTS
from world.regions import center, clear

SAVES = json.loads((Path(__file__).resolve().parent/'fixtures'/'maple_before_story.json').read_text(encoding='utf-8'))
STEP = 1/30
WON = ('badge', 'roof', 'tour', 'band')


class OldSaves(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)

    def load(self, name):
        path = self.folder/(name+'.gz')
        path.write_bytes(gzip.compress(json.dumps(dict(SAVES[name], keys=[saves.digest('a'), saves.digest('b')])).encode()))
        return self.back(path)

    def back(self, path):
        r = Room()
        r.path = path
        self.assertTrue(saves.restore(r, 'a'))
        r.game.field.offline = [False, False]
        return r

    def run_for(self, f, seconds):
        for _ in range(round(seconds/STEP)):
            f.tick(STEP)

    def seats(self, f):
        return (0,) if f.solo else (0, 1)

    def read(self, f, key):
        """Every trainer reads this talk, which is open, to its end."""
        f.pressed_at = [f.now]*2
        for _ in range(300):
            if all(f.panel[i] and f.panel[i][0] == key for i in self.seats(f)):
                break
            f.tick(STEP)
        for i in self.seats(f):
            self.assertEqual(key, (f.panel[i] or ['nothing'])[0])
        for i in self.seats(f):
            f.act(i, 'dismiss', None)
        f.tick(STEP)

    def stand(self, f, z, places):
        for i, at in enumerate(places):
            f.players[i].update(region=z, pos=center(*at), moving=False)
            f.stop(i)
        f.pressed_at = [f.now]*2

    def test_they_are_all_here(self):
        self.assertEqual({f'{name}.{who}' for name in ('arrived', 'card', 'train', 'gym', *WON) for who in ('solo', 'two')}, set(SAVES))

    def test_everybody_stands_free_and_is_shown_a_way_on(self):
        for name in SAVES:
            with self.subTest(name):
                f = self.load(name).game.field
                self.run_for(f, 1)
                for i in self.seats(f):
                    p = f.players[i]
                    self.assertTrue(clear(p['pos'], p['region'], f.walls(i, p['region'])), p['pos'])
                    goal = f.goal(i)
                    self.assertEqual(ms.MASTER, goal['id'], 'the story begins with the station master, whatever was done before')
                    self.assertIsNotNone(f.goal_way(i))

    def test_nothing_that_was_won_is_lost(self):
        for name, save in SAVES.items():
            with self.subTest(name):
                f = self.load(name).game.field
                for key, value in save['data']['flags'].items():
                    self.assertEqual(value, f.flags.get(key), key)
                for i in self.seats(f):
                    self.assertEqual(name.split('.')[0] in WON, f.maple_badge(i))

    def test_the_story_can_be_read_to_its_end(self):
        for name in SAVES:
            with self.subTest(name):
                r = self.load(name)
                f = r.game.field
                x, y = SPOTS[ms.MASTER]['x'], SPOTS[ms.MASTER]['y']
                self.stand(f, mt.TOWN, ((x-1, y+1), (x+1, y+1)))
                f.act(0, 'site', ms.MASTER)
                self.read(f, ms.LOST)
                if name.split('.')[0] not in WON:
                    self.assertEqual('maple', f.goal(0)['id'])
                    for i in (0, 1):
                        f.seen[i]['maple'] = '胜利'
                self.assertNotEqual('maple', f.goal(0)['id'])
                saves.checkpoint(r)  # once more over the disk, now by the code of today
                f = self.back(r.path).game.field
                self.assertTrue(all(f.has_read(i, ms.LOST) for i in self.seats(f)))
                self.stand(f, ms.ROOF, ((6, 4), (7, 4)))
                self.read(f, ms.RAILS)
                self.assertNotIn(f.goal(0)['id'], (ms.MASTER, 'maple', ms.VIEW))

    def test_a_wristband_is_only_offered_to_who_has_none(self):
        for who in ('solo', 'two'):
            f = self.load('band.'+who).game.field
            self.assertEqual(['yes', 'no'], [f.flags['maple_band:%d' % i] for i in (0, 1)])
            self.stand(f, mt.LOBBY, ((5, 8), (6, 8)))
            self.assertFalse(any(f.band_due(i) for i in (0, 1)))
            f = self.load('tour.'+who).game.field
            self.stand(f, mt.LOBBY, ((5, 8), (6, 8)))
            self.assertTrue(all(f.band_due(i) for i in self.seats(f)))


if __name__ == '__main__':
    unittest.main()
