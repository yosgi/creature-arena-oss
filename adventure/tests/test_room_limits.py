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
from pages import broadcast
from rooms import room as rooms_module
from rooms.room import (CREATES_PER_DAY, HELD, LOBBY_KEPT, MAX_ROOMS, OPENS_PER_MINUTE, RECONNECT,
                        SAVE_RETRY, STARTED_KEPT, UNSAVED_KEPT, Room, forget, holder, join, leave,
                        loop)


class Socket:
    def __init__(self):
        self.closed = False
        self.sent = []

    async def send_json(self, data):
        self.sent.append(data)

    async def close(self, code=1000):
        self.closed = True


def away(seat, seconds=RECONNECT+1):
    """The player left this long ago."""
    leave(seat)
    seat.room.last -= seconds


class Limits(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        env = patch.dict(os.environ, PROLOGUE_DATA=folder.name)
        env.start()
        self.addCleanup(env.stop)
        self.app = dict(rooms={}, creates=Counter(), direct=None, lan=None)
        self.rooms = self.app['rooms']
        self.new_day = True

    async def open(self, ip='198.51.100.1', code='', key=None):
        """Return the seat (None when refused) and the first message."""
        forget(self.app['creates'], day=self.new_day)
        ws = Socket()
        seat = await join(self.app, ws, dict(code=code, key=key), ip)
        return seat, ws.sent[0]

    async def test_a_seat_that_leaves_during_a_broadcast_is_skipped(self):
        first, _ = await self.open()
        room = first.room
        second, _ = await self.open(code=next(iter(self.rooms)))
        self.assertEqual([True, True], room.connected())
        ws, sent = room.clients[0], []

        async def slow(data):
            sent.append(data)
            leave(second)
        ws.send_json = slow
        with self.assertNoLogs(level='ERROR'):
            await broadcast(room)
        await broadcast(room)
        self.assertEqual([True, False], sent[-1]['online'])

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
            away((await self.open())[0])
        self.assertEqual(len(self.rooms), HELD[0])

    async def test_many_networks_of_one_line_cannot_fill_the_server(self):
        for n in range(MAX_ROOMS):
            await self.open('2001:db8:0:%x::1' % n)
        self.assertEqual(len(self.rooms), HELD[1])
        self.assertIsNotNone((await self.open('203.0.113.9'))[0])

    async def test_abandoned_rooms_never_block_a_full_server(self):
        for n in range(MAX_ROOMS):
            seat, _ = await self.open('198.51.100.%d' % n)
            if n < 2:
                away(seat, RECONNECT+1+n)
        self.assertEqual(len(self.rooms), MAX_ROOMS)
        self.assertIsNotNone((await self.open('203.0.113.9'))[0])
        self.assertIsNotNone((await self.open('203.0.113.9'))[0])
        refused, answer = await self.open('203.0.113.9')
        self.assertIsNone(refused)
        self.assertEqual(answer['reason'], 'busy')

    async def test_at_the_limit_the_longest_empty_room_makes_space(self):
        seats = [await self.open() for _ in range(HELD[0])]
        self.assertIsNone((await self.open())[0])
        # A short interruption costs nobody the room.
        leave(seats[0][0])
        self.assertIsNone((await self.open())[0])
        away(seats[1][0])
        away(seats[3][0], RECONNECT*2)
        self.assertIsNotNone((await self.open())[0])
        self.assertNotIn(seats[3][1]['code'], self.rooms)
        self.assertIn(seats[1][1]['code'], self.rooms)

    async def test_a_room_with_a_broken_state_harms_nobody(self):
        broken, hello = await self.start()
        broken.room.game.field.flags = [object(), {}]
        with self.assertLogs(level='ERROR'):
            broken.room.last -= UNSAVED_KEPT
            leave(broken)
            self.assertLess(time.monotonic()-broken.room.last, 1)
            broken.room.last -= STARTED_KEPT+1
            for _ in range(HELD[0]-1):
                await self.open()
            refused, answer = await self.open()
            self.assertIsNone(refused)
            self.assertEqual(answer['reason'], 'busy')
            await self.ticks()
        self.assertIn(hello['code'], self.rooms)

    async def test_both_players_return_to_an_unloaded_adventure(self):
        host, first = await self.open()
        guest, second = await self.open('203.0.113.9', first['code'])
        r = host.room
        for action, values in (('ok', (dict(name='John', look=1), dict(name='Jane', look=2))),
                               ('ok', ([0], [1]))):
            for seat, value in enumerate(values):
                r.act(seat, dict(action=action, value=value, rev=r.game.revision))
        self.assertIsNotNone(r.game.field)
        away(host)
        away(guest, STARTED_KEPT+1)
        await self.ticks()
        self.assertEqual(self.rooms, {})
        for hello, seat in ((second, 1), (first, 0)):
            back, _ = await self.open(code=first['code'], key=hello['key'])
            self.assertEqual(back.index, seat)
        self.assertEqual([p['name'] for p in back.room.game.players], ['John', 'Jane'])

    async def test_continuing_saves_never_runs_into_the_limit(self):
        saved = []
        for _ in range(HELD[0]+2):
            seat, hello = await self.start()
            away(seat)
            saved.append(hello)
        for hello in saved:
            seat, _ = await self.open(code=hello['code'], key=hello['key'])
            self.assertIsNotNone(seat)
            away(seat)
        self.assertEqual(len(self.rooms), HELD[0])

    async def test_full_server_says_busy_for_a_save(self):
        seat, hello = await self.start()
        leave(seat)
        self.rooms.clear()
        for n in range(MAX_ROOMS):
            r = self.rooms[str(n)] = Room()
            r.clients[0] = object()
        refused, answer = await self.open(code=hello['code'], key=hello['key'])
        self.assertIsNone(refused)
        self.assertEqual(answer['reason'], 'busy')
        # Codes without a save still count as missing.
        self.assertEqual((await self.open(code='22222222'))[1]['reason'], 'missing')

    async def test_this_computer_and_the_local_network_have_no_limit(self):
        for _ in range(HELD[0]+1):
            self.assertIsNotNone((await self.open('127.0.0.1'))[0])
        self.app['lan'] = object()
        for _ in range(HELD[0]+1):
            self.assertIsNotNone((await self.open('192.168.1.5'))[0])

    async def test_new_rooms_per_day(self):
        seat, saved = await self.start()
        away(seat)
        held = [(await self.open())[0] for _ in range(HELD[0]-1)]
        held.append((await self.open())[0])
        self.new_day = False
        self.app['creates'].clear()
        # Refusals cost nothing.
        self.assertIsNone((await self.open())[0])
        self.assertEqual(self.app['creates']['198.51.100.1', 'day'], 0)
        away(held.pop())
        for _ in range(CREATES_PER_DAY[0]):
            seat, _ = await self.open()
            self.assertIsNotNone(seat)
            away(seat)
        self.assertIsNone((await self.open())[0])
        # The main loop starts a new minute long before a new day.
        with patch.object(rooms_module, 'forget', wraps=forget) as cleared, \
                patch.object(rooms_module, 'pause', side_effect=[None]*800+[EOFError]):
            with self.assertRaises(EOFError):
                await loop(self.app)
        cleared.assert_called_once_with(self.app['creates'], day=False)
        self.assertIsNone((await self.open())[0])
        # Saves still open, and the next day starts fresh.
        self.assertIsNotNone((await self.open(code=saved['code'], key=saved['key']))[0])
        away(held.pop())
        self.new_day = True
        self.assertIsNotNone((await self.open())[0])

    async def test_new_rooms_per_minute(self):
        for n in range(OPENS_PER_MINUTE[0]+1):
            ws = Socket()
            seat = await join(self.app, ws, dict(code=''), '2001:db8::%x' % n)
            if seat:
                leave(seat)
        self.assertEqual(ws.sent[0]['reason'], 'busy')

    async def test_loading_counts_as_opening(self):
        seat, hello = await self.start()
        leave(seat)
        for n in range(OPENS_PER_MINUTE[0]+2):
            self.rooms.clear()
            ws = Socket()
            # Wrong keys cost the same work.
            await join(self.app, ws, dict(code=hello['code'], key='wrong'), '203.0.113.9')
        self.assertEqual(ws.sent[0]['reason'], 'busy')


class Addresses(unittest.TestCase):
    def test_holder(self):
        self.assertEqual(holder('198.51.100.1'), ('198.51.100.1',))
        self.assertEqual(holder('::ffff:198.51.100.1'), ('198.51.100.1',))
        self.assertEqual(holder('2001:db8::1'), holder('2001:db8::ffff:2'))
        near, far = holder('2001:db8::1'), holder('2001:db8:0:1::1')
        self.assertNotEqual(near[0], far[0])
        self.assertEqual(near[1], far[1])
        self.assertEqual(holder('junk'), holder('other junk'))
        for local in ('127.0.0.1', '::1', '::ffff:127.0.0.1', '', None):
            self.assertEqual(holder(local), ())

    def test_only_a_proxy_on_this_computer_names_the_visitor(self):
        def visitor(remote, **headers):
            return server.visitor(SimpleNamespace(remote=remote, headers=headers))
        forged = {'CF-Connecting-IP': '203.0.113.9'}
        self.assertEqual(visitor('198.51.100.1', **forged), '198.51.100.1')
        self.assertEqual(visitor('127.0.0.1', **forged), '203.0.113.9')
        self.assertEqual(visitor('127.0.0.1'), '127.0.0.1')


if __name__ == '__main__':
    unittest.main()
