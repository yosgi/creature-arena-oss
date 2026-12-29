"""Try the battles for two minutes, without the story and without touching any save.

    python3 adventure/tools/try_battles.py

Opens the browser and asks: alone or together. Then a wild battle starts, after it a gym battle, then a second gym with
grown creatures that have their ultimates, and so on in turn. The game runs on this computer only, with a new pair of trainers each time; everything it stores lies in a
temporary folder that is removed at the end (Ctrl-C). Needs the arena (bash adventure/build_battle.sh).
The page keeps what it learned about the delay of the screen and the controller as long as the port is the same.
"""
import argparse
import asyncio
import contextlib
import os
import signal
import sys
import tempfile
import webbrowser
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE.parent/'server'), str(HERE/'stage')]

PAGE = """<!doctype html><meta charset="utf-8"><title>试一试对战</title>
<style>body{font:20px system-ui;background:#132b33;color:#fff6d2;display:grid;place-content:center;height:100vh;margin:0;text-align:center;gap:18px}
button{font:inherit;padding:14px 34px;margin:0 8px;border:0;background:#ffe06a;cursor:pointer}p{margin:0;line-height:1.7}</style>
<p>一场野外战，一场道馆战，一场有大招的道馆战，三场轮流。<br>对手要出重招时，「护盾」牌会亮起来：等牌边走满一圈再按。手柄 B；单人键盘 Q；双人键盘左边 G、右边 L。<br>
换人：先用左右选好下一只（手柄方向键；单人键盘 A / D；双人键盘左边 A / D、右边 ← / →），再按一下就换。对手的大范围绝招来了，亮的是「换上」这张牌，同样等走满一圈再按。手柄 A；单人键盘 E；双人键盘左边 F、右边 K。<br>
两个人都有大招、其中一个充满时，牌上会写「两边一起按」：手柄 LB；键盘左边 Q、右边 U。<br>打完点「继续探索」：手柄 A；单人键盘 E；双人键盘左边 F、右边 K。</p>
<div><button onclick="go(1)">一个人</button><button onclick="go(0)">两个人</button></div>
<script>async function go(solo){
await fetch('/try/start?solo='+solo,{method:'POST'})
for(const p of ['','couch2.'])for(const k of ['keyboard','touch','pad'])localStorage.setItem(p+'summer.tutorial.story.'+k,'1')
localStorage.setItem('summer.%(code)s','%(one)s');localStorage.setItem('wild.mode.%(code)s',solo?'solo':'couch')
if(!solo)localStorage.setItem('couch2.summer.%(code)s','%(two)s')
location.href=solo?'/#%(code)s':'/couch.html?resume=%(code)s'}</script>"""
# Grown already: at this level a young one would evolve after the first battle and hold up the next.
TEAM = ('charmeleon', 'flaaffy', 'furret'), ('wartortle', 'pikachu', 'furret')
GROWN = 'venusaur', 'blastoise'  # lead the third battle: only grown ones have an ultimate
KINDS = 'wild', 'tide', 'wind_rematch'
PAUSE = 2.5  # seconds in the field before the next battle


def ready(stage, solo):
    """Trainers at the first gym's level, awake in a meadow."""
    f = stage.new(solo)
    stage.quiet()
    stage.stand('windmill_meadow')
    stage.clock(12)
    for seat, team in enumerate(TEAM):
        for key in reversed(team):
            stage.lead(key, 6, seat)
        front = f.party[seat][:3]
        grown = stage.lead(GROWN[seat], 12, seat)
        f.party[seat] = front+[grown]
    stage.quiet()
    return f


def order(stage, big):
    """The grown one walks in front for the third battle and waits at the end for the others."""
    f = stage.f
    for seat, form in enumerate(GROWN):
        grown = next(n for n in f.party[seat] if f.books[seat][n]['form'] == form)
        rest = [n for n in f.party[seat] if n != grown]
        f.party[seat] = [grown]+rest if big else rest+[grown]
        f.players[seat].update(slot=f.party[seat][0], lead=f.books[seat][f.party[seat][0]]['form'])
        f.changes[seat] += 1


def begin(stage, kind):
    f = stage.f
    stage.quiet()
    order(stage, kind == 'wind_rematch')
    if kind != 'wild':
        return f.begin_trial(0, kind, not stage.solo)
    me = f.players[0]
    f.start(0, f.spawn(me['region'], me['pos'].copy(), 'geodude'))
    if not stage.solo:
        f.enter_wild(1, f.fights[0])


async def director(stage, state):
    """Whenever everybody is back in the field for a moment, the next battle begins."""
    calm = 0
    while True:
        await asyncio.sleep(.25)
        if not state['on']:
            continue
        f = stage.f
        here = stage.room.connected()
        busy = any(f.fights) or any(f.results) or not all(here[:1 if stage.solo else 2])
        calm = 0 if busy else calm+.25
        if calm >= PAUSE:
            calm = 0
            begin(stage, KINDS[state['turn'] % len(KINDS)])
            state['turn'] += 1


def make(folder):
    os.environ['PROLOGUE_DATA'] = folder
    from aiohttp import web
    import server
    from importlib import util
    spec = util.spec_from_file_location('stage_server', HERE/'stage/server.py')
    stage_server = util.module_from_spec(spec)
    spec.loader.exec_module(stage_server)
    app = server.make_app()
    stage, state = stage_server.Stage(app), dict(on=False, turn=0)
    app['try'] = stage, state

    @web.middleware
    async def page(request, handler):
        # The game answers every other address with its own files, so this page comes before them.
        if request.method != 'GET' or request.path != '/try':
            return await handler(request)
        return web.Response(text=PAGE % dict(code=stage_server.CODE, one=stage_server.KEYS[0], two=stage_server.KEYS[1]),
                            content_type='text/html')

    async def start(request):
        # Another page open in the same browser must not restart the game, nor reach it under another name.
        if (request.url.host not in ('127.0.0.1', 'localhost')
                or request.headers.get('Origin', 'http://'+request.host) != 'http://'+request.host):
            raise web.HTTPForbidden()
        ready(stage, request.query.get('solo') == '1')
        state.update(on=True, turn=0)
        return web.Response()

    async def direct(_):
        task = asyncio.create_task(director(stage, state))
        yield
        task.cancel()
        with contextlib.suppress(asyncio.CancelledError):
            await task

    app.middlewares.insert(0, page)
    app.router.add_post('/try/start', start)
    app.cleanup_ctx.append(direct)
    return app


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--port', type=int, default=8792)
    parser.add_argument('--no-browser', action='store_true')
    args = parser.parse_args()
    from aiohttp import web
    with tempfile.TemporaryDirectory(prefix='try-battles-') as folder:
        app = make(folder)
        url = 'http://127.0.0.1:%d/try' % args.port

        async def show(_):
            # Closing the terminal ends it like Ctrl-C, so the temporary folder goes as well.
            if hasattr(signal, 'SIGHUP'):
                asyncio.get_running_loop().add_signal_handler(signal.SIGHUP, os.kill, os.getpid(), signal.SIGTERM)
            print('打开 '+url+'　（Ctrl-C 结束）', flush=True)
            if not args.no_browser:
                asyncio.get_running_loop().call_later(.5, webbrowser.open, url)
        app.on_startup.append(show)
        web.run_app(app, host='127.0.0.1', port=args.port, access_log=None, print=None)
        # The referee's pipes are collected after the loop has closed; that is no news to somebody pressing Ctrl-C.
        sys.unraisablehook = lambda _: None


if __name__ == '__main__':
    main()
