"""Versioned room checkpoints. No peer messages, pipes or in-progress simulations on disk."""
import hashlib
import logging
import json
import os
from pathlib import Path
import secrets
import gzip
from battle.bridge import PROJECT
from field.wild import Field, HOOK_STAY
from creatures.field_data import DOWN_SECONDS
from battle.trials import Trial
from rooms.session import Adventure
from activities.life import Resident,PEOPLE
from world.regions import outside,REGION_IDS,Z,OUTDOORS,TOWN,HOME,GATES,ZONES,GYM_ROOMS,MAPS,PASSABLE,center,clear,region_id,region_index
from field.signs import migrate_signs
from activities import shop
from stories.valley import VALLEY,inside as in_village

# 存档格式版本。旧版本读档时按 MIGRATIONS 一级一级升上来（1 → 2 → …），写档总是写最新版。
VERSION=2
# v1 存档里区域整数下标的含义：0..11 是野外（旧 NAMES 顺序），12..21 是室内（旧 ROOMS 顺序）。
# 这张表冻结不改：以后 regions.py 怎么追加区域，v1 的下标都按这里解释。
V1_REGIONS=('mist_pines','north_wind','moonview_cave','red_rock_valley','evergreen_wood','windmill_meadow',
            'ranch','starfall_lake','rocky_shore','tide_town','white_sand','shipwreck_bay',
            'room.lab','room.photo_studio','room.tackle_shop','room.bakery','room.lighthouse',
            'room.windmill','room.herder_hut','room.herbalist','room.wreck_hold','room.miner_shelter')


def remap(v,fn):
    """把存档里所有带区域的字段用 fn 换一遍，返回新字典（不改原对象）。

    fn(old) 返回新值，认不出来返回 None：列表里的项直接丢掉，玩家位置留 None 由读档放回潮汐镇，
    伙伴的初遇地点（area）留 None。字段清单：玩家 region、伙伴册 area、visited、markers、respawn、
    finds、signs、野生个体 region、harvest 的格子。"""
    v=dict(v)
    v['players']=[dict(p,region=fn(p.get('region'))) for p in v.get('players') or []]
    data=v['data']=dict(v.get('data') or {})
    if 'books' in data:
        data['books']=[[dict(m,area=fn(m.get('area'))) for m in book] for book in data['books']]
    if 'visited' in data:
        data['visited']=[[z for z in map(fn,row) if z is not None] for row in data['visited']]
    if 'markers' in data:
        data['markers']=[[fn(m[0]),*m[1:]] if isinstance(m,list) and m and fn(m[0]) is not None else None
                         for m in data['markers']]
    if 'respawn' in data:
        data['respawn']=[[t,fn(z),home] for t,z,home in data['respawn'] if fn(z) is not None]
    for k in ('finds','signs'):
        if isinstance(v.get(k),list):
            v[k]=[[z for z in map(fn,row if isinstance(row,list) else []) if z is not None] for row in v[k]]
    v['monsters']=[dict(m,region=fn(m.get('region'))) for m in v.get('monsters') or [] if fn(m.get('region')) is not None]
    v['harvest']=[[[fn(k[0]),*k[1:]],t] for k,t in v.get('harvest') or [] if fn(k[0]) is not None]
    return v


def v1_region(z):
    return V1_REGIONS[z] if type(z) is int and 0<=z<len(V1_REGIONS) else None


def v1_to_v2(v):
    """v1 → v2：区域整数下标换成稳定 ID；seen 里的 evidence:16 这类键换成 evidence:room.lighthouse。
    队伍、背包、金币、旗标、路牌、场景技能、位置的内容都不变。"""
    v=remap(v,v1_region)
    seen=[]
    for row in v['data'].get('seen') or []:
        out={}
        for k,x in row.items():
            if k.startswith('evidence:') and k[9:].isdigit():
                rid=v1_region(int(k[9:]))
                if rid:k='evidence:'+rid
            out[k]=x
        seen.append(out)
    if 'seen' in v['data']:v['data']['seen']=seen
    v['version']=2
    return v


MIGRATIONS={1:v1_to_v2}


def upgrade(v):
    """按迁移链把任意旧版本升到 VERSION。版本不认识（包括比本服务新的）就报 ValueError。"""
    if not isinstance(v,dict):raise ValueError('save is not an object')
    try:
        while v.get('version')!=VERSION:
            step=MIGRATIONS.get(v.get('version'))
            if not step:raise ValueError('unsupported save version %r'%v.get('version'))
            v=step(v)
    except (TypeError,AttributeError) as e:
        raise ValueError('malformed save') from e
    return v


def encode(v):
    """运行时（整数下标）→ 存档（稳定 ID）。"""
    return remap(v,region_id)


