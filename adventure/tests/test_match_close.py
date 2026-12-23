"""A battle that ends while its referee starts leaves no process and no slot behind."""
import asyncio
import unittest
from unittest import mock

from battle import bridge


class Referee:
    def __init__(self):
        self.returncode = None
        self.ended = asyncio.Event()

    def terminate(self):
        self.returncode = 0
        self.ended.set()

    async def wait(self):
        await self.ended.wait()


def match():
    game = bridge.Match([[], []], True, opponents=[], gates=[])
    game.meta['loaded'] = [True, True]
    return game


class MatchCloseTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        patch = mock.patch.object(bridge, 'SLOTS', asyncio.Semaphore(4))
        patch.start()
        self.addCleanup(patch.stop)

    async def test_ends_while_the_referee_is_starting(self):
        started, go, referee = asyncio.Event(), asyncio.Event(), Referee()

        async def spawn(log):
            started.set()
            await go.wait()
            return referee

        with mock.patch.object(bridge, 'spawn', spawn):
            game = match()
            tick = asyncio.create_task(game.tick())
            await started.wait()
            game.close()
            go.set()
            await tick
        self.assertEqual((0, None, 4), (referee.returncode, game.process, bridge.SLOTS._value))

    async def test_a_closed_match_starts_no_referee(self):
        with mock.patch.object(bridge, 'spawn', mock.AsyncMock()) as spawn:
            game = match()
            game.close()
            await game.tick()
            spawn.assert_not_called()
        self.assertEqual(4, bridge.SLOTS._value)


if __name__ == '__main__':
    unittest.main()
