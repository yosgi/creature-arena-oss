"""Room worker on the game server. JSON over inherited pipes only, no listening socket."""
import asyncio
from collections import Counter
import json
import os
import sys
import traceback

from rooms.room import join, leave, loop
from transport.build_id import server_build
from transport.resources import FILES


def emit(peer, kind, payload):
    # Wire format is ASCII and newline delimited even for multi-byte trainer names.
    print(peer, kind, json.dumps(payload, separators=(',', ':'), ensure_ascii=True), flush=True)


class Socket:
    def __init__(self, peer):
        self.peer = peer
        self.closed = False

    async def send_json(self, data):
        if not self.closed:
            emit(self.peer, 'auth' if 'code' in data else 'send', data)

    async def close(self, code=1000):
        if not self.closed:
            self.closed = True
            emit(self.peer, 'close', code)


async def serve(reader, forgiving=False):
    last_count = 0

    def report(count):
        nonlocal last_count
        if count != last_count:
            emit(0, 'matches', count)
            last_count = count

    # build: online it comes from .deploy_commit, written by the deployment, and goes to the
    # client when it joins.
    app = dict(rooms={}, creates=Counter(), lan=None, direct=None, report=report,
               forgiving=forgiving, build=server_build(FILES))
    seats = {}
    task = asyncio.create_task(loop(app))
    try:
        while line := await reader.readline():
            packet = json.loads(line)
            peer = packet['id']
            seat = seats.get(peer)
            try:
                if 'hello' in packet:
                    app['draining'] = packet['draining']
                    seat = await join(app, Socket(peer), json.loads(packet['hello']), packet['ip'])
                    if seat:
                        seats[peer] = seat
                elif 'message' in packet and seat:
                    await seat.receive(packet['message'])
                elif seat:
                    leave(seats.pop(peer))
            except (ValueError, TypeError, RecursionError):
                await Socket(peer).close(1008)
            except Exception:
                traceback.print_exc(file=sys.stderr)
                await Socket(peer).close(1011)
    finally:
        task.cancel()
        await asyncio.gather(task, return_exceptions=True)
        for room in app['rooms'].values():
            room.save()
            room.close_matches()


async def main():
    os.environ['PROLOGUE_GODOT'], os.environ['PROLOGUE_DATA'] = sys.argv[1:]
    os.set_blocking(sys.stdout.fileno(), True)
    reader = asyncio.StreamReader()
    transport, _ = await asyncio.get_running_loop().connect_read_pipe(
        lambda: asyncio.StreamReaderProtocol(reader), sys.stdin)
    try:
        await serve(reader, forgiving=True)
    finally:
        transport.close()


if __name__ == '__main__':
    asyncio.run(main())