def decode(v):
    """存档（稳定 ID）→ 运行时（按当前区域表生成的整数下标）。"""
    try:
        return remap(v,region_index)
    except (TypeError,AttributeError) as e:
        raise ValueError('malformed save') from e


def directory(lan=False):
    return Path(os.environ.get('PROLOGUE_DATA',PROJECT/'build/prologue-saves'))/('lan' if lan else 'world')


def digest(key):
    return hashlib.sha256(key.encode()).hexdigest() if key else None


def snapshot(r):
    f=r.game.field
    a=f.life
    monsters=list(f.wild.values())+[b.target for b in dict.fromkeys(f.fights) if b and not isinstance(b,Trial)]
    return encode(dict(version=VERSION,gymLayout=2,keys=r.saved_keys or [digest(k) for k in r.tokens],solo=f.solo,players=f.town_saved(),
        data={k:getattr(f,k) for k in ('now','serial','books','party','flags','log','stats','seen',
             'visited','markers','next_ai','respawn','build_at','quiet_at','cooldown','keepsakes',
             # 放生的连放疲劳（release.py）。新加字段，旧存档没有时读成 0；放生标记本身存在伙伴册里（released: true）。
             'release_fatigue','wild_days',
             # 首领和馆主各连输了几次（journey.eased）。新加字段，旧存档没有时从零开始。
             'tries')},
        # effects / wardrobe / deals 是商店追加的字段（shop.py）：旧存档没有时读成默认值，旧服务端读到也只是带着不用。
        # bags 用 saved_bags：还在水里的线用掉的香饵记回去，重启 / 读档丢了线也不白扔（评审 E5）。
        life={k:a.saved_bags() if k=='bags' else getattr(a,k) for k in ('coins','bags','sprint','offset','effects','wardrobe','deals')},
        found=sorted(a.found),finds=[sorted(s) for s in f.finds],signs=[sorted(s) for s in f.signs],monsters=monsters,
        harvest=[[list(k),v] for k,v in f.harvest.items() if v>f.now],
        # 场景技能：各自砍掉的树、打碎的石头，共享的推开的石头（skills.py）。
        skills=f.skill_state(),
        # 旧第一章留下的状态（chapter1.py）：内容已经撤掉，字段原样读写，第五章还要用其中一项。
        chapter1=f.ch1_state(),
        # 第二章剧情（chapter2.py）：栗子的去留、按人保存的两半证据、最后一封信的两页。新加字段，旧存档读成初始状态。
        chapter2=f.ch2_state(),
        # 第三章剧情（chapter3.py）：不肯比赛的陶俑兵（按人）、三方对话（按人）、第二次劲敌战的结果和下一站提示。
        # 同样是新加的字段，旧存档没有时读成初始状态，存档仍是 v2。
        chapter3=f.ch3_state(),
        # 第四章剧情（chapter4.py）：托球日（按人：保管的球数、记号、结果）、雾港规矩、阿岸的徽章、无名者目击。
        # 新加字段，旧存档没有时读成初始状态，存档仍是 v2。
        chapter4=f.ch4_state(),
        # 第五章剧情（chapter5.py）：按人保存的 A / B 线证据、第三次劲敌战、编号 07 的结局、基地出事
        # （incident.egg='taken' 是第八章取回小满的蛋时校验的标记）。新加字段，旧存档读成初始状态，存档仍是 v2。
        chapter5=f.ch5_state(), tideStory=f.tide_state(),
        # 看过哪些地图的标题卡、走到的先后（titles.py）。新加字段，旧存档没有时按去过的区域补。
        titles=f.title_state()))


def clean_tries(raw):
    return {k:min(n,99) for k,n in raw.items() if type(k) is str and type(n) is int and n>0} if isinstance(raw,dict) else {}


def clean_keepsakes(raw):
    """每人一份纪念册：只留带字符串 id / title / text 的页，同一 id 只留第一页。"""
    out=[]
    for row in (raw if isinstance(raw,list) else [])[:2]:
        pages,ids=[],set()
        for page in row if isinstance(row,list) else []:
            if not isinstance(page,dict) or not all(isinstance(page.get(k),str) for k in ('id','title','text')):continue
            if page['id'] in ids:continue
            ids.add(page['id'])
            pages.append(dict(page))
        out.append(pages)
    return out+[[] for _ in range(2-len(out))]


def checkpoint(r):
    if not r.path or not r.game.field:return
    path=r.path
    path.parent.mkdir(parents=True,exist_ok=True,mode=0o700)
    payload=json.dumps(snapshot(r),ensure_ascii=False,separators=(',',':')).encode()
    tmp=path.with_suffix('.tmp')
    with tmp.open('wb') as out:out.write(gzip.compress(payload,compresslevel=1))
    os.replace(tmp,path)


