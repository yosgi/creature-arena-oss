"""Transport only. Godot supplies the entire battle, snapshots, events and result."""
import asyncio
import json
from pathlib import Path
import secrets
import os
import sys

PROJECT=Path(__file__).resolve().parents[2]
SLOTS=asyncio.Semaphore(4)


def log_path(name):
    return Path(os.environ.get('PROLOGUE_DATA',PROJECT/'build/prologue-battle'))/('ref-'+name+'.log')


async def spawn(log):
    log.parent.mkdir(parents=True,exist_ok=True)
    return await asyncio.create_subprocess_exec(
        os.environ.get('PROLOGUE_GODOT','godot'),'--headless','--path',str(PROJECT),
        '--log-file',str(log),
        '-s','adventure/battle/referee.gd',stdin=asyncio.subprocess.PIPE,
        stdout=asyncio.subprocess.PIPE,stderr=asyncio.subprocess.DEVNULL,limit=1024*1024)


class Spare:
    """预先启动好的一个裁判进程：Godot 已经启动、项目脚本已经载入，停在 referee.gd 读 stdin 那一步。

    每场对战都要起一个 headless Godot，冷启动到第一帧实测 1.0–2.6 秒，占了野外对战「正在同步双方阵容」的大头；
    用备好的进程只剩 0.3–0.4 秒（建对局 + 第一步模拟）。只备一个，开局拿走后隔几秒再补，免得和刚开的对战抢 CPU。
    只有服务器（server.py 的 run）打开；单元测试里的 Match 照旧冷启动，不会留下多余进程。
    备用进程开服（或上一场开局几秒后）就载入了脚本：改了 referee / 战斗 GDScript 要重启服务器，
    开发时也可以设 PROLOGUE_SPARE=0 关掉，回到每场冷启动。
    服务器异常退出时，备用进程的 stdin 被关掉，referee.gd 读到空内容就自己退出。"""
    REFILL_AFTER = 3

    def __init__(self):
        self.on=False
        self.proc=None
        self.log=None
        self.task=None

    def enable(self):
        if os.environ.get('PROLOGUE_SPARE','1')=='0':return
        self.on=True
        self.refill(0)

    def refill(self,delay=None):
        if delay is None:delay=self.REFILL_AFTER
        if self.on and self.proc is None and (self.task is None or self.task.done()):
            self.task=asyncio.create_task(self.start(delay))

    async def start(self,delay):
        if delay:await asyncio.sleep(delay)
        log=log_path('spare-'+secrets.token_hex(8))
        try:proc=await spawn(log)
        except Exception:
            # 备不上（找不到 Godot 等）就算了：开局时照旧冷启动，那里会报错。
            log.unlink(missing_ok=True)
            return
        if not self.on:
            await self.discard(proc,log)
            return
        self.proc,self.log=proc,log

    def take(self):
        """拿走备用进程（没有或已经退出就返回 (None, None)），并排上下一个。"""
        proc,log=self.proc,self.log
        self.proc=self.log=None
        if proc and proc.returncode is not None:
            log.unlink(missing_ok=True)
            proc=log=None
        self.refill()
        return proc,log

    @staticmethod
    async def discard(proc,log):
        if proc.returncode is None:
            try:proc.terminate()
            except ProcessLookupError:pass
        await proc.wait()
        log.unlink(missing_ok=True)

    async def close(self):
        self.on=False
        if self.task and not self.task.done():
            self.task.cancel()
            await asyncio.gather(self.task,return_exceptions=True)
        if self.proc:
            proc,log=self.proc,self.log
            self.proc=self.log=None
            await self.discard(proc,log)


SPARE=Spare()

class Match:
    def __init__(self,picks,solo,*,opponents,gates):
        self.assist=[False,False]
        self.phase=False
        self.spec=dict(coop=bool(opponents),opponents=opponents,picks=picks,solo=solo,
                       gates=gates)
        self.process=None
        self.id=secrets.token_hex(8)
        self.log=log_path(self.id)
        self.meta=dict(id=self.id,loaded=[False,solo],mounted=[False,solo],count=3)
        self.inbox=[]
        self.frames=None
        self.over=0
        self.winner=''
        self.lock=False
        self.join_party=None
        self.joined=False

    def action(self,i,name,val):
        if name=='load': self.meta['loaded'][i]=True
        elif name=='mount' and val==self.id: self.meta['mounted'][i]=True
        elif name=='card' and self.meta['count']==0 and not self.winner and isinstance(val,dict):
            if len(self.inbox)<14 and isinstance(val.get('target'),dict) and isinstance(val.get('card_id'),str):
                self.inbox.append(dict(seat=i,card=val))

    def close(self):
        if self.process:
            if self.process.returncode is None:
                try:self.process.terminate()
                except ProcessLookupError:pass
            asyncio.create_task(self.reap(self.process))
            self.process=None
            SLOTS.release()

    async def reap(self,proc):
        await proc.wait()
        self.log.unlink(missing_ok=True)

    def write(self,value):
        self.process.stdin.write(json.dumps(value,separators=(',',':'),ensure_ascii=False).encode()+b'\n')

    async def advance(self):
        proc=self.process
        if not proc:
            if SLOTS.locked():return
            await SLOTS.acquire()
            try:
                proc,log=SPARE.take()
                if proc:self.log=log
                else:proc=await spawn(self.log)
                self.process=proc
            except Exception:
                SLOTS.release()
                raise
            self.write(self.spec)
        adding=self.join_party is not None and not self.joined
        if self.frames and not all(self.meta['mounted']) and not adding:return
        if self.frames and self.meta['count']>0 and not adding:
            self.meta['count']=max(0,round(self.meta['count']-.075,3))
            return
        self.write(dict(cards=self.inbox,assist=self.assist,delta=.075 if self.frames and not adding else 0,
                        join=self.join_party if adding else None))
        self.inbox=[]
        await proc.stdin.drain()
        while True:
            raw=await proc.stdout.readline()
            if not raw:raise EOFError('battle child exited')
            if raw.startswith(b'@battle'):break
        reply=json.loads(raw[7:])
        self.phase=reply.get('phase',False)
        self.joined=reply.get('joined',False)
        self.frames=reply['packets']
        for frame in self.frames:frame['id']=self.id
        self.winner=reply['winner']
        if self.winner:self.close()

    async def tick(self):
        if self.winner:self.over+=.075
        elif all(self.meta['loaded']) and not self.lock:
            self.lock=True
            try:
                await asyncio.wait_for(self.advance(),10)
            except (OSError,ValueError,EOFError,asyncio.TimeoutError) as e:
                self.close()
                print('Battle unavailable:',type(e).__name__,file=sys.stderr,flush=True)
                self.winner='error'
                self.over=4
            finally:self.lock=False

    def frame(self,i):
        if i==1 and self.join_party is not None and not self.joined:return None
        return self.frames[i] if self.frames and not self.winner=='error' else None
