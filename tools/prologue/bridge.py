"""Transport only. Godot supplies the entire battle, snapshots, events and result."""
import asyncio
import json
from pathlib import Path
import secrets
import os
import sys

PROJECT=Path(__file__).resolve().parents[2]
SLOTS=asyncio.Semaphore(4)

class Match:
    def __init__(self,picks,solo,*,opponents,gates):
        self.assist=[False,False]
        self.phase=False
        self.spec=dict(coop=bool(opponents),opponents=opponents,picks=picks,solo=solo,
                       gates=gates)
        self.process=None
        self.id=secrets.token_hex(8)
        self.log=Path(os.environ.get('PROLOGUE_DATA',PROJECT/'build/prologue-battle'))/('ref-'+self.id+'.log')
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
                self.log.parent.mkdir(parents=True,exist_ok=True)
                proc=self.process=await asyncio.create_subprocess_exec(
                    os.environ.get('PROLOGUE_GODOT','godot'),'--headless','--path',str(PROJECT),
                    '--log-file',str(self.log),
                    '-s','tools/prologue/referee.gd',stdin=asyncio.subprocess.PIPE,
                    stdout=asyncio.subprocess.PIPE,stderr=asyncio.subprocess.DEVNULL,limit=1024*1024)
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
