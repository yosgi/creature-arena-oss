"""Local life in a shared exploration room."""
from math import dist, atan2, pi
from random import Random, SystemRandom

from activities import fishing
from world import swimmers
from creatures.field_data import FORMS, partner_rarity
from world.regions import OUTDOORS, ROOMS, TILE, Z, ROOM_POS, ZONES, REGION_IDS, cell, center, clear, neighbours
# 商店货架、每日特价、新道具的效果和服装（shop.py）。
from activities import shop
from stories.ranch import HERDER, FRAUD, SHEEP

# Name, portrait, indoor post, daytime post, two lines of dialogue.
PEOPLE = [
    ('阿澄', 8, (Z('room.lab'),3,4), (Z('tide_town'),26,16),
     '我在照相馆右边那棵树上系了条丝带。穿过去就到星落湖南岸了。', '湖边过来的？你鞋上还粘着芦苇呢。'),
    ('弥生', 9, (Z('room.photo_studio'),7,4), (Z('tide_town'),47,25),
     '这几件衣服都能试穿。要拍灯塔的话，等窗子亮起来再去。', '底片还没干。你看，角上那两个人又没站好。'),
    ('老汀', 10, (Z('room.tackle_shop'),3,4), (Z('tide_town'),15,25),
     '小竿子也能钓。浮漂轻轻点两下别急，等它猛地一沉再提竿！白天有机会钓到杰尼龟，夜里这片海偶尔会出现化石盔。', '夜钓啊？带几粒香饵吧。咬了钩能多等你一会儿，收线也稳当些。'),
    ('麦子', 11, (Z('room.bakery'),7,4), (Z('tide_town'),51,25),
     '刚出炉。别把两块都吃了，给同行的那位也留一块吧。', '明早的面团醒着呢，我倒是困了。'),
    ('乔叔', 10, (Z('room.lighthouse'),3,5), (Z('tide_town'),32,31),
     '有条小路连着沉船湾和月见洞。天一黑，湾里断船北边的石头就会发亮。', '看见海上那两个小点没？最后两条船也回来了。'),
    ('小穗', 9, (Z('room.windmill'),7,4), (Z('windmill_meadow'),32,15),
     '磨坊正南，路边有棵树一直往外吹冷风。穿过去就是雾松林。', '听，磨盘还在转。明早镇上等着这袋面粉呢。'),
    ('阿牧', 12, (Z('room.herder_hut'),3,4), (Z('ranch'),30,20),
     '小羊总往西边跑。风车底下那条小路，连它都知道。', '嘘。铃铛都裹好了，让它们睡会儿吧。'),
    ('青禾', 11, (Z('room.herbalist'),7,4), (Z('ranch'),40,28),
     '打赢了，它会趴一会儿。别发呆，赶紧投球。', '这些捣碎的叶子，闻着像不像下过雨的森林？'),
    ('砾子', 13, (Z('room.wreck_hold'),3,3), (Z('shipwreck_bay'),35,28),
     '我在这儿等天黑。右边那块石头后面有条矿道，白天可看不清。', '船往下沉的时候，那只铜钟还响了一下。'),
    ('石伯', 12, (Z('room.miner_shelter'),7,4), (Z('moonview_cave'),38,27),
     '避难所正南有块大石头。等夜里矿石发光，顺着石缝能走到海边。', '从这儿出去闻到海腥味，别慌。那头就是沉船湾。'),
]
# Each discovery permanently opens both directions for this expedition.
PASSAGES = [
    ('芦苇隧道', (Z('tide_town'),49,21), (Z('starfall_lake'),32,35), False),
    ('穿林风道', (Z('windmill_meadow'),36,24), (Z('mist_pines'),28,20), False),
    ('夜光矿道', (Z('moonview_cave'),37,24), (Z('shipwreck_bay'),39,28), True),
]
# One convenient cast per region. Any accessible shoreline works.
PIERS = {Z(k):v for k,v in [('mist_pines',(28,30)),('evergreen_wood',(27,29)),('windmill_meadow',(45,38)),
                            ('starfall_lake',(33,34)),('rocky_shore',(36,41)),('tide_town',(35,41)),
                            ('white_sand',(34,41)),('shipwreck_bay',(34,41))]}
