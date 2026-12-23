"""Private-room playtest server. Only the explicit game files below are served."""
import argparse, asyncio
from collections import Counter
from urllib.parse import urlsplit

from aiohttp import web, WSMsgType
from transport import lan
from transport.direct import DirectHost
from rooms.room import join, leave, loop
from battle import bridge
from transport.resources import FILES, sprites
from transport.build_id import server_build
from creatures.roster import PARTNERS
from field.wild import WORLD
from world.regions import MAPS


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


async def socket(request):
    origin = urlsplit(request.headers.get('Origin', ''))
    if origin.netloc != request.host or origin.scheme not in ('https', 'http'):
        raise web.HTTPForbidden()
    ws = web.WebSocketResponse(heartbeat=16, max_msg_size=1024)
    await ws.prepare(request)
    async def error(reason):
        await ws.send_json(dict(error=reason))
        await ws.close()
        return ws
    try:
        data = await asyncio.wait_for(ws.receive_json(), 8)
    except (ValueError, TypeError, asyncio.TimeoutError):
        return await error('连接超时，请重试')
    seat = await join(request.app, ws, data,
                      request.headers.get('CF-Connecting-IP', request.remote))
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
    if request.path.startswith('/region-'):
        for i, region in enumerate(MAPS):
            if request.path == f'/region-{i}.json':
                return web.json_response(region, headers={'Cache-Control': 'no-cache'})
        raise web.HTTPNotFound()
    if request.path in ('/info', '/info.json'):
        # When info.json is served locally, the client gets this server's build id, so they always
        # match. On Pages package_web.py writes it.
        info = dict(field=WORLD, sprites=sprites, partners=PARTNERS, build=request.app['build'])
        if request.app['lan']:
            info['lanOrigin'] = request.app['lan'].origin
        if request.app['direct'] and request.app['direct'].enabled:
            info['direct'] = True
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


def make_app(network=None, *, direct=False):
    instance = web.Application(client_max_size=2048,
                               middlewares=[lan.local_only] if network else [])
    instance['lan'] = network
    instance['direct'] = DirectHost() if direct and not network else None
    instance['rooms'] = {}
    instance['build'] = server_build(FILES)
    instance['creates'] = Counter()
    instance.cleanup_ctx.append(run)
    instance.router.add_get('/room', socket)
    if network:
        instance.router.add_get('/invite/{code}.png', lan.invitation)
    instance.router.add_get('/{name:.*}', static)
    return instance


app = make_app(direct=True)
if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='潮汐镇 · 自由探索')
    parser.add_argument('--lan', nargs='?', const='auto', metavar='IP',
                        help='开启局域网模式，可指定本机私有 IPv4 地址')
    parser.add_argument('--port', type=int, help='本机默认 8867，局域网默认 8870')
    args = parser.parse_args()
    port = args.port if args.port is not None else (lan.DEFAULT_PORT if args.lan else 8867)
    if not 1024 <= port <= 65535:
        parser.error('端口范围为 1024 至 65535')
    host = '127.0.0.1'
    if args.lan:
        try:
            network = lan.LocalNetwork(lan.select_interface(args.lan), port)
        except ValueError as exc:
            parser.error(str(exc))
        host = network.hosts
        app = make_app(network)
        print(f'同一 Wi-Fi 下的设备可打开 {network.origin}/ ，按 Ctrl+C 停止局域网服务。')
    web.run_app(app, host=host, port=port, access_log=None, handle_signals=True)
