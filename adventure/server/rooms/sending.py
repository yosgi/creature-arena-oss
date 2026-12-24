"""Sends every page the state of its room, so that nobody waits for a page that is slow or stuck.

Messages first fill the buffers of the connection, as on any line. From the point where the server's own
buffer is full, a message waits, and what happens meanwhile is not queued: when there is room again, the
page gets the state of that moment. What is in the buffers still arrives before it, so on a weak line the
page is seconds behind (docs/architecture.md has numbers). Only the events of a battle have to arrive one
and all, in order. They are collected in the newest frame, as the arena adds up those of several frames.
"""
import asyncio
import logging

from i18n.catalog import SOURCE, translate

LIMIT = 2  # seconds a message may take before the connection of the page is closed

APART = set()  # what runs apart from the main loop; asyncio itself keeps no reference to a task


def apart(work):
    """Run this without anybody waiting for it, even if the main loop ends."""
    task = asyncio.create_task(work)
    APART.add(task)
    task.add_done_callback(finished)
    return task


def finished(task):
    APART.discard(task)
    if not task.cancelled() and task.exception():
        logging.info('A connection failed while sending or closing: %r', task.exception())


def joined(old, new):
    """Two frames of a battle as one: the newest state with the events of both."""
    if not old or old.get('id') != new.get('id'):
        return new
    return dict(new, events=[*old.get('events', ()), *new.get('events', ())])


class Sending:
    """What goes to one connection of a seat."""

    def __init__(self, room, i):
        self.room, self.i, self.client = room, i, room.clients[i]
        self.task = None
        self.due = False  # something is new since the last message was made
        self.frame = None  # of the battle, not yet sent
        self.newest = None  # the last one that is part of it

    def current(self):
        return self.room.clients[self.i] is self.client and not self.client.closed

    def post(self):
        """The state is new. Called after each change, and never waits."""
        room, i = self.room, self.i
        match, side = room.match(i)
        frame = match.frame(side) if match else None
        if not match:
            room.latest[i] = self.frame = None
        elif frame is not None and room.latest[i] is not frame:
            if not self.frame or self.newest is not frame:
                self.frame = joined(self.frame, frame)
            self.newest = room.latest[i] = frame
        self.due = True
        if not self.task or self.task.done():
            self.task = apart(self.send())

    async def send(self):
        while self.due and self.current():
            self.due = False
            try:
                async with asyncio.timeout(LIMIT):
                    await self.client.send_json(self.message())
            except (OSError, TimeoutError):
                if self.room.clients[self.i] is self.client:
                    await self.client.close()
            except Exception:
                # One seat's broken view must not stop the other seat's updates (or later ones).
                self.frame = None
                self.room.complain(self.i, 'Sending to seat %d failed', self.i)

    def message(self):
        room, i = self.room, self.i
        obj = dict(**room.game.view(i), online=room.connected(),
                   canSolo=i == 0 and room.can_start_solo())
        if room.game.field:
            obj['saved'] = bool(room.path and room.saved_at and not room.save_error)
            obj['saveTick'] = room.save_tick
        frame, self.frame = self.frame, None
        match = room.match(i)[0]
        if frame and match and frame.get('id', match.id) == match.id:
            obj['frame'] = frame
        return translate(obj, getattr(self.client, 'language', SOURCE))