# The field, the referee and the fishing pier spend from the same per-seat bag.
ITEMS = {
    'balls': ('精灵球', 30, '每次投球消耗 1 个，挣脱也会消耗。'),
    'bait': ('香饵', 9, '稀有收获更常见，咬钩多留一会儿，拉线时捕捉框更大。'),
    'bread': ('蜂蜜面包', 3, '步速 +50%，持续 90 秒。'),
}
# 新道具（青羽球、驱兽香囊……）的名字、上限和说明在 shop.SHOP_ITEMS，同形并进来。
ITEMS.update(shop.SHOP_ITEMS)
BALLS = [('balls',1,5), ('balls',5,22)]
# 键是房间在 ROOMS 里的位置（= 住在那间屋的住户编号），按房间 ID 取。
GOODS = {
    ROOM_POS['room.lab']: BALLS,
    ROOM_POS['room.photo_studio']: [],
    ROOM_POS['room.tackle_shop']: [('bait',1,6)],
    ROOM_POS['room.bakery']: [('bread',1,9)],
    ROOM_POS['room.herbalist']: BALLS,
}
# 雾港新开的两处自助柜台（归巢会会馆、修船坊）。每家店追加的货架和每日特价见 shop.EXTRA / shop.SPECIALS。
GOODS.update(shop.COUNTER_POS)
# 看店的帮手：店主白天在外面走动，柜台边就由帮手招呼；店主晚上回来，帮手就下班。枫糖面包房没有住户，一直有人。
# (名字, 外观, 衣服, 进门时喊的一句, 买东西时说的话)
KEEPERS = {ROOM_POS[k]:v for k,v in {
    'room.lab': ('豆丁',2,'labcoat','欢迎！阿澄在外面呢，球找我拿。','每一颗我都擦过，丢出去可漂亮了。'),
    'room.photo_studio': ('小影',5,'purple_dress','请进！看中哪件，随便试。','转一圈给我看看？好看，真好看。'),
    'room.tackle_shop': ('鱼丸',1,'fisher','老汀去海边占位子啦！要香饵吗？','这桶是今早拌的，鱼闻见就走不动。'),
    'room.bakery': ('面团',3,'baker','欢迎！小心烫，刚出炉的。','蜂蜜面包吃一个，能一口气跑到风车那边。'),
    'room.herbalist': ('薄荷',7,'green_dress','闻到了吗？今天晒的是甜树果。','出远门的话，多带几颗球准没错。'),
    'room.maple_bakery': ('枫婆婆',4,'granny','来得正好，枫糖卷还热着。','不着急，慢慢挑。试吃的那块不算钱。'),
}.items()}
KEEPER_SPOT = (4,3)
HOUR = 20


# Residents take a short walk between two stops, then walk home at dusk.
STROLLS = [(29,15),(45,26),(14,31),(51,32),(32,38),
           (28,13),(33,19),(38,31),(35,31),(41,25)]


def rest_spot(z,x,y):
    from field.spacing import rest_spot
    return rest_spot(z,x,y)


def stroll_route(pos,x,y,z):
    # spacing 要导入本模块，这里用时再导入。
    from field.spacing import stroll_route
    return stroll_route(pos,x,y,z)


