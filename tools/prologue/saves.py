"""Versioned room checkpoints. No peer messages, pipes or in-progress simulations on disk."""
import hashlib
import logging
import json
import os
from pathlib import Path
import secrets
import gzip
from bridge import PROJECT
from wild import Field
from field_data import DOWN_SECONDS
from trials import Trial
from session import Adventure
from story import stage
from life import Resident,PEOPLE
from regions import OUTDOORS,TOWN
from signs import migrate_signs


def directory(lan=False):
    return Path(os.environ.get('PROLOGUE_DATA',PROJECT/'build/prologue-saves'))/('lan' if lan else 'world')


def digest(key):
    return hashlib.sha256(key.encode()).hexdigest() if key else None


def snapshot(r):
    f=r.game.field
    a=f.life
    monsters=list(f.wild.values())+[b.target for b in f.fights if b and not isinstance(b,Trial)]
    return dict(version=1,keys=r.saved_keys or [digest(k) for k in r.tokens],solo=f.solo,players=f.players,
        data={k:getattr(f,k) for k in ('now','serial','books','party','flags','log','stats','seen',
             'visited','markers','next_ai','respawn','build_at','quiet_at','cooldown')},
        life={k:getattr(a,k) for k in ('coins','bags','sprint','offset')},
        found=sorted(a.found),finds=[sorted(s) for s in f.finds],signs=[sorted(s) for s in f.signs],monsters=monsters,
        harvest=[[list(k),v] for k,v in f.harvest.items() if v>f.now],
        # 场景技能：各自砍掉的树、打碎的石头，共享的推开的石头（skills.py）。
        skills=f.skill_state())


def checkpoint(r):
    if not r.path or not r.game.field:return
    path=r.path
    path.parent.mkdir(parents=True,exist_ok=True,mode=0o700)
    payload=json.dumps(snapshot(r),ensure_ascii=False,separators=(',',':')).encode()
    tmp=path.with_suffix('.tmp')
    with tmp.open('wb') as out:out.write(gzip.compress(payload,compresslevel=1))
    os.replace(tmp,path)


def restore(r,key):
    if not isinstance(key,str) or not key:return False
    v=json.loads(gzip.decompress(r.path.read_bytes()))
    if v['version']!=1 or digest(key) not in v['keys']:return False
    g=Adventure()
    g.explore=True
    g.solo=v['solo']
    g.go(stage('pick'))
    g.players=v['players']
    for i,p in enumerate(g.players):
        p.update(battling=False,moving=False)
        # 旧存档没有「一直跑」。
        p.setdefault('run',False)
        g.books[i].earn([p['partner']],0)
    g.kind='field'
    g.scene=dict(kind='field')
    g.ready=[False,False]
    # Construct the field without altering the checkpoint's two positions.
    first=[dict(p) for p in g.players]
    f=g.field=Field(g.players,g.solo)
    for i,p in enumerate(g.players):p.update(first[i])
    for k,x in v['data'].items():setattr(f,k,x)
    for k,x in v['life'].items():setattr(f.life,k,x)
    f.life.found=set(v['found'])
    f.finds=list(map(set,v['finds']))
    f.harvest={tuple(k):t for k,t in v['harvest']}
    # 路牌：旧存档没有这一项，按去过的区域补发；潮汐镇总是解锁。
    if isinstance(v.get('signs'),list):
        f.signs=[{z for z in (s if isinstance(s,list) else []) if type(z) is int and 0<=z<OUTDOORS}|{TOWN} for s in v['signs']][:2]
        f.signs+=[{TOWN} for _ in range(2-len(f.signs))]
    else:
        f.signs=migrate_signs(f.visited,f.finds,f.seen)
    # 旧存档没有 skills：障碍都在原位。
    f.load_skills(v.get('skills'))
    try:
        f.unstick()
    except Exception:
        logging.exception('unstick after restore failed')
    f.wild.clear()
    for group in f.local:group.clear()
    for m in v['monsters']:
        # 旧存档里还有树果字段（fed/bonus），也没有趴下字段：读档时迁移，免得主循环因缺键崩掉。
        for old in ('fed','bonus','food'):m.pop(old,None)
        m.setdefault('down',0)
        m.setdefault('down_by',None)
        m.setdefault('emote',0)
        f.wild[m['id']]=f.local[m['region']][m['id']]=m
    # 结算画面不存档：读档后趴着的伙伴直接进入 20 秒倒计时，不再等满 DOWN_HOLD。
    for m in f.wild.values():
        if m['down']>f.now:m['down']=m['next']=min(m['down'],f.now+DOWN_SECONDS)
    f.downed={m['id'] for m in f.wild.values() if m['down']>f.now}
    for bag in f.life.bags:
        bag.pop('special',None)
        bag.pop('autoSweet',None)
    f.last_refresh=f.now
    f.sky_step=-1
    f.start_weather()
    f.life.residents=[Resident(n,f.now,f.life.night(f.now)) for n in range(len(PEOPLE))]
    r.game=g
    r.saved_keys=v['keys']
    # Non-None sentinel reserves the other seat until its owner returns.
    r.tokens=[secrets.token_urlsafe(24) if h else None for h in v['keys']]
    r.tokens[v['keys'].index(digest(key))]=key
    return True