# 重做过的三座（有平面图）由 Field.gym_restore 安排位置。
EXPANDED_GYMS = {Z(r) for r,gym in GYM_ROOMS.items() if 'plan' not in gym}
REMODELED_REGIONS = {TOWN, *(Z(r) for r in ('fog_harbor','clock_district','maple_bridge','ranch','wind_stones','deepwood','thunder_gorge','mist_pines','shipwreck_bay','north_wind','maple_wood','room.homing_tent','room.maple_station'))}

def town_walkable(pos,z=TOWN):
    """旧存档的位置落在新门面上时，换到最近的可走格。"""
    if clear(pos,z):
        return pos
    x,y = pos
    return min((center(u,v) for v,row in enumerate(MAPS[z]['rows'])
                for u,tile in enumerate(row) if tile in PASSABLE),
               key=lambda q: (q[0]-x)**2+(q[1]-y)**2)


def restore(r,key):
    if not isinstance(key,str) or not key:return False
    raw=r.path.read_bytes()
    v=json.loads(gzip.decompress(raw))
    old=v.get('version') if isinstance(v,dict) else None
    v=upgrade(v)
    if digest(key) not in v['keys']:return False
    # 版本号没变、但剧情整个换过（没有 tries 这一项）的，读档时会改写进度，同样先留一份。
    before_story=old==VERSION and 'tries' not in v['data']
    if old!=VERSION or before_story:
        # 第一次读旧版存档：原文件另存一份（.v<版本>.bak），下次存档会写成新版本，出问题还能回滚。
        try:
            backup=r.path.with_name(r.path.name+('.story.bak' if before_story else '.v%s.bak'%old))
            if not backup.exists():
                # 先写临时文件再换名：磁盘写满时不会留下半份、让以后都以为已经备份过。
                tmp=backup.with_name(backup.name+'.tmp')
                try:
                    tmp.write_bytes(raw)
                    os.replace(tmp,backup)
                finally:tmp.unlink(missing_ok=True)
        except OSError:
            logging.exception('Could not back up old save')
    v=decode(v)
    g=Adventure()
    g.solo=v['solo']
    g.revision+=1
    g.players=v['players']
    for p in g.players:
        p.update(battling=False,moving=False)
        # 「一直跑」已经去掉了：旧存档里开着的也一律关掉，读档后照常步速。
        p['run']=False
    g.kind='field'
    # Construct the field without altering the checkpoint's two positions.
    for p in g.players:
        # 区域 ID 已经不在区域表里（不该发生）：放回潮汐镇出生点，免得主循环拿 None 当下标。
        if p.get('region') is None or outside(p['region']) in Field.roadworks:p.update(region=TOWN,pos=list(HOME))
        elif p['region'] in EXPANDED_GYMS:
            if not v.get('gymLayout'):
                # The old single-room floor is now past the staff checkpoints.
                gate=GATES[p['region']][0]
                p['pos']=center(gate['x'],gate['y']-1)
            else:
                p['pos']=town_walkable(p['pos'],p['region'])
        elif p['region'] in REMODELED_REGIONS:p['pos']=town_walkable(p['pos'],p['region'])
    first=[dict(p) for p in g.players]
    f=g.field=Field(g.players,g.solo)
    for i,p in enumerate(g.players):p.update(first[i])
    for k,x in v['data'].items():setattr(f,k,x)
    f.clean_party()
    # 纪念册（v2 追加字段）：旧存档没有，坏数据按空册处理。
    f.keepsakes=clean_keepsakes(v['data'].get('keepsakes'))
    f.tries=clean_tries(v['data'].get('tries'))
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
    f.load_tide_story(v.get('tideStory'))
    if f.tide_story['active']:
        for i in ([0] if f.solo else [0,1]):
            if not f.tide_story['opening'][i] and f.players[i]['region']==TOWN:
                f.tide_open(i, 'tide_opening')
    f.load_ch1(v.get('chapter1'))
    # 旧存档没有 chapter2：栗子还在站台等车，证据都没找。
    f.load_ch2(v.get('chapter2'))
    # 旧存档没有 chapter3：第三章从头开始。
    f.load_ch3(v.get('chapter3'))
    # 旧存档没有 chapter4：第四章从头开始。
    f.load_ch4(v.get('chapter4'))
    # 旧存档没有 chapter5：第五章从头开始。放在 load_ch1 之后：读完会把小满的蛋和基地事件对齐。
    f.load_ch5(v.get('chapter5'))
    f.load_titles(v.get('titles'))
    # 雾松林的旧校舍：旧存档里已经通了放学小路、或耿鬼已经同行的，直接算结局之后。
    f.load_school()
    # 北风山：旧存档接到《断桥》对应的阶段，站在新山谷里的人挪到安全的地方。
    f.north_load()
    # 赤岩谷：旧存档的两种选择、已经收服的九尾换成对应的段落（valley_story.py）。
    f.load_valley()
    # 道馆换过样子（gymLayout 1 → 2）：旧存档里站在屋里的人从门口进；机关走到一半的也回到门口。
    f.gym_restore(v.get('gymLayout',0)<2)
    # 骑乘：旧存档没有 ride；还能接着骑的停在原来的水面上，对不上的由下面的 unstick 送回岸上。
    f.load_mounts()
    f.ch4_release()
    try:
        f.unstick()
    except Exception:
        logging.exception('unstick after restore failed')
    f.wild.clear()
    for group in f.local:group.clear()
    for m in v['monsters']:
        # 野生个体只在野外；坏数据（落在室内的）丢掉，免得主循环按野外表取属性时越界。
        if type(m.get('region')) is not int or not 0<=m['region']<OUTDOORS:continue
        # 钓上岸的伙伴只属于钓它的人：owner 不是 0 / 1（缺失、None、布尔、别的类型、越界）就整只丢掉，
        # 否则视图（m['owner']）和 tick_hooked 的 notice(owner) 会在每次广播、每个 tick 里抛错（评审 E1）。
        # 水里的伙伴不跟着存档走，下次下水再来。
        if m.get('water'):continue
        if m.get('hooked') and not (type(m.get('owner')) is int and m['owner'] in (0,1)):continue
        # 赤岩谷的旧村子里不再有野生伙伴，旧存档里正好在那儿的不放回去。
        if m['region']==VALLEY and in_village(m['pos']):continue
        # 旧存档里还有树果字段（fed/bonus），也没有趴下字段：读档时迁移，免得主循环因缺键崩掉。
        for old in ('fed','bonus','food'):m.pop(old,None)
        m.setdefault('down',0)
        m.setdefault('down_by',None)
        if not isinstance(m.get('down_team'),list):m.pop('down_team',None)
        m.setdefault('emote',0)
        # 枫桥镇改成大城镇后野生伙伴只有几只：旧存档里多出来的不再放回去。
        if len(f.local[m['region']])>=ZONES[m['region']].get('population',999) and not m.get('hooked'):continue
        if m['region'] in REMODELED_REGIONS:
            m['pos']=town_walkable(m['pos'],m['region'])
            m['home']=town_walkable(m['home'],m['region'])
        f.wild[m['id']]=f.local[m['region']][m['id']]=m
    # 结算画面不存档：读档后趴着的伙伴直接进入 20 秒倒计时，不再等满 DOWN_HOLD。
    for m in f.wild.values():
        if m['down']>f.now:m['down']=m['next']=min(m['down'],f.now+DOWN_SECONDS)
    f.downed={m['id'] for m in f.wild.values() if m['down']>f.now}
    # 钓上岸的伙伴随野生个体一起存档（hooked 是跳回水里的时刻）。
    f.hooked={m['id'] for m in f.wild.values() if m.get('hooked')}
    # 读档后重新给它们一段等待时间（存档时可能正在对战，计时早就过了）。
    for m in f.wild.values():
        if m.get('hooked'):m['hooked']=f.now+HOOK_STAY
    # Older saves had no refresh dates. Regenerate each ordinary population on its next visit.
    raw_days = v['data'].get('wild_days', {})
    f.wild_days = ({k:d for k,d in raw_days.items() if k in REGION_IDS[:OUTDOORS] and type(d) is int}
                   if isinstance(raw_days,dict) else {})
    f.serial = max(f.serial, max(f.wild, default=0))
    for bag in f.life.bags:
        bag.pop('special',None)
        bag.pop('autoSweet',None)
    # 商店字段：补默认值、丢坏数据，身上的衣服必须在自己的衣柜里（旧存档一律是原本的样子）。
    shop.clean_save(f)
    f.respawn=[]
    f.last_refresh=f.now
    f.sky_step=-1
    f.start_weather()
    f.life.residents=[Resident(n,f.now,f.life.night(f.now)) for n in range(len(PEOPLE))]
    # 等级上限按当前徽章数重算（只影响「下一级所需经验」的显示，经验和等级不动）。
    for i in range(len(f.books)):f.refresh_caps(i)
    r.game=g
    r.saved_keys=v['keys']
    # Non-None sentinel reserves the other seat until its owner returns.
    r.tokens=[secrets.token_urlsafe(24) if h else None for h in v['keys']]
    r.tokens[v['keys'].index(digest(key))]=key
    return True
