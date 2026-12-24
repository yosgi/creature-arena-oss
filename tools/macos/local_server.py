"""Run only for the lifetime of the bundled WebKit window."""
import asyncio
import os
from pathlib import Path
import sys
from aiohttp import web
from server import make_app


async def serve():
    parent = os.getppid()
    runner = web.AppRunner(make_app(forgiving=True), access_log=None, handle_signals=True)
    await runner.setup()
    try:
        await web.TCPSite(runner, '127.0.0.1', int(sys.argv[1])).start()
        print('READY', flush=True)
        while os.getppid() == parent:
            await asyncio.sleep(1)
    finally:
        await runner.cleanup()


if __name__ == '__main__':
    asyncio.run(serve())
