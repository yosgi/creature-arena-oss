"""Optional LAN transport for an existing, authenticated WebSocket seat."""
import asyncio
from ipaddress import ip_address
import json
import logging
import re
import time

from i18n.catalog import SOURCE


class DirectHost:
    """Advertise only a random, link-local name to the browser. No STUN/TURN."""

    def __init__(self):
        self.mdns = None
        self.enabled = False
        self.peers = set()

    async def start(self):
        try:
            from transport import lan
            from aioice.mdns import create_mdns_hostname, create_mdns_protocol
            import aiortc  # Load the optional transport before enabling the UI.
            self.interface = lan.select_interface()
            self.name = create_mdns_hostname()
            self.mdns = await create_mdns_protocol()
            await self.mdns.publish(self.name, str(self.interface.ip))
        except (ImportError, OSError, ValueError) as exc:
            logging.info("LAN acceleration unavailable: %s", exc)
            return
        self.enabled = True

    async def close(self):
        self.enabled = False
        await asyncio.gather(*(peer.close() for peer in list(self.peers)))
        if self.mdns:
            await self.mdns.close()

    def local(self, pc):
        # We accept no remote candidates in signaling. Every address here
        # came from an authenticated connectivity check received by the host.
        peers = pc.sctp.transport.transport.getRemoteCandidates()
        return bool(peers) and all(ip_address(c.ip) in self.interface.network for c in peers)

    def answer(self, sdp):
        rows = []
        found = False
        for line in sdp.splitlines():
            if line.startswith('c='):
                line = 'c=IN IP4 0.0.0.0'
            if line.startswith('a=candidate:'):
                fields = line.split()
                if fields[4] != str(self.interface.ip) or fields[7] != 'host':
                    continue
                fields[0], fields[4] = 'a=candidate:1', self.name
                line = ' '.join(fields)
                found = True
            rows.append(line)
        if not found:
            raise ValueError('No local candidate')
        return '\r\n'.join(rows) + '\r\n'


def data_offer(sdp):
    """Only negotiate a single data channel. Never dial client-supplied addresses."""
    if not isinstance(sdp, str) or len(sdp) > 960:
        raise ValueError('Invalid offer')
    if not re.search(r'^m=application \d+ UDP/DTLS/SCTP webrtc-datachannel\r?$', sdp, re.M):
        raise ValueError('Expected a data channel')
    if sum(row.startswith('m=') for row in sdp.splitlines()) != 1:
        raise ValueError('Unexpected media')
    # Reconstruct a minimal offer so no candidate, media or server address
    # from an untrusted browser can enter the ICE agent.
    def field(prefix, pattern):
        value = re.search(r'^a=' + prefix + '(' + pattern + r')\r?$', sdp, re.M)
        if not value:
            raise ValueError('Missing ' + prefix)
        return value[1]
    mid = field('mid:', r'[\w-]{1,32}')
    user = field('ice-ufrag:', r'[a-zA-Z0-9+/]{4,64}')
    password = field('ice-pwd:', r'[a-zA-Z0-9+/]{22,128}')
    digest = field('fingerprint:sha-256 ', r'(?:[0-9a-fA-F]{2}:){31}[0-9a-fA-F]{2}')
    port = field('sctp-port:', r'[0-9]{1,5}')
    return '\r\n'.join([
        'v=0', 'o=- 1 1 IN IP4 0.0.0.0', 's=-', 't=0 0', 'a=group:BUNDLE ' + mid,
        'm=application 9 UDP/DTLS/SCTP webrtc-datachannel', 'c=IN IP4 0.0.0.0',
        'a=mid:' + mid, 'a=ice-ufrag:' + user, 'a=ice-pwd:' + password,
        'a=fingerprint:sha-256 ' + digest, 'a=setup:actpass', 'a=sctp-port:' + port, '',
    ])


