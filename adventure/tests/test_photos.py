"""The local photo album: who may use it, what it accepts, its limits, and that pages elsewhere get
nothing (transport/photos.py)."""
import asyncio
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import AsyncMock, patch

from aiohttp.test_utils import TestClient, TestServer

from server import make_app
from transport import photos

START = datetime(2026, 12, 24, 1, 2, 3, 456000, tzinfo=timezone.utc)


def jpeg(width=1280, height=800, fill=200):
    """A JPEG as far as the server looks: header, one filler segment, size, end."""
    return (b'\xff\xd8\xff\xe0'+struct.pack('>H', fill+2)+b'x'*fill
            + b'\xff\xc0'+struct.pack('>HBHHB', 11, 8, height, width, 1)+b'\1\x11\0'
            + b'\xff\xda\0\2'+b'data'+b'\xff\xd9')


def body(meta=None, thumb=None, photo=None):
    facts = json.dumps({'place': '白沙滩', 'names': ['小北', '阿南']} if meta is None else meta).encode()
    thumb = jpeg(320, 200) if thumb is None else thumb
    photo = jpeg() if photo is None else photo
    return struct.pack('>II', len(facts), len(thumb))+facts+thumb+photo


class AlbumTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)/'photos'
        app = make_app()
        self.album = app['album'] = photos.Album(self.root, self.clock)
        self.time = START
        self.client = TestClient(TestServer(app, host='127.0.0.1'))
        await self.client.start_server()
        self.addAsyncCleanup(self.client.close)
        self.own = {'Origin': str(self.client.make_url('/')).rstrip('/'), 'Sec-Fetch-Site': 'same-origin'}

    def clock(self):
        self.time += timedelta(seconds=1)
        return self.time

    async def post(self, data=None, headers=None, path='/photos'):
        reply = await self.client.post(path, data=body() if data is None else data,
                                       headers={**self.own, 'Content-Type': 'application/octet-stream', **(headers or {})})
        return reply.status, await reply.json() if reply.content_type == 'application/json' else None

    async def list(self):
        return (await (await self.client.get('/photos')).json())['photos']

    async def test_save_list_view_delete(self):
        status, first = await self.post()
        self.assertEqual(200, status)
        _, second = await self.post(body({'place': '枫桥镇', 'names': ['A', 'B'], 'path': '../../x'}))
        found = await self.list()
        self.assertEqual([second['id'], first['id']], [p['id'] for p in found])
        self.assertEqual({'id': first['id'], 'at': '2026-12-24T01:02:04.456Z', 'place': '白沙滩',
                          'names': ['小北', '阿南'], 'w': 1280, 'h': 800}, found[1])
        for suffix, data in (('.jpg', jpeg()), ('.thumb', jpeg(320, 200))):
            reply = await self.client.get('/photos/'+first['id']+suffix)
            self.assertEqual((200, data, 'image/jpeg', 'nosniff', 'same-origin'), (
                reply.status, await reply.read(), reply.content_type, reply.headers['X-Content-Type-Options'],
                reply.headers['Cross-Origin-Resource-Policy']))
        gone = await self.client.delete('/photos/'+first['id'], headers=self.own)
        again = await self.client.delete('/photos/'+first['id'], headers=self.own)
        self.assertEqual((200, 404), (gone.status, again.status))
        self.assertEqual([second['id']], [p['id'] for p in await self.list()])
        self.assertEqual(3, len(list(self.root.iterdir())))

    async def test_only_the_page_on_this_computer(self):
        _, saved = await self.post()
        port = self.client.port
        for headers in ({'Origin': 'http://evil.example'}, {'Origin': ''}, {'Origin': 'null'}, {'Host': 'evil.example:%d' % port},
                        {'Host': '127.0.0.1:1'}, {'X-Forwarded-For': '1.2.3.4'}, {'CF-Connecting-IP': '1.2.3.4'},
                        {'Sec-Fetch-Site': 'cross-site'}, {'Sec-Fetch-Site': 'same-site'}):
            with self.subTest(headers):
                self.assertEqual(403, (await self.post(headers=headers))[0])
                reply = await self.client.delete('/photos/'+saved['id'], headers={**self.own, **headers})
                self.assertEqual(403, reply.status)
        for headers in ({'Host': 'evil.example'}, {'Sec-Fetch-Site': 'cross-site'}, {'Origin': 'http://evil.example'}):
            for path in ('/photos', '/photos/'+saved['id']+'.jpg'):
                self.assertEqual(403, (await self.client.get(path, headers=headers)).status)
        # No Origin at all, as from a program that is not the page.
        self.assertEqual(403, (await self.client.post('/photos', data=body())).status)
        with patch('transport.photos.is_local', return_value=False):  # a guest in the same Wi-Fi
            self.assertEqual(403, (await self.post())[0])
            self.assertNotIn('photos', await (await self.client.get('/info')).json())
        self.assertIn((await (await self.client.get('/info')).json())['photos'], ('folder', 'files'))
        self.assertEqual(1, len(await self.list()))

    async def test_a_tall_picture_is_kept(self):
        for thumb, status in (((221, 480), 200), ((320, 693), 413)):  # what a phone held upright sends, and what it once sent
            self.assertEqual(status, (await self.post(body(thumb=jpeg(*thumb), photo=jpeg(603, 1277))))[0])
        self.assertEqual([(603, 1277)], [(p['w'], p['h']) for p in await self.list()])

    async def test_bad_pictures_are_refused(self):
        good = body()
        png = b'\x89PNG\r\n\x1a\n'+b'0'*400
        for data, status in (
                (b'', 400), (b'abc', 400), (good[:40], 400), (good[:-2], 400), (body(photo=png), 400), (body(thumb=png), 400),
                (body(photo=b'<html><script>1</script>'), 400), (body(photo=jpeg(9000, 100)), 413), (body(photo=jpeg(4, 4)), 400),
                (body(thumb=jpeg(1000, 700)), 413), (body(photo=jpeg(100, 100, 60000)[:-1]), 400),
                (struct.pack('>II', 2**31, 5)+b'{}', 413), (struct.pack('>II', 4, 2)+b'nullab'+jpeg(), 400),
                (body(meta=[]), 400), (body(meta={}), 400), (body(meta={'place': 3, 'names': []}), 400),
                (body(meta={'place': 'x', 'names': ['a', 'b', 'c']}), 400), (body(meta={'place': 'x', 'names': [{}]}), 400),
                (body(meta={'place': 'x'*2000, 'names': []}), 413)):
            with self.subTest(data[:30]):
                self.assertEqual(status, (await self.post(data))[0])
        self.assertEqual(415, (await self.post(headers={'Content-Type': 'text/plain'}))[0])
        self.assertEqual([], await self.list())
        self.assertFalse(self.root.exists() and list(self.root.iterdir()))

    async def test_too_large_uploads_stop(self):
        with patch('transport.photos.MAX_PHOTO', 30000), patch('transport.photos.MAX_THUMB', 1000):
            self.assertEqual((413, {'error': 'big'}), await self.post(body(photo=jpeg(100, 100, 30500))))
            async def endless():
                for _ in range(10):
                    yield b'0'*10000
            try:
                status = (await self.post(endless()))[0]
            except (ConnectionError, OSError):  # closed while still sending
                status = 413
            self.assertEqual(413, status)
        self.assertEqual([], await self.list())

    async def test_names_from_a_request_never_leave_the_folder(self):
        await self.post()
        (self.root.parent/'save.jpg').write_bytes(b'secret')
        link = self.root/'20260101T000000000Z-00000000.jpg'
        link.symlink_to(self.root.parent/'save.jpg')
        for name in ('../save.jpg', '..%2Fsave.jpg', '%2e%2e%2fsave.jpg', 'save.jpg', '.jpg', link.name,
                     '20260101T000000000Z-0000000G.jpg', '20260101T000000000Z-00000001.json', '20261224T010204456Z-00000000.jpg%00'):
            with self.subTest(name):
                reply = await self.client.get('/photos/'+name)
                self.assertEqual(404, reply.status)
                self.assertNotIn(b'secret', await reply.read())
        for name in ('..%2Fsave', '..', '*'):
            self.assertIn((await self.client.delete('/photos/'+name, headers=self.own)).status, (404, 405))
        self.assertTrue((self.root.parent/'save.jpg').exists())

    async def test_text_is_cleaned(self):
        await self.post(body({'place': ' a\n\x00b\u202e'+'长'*99, 'names': ['<b>x</b>', 'n'*90]}))
        item = (await self.list())[0]
        self.assertEqual(('a b '+'长'*99)[:60], item['place'])
        self.assertEqual(['<b>x</b>', 'n'*24], item['names'])

    async def test_limits_hold_for_uploads_at_the_same_time(self):
        with patch('transport.photos.MAX_PHOTOS', 3):
            replies = await asyncio.gather(*[self.post() for _ in range(6)])
        self.assertEqual([200]*3+[409]*3, sorted(r[0] for r in replies))
        self.assertIn({'error': 'full'}, [r[1] for r in replies])
        self.assertEqual(3, len(await self.list()))
        with patch('transport.photos.MAX_TOTAL', 2000):
            self.assertEqual((409, {'error': 'full'}), await self.post())
        with patch('transport.photos.shutil.disk_usage', return_value=type('Disk', (), {'free': 5})):
            self.assertEqual((507, {'error': 'disk'}), await self.post())

    async def test_a_failed_write_leaves_nothing(self):
        await self.post()
        before = sorted(self.root.iterdir())
        real = Path.write_bytes
        def broken(path, data):
            if path.name.endswith('.jpg.tmp'):
                raise OSError('disk full')
            return real(path, data)
        with patch.object(Path, 'write_bytes', broken):
            self.assertEqual((507, {'error': 'disk'}), await self.post())
        self.assertEqual(before, sorted(self.root.iterdir()))
        # What a crash in the middle leaves behind goes with the next picture.
        (self.root/'20260101T000000000Z-00000000.jpg.tmp').write_bytes(b'half')
        await self.post()
        self.assertFalse(list(self.root.glob('*.tmp')))

    async def test_damaged_facts_do_not_hide_the_album(self):
        _, saved = await self.post()
        (self.root/(saved['id']+'.json')).write_text('{')
        item = (await self.list())[0]
        self.assertEqual(('', []), (item['place'], item['names']))

    async def test_open_folder_runs_one_fixed_command(self):
        with patch('transport.photos.can_open', return_value=True), \
                patch('transport.photos.asyncio.create_subprocess_exec', new=AsyncMock()) as run:
            run.return_value.returncode = 0
            self.assertEqual((200, {'ok': True}), await self.post(b'/etc', path='/photos/folder'))
            run.assert_called_once_with('/usr/bin/open', str(self.root))
            self.assertEqual(403, (await self.post(headers={'Origin': 'http://evil.example'}, path='/photos/folder'))[0])
        with patch('transport.photos.can_open', return_value=False):
            self.assertEqual(404, (await self.post(path='/photos/folder'))[0])


if __name__ == '__main__':
    unittest.main()
