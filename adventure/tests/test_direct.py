"""Transport and seat boundaries independent of a particular Wi-Fi adapter."""
import json
import unittest
from ipaddress import IPv4Interface
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

from rooms.room import Room
from transport.direct import DirectHost, Seat, data_offer


class Signaling(unittest.TestCase):
    def test_answer_only_advertises_link_local_name(self):
        host = DirectHost()
        host.name = 'random.local'
        host.interface = IPv4Interface('192.168.1.7/24')
        answer = host.answer(
            'c=IN IP4 10.0.0.2\r\n'
            'a=candidate:a 1 udp 4 10.0.0.2 1200 typ host\r\n'
            'a=candidate:b 1 udp 3 192.168.1.7 1300 typ host\r\n'
            'a=candidate:c 1 udp 2 192.168.1.7 1400 typ srflx\r\n'
        )
        self.assertEqual(
            answer, 'c=IN IP4 0.0.0.0\r\na=candidate:1 1 udp 3 random.local 1300 typ host\r\n')
        with self.assertRaises(ValueError):
            host.answer('c=IN IP4 10.0.0.2')

    def test_remote_settings_only_allow_data_without_dialing(self):
        offer = '\r\n'.join([
            'm=application 9 UDP/DTLS/SCTP webrtc-datachannel', 'a=mid:0',
            'a=ice-ufrag:peer', 'a=ice-pwd:' + 'k' * 24, 'a=sctp-port:5000',
            'a=fingerprint:sha-256 ' + ':'.join(['AB'] * 32),
            'a=candidate:1 1 udp 3 10.0.0.2 1300 typ host', 'a=end-of-candidates', '',
        ])
        result = data_offer(offer)
        self.assertNotIn('10.0.0.2', result)
        self.assertNotIn('candidate', result)
        with self.assertRaises(ValueError):
            data_offer(offer + 'm=video 9 RTP/AVP 96\r\n')
        with self.assertRaises(ValueError):
            data_offer(None)

    def test_reject_other_networks(self):
        host = DirectHost()
        host.interface = IPv4Interface('192.168.1.7/24')
        pc = Mock()
        lookup = pc.sctp.transport.transport.getRemoteCandidates
        for ips, expected in [([], False), (['192.168.1.5'], True),
                              (['192.168.1.5', '192.168.2.5'], False), (['::1'], False)]:
            lookup.return_value = [SimpleNamespace(ip=ip) for ip in ips]
            self.assertEqual(host.local(pc), expected)


class Handover(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.room = Room()
        self.ws = SimpleNamespace(closed=False, send_json=AsyncMock())
        self.link = self.room.clients[0] = Seat(self.ws, SimpleNamespace(enabled=True), self.room,
                                                0)
        self.pipe = Mock(readyState='open', bufferedAmount=0)

    async def test_route_change_replays_once_and_sends_full_snapshot(self):
        self.room.act = Mock()
        first = dict(seq=1, action='card')
        self.link.action(first)
        self.link.switch(self.pipe)
        self.link.action(first)
        await self.link.send_json({})
        self.assertEqual(json.loads(self.pipe.send.call_args.args[0]),
                         dict(serial=1, ack=1, localSeats=[True, False]))
        self.ws.send_json.assert_not_called()
        self.room.latest[0] = {'battle': 2}
        await self.link.receive('{"direct":"off"}')
        self.assertIsNone(self.room.latest[0])
        await self.link.receive(json.dumps(first))
        self.room.act.assert_called_once_with(0, first)
        await self.link.receive('{"seq":2,"action":"ok"}')
        await self.link.send_json({})
        self.ws.send_json.assert_awaited_once_with(dict(serial=2, ack=2, localSeats=[False, False]))

    async def test_congestion_falls_back_on_same_seat(self):
        self.link.switch(self.pipe)
        self.pipe.bufferedAmount = 500000
        await self.link.send_json({'frame': 1})
        self.assertTrue(self.link.current())
        self.assertIsNone(self.link.channel)
        self.ws.send_json.assert_awaited_once_with(dict(frame=1, serial=1, ack=0,
                                                        localSeats=[False, False]))

    async def test_old_seat_cannot_act_after_reconnect(self):
        self.room.clients[0] = None
        with self.assertRaises(ValueError):
            await self.link.receive('{"seq":1,"action":"ok"}')


if __name__ == '__main__':
    unittest.main()
