"""For tests that start the real battle engine."""
import asyncio
import time

from battle import bridge


async def started(test, field, seat, match):
    """Advance until the battle has its first frame and return its process. The start itself may take
    as long as in the game (bridge.START_LIMIT); a slot may still belong to a battle that is closing.
    A failure ends the test at once with the words of the engine.
    """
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
