"""What happens while the battle engine starts: slow is not broken, broken is noticed at once and
says why, and neither costs a slot. A small Python program stands in for the engine.
"""
import asyncio
import io
import sys
import unittest
from contextlib import redirect_stderr
from tempfile import TemporaryDirectory
from unittest import mock

from battle import bridge
from battle.encounter import Encounter

ANSWER = ("import sys,time\nsys.stdin.readline();sys.stdin.readline()\ntime.sleep(%s)\n"
          "print('@battle{\"packets\":[{},{}],\"winner\":\"\"}',flush=True)\nsys.stdin.read()\n")
BROKEN = "print('SCRIPT ERROR: Parse Error in battle_sim.gd');sys.exit(1)"


class Start(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.spare = bridge.Spare()
        self.children = []
        for patch in (mock.patch.dict('os.environ', PROLOGUE_DATA=folder.name),
                      mock.patch.object(bridge, 'SLOTS', asyncio.Semaphore(4)),
                      mock.patch.object(bridge, 'SPARE', self.spare)):
            patch.start()
            self.addCleanup(patch.stop)

    def engine(self, program):
        async def spawn(log):
            log.parent.mkdir(parents=True, exist_ok=True)
            log.write_text('Engine v0\n@battle{"secret":1}\nSCRIPT ERROR: Parse Error in battle_sim.gd\n')
            self.children.append(await asyncio.create_subprocess_exec(
                sys.executable, '-c', program, stdin=asyncio.subprocess.PIPE,
                stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL))
            return self.children[-1]
        return mock.patch.object(bridge, 'spawn', spawn)

    def match(self):
        game = bridge.Match([[], []], True, opponents=[], gates=[])
        game.meta['loaded'] = [True, True]
        return game

    async def over(self):
        self.assertEqual(4, bridge.SLOTS._value)
        for child in self.children:
            await asyncio.wait_for(child.wait(), 60)

    async def test_a_slow_start_may_take_longer_than_a_step(self):
        with self.engine(ANSWER % 1), mock.patch.object(bridge, 'STEP_LIMIT', .2):
            game = self.match()
            await game.tick()
            self.assertEqual(('', ''), (game.winner, game.failure))
            self.assertTrue(game.frames)
            game.close()
        await self.over()

    async def test_a_dead_engine_ends_the_wait_at_once_and_says_why(self):
        err = io.StringIO()
        with self.engine('import sys;'+BROKEN), redirect_stderr(err):
            game = self.match()
            await game.tick()  # far below START_LIMIT, or the suite would stand still
        self.assertEqual('error', game.winner)
        for text in (game.failure, err.getvalue()):
            self.assertRegex(text, 'at the start after .* Parse Error in battle_sim')
            self.assertNotIn('secret', text)
        await self.over()

    async def test_a_silent_engine_ends_at_the_limit(self):
        with self.engine('import sys;sys.stdin.read()'), redirect_stderr(io.StringIO()), \
                mock.patch.object(bridge, 'START_LIMIT', .3):
            game = self.match()
            await game.tick()
        self.assertIn('TimeoutError at the start', game.failure)
        await self.over()

    async def test_the_limit_during_the_spawn_keeps_the_slot(self):
        async def spawn(log):
            await asyncio.sleep(3600)
        with mock.patch.object(bridge, 'spawn', spawn), redirect_stderr(io.StringIO()), \
                mock.patch.object(bridge, 'START_LIMIT', .05):
            for _ in range(5):
                game = self.match()
                await game.tick()
                self.assertEqual('error', game.winner)
        await self.over()

    async def test_leaving_does_not_wait_for_the_start(self):
        with self.engine('import sys;sys.stdin.read()'), redirect_stderr(io.StringIO()) as err:
            game = self.match()
            fight = Encounter.__new__(Encounter)
            fight.game, fight.outcome, fight.retreating = game, None, False
            tick = asyncio.create_task(game.tick())
            while not game.process:
                await asyncio.sleep(.01)
            fight.act('retreat', None)
            await asyncio.wait_for(tick, 30)
            self.assertEqual(('', '', ''), (game.winner, game.failure, err.getvalue()))
            self.assertEqual('retreat', await fight.tick(None))
        await self.over()

    async def test_the_next_spare_waits_for_the_first_frame(self):
        self.spare.on, self.spare.REFILL_AFTER = True, 0
        with self.engine(ANSWER % .3):
            game = self.match()
            tick = asyncio.create_task(game.tick())
            while not game.process:
                await asyncio.sleep(.01)
            self.assertIsNone(self.spare.task)
            await tick
            await self.spare.task
            self.assertEqual(2, len(self.children))
            game.close()
            await self.spare.close()
        await self.over()


if __name__ == '__main__':
    unittest.main()