class Seat:
    """The socket owns the seat for its entire lifetime, including handovers."""

    def __init__(self, ws, host, room, index, language=SOURCE):
        self.ws, self.host, self.room, self.index = ws, host, room, index
        self.language = language
        self.pc = self.channel = self.expiry = None
        self.serial = self.ack = self.count = 0
        self.since = time.monotonic()
        self.attempted = False

    @property
    def closed(self):
        return self.ws.closed

    def current(self):
        return not self.closed and self.room.clients[self.index] is self

    def switch(self, channel):
        self.channel = channel
        if self.current():
            self.room.latest[self.index] = None
            self.room.change = True

    def fallback(self):
        if self.expiry:
            self.expiry.cancel()
            self.expiry = None
        if self.channel:
            self.switch(None)
        pc, self.pc = self.pc, None
        if pc:
            task = asyncio.create_task(pc.close())
            task.add_done_callback(lambda _: self.host.peers.discard(pc))

    async def close(self, **kwargs):
        self.fallback()
        await self.ws.close(**kwargs)

    def decode(self, message):
        if not self.current() or not isinstance(message, str) or len(message.encode()) > 1024:
            raise ValueError('Bad packet')
        now = time.monotonic()
        if now - self.since > 1:
            self.since, self.count = now, 0
        self.count += 1
        if self.count > 45:
            raise ValueError('Too many packets')
        obj = json.loads(message)
        if not isinstance(obj, dict):
            raise ValueError('Bad packet')
        return obj

    def action(self, obj):
        # A handover can replay unconfirmed input on the other route.
        if 'seq' in obj:
            seq = obj['seq']
            if type(seq) is not int or seq != self.ack + 1:
                return
            self.ack = seq
        self.room.act(self.index, obj)

    async def receive(self, message):
        obj = self.decode(message)
        if 'offer' in obj:
            if self.host and self.host.enabled and not self.attempted and len(self.host.peers) < 24:
                self.attempted = True
                try:
                    answer = await asyncio.wait_for(self.negotiate(obj['offer']), 4)
                    if self.current() and self.pc:
                        await self.ws.send_json({'answer': answer})
                except Exception:
                    logging.debug('LAN negotiation failed', exc_info=True)
                    self.fallback()
            return
        if obj.get('direct') == 'off':
            self.fallback()
            self.room.change = True
            return
        self.action(obj)

    async def negotiate(self, offer):
        from aiortc import RTCPeerConnection, RTCConfiguration, RTCSessionDescription
        sdp = data_offer(offer)
        pc = self.pc = RTCPeerConnection(RTCConfiguration(iceServers=[]))
        self.host.peers.add(pc)
        self.expiry = asyncio.get_running_loop().call_later(10, self.fallback)

        @pc.on('connectionstatechange')
        def changed():
            if self.pc is pc and pc.connectionState in ('closed', 'failed'):
                self.fallback()

        @pc.on('datachannel')
        def opened(channel):
            if (self.pc is not pc or not self.current() or channel.label != 'town'
                    or not channel.ordered or self.channel or not self.host.local(pc)):
                channel.close()
                return
            self.expiry.cancel()
            self.switch(channel)

            @channel.on('close')
            def ended():
                if self.channel is channel:
                    self.fallback()

            @channel.on('message')
            def incoming(message):
                if self.channel is not channel:
                    return
                try:
                    obj = self.decode(message)
                    if obj.get('direct') == 'ping':
                        channel.send('{"direct":"pong"}')
                    else:
                        self.action(obj)
                except (ValueError, RecursionError):
                    self.fallback()

        await pc.setRemoteDescription(RTCSessionDescription(sdp=sdp, type='offer'))
        await pc.setLocalDescription(await pc.createAnswer())
        return self.host.answer(pc.localDescription.sdp)

    async def send_json(self, obj):
        if self.host and self.host.enabled:
            self.serial += 1
            obj.update(serial=self.serial, ack=self.ack,
                       localSeats=[bool(c and c.channel) for c in self.room.clients])
        if self.channel:
            packet = json.dumps(obj, ensure_ascii=False, separators=(',', ':'))
            if (self.channel.readyState == 'open' and self.channel.bufferedAmount < 262144
                    and len(packet.encode()) < 64000):
                self.channel.send(packet)
                return
            self.fallback()
            obj['localSeats'][self.index] = False
        await self.ws.send_json(obj)
