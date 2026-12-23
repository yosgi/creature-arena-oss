"""The game clock keeps real time although each step costs some work."""
import asyncio
import time
import unittest

from rooms.room import loop


class Rooms(dict):
    """Counts the steps and makes each one cost some time."""
    steps, cost = 0, 0

    def items(self):
        self.steps += 1
        time.sleep(self.cost)
        return super().items()


async def count(seconds, cost):
    rooms = Rooms()
    rooms.cost = cost
    app = dict(rooms=rooms, lan=None, direct=None, creates={})
    task = asyncio.create_task(loop(app))
    await asyncio.sleep(seconds)
    task.cancel()
    return rooms.steps


class Clock(unittest.TestCase):
    def test_work_does_not_slow_the_game_down(self):
        self.assertGreaterEqual(asyncio.run(count(1.6, .03)), 19)  # 21 at best, 15 with the old loop

    def test_after_a_stall_it_does_not_race(self):
        async def stall():
            rooms = Rooms()
            app = dict(rooms=rooms, lan=None, direct=None, creates={})
            task = asyncio.create_task(loop(app))
            await asyncio.sleep(.2)
            time.sleep(1.5)
            before = rooms.steps
            await asyncio.sleep(.15)
            task.cancel()
            return rooms.steps-before
        self.assertLessEqual(asyncio.run(stall()), 6)


if __name__ == '__main__':
    unittest.main()
