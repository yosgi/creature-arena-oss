"""The photo album of a local game: pictures taken while playing, kept beside the saves.

Only the page on this computer may use it. A hosted server and guests on the same Wi-Fi get no
album here; their pages keep pictures in the browser (web/game/album_store.js).
"""
import asyncio
from datetime import datetime, timezone
import json
import logging
import os
from pathlib import Path
import re
import secrets
import shutil
import struct
import sys

from aiohttp import web

NAME = re.compile(r'\d{8}T\d{9}Z-[0-9a-f]{8}')
MAX_PHOTOS = 500
MAX_TOTAL = 600*1024*1024
MAX_PHOTO = 8*1024*1024
MAX_THUMB = 120*1024
MAX_META = 1024
MIN_FREE = 200*1024*1024  # never fill the disk the saves are on
UPLOAD_SECONDS = 30
PROXIED = ('Forwarded', 'X-Forwarded-For', 'X-Real-IP', 'CF-Connecting-IP')
HEADERS = {'X-Content-Type-Options': 'nosniff', 'Cross-Origin-Resource-Policy': 'same-origin',
           'Referrer-Policy': 'no-referrer', 'X-Robots-Tag': 'noindex'}


class PhotoError(Exception):
    """A refused picture. code is what the page turns into a sentence."""
    def __init__(self, status, code):
        super().__init__(code)
        self.status, self.code = status, code


def jpeg_size(data):
    """(width, height) of a complete JPEG, or None for anything else."""
    if data[:3] != b'\xff\xd8\xff' or data[-2:] != b'\xff\xd9':
        return None
    at = 2
    while at+9 < len(data):
        if data[at] != 0xff:
            return None
        kind, length = data[at+1], int.from_bytes(data[at+2:at+4], 'big')
        if kind in (0xc0, 0xc1, 0xc2):
            height, width = struct.unpack('>HH', data[at+5:at+9])
            return width, height
        if kind == 0xda or length < 2:
            return None
        at += 2+length
    return None


def check_picture(data, most, side):
    size = jpeg_size(data)
    if not size:
        raise PhotoError(400, 'bad')
    if len(data) > most or max(size) > side:
        raise PhotoError(413, 'big')
    if min(size) < 16:
        raise PhotoError(400, 'bad')
    return size


def plain(value, most):
    """One short line of text without control characters."""
    if not isinstance(value, str):
        raise PhotoError(400, 'bad')
    return ' '.join(''.join(c if c.isprintable() else ' ' for c in value).split())[:most]


def unpack(body):
    """Body: length of the facts and of the thumbnail (4 bytes each), facts as JSON, both JPEGs."""
    if len(body) < 8:
        raise PhotoError(400, 'bad')
    facts, thumb = struct.unpack('>II', body[:8])
    if facts > MAX_META or thumb > MAX_THUMB:
        raise PhotoError(413, 'big')
    if 8+facts+thumb >= len(body):
        raise PhotoError(400, 'bad')
    try:
        meta = json.loads(body[8:8+facts].decode())
    except (ValueError, RecursionError):
        raise PhotoError(400, 'bad') from None
    if not isinstance(meta, dict) or not isinstance(meta.get('names'), list) or len(meta['names']) > 2:
        raise PhotoError(400, 'bad')
    meta = dict(place=plain(meta.get('place'), 60), names=[plain(n, 24) for n in meta['names']])
    return meta, body[8+facts:8+facts+thumb], body[8+facts+thumb:]


class Album:
    def __init__(self, root, now=lambda: datetime.now(timezone.utc)):
        self.root, self.now = Path(root), now
        self.lock = asyncio.Lock()

    def names(self):
        return sorted((p.stem for p in self.root.glob('*.jpg') if NAME.fullmatch(p.stem)), reverse=True)

    def path(self, name, thumb=False):
        # fullmatch: the name is the only thing from the request that ever becomes part of a path.
        if not NAME.fullmatch(name):
            raise PhotoError(404, 'missing')
        path = self.root/(name+('.thumb' if thumb else '.jpg'))
        if path.is_symlink() or not path.is_file():
            raise PhotoError(404, 'missing')
        return path

    def list(self):
        out = []
        for name in self.names():
            try:
                facts = json.loads((self.root/(name+'.json')).read_text('utf-8'))
                item = dict(place=str(facts['place']), names=[str(n) for n in facts['names']][:2],
                            w=int(facts['w']), h=int(facts['h']))
            except (OSError, ValueError, KeyError, TypeError):
                item = dict(place='', names=[], w=0, h=0)
            # The time in the name is UTC; the page shows it in UTC+8.
            at = f'{name[:4]}-{name[4:6]}-{name[6:8]}T{name[9:11]}:{name[11:13]}:{name[13:15]}.{name[15:18]}Z'
            out.append(dict(item, id=name, at=at))
        return out

    def save(self, body):
        meta, thumb, photo = unpack(body)
        width, height = check_picture(photo, MAX_PHOTO, 4096)
        check_picture(thumb, MAX_THUMB, 640)
        self.root.mkdir(parents=True, exist_ok=True)
        used = 0
        for path in self.root.iterdir():
            # Left over from a write that was cut off. Only one write runs at a time.
            if path.name.endswith('.tmp'):
                path.unlink(missing_ok=True)
            elif path.is_file():
                used += path.stat().st_size
        if len(self.names()) >= MAX_PHOTOS or used+len(body) > MAX_TOTAL:
            raise PhotoError(409, 'full')
        if shutil.disk_usage(self.root).free < MIN_FREE+len(body):
            raise PhotoError(507, 'disk')
        now = self.now().astimezone(timezone.utc)
        name = f'{now:%Y%m%dT%H%M%S}{now.microsecond//1000:03}Z-{secrets.token_hex(4)}'
        facts = json.dumps(dict(meta, w=width, h=height), ensure_ascii=False).encode()
        # The picture itself comes last: the album only lists what has one.
        made = []
        try:
            for suffix, data in (('.json', facts), ('.thumb', thumb), ('.jpg', photo)):
                tmp, final = self.root/(name+suffix+'.tmp'), self.root/(name+suffix)
                made += [tmp, final]
                tmp.write_bytes(data)
                os.replace(tmp, final)
        except OSError:
            for path in made:
                path.unlink(missing_ok=True)
            raise PhotoError(507, 'disk') from None
        return name

    def delete(self, name):
        path = self.path(name)
        path.unlink()
        for suffix in ('.thumb', '.json'):
            (self.root/(name+suffix)).unlink(missing_ok=True)