class Resident:
    def __init__(self,n,now,night):
        self.n = n
        self.inside,self.outside = PEOPLE[n][2:4]
        self.z,x,y = self.inside if night else self.outside
        self.pos = center(*rest_spot(self.z,x,y))
        self.waypoints = []
        self.next = now+8+n*.8
        self.direction = 0
        self.moving = False
        self.to_work = False

    def walk(self,x,y,stop=True):
        # 要停下来的地方（站岗点、散步点）离对战地点和门太近时就近换一格；走去门口（stop=False）不换。
        if stop:
            x,y = rest_spot(self.z,x,y)
        self.waypoints = stroll_route(self.pos,x,y,self.z)

    def step(self,now,dt,night,held):
        self.moving = False
        if held:
            return
        indoors = self.z>=OUTDOORS
        if indoors!=night:
            # Finish the walk to the nearest door before changing maps.
            x,y=ROOMS[self.n][1:3]
            door = (5,8) if indoors else (x,y+1)
            if self.pos==center(*door):
                self.z = self.inside[0] if night else self.outside[0]
                self.pos = center(5,7) if night else center(x,y+1)
                self.walk(*(self.inside if night else self.outside)[1:])
                self.to_work = False
            elif not self.waypoints or self.waypoints[0]!=center(*door):
                self.walk(*door,stop=False)
        elif not indoors and now>=self.next and not self.waypoints:
            self.walk(*(self.outside[1:] if self.to_work else STROLLS[self.n]))
            self.to_work = not self.to_work
        if not self.waypoints:
            return
        x,y = self.pos
        u,v = self.waypoints[-1]
        d = dist(self.pos,(u,v))
        if d:
            self.moving = True
            self.direction = round(atan2(x-u,v-y)*4/pi)%8
        if d<=dt*26:
            self.pos = self.waypoints.pop()
            self.next = now+5+self.n%4
        else:
            self.pos = [x+(u-x)*dt*26/d,y+(v-y)*dt*26/d]


