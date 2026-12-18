"""Common room and session lifecycle for the local and hosted transports."""
import asyncio
import secrets
import time
from direct import Seat
from session import Adventure
from trials import Trial
import saves
import logging

alphabet='23456789ABCDEFGHJKLMNPQRSTUVWXYZ'
# 平时每 8 秒存一次；关键时刻（收服、进出门、field.want_save）立即存，但两次存档至少隔 1 秒。
SAVE_EVERY=8
SAVE_GAP=1

class Room:
    def __init__(self):
        self.game=Adventure()
        self.tokens=[None,None]
        self.clients=[None,None]
        self.last=time.monotonic()
        self.change=True
        self.task=None
        self.latest=[None,None]
        self.encounters=[None,None]
        self.absent=None
        self.path=None
        self.saved_keys=None
        self.saved_at=0
        self.save_error=False
        # 关键时刻存档成功的次数。客户端看到它变了就在右上角闪一下存档图标。
        self.save_tick=0
        self.moment=None
        self.clock=time.monotonic

    def save(self,noted=False):
        try:
            saves.checkpoint(self)
            self.save_error=False
            if noted and self.path:self.save_tick+=1
        except OSError:
            logging.exception('Checkpoint failed')
            self.save_error=True
        self.saved_at=self.clock()
        if self.game.field:self.game.field.want_save=False

    def key_moment(self):
        """伙伴册变长（收服、孵蛋）或有人换了区域（进出门、传送）就算关键时刻。"""
        f=self.game.field
        now=(tuple(len(b) for b in f.books),tuple(p['region'] for p in f.players))
        changed=self.moment is not None and now!=self.moment
        self.moment=now
        return changed

    def autosave(self,now=None):
        """主循环每拍调用一次。返回这一拍有没有存档。"""
        f=self.game.field
        if not f:return False
        now=self.clock() if now is None else now
        if self.key_moment():f.want_save=True
        urgent=bool(getattr(f,'want_save',False))
        if now-self.saved_at>=SAVE_EVERY or (urgent and now-self.saved_at>=SAVE_GAP):
            self.save(noted=urgent)
            return True
        return False

    def presence(self):
        if self.game.field:
            self.game.field.set_presence([not on and not self.game.solo for on in self.connected()])

    def connected(self):
        return [c is not None and not c.closed for c in self.clients]

    def can_start_solo(self):
        return self.game.kind=='lobby' and self.tokens[1] is None

    def running(self):
        online=self.connected()
        if self.game.field and not self.game.solo:
            if any(isinstance(f,Trial) and f.duel for f in self.game.field.fights):return all(online)
            return any(online)
        return online[0] and (self.game.solo or online[1])

    def match(self,i):
        field=self.game.field
        if field and field.fights[i]:
            f=field.fights[i]
            return f.game,f.seats.index(i) if isinstance(f,Trial) else 0
        return self.game.fight,i

    def count_matches(self):
        if self.game.field:
            return len({f for f in self.game.field.fights if f})
        return int(bool(self.game.fight))

    def close_matches(self):
        if self.game.fight:
            self.game.fight.close()
        if self.game.field:
            for f in self.game.field.fights:
                if f:
                    f.game.close()

    def step_field(self,active):
        field=self.game.field
        for i,f in enumerate(field.fights):
            if not f or (isinstance(f,Trial) and f.host!=i) or (self.encounters[i] and not self.encounters[i].done()):
                continue
            if active:
                self.encounters[i]=asyncio.create_task(field.advance(i))
            else:
                field.finish(i,f.outcome or 'error')
            self.change=True

    def paused_duel(self):
        field=self.game.field
        if not field or self.game.solo or all(self.connected()):return None
        duel=next((f for f in field.fights if isinstance(f,Trial) and f.duel),None)
        if duel and all(not e or e.done() for e in self.encounters):return duel
        return None

    def end_duel(self,duel,note):
        field=self.game.field
        field.finish_trial(duel,'retreat')
        for seat in duel.seats:field.notice(seat,note)
        self.absent=None
        self.change=True

    def act(self,i,action):
        if not isinstance(action,dict): return
        name=action.get('action')
        duel=self.paused_duel()
        if duel and name=='retreat' and i in duel.seats:
            # The friend dropped out mid-duel. Let the one still here walk away instead of waiting.
            return self.end_duel(duel,'约战已取消，好友断线了。')
        if name=='solo':
            # Seat allocation and this transition run on the same event loop, without an await.
            if i==0 and self.can_start_solo():
                self.game.start_solo(action.get('rev'),action.get('value'))
        elif self.game.kind=='lobby' or (self.match(i)[0] and name in ('load','mount')) or self.running():
            self.game.act(i,action)
            if self.game.field and not self.saved_at:self.save()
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
                    if self.game.field:
                        obj['saved']=bool(self.path and self.saved_at and not self.save_error)
                        obj['saveTick']=self.save_tick
                    match,side=self.match(i)
                    frame=match.frame(side) if match else None
                    if not match:self.latest[i]=None
                    if frame is not None and self.latest[i] is not frame:
                        obj['frame']=frame
                        self.latest[i]=frame
                    await asyncio.wait_for(c.send_json(obj),2)
                except (OSError,asyncio.TimeoutError):
                    if self.clients[i] is c:
                        await c.close()
                except asyncio.CancelledError:
                    raise
                except Exception as e:
                    # One seat's broken view must not stop the other seat's updates (or later broadcasts).
                    # 同一个错误每座位每分钟只记一次完整堆栈，持续出错时不刷屏（评审 E7）。
                    # 按座位、异常类型和最内层出错位置（文件:行）去重，不看消息文本，消息里带 id 也不会刷屏。
                    tb=e.__traceback__
                    while tb and tb.tb_next:tb=tb.tb_next
                    where=(tb.tb_frame.f_code.co_filename,tb.tb_lineno) if tb else None
                    key=(i,type(e).__name__,where)
                    seen=getattr(self,'_view_errors',None)
                    if seen is None:seen=self._view_errors={}
                    now=time.monotonic()
                    for k in [k for k,t in seen.items() if now-t>=VIEW_ERROR_EVERY]:del seen[k]
                    if key not in seen and len(seen)<VIEW_ERROR_KEYS:
                        seen[key]=now
                        logging.exception('Broadcast to seat %d failed',i)