def is_local(request):
    """Whether the request comes from a page of this server on this computer.

    The Host check stops other sites that point their own name at 127.0.0.1.
    """
    name = request.transport and request.transport.get_extra_info('sockname')
    if not name or request.remote not in ('127.0.0.1', '::1') or any(h in request.headers for h in PROXIED):
        return False
    return request.host in (f'127.0.0.1:{name[1]}', f'localhost:{name[1]}')


def guard(handler):
    async def checked(request):
        origin, site = request.headers.get('Origin'), request.headers.get('Sec-Fetch-Site')
        own = 'http://'+request.host
        writes = request.method != 'GET'
        if (not is_local(request) or site not in (None, 'same-origin', 'none')
            or (origin != own if writes else origin not in (None, own))):
            raise web.HTTPForbidden()
        try:
            return await handler(request, request.app['album'])
        except PhotoError as exc:
            # The rest of a refused upload is not read, so the connection cannot be used again.
            reply = web.json_response(dict(error=exc.code), status=exc.status, headers=HEADERS)
            if writes:
                reply.force_close()
            return reply
        except OSError:
            logging.exception('photo album')
            return web.json_response(dict(error='disk'), status=507, headers=HEADERS)
    return checked


@guard
async def listing(request, album):
    async with album.lock:
        photos = await asyncio.to_thread(album.list)
    return web.json_response(dict(photos=photos), headers={**HEADERS, 'Cache-Control': 'no-store'})


@guard
async def upload(request, album):
    if request.content_type != 'application/octet-stream':
        raise PhotoError(415, 'bad')
    most = MAX_PHOTO+MAX_THUMB+MAX_META+8
    if (request.content_length or 0) > most:
        raise PhotoError(413, 'big')
    body = bytearray()
    try:
        async with asyncio.timeout(UPLOAD_SECONDS):
            async for chunk in request.content.iter_chunked(65536):
                body += chunk
                if len(body) > most:
                    raise PhotoError(413, 'big')
    except TimeoutError:
        raise PhotoError(408, 'bad') from None
    async with album.lock:
        name = await asyncio.to_thread(album.save, bytes(body))
    return web.json_response(dict(id=name), headers=HEADERS)


@guard
async def picture(request, album):
    name, dot, kind = request.match_info['name'].partition('.')
    if kind not in ('jpg', 'thumb'):
        raise PhotoError(404, 'missing')
    path = album.path(name, kind == 'thumb')
    return web.FileResponse(path, headers={**HEADERS, 'Content-Type': 'image/jpeg',
                                           'Cache-Control': 'private, max-age=86400, immutable'})


@guard
async def remove(request, album):
    async with album.lock:
        await asyncio.to_thread(album.delete, request.match_info['name'])
    return web.json_response(dict(ok=True), headers=HEADERS)


@guard
async def open_folder(request, album):
    if not can_open():
        raise PhotoError(404, 'missing')
    album.root.mkdir(parents=True, exist_ok=True)
    # A fixed program with a fixed folder: nothing from the request is passed on.
    process = await asyncio.create_subprocess_exec('/usr/bin/open', str(album.root))
    await process.wait()
    return web.json_response(dict(ok=process.returncode == 0), headers=HEADERS)


def can_open():
    return sys.platform == 'darwin'


def add_album(app, root):
    app['album'] = Album(root)
    app.router.add_get('/photos', listing)
    app.router.add_post('/photos', upload)
    app.router.add_post('/photos/folder', open_folder)
    app.router.add_get('/photos/{name}', picture)
    app.router.add_delete('/photos/{name}', remove)
