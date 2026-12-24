"""A page that is slow or stuck holds up nobody, and still misses nothing (server/rooms/sending.py)."""
import asyncio
import unittest
from unittest.mock import patch

from field.wild import Field
from pages import broadcast
from rooms import sending
from rooms.room import join, loop
from test_growth import Peer
from test_rewind import Rooms, pays_and_breaks


class Page(Peer):
    """Takes one message at a time, and only when the test lets it."""

    def __init__(self):
        self.ready = asyncio.Event()
        self.ready.set()
        self.begun, self.got, self.busy, self.most = 0, [], 0, 0

    async def send_json(self, msg):
        self.begun += 1
        self.busy += 1
        self.most = max(self.most, self.busy)
        try:
            await self.ready.wait()
        finally:
            self.busy -= 1
        self.data = msg
        self.got.append(msg)


class Match:
    """A battle whose engine gives the frames of the test."""
    closed = winner = False
    id = 'b1'

    def __init__(self):
        self.locales, self.now = ['zh_CN']*2, None

    def step(self, n):
        self.now = dict(id=self.id, state=n, events=[f'{n}a', f'{n}b'])

    def frame(self, side):
        return self.now


class Sending(Rooms):
    async def open(self, solo=False):
        with patch('test_rewind.Peer', Page):
            room, pages, seats = await super().open(solo)
        room.running = lambda: True
        await broadcast(room)
        for page in pages:
            page.got.clear()
            page.begun = 0
        return room, pages, seats

    async def turns(self, n=20):
        for _ in range(n):
            await asyncio.sleep(0)

    def fight(self, room):
        match = Match()
        room.game.view = lambda i: dict(scene={}, rev=1)
        room.match = lambda i: (match, i)
        return match

    async def test_a_stuck_page_holds_up_neither_its_friend_nor_another_room(self):
        room, (stuck, friend), _ = await self.open()
        other, (third, _), _ = await self.open()
        stuck.ready.clear()
        with patch.object(sending, 'LIMIT', None):  # it stays stuck for as long as the test lasts
            self.assertTrue(await self.run_for(lambda: len(friend.got) > 5 and len(third.got) > 5))
            self.assertEqual((1, []), (stuck.begun, stuck.got))
            newest = room.game.field.now
            stuck.ready.set()
            view = room.game.view
            with patch.object(room.game, 'view', lambda i: dict(view(i), at=room.game.field.now)):
                await self.turns()
        # The message that was stuck, then only the state of now. Never two at a time.
        self.assertEqual(2, len(stuck.got))
        self.assertEqual(newest, stuck.got[-1]['at'])
        self.assertEqual(1, stuck.most)

    async def test_a_stuck_page_is_closed_at_its_limit_and_nobody_waits_for_that_either(self):
        room, (stuck, friend), _ = await self.open()
        stuck.ready.clear()
        closing, gone = [], asyncio.Event()

        async def close(**kwargs):
            closing.append(kwargs)
            await gone.wait()
        stuck.close = close
        with patch.object(sending, 'LIMIT', 0):
            room.broadcast()
            await self.turns()
        self.assertEqual([{}], closing)
        self.assertEqual(1, len(friend.got))
        for _ in range(3):
            room.broadcast()
            await self.turns()
        self.assertEqual(4, len(friend.got))
        self.assertEqual((1, 1), (stuck.begun, len(closing)))
        stuck.closed = True
        gone.set()
        await self.turns()

    async def test_every_event_of_a_battle_arrives_once_and_in_order(self):
        room, (slow, quick), _ = await self.open()
        match = self.fight(room)
        slow.ready.clear()
        for n in range(1, 6):
            match.step(n)
            room.broadcast()
            room.broadcast()  # nothing new in the battle
            await self.turns()
        before = dict(match.now)
        slow.ready.set()
        await self.turns()
        for page in (slow, quick):
            frames = [m['frame'] for m in page.got if 'frame' in m]
            self.assertEqual([f'{n}{x}' for n in range(1, 6) for x in 'ab'], [e for f in frames for e in f['events']])
            self.assertEqual(5, frames[-1]['state'])
        self.assertEqual([1, 5], [m['frame']['state'] for m in slow.got])
        self.assertEqual(before, match.now)  # the friend gets the same frame

    async def test_a_frame_asked_for_again_does_not_double_its_events(self):
        room, (slow, _), _ = await self.open()
        match = self.fight(room)
        slow.ready.clear()
        room.broadcast()
        await self.turns()
        match.step(1)
        room.broadcast()
        room.latest = [None, None]  # as after a change of the connection, or after going back
        room.broadcast()
        slow.ready.set()
        await self.turns()
        self.assertEqual(['1a', '1b'], slow.got[-1]['frame']['events'])

    async def test_a_battle_that_ended_meanwhile_sends_no_late_frame(self):
        room, (slow, _), _ = await self.open()
        match = self.fight(room)
        slow.ready.clear()
        for n in (1, 2):
            match.step(n)
            room.broadcast()
            await self.turns()
        room.match = lambda i: (None, i)
        slow.ready.set()
        await self.turns()
        self.assertEqual([True, False], ['frame' in m for m in slow.got])

    async def test_a_new_connection_does_not_wait_for_the_old_one(self):
        room, (old, _), seats = await self.open()
        old.ready.clear()
        room.broadcast()
        await self.turns()
        new = Page()
        await join(self.app, new, dict(code=next(iter(self.app['rooms'])), key=room.tokens[0]), 'a')
        room.broadcast()
        await self.turns()
        self.assertEqual(['code', 'scene'], [next(k for k in ('code', 'scene') if k in m) for m in new.got])
        old.ready.set()
        room.broadcast()
        await self.turns()
        self.assertEqual(1, old.begun)  # nothing more for a connection that was replaced

    async def test_going_back_while_a_message_is_on_its_way(self):
        room, (slow, _), _ = await self.open()
        coins = room.game.field.life.coins[0]
        slow.ready.clear()
        room.broadcast()
        await self.turns()
        with patch.object(Field, 'interact', pays_and_breaks), self.assertLogs(level='ERROR'):
            self.send(room, 0, 'interact', 'inspect')
        room.broadcast()
        slow.ready.set()
        await self.turns()
        first, last = slow.got
        self.assertGreater(last['rev'], first['rev'])
        self.assertEqual(coins, last['scene']['coins'])

    async def test_the_end_of_the_main_loop_leaves_nothing_behind(self):
        room, (stuck, _), _ = await self.open()
        stuck.ready.clear()
        task = asyncio.create_task(loop(self.app))
        room.broadcast()
        await self.turns()
        task.cancel()
        await asyncio.wait_for(asyncio.gather(task, return_exceptions=True), 1)
        stuck.ready.set()
        await self.turns()
        self.assertFalse(sending.APART)


class Frames(unittest.TestCase):
    def test_frames_of_two_battles_are_not_joined(self):
        new = dict(id=2, events=[3])
        self.assertIs(new, sending.joined(dict(id=1, events=[1]), new))
        self.assertIs(new, sending.joined(None, new))


if __name__ == '__main__':
    unittest.main()
