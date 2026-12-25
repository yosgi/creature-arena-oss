"""bridge.Spare: a referee process started ahead of time. A fake process stands in for Godot; it
reads two lines from stdin and answers with one @battle frame.
"""
import asyncio
import sys
import unittest
from tempfile import TemporaryDirectory
from unittest import mock

from battle import bridge
from real_battle import ended

FAKE = ('import sys\n'
        'sys.stdin.readline()\n'  # spec
        'sys.stdin.readline()\n'  # first command
        'print(\'@battle{"packets":[{"state":1},{"state":2}],"winner":""}\', flush=True)\n'
        'sys.stdin.read()\n')


def fake_spawn(calls):
    async def spawn(log):
        calls.append(log)
        log.parent.mkdir(parents=True, exist_ok=True)
        log.write_text('')
        return await asyncio.create_subprocess_exec(sys.executable, '-c', FAKE,
                                                    stdin=asyncio.subprocess.PIPE,
                                                    stdout=asyncio.subprocess.PIPE,
                                                    stderr=asyncio.subprocess.DEVNULL)
    return spawn


class SpareTest(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        env = mock.patch.dict('os.environ', PROLOGUE_DATA=folder.name)
        env.start()
        self.addCleanup(env.stop)
        self.calls = []
        patch = mock.patch.object(bridge, 'spawn', fake_spawn(self.calls))
        patch.start()
        self.addCleanup(patch.stop)

    def run_async(self, body):
        async def run():
            await asyncio.wait_for(body(), 60)
            await ended()
        return asyncio.run(run())

    async def ready(self, spare):
        while not spare.proc:  # run_async ends it if it never comes
            await asyncio.sleep(.01)

    def test_match_uses_the_spare_and_a_new_one_follows(self):
        async def body():
            spare = bridge.Spare()
            spare.REFILL_AFTER = 0
            with mock.patch.object(bridge, 'SPARE', spare):
                spare.enable()
                await self.ready(spare)
                first = spare.proc
                m = bridge.Match([], True, opponents=[], gates=[])
                await m.advance()
                self.assertIs(first, m.process)
                self.assertNotEqual(bridge.log_path(m.id), m.log)  # no cold start for the match
                self.assertEqual([{'state': 1, 'id': m.id}, {'state': 2, 'id': m.id}], m.frames)
                # the match owns (and later removes) the spare's log
                self.assertEqual(self.calls[0], m.log)
                await self.ready(spare)  # a replacement is lined up
                self.assertIsNot(first, spare.proc)
                m.close()
                await spare.close()
                self.assertIsNone(spare.proc)
                await asyncio.sleep(.05)
                self.assertFalse(any(log.exists() for log in self.calls))
        self.run_async(body)

    def test_dead_spare_falls_back_to_a_cold_start(self):
        async def body():
            spare = bridge.Spare()
            spare.REFILL_AFTER = 60
            with mock.patch.object(bridge, 'SPARE', spare):
                spare.enable()
                await self.ready(spare)
                spare.proc.kill()
                await spare.proc.wait()
                m = bridge.Match([], True, opponents=[], gates=[])
                await m.advance()
                self.assertEqual(2, len(self.calls))  # spare + cold start
                self.assertEqual(self.calls[1], m.log)
                self.assertFalse(self.calls[0].exists())  # the dead spare's log is gone
                m.close()
                await spare.close()
        self.run_async(body)

    def test_env_switch_turns_the_spare_off(self):
        async def body():
            spare = bridge.Spare()
            with mock.patch.dict('os.environ', PROLOGUE_SPARE='0'):
                spare.enable()
            await asyncio.sleep(.05)
            self.assertFalse(spare.on)
            self.assertEqual([], self.calls)
        self.run_async(body)

    def test_matches_alone_never_start_a_spare(self):
        # Only server.py's run() turns the spare on; a Match by itself cold-starts and lines nothing up.
        async def body():
            spare = bridge.Spare()
            with mock.patch.object(bridge, 'SPARE', spare):
                m = bridge.Match([], True, opponents=[], gates=[])
                await m.advance()
                self.assertEqual([m.log], self.calls)
                self.assertIsNone(spare.proc)
                self.assertIsNone(spare.task)
                m.close()
                await asyncio.sleep(.05)
        self.run_async(body)


if __name__ == '__main__':
    unittest.main()
