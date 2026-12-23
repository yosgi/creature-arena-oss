"""Private IPv4 listeners for local play. No discovery broadcasts or external QR service."""
from aiohttp import web
from dataclasses import dataclass
from io import BytesIO
from ipaddress import IPv4Address, IPv4Interface, IPv4Network
import socket

PRIVATE = tuple(IPv4Network(s) for s in ('10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16'))
DEFAULT_PORT = 8870


def select_interface(address='auto'):
    import psutil

    interfaces = []
    stats = psutil.net_if_stats()
    for name, addresses in psutil.net_if_addrs().items():
        if name not in stats or not stats[name].isup:
            continue
        if (address == 'auto'
            and name.startswith(('utun', 'tun', 'tap', 'wg', 'docker', 'veth', 'br-', 'vmnet'))):
            continue
        for entry in addresses:
            if entry.family != socket.AF_INET or not entry.netmask:
                continue
            interface = IPv4Interface((entry.address, entry.netmask))
            if any(interface.network.subnet_of(block) for block in PRIVATE):
                interfaces.append(interface)
    if address != 'auto':
        interfaces = [item for item in interfaces if str(item.ip) == address]
    if not interfaces:
        raise ValueError('No such private IPv4 address found. Check the Wi-Fi or cable connection.')
    if len(interfaces) > 1:
        choices = ', '.join(str(item.ip) for item in interfaces)
        raise ValueError(f'This computer has several addresses. Choose one with --lan: {choices}')
    return interfaces[0]


@dataclass(frozen=True)
class LocalNetwork:
    interface: IPv4Interface
    port: int

    @property
    def hosts(self):
        return ['127.0.0.1', str(self.interface.ip)]

    @property
    def origin(self):
        return f'http://{self.interface.ip}:{self.port}'

    def allows(self, remote, host):
        try:
            ip = IPv4Address(remote)
        except (ValueError, TypeError):
            return False
        if host in (f'localhost:{self.port}', f'127.0.0.1:{self.port}'):
            return ip.is_loopback
        return host == f'{self.interface.ip}:{self.port}' and ip in self.interface.network


@web.middleware
async def local_only(request, handler):
    network = request.app['lan']
    if (not network.allows(request.remote, request.host)
        or any(h in request.headers for h in ('Forwarded', 'X-Forwarded-For', 'CF-Connecting-IP'))):
        raise web.HTTPForbidden()
    return await handler(request)


def invitation_png(link):
    import qrcode

    image = qrcode.make(link, box_size=6, border=4)
    data = BytesIO()
    image.save(data, format='PNG')
    return data.getvalue()


async def invitation(request):
    code = request.match_info['code']
    if code not in request.app['rooms']:
        raise web.HTTPNotFound()
    link = request.app['lan'].origin + '/#' + code
    return web.Response(body=invitation_png(link), content_type='image/png',
                        headers={'Cache-Control': 'no-store', 'X-Robots-Tag': 'noindex'})
