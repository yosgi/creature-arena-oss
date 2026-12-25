"""Tests: send the state of a room to its pages and wait until it is there."""
import asyncio

from rooms.sending import APART


async def broadcast(room):
    room.broadcast()
    while APART:
        await asyncio.gather(*APART, return_exceptions=True)
