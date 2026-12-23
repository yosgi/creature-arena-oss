"""Empty rooms leave memory, one address cannot hold them all, and no saved adventure is lost."""
import asyncio
from collections import Counter
import os
import tempfile
import time
import unittest
from types import SimpleNamespace
from unittest.mock import patch

import server
from rooms import room as rooms_module
from rooms.room import (LOBBY_KEPT, MAX_ROOMS, OPENS_PER_MINUTE, ROOMS_PER_ADDRESS, SAVE_RETRY,
                        STARTED_KEPT, UNSAVED_KEPT, Room, holder, join, leave, loop)


class Socket:
    def __init__(self):
        self.closed = False
        self.sent = []

    async def send_json(self, data):
        self.sent.append(data)

    async def close(self, code=1000):
        self.closed = True


class Limits(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        env = patch.dict(os.environ, PROLOGUE_DATA=folder.name)
        env.start()
        self.addCleanup(env.stop)
        self.app = dict(rooms={}, creates=Counter(), direct=None, lan=None)
        self.rooms = self.app['rooms']

    async def open(self, ip='198.51.100.1', code='', key=None):
        """Return the seat (None when refused) and the first message."""
        self.app['creates'].clear()
        ws = Socket()
        seat = await join(self.app, ws, dict(code=code, key=key), ip)
        return seat, ws.sent[0]

    async def start(self, ip='198.51.100.1'):
        seat, hello = await self.open(ip)
        game = seat.room.game
        for action, value in (('solo', dict(name='John', look=1)), ('ok', [0])):
            seat.room.act(0, dict(action=action, value=value, rev=game.revision))
        self.assertIsNotNone(game.field)
        return seat, hello

    async def ticks(self):
        task = asyncio.create_task(loop(self.app))
        await asyncio.sleep(.2)
        task.cancel()
        await asyncio.gather(task, return_exceptions=True)

    async def test_empty_lobby_goes_but_an_occupied_one_stays(self):
        gone, _ = await self.open()
        stays, hello = await self.open()
        leave(gone)
        gone.room.last = time.monotonic()-LOBBY_KEPT+30
        stays.room.last = time.monotonic()-UNSAVED_KEPT*2
        await self.ticks()
        self.assertEqual(len(self.rooms), 2)
        gone.room.last -= 60
        await self.ticks()
        self.assertEqual(list(self.rooms), [hello['code']])

    async def test_started_room_comes_back_from_disk(self):
        seat, hello = await self.start()
        seat.room.game.field.life.coins[0] = 4321
        leave(seat)
        seat.room.last = time.monotonic()-LOBBY_KEPT-60
        await self.ticks()
        self.assertIn(hello['code'], self.rooms)
        # Anything that changed after the player left counts too.
        seat.room.game.field.life.coins[0] = 4322
        seat.room.last = time.monotonic()-STARTED_KEPT-1
        await self.ticks()
        self.assertEqual(self.rooms, {})
        refused, answer = await self.open(code=hello['code'], key='wrong')
        self.assertIsNone(refused)
        self.assertEqual(answer['reason'], 'other_device')
        back, _ = await self.open(code=hello['code'], key=hello['key'])
        self.assertIsNot(back.room, seat.room)
        self.assertEqual(back.room.game.field.life.coins[0], 4322)

    async def test_room_that_cannot_be_saved_stays(self):
        seat, hello = await self.start()
        leave(seat)
        r = seat.room
        now = r.last+STARTED_KEPT+1
        r.clock = lambda: now
        with patch.object(rooms_module.saves, 'checkpoint', side_effect=OSError) as disk, \
                self.assertLogs(level='ERROR'):
            self.assertFalse(r.expired(now))
            self.assertFalse(r.expired(now))
            self.assertEqual(disk.call_count, 1)  # not once per step
            now += SAVE_RETRY
            self.assertFalse(r.expired(now))
            self.assertEqual(disk.call_count, 2)
        now += SAVE_RETRY
        self.assertTrue(r.expired(now))

    async def test_battle_is_finished_first(self):
        seat, _ = await self.start()
        leave(seat)
        r = seat.room
        now = r.last+STARTED_KEPT+1
        with patch.object(Room, 'count_matches', return_value=1):
            self.assertFalse(r.expired(now))
            self.assertTrue(r.expired(r.last+UNSAVED_KEPT+1))
        self.assertTrue(r.expired(now))

    async def test_one_address_cannot_fill_the_server(self):
        for _ in range(MAX_ROOMS+20):
            seat, _ = await self.open()
            leave(seat)
        self.assertEqual(len(self.rooms), ROOMS_PER_ADDRESS)
        other, _ = await self.open('203.0.113.9')
        self.assertIsNotNone(other)

    async def test_at_the_limit_the_oldest_empty_room_makes_space(self):
        seats = [await self.open() for _ in range(ROOMS_PER_ADDRESS)]
        refused, answer = await self.open()
        self.assertIsNone(refused)
        self.assertEqual(answer['reason'], 'busy')
        leave(seats[3][0])
        leave(seats[1][0])
        self.assertIsNotNone((await self.open())[0])
        self.assertNotIn(seats[3][1]['code'], self.rooms)
        self.assertIn(seats[1][1]['code'], self.rooms)

    async def test_continuing_saves_never_runs_into_the_limit(self):
        saved = []
        for _ in range(ROOMS_PER_ADDRESS+2):
            seat, hello = await self.start()
            leave(seat)
            saved.append(hello)
        for hello in saved:
            seat, _ = await self.open(code=hello['code'], key=hello['key'])
            self.assertIsNotNone(seat)
            leave(seat)
        self.assertEqual(len(self.rooms), ROOMS_PER_ADDRESS)

    async def test_full_server_says_busy_for_a_save(self):
        seat, hello = await self.start()
        leave(seat)
        self.rooms.clear()
        seated = SimpleNamespace(clients=[object(), None], holder='x')
        self.rooms.update({str(n): seated for n in range(MAX_ROOMS)})
        refused, answer = await self.open(code=hello['code'], key=hello['key'])
        self.assertIsNone(refused)
        self.assertEqual(answer['reason'], 'busy')
        # Codes without a save still count as missing.
        self.assertEqual((await self.open(code='22222222'))[1]['reason'], 'missing')

    async def test_this_computer_and_the_local_network_have_no_limit(self):
        for _ in range(ROOMS_PER_ADDRESS+1):
            self.assertIsNotNone((await self.open('127.0.0.1'))[0])
        self.app['lan'] = object()
        for _ in range(ROOMS_PER_ADDRESS+1):
            self.assertIsNotNone((await self.open('192.168.1.5'))[0])

    async def test_new_rooms_per_minute(self):
        for n in range(OPENS_PER_MINUTE+1):
            ws = Socket()
            seat = await join(self.app, ws, dict(code=''), '2001:db8::%x' % n)
            if seat:
                leave(seat)
        self.assertEqual(ws.sent[0]['reason'], 'busy')

    async def test_loading_counts_as_opening(self):
        seat, hello = await self.start()
        leave(seat)
        for n in range(OPENS_PER_MINUTE+2):
            self.rooms.clear()
            ws = Socket()
            # Wrong keys cost the same work.
            await join(self.app, ws, dict(code=hello['code'], key='wrong'), '203.0.113.9')
        self.assertEqual(ws.sent[0]['reason'], 'busy')


class Addresses(unittest.TestCase):
    def test_holder(self):
        self.assertEqual(holder('198.51.100.1'), '198.51.100.1')
        self.assertEqual(holder('::ffff:198.51.100.1'), '198.51.100.1')
        self.assertEqual(holder('2001:db8::1'), holder('2001:db8::ffff:2'))
        self.assertNotEqual(holder('2001:db8::1'), holder('2001:db8:0:1::1'))
        for local in ('127.0.0.1', '::1', '::ffff:127.0.0.1', '', None):
            self.assertEqual(holder(local), '')

    def test_only_a_proxy_on_this_computer_names_the_visitor(self):
        def visitor(remote, **headers):
            return server.visitor(SimpleNamespace(remote=remote, headers=headers))
        forged = {'CF-Connecting-IP': '203.0.113.9'}
        self.assertEqual(visitor('198.51.100.1', **forged), '198.51.100.1')
        self.assertEqual(visitor('127.0.0.1', **forged), '203.0.113.9')
        self.assertEqual(visitor('127.0.0.1'), '127.0.0.1')


if __name__ == '__main__':
    unittest.main()
