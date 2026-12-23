"""Regressions for LAN-only addresses, private invites and independent rooms."""
import unittest
from ipaddress import IPv4Interface
from unittest.mock import patch

from aiohttp.test_utils import TestClient, TestServer

from transport.lan import LocalNetwork

from server import make_app


NETWORK = LocalNetwork(IPv4Interface('192.168.1.8/24'), 8870)
HOST = '127.0.0.1:8870'


class AddressTest(unittest.TestCase):
    def test_lan_listener(self):
        self.assertEqual(NETWORK.hosts, ['127.0.0.1', '192.168.1.8'])
        self.assertTrue(NETWORK.allows('192.168.1.2', '192.168.1.8:8870'))
        self.assertTrue(NETWORK.allows('127.0.0.1', HOST))
        for peer, host in [
            ('192.168.1.2', HOST),
            ('192.168.2.3', '192.168.1.8:8870'),
            ('127.0.0.1', 'example.org:8870'),
            ('192.168.1.2', '192.168.1.8:8868'),
        ]:
            self.assertFalse(NETWORK.allows(peer, host))


class ServerTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.local = TestClient(TestServer(make_app(NETWORK)), headers={'Host': HOST})
        self.regular = TestClient(TestServer(make_app()))
        for client in (self.local, self.regular):
            await client.start_server()
            self.addAsyncCleanup(client.close)

    async def test_lan_metadata_and_proxy(self):
        data = await (await self.local.get('/info')).json()
        self.assertEqual(data['lanOrigin'], NETWORK.origin)
        self.assertNotIn('lanOrigin', await (await self.regular.get('/info')).json())
        for header in [{'Host': 'example.org'}, {'X-Forwarded-For': '192.168.1.7'}]:
            self.assertEqual((await self.local.get('/info', headers=header)).status, 403)

    async def test_invite_and_room_isolation(self):
        host = await self.local.ws_connect('/room', origin='http://' + HOST)
        await host.send_json({'code': ''})
        seat = await host.receive_json(timeout=2)
        code = seat['code']
        path = '/invite/' + code + '.png'
        with patch('transport.lan.invitation_png', return_value=b'QR') as generate:
            qr = await self.local.get(path)
            self.assertEqual(qr.status, 200)
            self.assertEqual(qr.headers['Cache-Control'], 'no-store')
            generate.assert_called_once_with(NETWORK.origin + '/#' + code)
        self.assertEqual((await self.regular.get(path)).status, 404)
        self.assertEqual((await self.local.get('/invite/test.png')).status, 404)
        other = await self.regular.ws_connect(
            '/room', origin=str(self.regular.make_url('/')).rstrip('/'))
        await other.send_json({'code': code})
        self.assertIn('error', await other.receive_json(timeout=2))
        guest = await self.local.ws_connect('/room', origin='http://' + HOST)
        await guest.send_json({'code': code})
        second = await guest.receive_json(timeout=2)
        self.assertEqual(second['seat'], 1)
        self.assertNotEqual(second['key'], seat['key'])
        for ws in (host, guest, other):
            await ws.close()


if __name__ == '__main__':
    unittest.main()
