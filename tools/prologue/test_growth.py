"""Progression invariants across parties, restarts and repeated attempts."""
from collections import Counter
import tempfile
import unittest

from growth import Collection, describe, THRESHOLDS
from rooms import join, leave
from roster import PARTNERS
from session import Adventure
from story import stage, arrival


class Growth(unittest.TestCase):
    def test_per_family_stages(self):
        self.assertEqual(PARTNERS[9]['stages'], ['皮丘', '皮卡丘', '雷丘'])
        for i, mon in enumerate(PARTNERS):
            self.assertEqual(describe(i, 39)['gates'][0], 2)
            self.assertEqual(describe(i, 40)['gates'][0], 0)
            if len(mon['stages']) == 3:
                self.assertEqual(describe(i, 159)['gates'][1], 4)
                self.assertEqual(describe(i, 160)['gates'], [0, 0])
            else:
                self.assertEqual(describe(i, 40)['gates'], [0])

    def test_two_rooms_and_restart(self):
        with tempfile.TemporaryDirectory() as path:
            a, b = Collection('a'*64, path), Collection('a'*64, path)
            a.earn([9], 10)
            b.earn([9, 10], 30)
            recovered = Collection('a'*64, path)
            self.assertEqual(recovered.gates([10,9]), [[2], [0,4]])
            self.assertEqual(Collection('b'*64, path).records, {})
            recovered.earn([9], 9999)
            self.assertEqual(recovered.records[9]['xp'], THRESHOLDS[-1])
            self.assertIsNone(recovered.records[9]['next'])

    def test_ownership_and_one_time_awards(self):
        g = Adventure()
        g.go(stage('pick'))
        first = g.view(0)
        g.choose(0, [2])
        self.assertFalse(first['ready'][0])
        self.assertIsNone(first['scene']['pending'])
        self.assertFalse(g.view(0)['journal'])
        g.choose(1, [3])
        self.assertEqual(list(g.view(0)['journal']), [2])
        self.assertEqual(list(g.view(1)['journal']), [3])
        g.go(arrival('light')-1)
        g.go(arrival('light'))
        self.assertEqual(g.books[0].records[2]['xp'], 20)
        g.go(stage('recruit'))
        g.choose(0, [2,9])
        g.choose(1, [3,10])
        frames = [dict(side='a', state=dict(active={'a':'a_1'}, units={'a_1':dict(slot=1,hp=10)}))]*2
        for _ in range(2):
            g.reward(('rescue',1), 10, frames)
        self.assertEqual(g.books[0].records[9]['xp'], 10)
        self.assertEqual(g.books[0].records[2]['xp'], 20)
        self.assertEqual(g.books[1].records[10]['xp'], 10)
        self.assertNotIn(9, g.view(1)['journal'])


class Peer:
    closed = False

    async def send_json(self, msg):
        self.data = msg

    async def close(self, **kwargs):
        self.closed = True


class Resume(unittest.IsolatedAsyncioTestCase):
    async def test_cannot_replace_owner_or_claim_levels(self):
        with tempfile.TemporaryDirectory() as path:
            app = dict(rooms={}, creates=Counter(), direct=None, storage=path)
            ws = Peer()
            seat = await join(app, ws, dict(code='', profile='c'*64, level=10), 'local')
            seat.room.game.books[0].earn([2], 20)
            leave(seat)
            rejoined = await join(app, Peer(), dict(ws.data, profile='d'*64, xp=1000), 'local')
            book = rejoined.room.game.books[0]
            self.assertEqual(book.records[2]['level'], 1)
            book.earn([2], 20)
            self.assertEqual(Collection('c'*64, path).records[2]['level'], 2)
            self.assertFalse(Collection('d'*64, path).records)
            self.assertNotIn('profile', ws.data)
