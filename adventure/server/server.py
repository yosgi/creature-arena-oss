"""Private-room playtest server. Only the explicit game files below are served."""
import argparse, asyncio
from collections import Counter
from urllib.parse import urlsplit

from aiohttp import web, WSMsgType
from transport import lan, photos
from transport.direct import DirectHost
from rooms.room import join, leave, loop, refuse
from rooms.saves import directory
from battle import bridge
from transport.arena_build import arena_notice
from transport.resources import BUNDLE, FILES, art_notice
from transport.static_data import DATA, INFO
from transport.build_id import server_build


async def run(app):
    if app['direct']:
        await app['direct'].start()
    t = asyncio.create_task(loop(app))
    # Prepare one referee process, so that the first wild battle does not wait for Godot to start
    # (bridge.Spare).
    bridge.SPARE.enable()
    yield
    for room in app['rooms'].values():
        room.save()
        room.close_matches()
    # Save first, then stop the spare referee; failing to stop it must not block the exit.
    try:
        await asyncio.wait_for(bridge.SPARE.close(), 5)
    except (asyncio.TimeoutError, OSError):
        pass
    t.cancel()
    await asyncio.gather(t, return_exceptions=True)
    if app['direct']:
        await app['direct'].close()


def visitor(request):
    """The address of the player. Anyone can send CF-Connecting-IP, so it only counts when the
    connection comes from a proxy on this computer, such as cloudflared.
    """
    if request.remote in ('127.0.0.1', '::1'):
        return request.headers.get('CF-Connecting-IP', request.remote)
    return request.remote


async def socket(request):
    origin = urlsplit(request.headers.get('Origin', ''))
    if origin.netloc != request.host or origin.scheme not in ('https', 'http'):
        raise web.HTTPForbidden()
    ws = web.WebSocketResponse(heartbeat=16, max_msg_size=1024)
    await ws.prepare(request)
    try:
        data = await asyncio.wait_for(ws.receive_json(), 8)
    except (ValueError, TypeError, asyncio.TimeoutError):
        await refuse(ws, 'timeout')
        return ws
    seat = await join(request.app, ws, data, visitor(request))
    if seat is None:
        return ws
    try:
        async for msg in ws:
            if msg.type != WSMsgType.TEXT or not seat.current():
                break
            try:
                await seat.receive(msg.data)
            except (ValueError, RecursionError):
                break
    finally:
        leave(seat)
    return ws


async def static(request):
    name = request.path.lstrip('/')
    if name in DATA:
        return web.json_response(DATA[name], headers={'Cache-Control': 'no-cache'})
    if name.startswith('region-'):
        raise web.HTTPNotFound()
    if name == 'info' or name in INFO:
        # When info.json is served locally, the client gets this server's build id, so they always
        # match. On Pages package_web.py writes it.
        info = dict(INFO.get(name) or INFO['info.json'], build=request.app['build'])
        if request.app['lan']:
            info['lanOrigin'] = request.app['lan'].origin
        if request.app['direct'] and request.app['direct'].enabled:
            info['direct'] = True
        if photos.is_local(request):
            info['photos'] = 'folder' if photos.can_open() else 'files'
        return web.json_response(info, headers={"Cache-Control": "no-store"})
    if request.path not in FILES:
        raise web.HTTPNotFound()
    if request.path.startswith('/arena/'):
        return web.FileResponse(FILES[request.path],
                                headers={'X-Robots-Tag': 'noindex', 'Cache-Control': 'no-cache',
                                         'X-Frame-Options': 'SAMEORIGIN',
                                         'Content-Type': {'.wasm': 'application/wasm',
                                                          '.js': 'application/javascript',
                                                          '.html': 'text/html; charset=utf-8'}.get(
                                                              FILES[request.path].suffix,
                                                              'application/octet-stream')})
    return web.FileResponse(FILES[request.path],
                            headers={'X-Robots-Tag': 'noindex', 'Referrer-Policy': 'no-referrer',
                                     'Cache-Control': 'no-cache',
                                     'X-Content-Type-Options': 'nosniff',
                                     'Content-Security-Policy': "default-src 'self'; connect-src 'self' wss: ws:; style-src 'self' 'unsafe-inline'; img-src 'self' data:; frame-ancestors 'self'"})


def make_app(network=None, *, direct=False, forgiving=False):
    # forgiving: a mistake in the game costs a moment and not the room (rooms/rewind.py).
    instance = web.Application(client_max_size=2048,
                               middlewares=[lan.local_only] if network else [])
    instance['lan'] = network
    instance['direct'] = DirectHost() if direct and not network else None
    instance['rooms'] = {}
    instance['forgiving'] = forgiving
    instance['build'] = server_build(FILES)
    instance['creates'] = Counter()
    instance.cleanup_ctx.append(run)
    instance.router.add_get('/room', socket)
    if network:
        instance.router.add_get('/invite/{code}.png', lan.invitation)
    photos.add_album(instance, directory().parent/'photos')
    instance.router.add_get('/{name:.*}', static)
    return instance


app = make_app(direct=True)
if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Server of the story adventure')
    parser.add_argument('--lan', nargs='?', const='auto', metavar='IP',
                        help='play with devices in the same network; optionally the private IPv4 '
                             'address of this computer')
    parser.add_argument('--port', type=int, help='default: 8867, or 8870 with --lan')
    args = parser.parse_args()
    port = args.port if args.port is not None else (lan.DEFAULT_PORT if args.lan else 8867)
    if not 1024 <= port <= 65535:
        parser.error('the port must be between 1024 and 65535')
    host = '127.0.0.1'
    if args.lan:
        try:
            network = lan.LocalNetwork(lan.select_interface(args.lan), port)
        except ValueError as exc:
            parser.error(str(exc))
        host = network.hosts
        app = make_app(network)
        print(f'Devices in the same Wi-Fi can open {network.origin}/ . Press Ctrl+C to stop.')
    app['forgiving'] = True
    for notice in (art_notice(), arena_notice(BUNDLE)):
        if notice:
            print(notice, flush=True)
    web.run_app(app, host=host, port=port, access_log=None, handle_signals=True)