class Life:
    def __init__(self, seed):
        self.rng = Random(seed)
        self.offset = 8 * HOUR
        self.residents = [Resident(n,0,False) for n in range(len(PEOPLE))]
        self.coins = [30,30]
        self.bags = [dict(balls=10,bait=0,bread=0,autoBait=True)
                     for _ in range(2)]
        self.sprint = [0,0]
        self.lines = [None,None]
        self.talk = [None,None]
        self.ticket = 0
        # 钓鱼：抛竿编号、拉线输入的令牌桶、最近一次收获（客户端弹小卡片）。
        # 编号从随机数起：服务端重启、读档后不会和客户端记着的旧编号撞上（不影响其他随机数）。
        self.casts = SystemRandom().randrange(1<<20)
        self.hauls = [None,None]
        self.hauls_serial = SystemRandom().randrange(1<<20)
        self.found = set()
        self.votes = [None,None]
        # 持续效果、衣柜、今日特价买过没有、睡到早上的次数（shop.py）。
        shop.init_life(self)

    def hour(self,now):
        return (self.offset + now) / HOUR % 24

    def day(self,now):
        return int((self.offset + now) // (24 * HOUR))

    def night(self,now):
        return not 6 <= self.hour(now) < 18

    def post(self,n):
        person = self.residents[n]
        return person.z,*cell(person.pos)

    def rest(self,f,i,hour):
        if type(hour) is not int or hour not in (8,20):
            return
        if any(f.fights) or any(self.lines):
            return f.notice(i,'先结束对战或收竿吧。')
        self.votes[i] = (hour, f.now+20)
        other = self.votes[1-i]
        if not f.solo and not f.offline[1-i] and not (other and other[1]>f.now and other[0]==hour):
            f.notice(i,'等好友也选同一时间。')
            return f.notice(1-i,'好友想休息到%d点。点背包一起休息。'%hour)
        self.votes = [None,None]
        current = self.offset + f.now
        target = (self.day(f.now)*24 + hour)*HOUR
        if target <= current:
            target += 24*HOUR
        self.offset = target-f.now
        f.want_save = True
        self.residents = [Resident(n,f.now,hour==20) for n in range(len(PEOPLE))]
        for j in range(2):
            self.talk[j] = None
            f.notice(j,'天亮了。' if hour==8 else '镇上的灯亮了。')

    def keeper(self,n):
        """这间店现在看店的帮手；店主自己在屋里时没有。"""
        if n in KEEPERS and not any(r.z==n+OUTDOORS for r in self.residents):
            return KEEPERS[n]

    def keeper_view(self,n):
        k = self.keeper(n)
        return [*k[:3],*KEEPER_SPOT,k[3]] if k else None

    def speak(self,f,i,n,counter):
        if not counter and (f.tide_talk(i,n) or f.bay_talk_to(i,n)):return
        if not counter and n == HERDER and FRAUD in f.flags:
            f.tide_open(i, SHEEP)
            return
        self.ticket += 1
        keeper = self.keeper(n) if counter else None
        self.talk[i] = dict(id=self.ticket,n=n,counter=counter,
                            name=keeper[0] if keeper else "自助柜台" if counter else PEOPLE[n][0], shop_name=shop.LABELS.get(n),
                            text=("「欢迎！今天的蜂蜜面包刚出炉。是给灯塔下的电龙买的吗？」" if n==3 and f.tide_story['active'] and f.tide_story['accepted'] else keeper[4] if keeper else "把零钱放进木盒里。" if counter else PEOPLE[n][4+self.night(f.now)]),
                            offers=shop.offers(self,f,i,n,GOODS[n]) if n in GOODS else None,message='')

    def buy(self,f,i,request):
        panel = self.talk[i]
        if not panel or not panel['offers'] or not isinstance(request,list) or len(request)!=2:
            return
        ticket,slot = request
        n = panel['n']
        if (type(ticket) is not int or ticket!=panel['id'] or
                type(slot) is not int or not 0<=slot<len(panel['offers'])):
            return
        # 自助柜台在屋里 (5,3)；雾港的柜台屋里没有住户，不能按住户编号取位置。
        z,x,y = (n+OUTDOORS,5,3) if panel['counter'] else self.post(n)
        p = f.players[i]
        if p['region']!=z or dist(p['pos'],center(x,y))>26:
            self.talk[i] = None
            return
        item = panel['offers'][slot][0]
        self.ticket += 1
        panel['id'] = self.ticket
        if not f.ch4_shop_ok(i,'balls' if item in shop.BALL_KINDS else item):
            # 第四章托球日：球在归巢会保管着，这时买的会在取回时被背包上限截掉，所以先不卖。新出的几种球也一样。
            from stories.chapter4 import SHOP_HOLDING
            panel['message'] = SHOP_HOLDING
        else:
            panel['message'] = shop.purchase(self,f,i,n,panel['offers'][slot])
        # 特价可能换了、徽章可能多了：每买一次都按现在的情况重排货架（顺序不变，下标照旧）。
        panel['offers'] = shop.offers(self,f,i,n,GOODS[n])

    def use(self,f,i,value):
        if shop.use(self,f,i,value):
            return
        bag = self.bags[i]
        if value=='bread' and bag['bread'] and self.sprint[i]<=f.now:
            bag['bread'] -= 1
            self.sprint[i] = f.now+90
        elif (isinstance(value,list) and len(value)==2 and
              value[0]=='autoBait' and type(value[1]) is bool):
            bag[value[0]] = value[1]

    def saved_bags(self):
        """存档用的背包（评审 E5）：钓线不存档，重启或读档后线就没了，可抛竿时用掉的香饵已经扣了。
        所以存档里把还在水里的线用掉的香饵先记回去（不超过上限）：线真的断在重启上，香饵不白丢；
        没重启的话下一次存档时线已经收了，背包按实际数目存。"""
        out=[dict(b) for b in self.bags]
        for i,line in enumerate(self.lines):
            if line and line.get('baitSpent',line.get('bait')):
                out[i]['bait']=min(ITEMS['bait'][1],out[i].get('bait',0)+1)
        return out

    def cast(self,f,i,z,x,y):
        """抛竿：先排好 1–3 次假咬钩（浮漂轻点）和一次真咬钩（浮漂猛沉），时间表发给客户端本地画。"""
        bag = self.bags[i]
        bait = bool(bag['autoBait'] and bag['bait']>0)
        bait_spent = bait and not shop.equipped(f,i,'save_bait')
        bag['bait'] -= int(bait_spent)
        nibbles,bite,window = fishing.schedule(self.rng,bait)
        self.casts += 1
        now = f.now
        self.lines[i] = dict(id=self.casts,z=z,x=x,y=y,cast=now,nibbles=[now+n for n in nibbles],bite=now+bite,
                             window=window,end=now+bite+window+fishing.TABLE['grace'],bait=bait,baitSpent=bait_spent,
                             night=self.night(now),phase='wait')

    def reel(self,f,i,value=None):
        """提竿。真咬钩的窗口里提竿才算上钩（服务端判定，带一点网络宽限），之后进入拉线小游戏。"""
        line = self.lines[i]
        if not line:
            return
        if line['phase']=='fight':
            # 拉线时的按键走 fish 动作；reel 只负责剪线。
            if value=='cut':
                self.lines[i] = None
                f.notice(i,'你剪断了线。')
            return
        now = f.now
        if now<line['bite']:
            return f.notice(i,'等浮漂猛沉再提竿。')
        if now>=line['end']:
            self.lines[i] = None
            return f.notice(i,'它溜走了。')
        z = line['z']
        coast = z<OUTDOORS and ZONES[z].get('coast', False)
        catch = fishing.outcome(self.rng,line['bait'],coast,line['night'],REGION_IDS[z],
                                swimmers.near(z,line['x'],line['y'],line['night']))
        line.update(phase='fight',catch=catch,sim=fishing.Reel(self.rng,catch[0],line['bait'],now))

    def fish(self,f,i,value):
        """只接收当前钓线和当前提示的按键，限时由房间时钟判定。"""
        line = self.lines[i]
        if not line or line['phase']!='fight' or not fishing.tap_ok(value) or value[0]!=line['id']:
            return
        sim = line['sim']
        if value[1]!=sim.turn:
            return
        sim.advance(f.now,value[2])
        if sim.result:
            self.resolve(f,i)

    def resolve(self,f,i):
        line = self.lines[i]
        self.lines[i] = None
        result = line['sim'].result
        if result=='lose':
            return f.notice(i,'没跟上按键提示，它挣脱了。')
        if result!='win':
            return f.notice(i,'收线时间到了，它游走了。')
        tier,key,*rest = line['catch']
        self.hauls_serial += 1
        if tier=='loot':
            qty = rest[0]
            bag = self.bags[i]
            if key=='coins':
                self.coins[i] += qty
                text = f'金币 +{qty}'
            elif bag[key]+qty>ITEMS[key][1] or not f.ch4_shop_ok(i,key):
                # 背包装满（或托球日球不在身边）：折成 3 金币。
                self.coins[i] += 3
                text = ITEMS[key][0]+'装不下了 · 金币 +3'
            else:
                bag[key] += qty
                text = f'{ITEMS[key][0]} +{qty}'
            self.hauls[i] = [self.hauls_serial,f.now,'loot',key,qty,text]
            return
        if f.ch4_holding(i):
            # 托球日（第四章）精灵球在会馆保管着：它扑腾两下又回到水里。
            self.coins[i] += 5
            self.hauls[i] = [self.hauls_serial,f.now,'gone',key,0,'金币 +5']
            return f.notice(i,FORMS[key]+'扑通一声跳回水里了。精灵球不在身边，收不了它 · 金币 +5')
        low,high = rest
        # Fishing must not supply a creature above the lead's level to a new trainer.
        level = min(self.rng.randint(low,high),f.books[i][f.players[i]['slot']]['level'])
        m = f.hook(i,key,level,fishing.RANKS[tier])
        if not m:
            self.coins[i] += 5
            self.hauls[i] = [self.hauls_serial,f.now,'gone',key,0,'金币 +5']
            return
        # 「有没有球」按这次投球真会用的那种算（选中的青羽球等用完才换回精灵球，见 shop.ball_kind）。
        armed = self.bags[i].get(shop.ball_kind(self,i),0)>0
        self.hauls[i] = [self.hauls_serial,f.now,'mon',key,level,
                         '打倒它再投球' if armed else '没球也能先打倒它，赢了送 1 个球',
                         partner_rarity(key,m['rank'])]
        f.notice(i,FORMS[key]+('被拉到了跟前' if f.players[i].get('ride') else '被拽上了岸')+'！打倒它再投球。')

    def passage(self,f,i,point):
        for n,(name,a,b,dark) in enumerate(PASSAGES):
            if point not in (a,b):
                continue
            z,x,y = b if point==a else a
            if not f.gate_open(point[0],z):
                return True
            if n not in self.found:
                if dark and not self.night(f.now):
                    f.notice(i,'石缝里全是碎晶。等天黑再来看看吧。')
                    return True
                self.found.add(n)
                for seat in range(2):
                    f.notice(seat,'发现了'+name+'！地图上多了一条路。')
                return True
            landing = next(q for q in neighbours(x,y) if clear(center(*q),z))
            f.cross(i,dict(to=z,landing=landing))
            return True
        return False

    def tick(self,f,dt):
        # Asking for directions holds a resident in place while the player walks up.
        held = {panel['n'] for panel in self.talk if panel and not panel['counter']}
        held.update(w[1][1] for w in f.walk_to if w and w[1][0]=='talk')
        for person in self.residents:
            if f.ranch_herder_post(person):
                continue
            person.step(f.now,dt,self.night(f.now),person.n in held)
        for i,line in enumerate(self.lines):
            if not line:
                continue
            if f.fights[i] or f.results[i]:
                # 剧情或别的途径把人拉进了对战：这条线作废，不发收获。
                self.lines[i] = None
            elif line['phase']=='wait' and f.now>=line['end']:
                self.lines[i] = None
                f.notice(i,'浮漂又浮上来了。它溜走了。')
            elif line['phase']=='fight':
                line['sim'].advance(f.now)
                if line['sim'].result:
                    self.resolve(f,i)

    def line_view(self,f,l,mine):
        """钓线：时间都换成相对抛竿的秒数，客户端按 t 对齐本地时钟，自己画轻点和猛沉。"""
        c = l['cast']
        out = dict(id=l['id'],x=l['x'],y=l['y'],bait=l['bait'],phase=l['phase'],t=round(f.now-c,3),
                   nib=[round(n-c,3) for n in l['nibbles']],bite=round(l['bite']-c,3),win=l['window'])
        if mine and l['phase']=='fight':
            out['game'] = l['sim'].view(f.now)
        return out

    def view(self,f,i):
        p = f.players[i]
        z = p['region']
        routes,glints = [],[]
        for n,(name,a,b,dark) in enumerate(PASSAGES):
            src,dst = (a,b) if a[0]==z else (b,a)
            if not f.gate_open(src[0],dst[0]):
                continue
            if n in self.found:
                routes.append([name,*src,dst[0],n])
            elif src[0]==z and (not dark or self.night(f.now)) and dist(p['pos'],center(*src[1:]))<135:
                glints.append(src[1:])
        residents = [[r.n,*PEOPLE[r.n][:2],*(round(v/TILE-.5,2) for v in r.pos),
                      r.n in GOODS,r.direction,r.moving] for r in self.residents if r.z==z]
        lines = [None if not l or l['z']!=z else self.line_view(f,l,n==i) for n,l in enumerate(self.lines)]
        haul = self.hauls[i] if self.hauls[i] and f.now-self.hauls[i][1]<6 else None
        other = self.votes[1-i]
        return shop.view_extra(self,f,i,dict(minutes=int(self.hour(f.now)*60),day=self.day(f.now)+1,coins=self.coins[i],bag=self.bags[i].copy(),
                    sprint=max(0,round(self.sprint[i]-f.now)),lines=lines,people=residents,
                    conversation=self.talk[i],haul=haul,routes=routes,glints=glints,pier=PIERS.get(z),
                    counter=z-OUTDOORS in GOODS,keeper=self.keeper_view(z-OUTDOORS),shopName=shop.LABELS.get(z-OUTDOORS),invitation=other[0] if other and other[1]>f.now else None))
