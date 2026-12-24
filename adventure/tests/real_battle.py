"""For tests that start the real battle engine."""
import asyncio
import time

from battle import bridge


async def ended(match=None):
    """Wait for the engines that were told to stop: a child that a closed loop leaves behind prints
    "Event loop is closed" later on.
    """
    if match:
        match.close()
    await asyncio.gather(*(t for t in asyncio.all_tasks()
                           if t.get_coro().__qualname__ == bridge.stopped.__qualname__))


async def started(test, field, seat, match):
    """Advance until the battle has its first frame and return its process. The start itself may take
    as long as in the game (bridge.START_LIMIT); a slot may still belong to a battle that is closing.
    A failure ends the test at once with the words of the engine. The test ends when the engine has.
    """
    test.addAsyncCleanup(ended, match)
    end = time.monotonic()+bridge.START_LIMIT*2
    while not match.frames:
        if match.winner == 'error' or match.closed:
            test.fail('The battle did not start: '+(match.failure or 'it was closed'))
        if time.monotonic() > end:
            test.fail('No battle slot became free, %d left' % bridge.SLOTS._value)
        await field.advance(seat)
        if not match.process:
            await asyncio.sleep(.05)
    return match.process
