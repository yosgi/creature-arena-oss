"""Common room and session lifecycle for the local and hosted transports."""
import asyncio
import secrets
import time
from direct import Seat
from growth import Collection
from session import Adventure

alphabet='23456789ABCDEFGHJKLMNPQRSTUVWXYZ'

class Room:
    def __init__(self):
        self.game=Adventure()
        self.tokens=[None,None]
        self.clients=[None,None]
        self.last=time.monotonic()
        self.change=True
        self.task=None
        self.latest=[None,None]
        self.absent=None

    def connected(self):
        return [c is not None and not c.closed for c in self.clients]

    def can_start_solo(self):
        return self.game.kind=='lobby' and self.tokens[1] is None

    def running(self):
        online=self.connected()
        return online[0] and (self.game.solo or online[1])

    def act(self,i,action):
        if not isinstance(action,dict): return
        name=action.get('action')
        if name=='solo':
            # Seat allocation and this transition run on the same event loop, without an await.
            if i==0 and self.can_start_solo():
                self.game.start_solo(action.get('rev'),action.get('value'))
        elif self.game.kind=='lobby' or (self.game.fight and name in ('load','mount')) or self.running():
            self.game.act(i,action)
        self.change=True

    async def advance(self):
        await self.game.advance_match()
        self.change=True

    async def broadcast(self):
        online=self.connected()
        for i,c in enumerate(self.clients):
            if online[i]:
                try:
                    obj=dict(**self.game.view(i),online=online,canSolo=i==0 and self.can_start_solo())
                    frame=self.game.fight.frame(i) if self.game.fight else None
                    if frame is not None and self.latest[i] is not frame:
                        obj['frame']=frame
                        self.latest[i]=frame
                    await asyncio.wait_for(c.send_json(obj),2)
                except (OSError,asyncio.TimeoutError):
                    if self.clients[i] is c:
                        await c.close()

async def loop(app):
    rooms=app['rooms']
    # LAN movement and input acknowledgments run at 40 Hz. The Godot referee
    # expects exactly one 75 ms step, including its countdown and end delay.
    substeps=3 if app['lan'] or (app['direct'] and app['direct'].enabled) else 1
    dt=.075/substeps
    counter=0
    while True:
        await asyncio.sleep(dt)
        now=time.monotonic()
        counter+=1
        if counter%(800*substeps)==0: app['creates'].clear()
        sends=[]
        for code,r in list(rooms.items()):
            fast=app['lan'] or any(c and c.channel for c in r.clients)
            if not fast and counter%substeps:continue
            if not any(c is not None for c in r.clients) and now-r.last>6*3600:
                if r.game.fight:r.game.fight.close()
                del rooms[code]
                continue
            if r.running():
                r.absent=None
                if r.game.fight:
                    if counter%substeps==0:
                        if not r.task or r.task.done():
                            r.task=asyncio.create_task(r.advance())
                        r.change=True
                else:r.change |= r.game.tick(dt if fast else .075)
            elif r.game.fight:
                if r.absent is None:r.absent=now
                if now-r.absent>600 and r.game.fight.process and not r.game.fight.lock:
                    r.game.fight.close()
                    r.game.go(r.game.index)
                    r.change=True
            if r.change or counter%(100*substeps)==0:
                r.change=False
                sends.append(r.broadcast())
        if app.get('report'):
            app['report'](sum(bool(r.game.fight and r.running()) for r in rooms.values()))
        if sends: await asyncio.gather(*sends,return_exceptions=True)


async def join(app,ws,data,ip):
    rooms=app['rooms']
    creates=app['creates']
    async def error(reason):
        await ws.send_json(dict(error=reason))
        await ws.close()
    if not isinstance(data,dict):return await error('连接无效')
    code=data.get('code')
    if code=='':
        if app.get('draining'):return await error('服务正在更新，请稍后再试')
        if len(rooms)>=100 or creates[ip]>=12: return await error('房间繁忙，请稍后再开房')
        creates[ip]+=1
        while True:
            code=''.join(secrets.choice(alphabet) for _ in range(8))
            if code not in rooms:break
        rooms[code]=Room()
    if type(code)!=str or code not in rooms: return await error('房间不存在或已结束，请核对邀请码')
    r=rooms[code]
    key=data.get('key')
    if type(key)==str and key in r.tokens:
        i=r.tokens.index(key)
    elif r.game.solo:
        return await error('房主已开始单人冒险，请另建房间')
    elif None in r.tokens:
        i=r.tokens.index(None)
        r.game.books[i]=Collection(data.get('profile'),app.get('storage'))
        r.tokens[i]=secrets.token_urlsafe(24)
    else: return await error('房间已满，请使用原设备和浏览器返回')
    previous=r.clients[i]
    seat=r.clients[i]=Seat(ws, app['direct'], r, i)
    r.latest[i]=None
    if r.game.fight:
        r.game.fight.meta['loaded'][i]=False
        r.game.fight.meta['mounted'][i]=False
    try:
        if previous is not None:await previous.close(code=4000)
        await ws.send_json(dict(code=code,seat=i,key=r.tokens[i]))
        r.change=True
        return seat
    except BaseException:
        leave(seat)
        raise


def leave(seat):
    r,i=seat.room,seat.index
    seat.fallback()
    if r.clients[i] is seat:
        r.clients[i]=None
        r.game.stop(i)
        if r.game.fight:
            r.game.fight.meta['loaded'][i]=False
            r.game.fight.meta['mounted'][i]=False
        r.last=time.monotonic()
        r.change=True