# 同一座位同一错误的完整堆栈最短间隔（秒）。
VIEW_ERROR_EVERY=60
# 一个房间同时记住的不同错误最多这么多种；超出的在间隔内不再记堆栈。
VIEW_ERROR_KEYS=64

# A duel pauses while either rival is offline. The one still online can retreat at once,
# and the duel is called off automatically after this many seconds.
DUEL_WAIT=90


def drop_room(rooms,code,r):
    """把出错的房间从表里摘掉、关掉对战，断开两边的连接（返回要等的关闭协程）。自己再出错也不往外抛。"""
    if rooms.get(code) is r:del rooms[code]
    try:
        if r.task and not r.task.done():r.task.cancel()
        r.close_matches()
    except Exception:
        logging.exception('Closing matches of a failed room')
    closing=[]
    for i,c in enumerate(r.clients):
        # 先把座位清空再断开：leave() 看到座位已经不是自己，就不会再拿坏状态存档。
        r.clients[i]=None
        if c is not None:closing.append(c.close(code=1011))
    return closing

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
            try:
                fast=app['lan'] or any(c and c.channel for c in r.clients)
                if not fast and counter%substeps:continue
                if not any(c is not None for c in r.clients) and now-r.last>6*3600:
                    r.close_matches()
                    del rooms[code]
                    continue
                if r.running() and r.game.field:
                    try:
                        if r.autosave(now):r.change=True
                    except Exception:
                        # 存档出错不能拖垮其他房间。
                        logging.exception('Autosave failed')
                        r.saved_at=now
                if r.running():
                    r.absent=None
                    if r.game.fight:
                        if counter%substeps==0:
                            if not r.task or r.task.done():
                                r.task=asyncio.create_task(r.advance())
                            r.change=True
                    else:
                        r.change |= r.game.tick(dt if fast else .075)
                        if r.game.field and counter%substeps==0:
                            r.step_field(True)
                elif r.game.field and r.count_matches():
                    if r.absent is None:r.absent=now
                    duel=r.paused_duel()
                    if duel and any(r.connected()) and now-r.absent>DUEL_WAIT:
                        r.end_duel(duel,'好友迟迟没有回来，约战取消了。')
                    elif now-r.absent>600:r.step_field(False)
                elif r.game.fight:
                    if r.absent is None:r.absent=now
                    if now-r.absent>600 and r.game.fight.process and not r.game.fight.lock:
                        r.game.fight.close()
                        r.game.go(r.game.index)
                        r.change=True
                if r.change or counter%(100*substeps)==0:
                    r.change=False
                    sends.append(r.broadcast())
            except Exception:
                # 一个房间的 tick 出错不能拖垮全局主循环（评审 E1）：记下堆栈，关掉这个房间，其他房间照常跑。
                # 不存档（出错时的状态可能就是坏的），回到上次自动存档；玩家重连时从存档恢复。
                logging.exception('Room tick failed, closing the room')
                sends.extend(drop_room(rooms,code,r))
        if app.get('report'):
            app['report'](sum(r.count_matches() for r in rooms.values() if r.running()))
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
            if code not in rooms and not (saves.directory(bool(app.get('lan')))/(code+'.gz')).exists():break
        rooms[code]=Room()
        rooms[code].path=saves.directory(bool(app.get('lan')))/(code+'.gz')
        # Old clients may omit chapter or request a retired preview. All new
        # rooms use the field. Rejoining never changes an existing room.
        rooms[code].game.explore=True
    if type(code)!=str or (code not in rooms and (len(code)!=8 or any(c not in alphabet for c in code))):
        return await error('房间不存在或已结束，请核对邀请码')
    if code not in rooms:
        room=Room()
        room.path=saves.directory(bool(app.get('lan')))/(code+'.gz')
        if not room.path.exists() or len(rooms)>=100:return await error('房间不存在或已结束，请核对邀请码')
        try:
            if not saves.restore(room,data.get('key')):return await error('请用原来的设备继续这次冒险')
        except (ValueError,KeyError,IndexError,OSError,EOFError,TypeError,AttributeError):
            # 坏档、未知版本（含比本服务新的存档）都只拒绝这一个房间，不能让异常冒到主循环。
            logging.exception('Restore failed')
            return await error('存档暂时无法读取，请稍后再试')
        rooms[code]=room
    r=rooms[code]
    key=data.get('key')
    if r.saved_keys and isinstance(key,str) and key and saves.digest(key) in r.saved_keys:
        i=r.saved_keys.index(saves.digest(key))
        r.tokens[i]=key
    elif type(key)==str and key in r.tokens:
        i=r.tokens.index(key)
    elif r.game.solo:
        return await error('房主已开始单人冒险，请另建房间')
    elif None in r.tokens:
        i=r.tokens.index(None)
        r.tokens[i]=secrets.token_urlsafe(24)
    else: return await error('房间已满，请使用原设备和浏览器返回')
    previous=r.clients[i]
    seat=r.clients[i]=Seat(ws, app['direct'], r, i)
    r.latest[i]=None
    r.presence()
    match,side=r.match(i)
    if match:
        match.meta['loaded'][side]=False
        match.meta['mounted'][side]=False
    try:
        if previous is not None:await previous.close(code=4000)
        # build：服务端的构建号，客户端拿来和自己的比，不一样就刷新（build_id.py、web/build.js）。
        await ws.send_json(dict(code=code,seat=i,key=r.tokens[i],build=app.get('build','')))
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
        match,side=r.match(i)
        if match:
            match.meta['loaded'][side]=False
            match.meta['mounted'][side]=False
        r.presence()
        if r.game.field:r.save()
        r.last=time.monotonic()
        r.change=True
