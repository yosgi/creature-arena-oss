"""Battle-only progression, isolated to a single adventure."""
import unittest
from collections import Counter

from creatures.growth import describe, experience, thresholds
from creatures.roster import PARTNERS
from rooms.room import join, leave


class Growth(unittest.IsolatedAsyncioTestCase):
    def test_stage_thresholds_for_all_starters(self):
        for i, mon in enumerate(PARTNERS):
            for level, threshold in enumerate(thresholds(i), start=1):
                record = describe(i, threshold)
                self.assertEqual(record['level'], level)
                self.assertEqual(record['gates'][0], 5 if level < 5 else 0)
                if len(mon['stages']) == 3:
                    self.assertEqual(record['gates'][1], 10 if level < 10 else 0)
                else:
                    self.assertEqual(len(record['gates']), 1)
            self.assertEqual(describe(i, 9999), describe(i, thresholds(i)[-1]))
        self.assertEqual(thresholds(0), (0, 9, 57, 96, 135, 179, 236, 314, 419, 560))
        self.assertEqual(thresholds(9), (0, 8, 27, 64, 125, 216, 343, 512, 729, 1000))
        self.assertEqual(thresholds(17), (0, 10, 33, 80, 156, 270, 428, 640, 911, 1250))

    def test_every_opening_pair_stays_below_first_gate(self):
        for i in range(len(PARTNERS)):
            for mon in PARTNERS:
                xp = experience(mon['id'], 1, 1)
                self.assertIn(describe(i, xp)['level'], (1, 2))
                self.assertEqual(describe(i, xp)['gates'][0], 5)
        self.assertGreater(experience('mareep', 4, 2), experience('mareep', 4, 5))
        self.assertEqual(describe(17, 13)['next'], 33)


class Peer:
    closed = False

    async def send_json(self, msg):
        self.data = msg

    async def close(self, **kwargs):
        self.closed = True


class Resume(unittest.IsolatedAsyncioTestCase):
    async def test_new_rooms_ignore_retired_chapters(self):
        for args in [{}, dict(chapter='station'), dict(chapter='maple'), dict(chapter='wild')]:
            with self.subTest(args=args):
                app = dict(rooms={}, creates=Counter(), direct=None)
                host, guest = Peer(), Peer()
                seat = await join(app, host, dict(code='', **args), 'owner')
                await join(app, guest, dict(code=host.data['code'], chapter='station'), 'guest')
                game = seat.room.game
                for i in range(2):
                    game.act(i, dict(rev=game.revision, action='ok', value=dict(name='旅人', look=i)))
                self.assertEqual(game.kind, 'pick')
                game.choose(0, [0])
                game.choose(1, [1])
                self.assertEqual(game.kind, 'field')
                leave(seat)
                back = await join(app, Peer(), dict(**host.data, chapter='maple'), 'owner')
                self.assertIs(back.room.game, game)
                self.assertEqual(back.room.game.view(0)['scene']['kind'], 'field')

    async def test_reconnect_keeps_xp_new_room_always_resets(self):
        app = dict(rooms={}, creates=Counter(), direct=None)
        peer = Peer()
        old_client = dict(code='', profile='c'*64, level=10, xp=1000)
        seat = await join(app, peer, old_client, 'local')
        game = seat.room.game
        game.start_solo(game.revision, dict(name='旅人', look=0))
        game.choose(0, [2])
        game.field.books[0][0]['xp'] = 60
        leave(seat)
        rejoined = await join(app, Peer(), peer.data, 'local')
        self.assertEqual(rejoined.room.game.view(0)['scene']['book'][0]['xp'], 60)
        fresh = await join(app, Peer(), old_client, 'local')
        game = fresh.room.game
        game.start_solo(game.revision, dict(name='旅人', look=0))
        game.choose(0, [2])
        self.assertEqual(game.view(0)['scene']['book'][0]['xp'], 0)
        self.assertEqual(rejoined.room.game.view(0)['scene']['book'][0]['xp'], 60)
