"""Shared regions. Clients request actions, never positions or catches."""
import math
from random import Random
from typing import NamedTuple

from activities.life import Life, PEOPLE, PIERS, PASSAGES, GOODS, ITEMS
# 选用的球、驱兽香囊、斗志饭团（shop.py）。
from activities import shop
# 钓上岸的伙伴在岸边等多少秒（progression.json 的 fishing.stay）。
from activities.fishing import TABLE as FISHING
from world import swimmers
HOOK_STAY = FISHING['stay']
from world.regions import FURNITURE
from creatures.roster import PARTNERS, TRAINER_NAMES
from battle.encounter import Encounter, member
from creatures.temperament import decide, Ctx, EMOTE_CODES
from battle.trials import Trial,active_slots,set_parties,difficulty

from world.regions import (ROADWORKS, MAPS, SITES, TOWN, Z, GATES, ROOMS, NAMES, OUTDOORS, TILE, HOME, START, ZONES, REGION_IDS,
                     WIDTH, HEIGHT, cell, center, neighbours, clear, visible, route, zone_look, link_bend, near_gate)

# 每片野外 36 只（原来 64 只太挤，一屏能看到二十来只）。
POPULATION = 36
# 野战按实际能出战的伙伴数量恢复野生体力；开局独战保留原有的保护。
WILD_HEALTH_BY_TEAM = (.75, .90, 1.0)
# 刚出门：只有一只伙伴、还没到 3 级。原来小火龙带队第一场十场输七场，头几场野战不该是输着开始的。
FIRST_STEPS_LEVEL, FIRST_STEPS_HEALTH = 2, .55
# 单人模式的 AI 同伴一起打时，野生伙伴的体力和攻击倍率。用 balance_report.py --battles --only=wild 校准：
# 时长和自己打差不多（约 25 秒），剩余体力稍多；同伴等级落后、少一只伙伴时也不比自己打更难。
WILD_ALLY_HEALTH, WILD_ALLY_STRENGTH = 1.7, 1.2
from creatures.growth import GROWTH
from creatures.field_data import (partner_rarity,FORM_STATS,HABITATS,POOLS,WEIGHTS,CATCH_BASE,SNEAK_RADIUS,SNEAK_DELAY,CRUSH_GAP,
                        DOWN_SECONDS,DOWN_HOLD,DOWN_BONUS,SKITTISH,CURIOUS,FAMILY,LINES,START_STAGE,FORMS,CATALOG,unit,ability,
                        CHAPTER1_SPECIES,SPECIES_LEVELS,ROAMING_AGGRESSIVE,GATE_CLEARANCE)
from field.journey import Expedition, SPOTS, TRACKS,traits,share_rule,NO_XP
# 旧第一章留下的状态（chapter1.py）。
from stories.chapter1 import ChapterOne
# 第二章的剧情：栗子、分头取证、两场合作战、最后一封信和末班车（chapter2.py）。
from stories.chapter2 import ChapterTwo
# 第三章的剧情：不肯上场的伙伴、两座道馆的馆主、碑文与碑王、第二次劲敌战、千年心木（chapter3.py）。
from stories.chapter3 import ChapterThree
# 第四章的剧情：托球日、伙伴自愿出战、无球道馆、钟楼停摆、修船坊的阿岸、无名者（chapter4.py）。
from stories.chapter4 import ChapterFour, HOLDING
# 第五章的剧情：分头调查的两条线、第三次劲敌战、编号 07、基地出事、鸣霆（chapter5.py）。
from stories.chapter5 import ChapterFive
# 路牌与快速旅行、故事目标（signs.py）。
from field.signs import Signposts
from world.regions import SIGNS
from activities.skills import FieldSkills
# 野生伙伴均匀散开、给人和地点留白、走动不扎堆（spacing.py）。
from field.spacing import spread, open_spot, open_sites, roomy, battle_cells
from stories.tide import TideStory, STORY_SPOTS
from stories.lake import LakeStory, LAKE, FIRST as LAKE_FIRST
from stories.north import NorthStory
from stories.ranch import RanchStory, FRAUD, HUT, RETURN
# 城外雾林《雾是谁的家》：走散、两处会面、两条路（fog_story.py）。
from stories.fog import FogStory
# 雾松林《数到十》：旧校舍的捉迷藏（school_story.py）。
from stories.school import SchoolStory
# 牧场的日常小故事：三间小屋、四位住户（ranch_life.py）。
from stories.ranch_life import RanchLife
# 野外身边能做的小事：坐下、堆沙堡、踢皮球（map_play.py）。
from activities.map_play import MapPlay
# 重做过的道馆：机关、学员、馆主登场（gyms.py）。放在 Expedition 前面。
from activities.gyms import Gyms
# 进地图时的小标题（titles.py）。
from world import titles
# 骑着伙伴下水（mounts.py，水域数据在 seas.py）。
from activities import mounts
from activities.steeds import Steeds
from stories.reins import Reins
# 沉船湾：烧起来的渔村（bay_story.py）。
from stories.bay import BayStory, PANELS as BAY_PANELS, BAY
# 赤岩谷《没有影子的村庄》：村子和墙基两种样子、两种结局（valley_story.py）。
from stories.valley import ValleyStory, VALLEY, FAREWELL as VALLEY_FAREWELL, VILLAGE_CELLS
# 枫桥镇：小火车、小活动、晨芽生物（maple_town.py）。
from stories import maple_town
from stories.maple_town import MapleTown

assert NAMES == [name for name,_ in HABITATS]
# Elites and legends stay secret until found, so the static index carries only what the client needs.
PUBLIC_SPOTS={k:{f:v[f] for f in ('id','z','kind','name') if f in v} for k,v in SPOTS.items()}
PUBLIC_SPOTS.update({k:dict(id=k,kind='story',z=TOWN) for k in STORY_SPOTS})
PUBLIC_SPOTS.update({k:dict(id=k,kind='story',z=BAY) for k in BAY_PANELS})
WORLD = dict(catalog=CATALOG,formStats=FORM_STATS,statGrowth=GROWTH,skills={k:ability(k) for k in FORMS},spots=PUBLIC_SPOTS,tracks=TRACKS,items=ITEMS, shops=[n+OUTDOORS for n in GOODS], zones=NAMES, parents=[r[0] for r in ROOMS], rooms=[r[4] for r in ROOMS], names={k:FORMS[k] for k in FAMILY},
             forms=FORMS, tile=TILE, links=[[z,g['to']] for z in range(OUTDOORS)
             for g in GATES[z] if z < g['to'] < OUTDOORS])
WORLD['trainerNames'] = TRAINER_NAMES
# 枫桥镇的环线、时刻表、摊位（客户端按同一份表画车）。
WORLD['town'] = maple_town.public()
WORLD['swimmers'] = swimmers.SCHOOLS
WORLD['shopLabels'] = {n+OUTDOORS: label for n, label in shop.LABELS.items()}
WORLD['signs'] = [list(s) for s in SIGNS]
# 服装目录（名字、价格、说明）。外观由客户端 art.js 按键名画。
WORLD['outfits'] = shop.OUTFITS
WORLD['accessorySlots'] = shop.ACCESSORY_SLOTS
WORLD['gearEffects'] = {key:spec[2] for key,spec in shop.GEAR_EFFECTS.items()}
# 夜行物种的出生点（regions 的 night_perch 周围 3 格），第一次用到时算好。
PERCHES = {}
# 夜行物种在 night_perch 一带最多聚几只（评审 C10）。
PERCH_CAP = 3
# 区域外观（地面、树、粒子、配乐家族）和大地图格子，客户端按属性画，不再按下标写死（regions.LOOKS）。
WORLD['looks'] = [zone_look(z) for z in range(OUTDOORS)]
# 大地图上每条通路的弯曲量，和 links 一一对应。
WORLD['bends'] = [link_bend(a,b) for a,b in WORLD['links']]
# 稳定区域 ID，下标与 zones + rooms 的运行时下标一致（客户端仍按整数下标通信）。
WORLD['regionIds'] = list(REGION_IDS)
WORLD['titles'] = titles.public()
WORLD['mounts'] = mounts.public()


# 两人各拿一半的证据：按房间 ID。
CLUE_HALVES={
    'room.lighthouse':('合照里的救援船，船头有一道白漆。','灯塔值班表上，最后一班没有签退。'),
    'room.wreck_hold':('船头的白漆下刻着救援队的编号。','航海钟停在六点十分，和灯塔的日志一致。'),
    'room.photo_studio':('底片上还有一只年迈的伙伴。','相机背面写着「电龙」。'),
}


# 步速（像素/秒，2026-12 按玩家反馈从 106 调慢到 90）。潜行最优先；「一直跑」×1.25，吃了面包 ×1.5，两者取大的，不叠加。
WALK = 90
SNEAK_SPEED = 45
RUN_RATE = 1.25
BREAD_RATE = 1.5
OUTDOOR_COMPANION_GAP = 3 * TILE
INDOOR_COMPANION_GAP = 2 * TILE


def walk_speed(sneak, run=False, bread=False):
    if sneak:
        return SNEAK_SPEED
    return WALK*max(RUN_RATE if run else 1, BREAD_RATE if bread else 1)



def wild_health(team_size, level=99):
    if team_size == 1 and level <= FIRST_STEPS_LEVEL:
        return FIRST_STEPS_HEALTH
    return WILD_HEALTH_BY_TEAM[team_size - 1]


def ally_foe(m, team_size, level=99):
    """AI 同伴一起打时的野生伙伴：体力和攻击都加强。"""
    return dict(unit(m,wild_health(team_size,level)*WILD_ALLY_HEALTH),strength=WILD_ALLY_STRENGTH)


# 推着摇杆直走时撞上边角：旁边这么近（像素）有路，就顺着边滑过去（木栈道一阶一阶的，拐角很多）。
CORNER = TILE

def round_corner(x, y, dx, dy, z, walls):
    """直着走被挡住时，这一步该往旁边挪多少（像素，带方向）；不用挪或挪不过去就是 0。

    只管基本朝着一个方向走的时候（手柄会把方向收到 22.5 度一档，那一档也算）；斜着推时照旧贴着墙走。"""
    side = abs(dx) > abs(dy)          # 左右走：往上下挪
    ahead, drift = (dx, dy) if side else (dy, dx)
    if not ahead or abs(drift) > abs(ahead)*.45:
        return 0
    at = lambda k, go=0: [x+go, y+k] if side else [x+k, y+go]
    if clear(at(0, ahead), z, walls):
        return 0
    def gap(sign):
        for k in range(1, CORNER+1):
            if not clear(at(sign*k), z, walls):
                return None
            if clear(at(sign*k, ahead), z, walls):
                return k
    left, right = gap(-1), gap(1)
    # 正对着一棵树、一块石头推：两边差不多近（格子边界差一个像素）就停在它面前，方便按键。
    if left is None and right is None or None not in (left, right) and abs(left-right) <= 2:
        return 0
    sign = -1 if right is None or left is not None and left < right else 1
    near = left if sign < 0 else right
    return sign*min(near, math.hypot(dx, dy))


def step_player(x, y, dx, dy, z, walls, slip=0, steering=False):
    """走一步，返回新位置。滑过拐角的时候只滑、不算摇杆歪的那一点，不然两边抵消，人会停在缺口旁边。"""
    side = abs(dx) > abs(dy)
    if slip:
        return (x, y+slip) if side else (x+slip, y)
    # 推摇杆时先走主方向：歪的那一点要是先走，会把刚滑到缺口的人又推回墙后面。
    for across in ((side, not side) if steering else (True, False)):
        if across and clear([x+dx, y], z, walls):
            x += dx
        elif not across and clear([x, y+dy], z, walls):
            y += dy
    return x, y


def direction(dx, dy):
    return round(math.atan2(-dx,dy)*4/math.pi) % 8


class Capture(NamedTuple):
    rate: int
    reason: str
    quiet: int
    behind: int
    down: bool


def calm_spot(z, spot):
    """第一章的好斗物种能不能在这一格出生、走动：不在小镇，也不在出入口 GATE_CLEARANCE 格以内。"""
    if z >= OUTDOORS or ZONES[z].get('town'):
        return False
    x, y = cell(spot)
    return not near_gate(z, x, y, GATE_CLEARANCE)


class Field(Gyms, NorthStory, Reins, Expedition, Signposts, FieldSkills, ChapterOne, ChapterTwo, ChapterThree, ChapterFour, ChapterFive, TideStory, RanchStory, RanchLife, MapPlay, LakeStory, FogStory, SchoolStory, BayStory, ValleyStory, MapleTown, titles.MapTitles, Steeds, mounts.Mounts):
    # 还没开放的地方（regions.ROADWORKS）。旧章节的测试把它换成空集。
    roadworks = ROADWORKS

    def __init__(self, players, solo, seed=None):
        self.players, self.solo = players, solo
        self.rng = Random(seed)
        self.life = Life(seed)
        self.now = self.serial = 0
        self.axis, self.paths = [None,None], [[],[]]
        self.events, self.cooldown = [None,None], [0,0]
        # 打完一场后几秒内好斗的野生伙伴不会再扑上来。
        self.grace = [0,0]
        self.fights = [None,None]
        self.results = [None,None]
        self.changes = [0,0]
        self.books = []
        self.wild = {}
        self.local = [dict() for _ in MAPS]
        self.walk_to = [None,None]
        # 触屏摇杆推到底时自动跑，只在这次摇杆移动期间有效。
        self.dash = [False,False]
        # 关键时刻（如解锁路牌）置 True，rooms.py 会在一秒内存一次档。收服和进出门由 rooms.py 自己发现。
        self.want_save = False
        self.notices = [None,None]
        self.finds = [set(),set()]
        self.harvest = {}
        self.shakes = {}
        self.quiet_at = [0,0]
        self.respawn = []  # Legacy save field; ordinary encounters no longer respawn individually.
        self.wild_days = {}
        self.downed = set()
        # 钓上岸、等着对战的伙伴（编号）。没人理就跳回水里，不占这片野外的名额。
        self.hooked = set()
        # 每座位最近一次得到伙伴（收服、邀请同行……）：客户端据此弹出收服奖励。
        self.gains = [None,None]
        self.gain_serial = Random().randrange(1<<20)
        self.brain = self.refresh = self.last_refresh = 0
        self.tracking = [None,None]
        self.init_skills()
        self.init_play()
        for i,p in enumerate(players):
            starter = PARTNERS[p['partner']]['id']
            offset = OUTDOOR_COMPANION_GAP if solo else 30
            p.update(region=TOWN,pos=[START[0]+i*offset,START[1]], lead=starter, slot=0, sneak=False, run=False, moving=False)
            self.books.append([member(starter,1,TOWN)])
        self.init_journey(seed)
        # Allocate the first day's shared field; every slot is a random draw.
        # Town is generated last so its three nearby beginner encounters remain easy to find.
        for z in [n for n in range(len(SITES)) if n != TOWN] + [TOWN]:
            self.populate_wild_day(z)

        self.init_signs()
        self.init_titles()
        self.init_tide_story()
        self.init_lake()
        self.init_fog()
        self.init_valley()
        self.init_ranch()
        self.init_bay()
        self.init_town()
        self.init_ch1()
        self.init_ch2()
        self.init_ch3()
        self.init_ch4()
        self.init_ch5()
        self.init_gyms()
        self.init_school()
        self.init_mounts()
        self.init_north()
    def populate_wild_day(self,z):
        """Generate one shared population for a game date, without guaranteed species."""
        spots = spread(z, ZONES[z].get('population',POPULATION), self.rng)
        for j, spot in enumerate(spots):
            self.planned = spots[j+1:]
            self.spawn(z, spot)
        self.planned = []
        if z == TOWN:
            # Retain three accessible encounters near the laboratory, with random species.
            for dx,dy,level in [(-48,-24,2), (0,48,1), (48,-24,3)]:
                m = self.spawn(z,[HOME[0]+dx,HOME[1]+dy])
                m.update(level=level,face=direction(-dx,-dy),next=self.now+5)
        self.wild_days[REGION_IDS[z]] = self.life.day(self.now)

    def ensure_wild_day(self,z):
        if z >= OUTDOORS or self.wild_days.get(REGION_IDS[z]) == self.life.day(self.now):
            return
        # Never invalidate a live wild battle, including a battle shared across a date change.
        if any(f and not isinstance(f,Trial) and f.target['region'] == z for f in self.fights):
            return
        if any(m['down'] > self.now for m in self.local[z].values() if not m.get('hooked')):
            return
        for m in list(self.local[z].values()):
            # Fishing and habitat discoveries have their own lifecycle.
            if m.get('hooked') or m.get('habitat') is not None or m.get('water'):
                continue
            self.downed.discard(m['id'])
            self.take(m)
        self.populate_wild_day(z)
        self.want_save = True

    def spawn(self,z,spot,key=None):
        self.serial += 1
        zone = ZONES[z]
        asked = key is not None
        if key is None and hasattr(self,'sky'):
            if zone.get('ambusher') and self.eco.random()<.18:key=zone['ambusher']
            elif self.life.night(self.now) and zone.get('night_rare') and self.eco.random()<.35:key=POOLS[z][1]
            elif self.sky in ('小雨','阵雨','雷雨') and zone.get('rain_pichu') and self.eco.random()<.38:key='pichu'
            elif zone.get('night_key') and self.life.night(self.now) and self.eco.random()<.3:key=zone['night_key']
            elif zone.get('dusk_key') and self.dusk() and self.eco.random()<.06:key=zone['dusk_key']
        key = key or self.rng.choices(POOLS[z],WEIGHTS)[0]
        for _ in range(6):
            # 夜行的雾翅蛾、黑暗鸦、钟表鸮白天抽到就重抽；黄昏才出来的纸鹤灵别的时候抽到也重抽（开局的保底位、点名要的物种不受影响）。
            off_hours = not asked and hasattr(self,'sky') and (zone.get('night_key')==key and not self.life.night(self.now)
                                                or zone.get('dusk_key')==key and not self.dusk())
            if not off_hours:
                break
            key = self.rng.choices(POOLS[z],WEIGHTS)[0]
        if not asked and zone.get('night_perch') and key==zone.get('night_key'):
            # 钟表鸮守着旧信号塔、毛球绕着枫桥站门口的灯：夜行物种只在自己那一格附近出生（评审 C8）。
            # 离门口至少 3 格，不堵在站门、塔门前；同一片最多 PERCH_CAP 只，满了就换成本区别的物种（评审 C10）。
            px,py = zone['night_perch']
            near = PERCHES.setdefault(z,[q for q in SITES[z] if max(abs(cell(q)[0]-px),abs(cell(q)[1]-py))<=6
                                         and not near_gate(z,*cell(q),3)])
            crowd = sum(m['key']==key for m in self.local[z].values())
            if near and crowd < PERCH_CAP:
                # 栖木一带也挑离别的伙伴最远的一格，三只不挤在同一处。
                spot = open_spot(z,[m['home'] for m in self.local[z].values()]+getattr(self,'planned',[]),self.rng,sites=near)
            else:
                # 按正常权重从本区别的物种里重抽，跳过夜行 / 黄昏物种（评审 C12）。
                off = {zone.get('night_key'), zone.get('dusk_key')}
                rest = [(k,w) for k,w in zip(POOLS[z],WEIGHTS) if k not in off]
                if rest:
                    key = self.rng.choices([k for k,_ in rest],[w for _,w in rest])[0]
        if key in ROAMING_AGGRESSIVE and not calm_spot(z,spot):
            # 好斗的树洞獾不在小镇、不在通路 3 格以内出生：换到本区一处离出入口够远的出生点。
            options = [q for q in open_sites(z) if calm_spot(z,q)] or [q for q in SITES[z] if calm_spot(z,q)]
            if options:
                # 挑离本区其他伙伴最远的那个，免得挤在一起。
                spot = open_spot(z,[m['home'] for m in self.local[z].values()]+getattr(self,'planned',[]),self.rng,sites=options)
            else:
                key = POOLS[z][0]
        # 第一章物种按自己的等级带（枫铃鼠 6–9……红枫鹿 10），家乡物种按区域的等级带。
        band = (zone['wild'] if z in (TOWN, Z('windmill_meadow'), Z('ranch'))
                else SPECIES_LEVELS.get(key, zone['wild']))
        if key == zone.get('night_key') and zone.get('town') and zone.get('night_perch'):
            # 小镇里的夜行物种（枫桥站外的毛球）跟着小镇的等级带，不比镇上别的伙伴高一截（评审 C10）。
            band = zone['wild']
        self.wild[self.serial] = dict(id=self.serial, region=z, key=key, home=spot, pos=list(spot), face=0,
            level=self.rng.randint(*band), rank=POOLS[z].index(key) if key in POOLS[z] else 4,
            until=0, down=0, down_by=None, wary=0, velocity=(0,0), next=self.now+self.rng.uniform(1,5))

        self.local[z][self.serial] = self.wild[self.serial]
        if hasattr(self,'eco'):self.give_traits(self.wild[self.serial])
        return self.wild[self.serial]

    def spawn_chapter1(self,z,spot,key,level=None):
        """刷一只第一章原创物种：稀有档和等级带取 field_data.CHAPTER1_SPECIES。

        新区域接入前只给测试和调试用；接入后由区域的 CHAPTER1_POOLS 走普通 spawn。"""
        m = self.spawn(z,spot,key)
        _,rank,(low,high),_,_ = CHAPTER1_SPECIES.get(m['key'],CHAPTER1_SPECIES[key])
        m.update(rank=rank,level=level if level is not None else self.rng.randint(low,high))
        return m

    def dusk(self):
        """黄昏：16–20 点（柿子巷的纸鹤灵只在这时出来）。"""
        return 16<=self.life.hour(self.now)<20

    def take(self,m):
        del self.local[m['region']][m['id']]
        del self.wild[m['id']]

    def stop(self,i):
        line=self.life.lines[i]
        if line and line['phase']=='fight':
            # 剧情传送、约战开场等把拉线打断：说一声，不发收获。
            self.notice(i,'钓线断了，它游走了。')
        self.panel[i]=None
        self.life.talk[i] = self.life.lines[i] = None
        self.walk_to[i] = None
        self.tracking[i] = None
        self.axis[i] = None
        self.dash[i] = False
        self.paths[i].clear()
        self.players[i]['moving'] = False

    def capture(self,i,m):
        """Return the field throw rate, why a throw is not allowed, and active bonuses, or None out of reach.

        直接投球只在两种情况下可以：等级碾压（带头伙伴高 CRUSH_GAP 级以上），或者刚被自己打趴下。
        其余都要先对战。"""
        p = self.players[i]
        a,b = p['pos'],m['pos']
        d = math.dist(a,b)
        afloat = self.within(i,m)
        if m['region'] != p['region'] or d > 102 or not (visible(a,b,p['region']) if afloat is None else afloat):
            return None
        gap = m['level'] - self.books[i][p['slot']]['level']
        if m['down'] > self.now:
            if i not in m.get('down_team',[m['down_by']]):
                return Capture(0,'好友击倒的',0,0,True)
            # 趴下的伙伴不看潜行、朝向和距离，只看稀有度和等级差。
            rate = CATCH_BASE[m['rank']] + DOWN_BONUS - (5*gap if gap>0 else 0) + shop.ball_bonus(self,i,True)
            return Capture(max(25,min(95,rate)),'',0,0,True)
        angle = m['face']*math.pi/4
        behind = -(a[0]-b[0])*math.sin(angle)+(a[1]-b[1])*math.cos(angle) < -d*.55
        quiet = p['sneak'] and d<=SNEAK_RADIUS and self.now>=self.quiet_at[i]
        reason = ''
        if m.get('hooked') and m.get('owner')!=i:
            reason = '好友钓上来的'
        elif m.get('hooked'):
            # 钓上来的伙伴一定要先打倒再投球，等级碾压也不能直投。
            reason = '先对战'
        elif m['wary'] & (1<<i):
            reason = '警觉'
        elif m['rank']>=5:
            reason = '稀有'
        elif -gap < CRUSH_GAP:
            reason = '先对战'
        # 碾压得越多越好抓：刚好高 3 级 +15，每多 1 级再 +3，最多 +30。
        crush = min(30, 15 + 3*(-gap-CRUSH_GAP))
        penalty = round(max(0,d-SNEAK_RADIUS)*.32)
        rate = 0 if reason else max(2,min(85,CATCH_BASE[m['rank']]+crush+14*quiet+8*behind-penalty+shop.ball_bonus(self,i,False)))
        return Capture(rate,reason,14*quiet,8*behind,False)

    def chance(self,i,m):
        info = self.capture(i,m)
        return info.rate if info else 0

    def start(self,i,m):
        p = self.players[i]
        partner = self.books[i][p['slot']]
        slots=active_slots(self,i)
        ally=self.companion_joins(i)
        if ally:self.mate_keeps_pace()
        lineup=[unit(partner),ally_foe(m,len(slots),partner['level']) if ally else unit(m,wild_health(len(slots),partner['level']))]
        fight=self.fights[i]=Encounter(partner,m,lineup)
        fight.host=i
        fight.seats=[i]
        fight.slots=slots
        fight.used={p['slot']}
        set_parties(fight.game,[[unit(self.books[i][n]) for n in fight.slots],[lineup[1]]])
        if self.sky in ('小雨','阵雨','雷雨'):
            fight.game.spec['terrain']='electric' if self.sky=='雷雨' else 'water'
        if m.get('water'):
            fight.game.spec['terrain']='water'
        shop.boost_battle(self,i,fight)
        if ally:self.enter_wild(1-i,fight,ai=True)
        self.changes[i] += 1
        p['battling'] = True
        # Reserve by removing it from the shared field in the same server action.
        self.take(m)

    def companion_joins(self,i):
        """单人模式：同行的 AI 同伴和玩家在同一片区域、手上没事时，野外对战一开场就一起上。"""
        j=1-i
        return bool(self.solo and i==0 and self.books[j] and not self.fights[j] and not self.ch3_rival_away() and not self.fog_apart() and
                    self.players[j]['region']==self.players[i]['region'])

    def nearby_wild_fight(self,i):
        """Only a free, nearby human can join the other trainer's live encounter."""
        j=1-i
        f=self.fights[j]
        p,other=self.players[i],self.players[j]
        if (self.solo or self.offline[i] or self.offline[j] or self.fights[i] or self.results[i] or
                self.staff_approach[i] or self.panel[i] or self.life.talk[i] or self.life.lines[i] or self.invite or
                not isinstance(f,Encounter) or len(f.seats)!=1 or f.retreating or f.outcome or f.game.winner or
                p['region']!=other['region'] or self.fog_apart() or math.dist(p['pos'],other['pos'])>110 or
                not (p.get('ride') and other.get('ride') or visible(p['pos'],other['pos'],p['region']))):
            return None
        return f

    def join_wild(self,i,ident):
        f=self.nearby_wild_fight(i)
        if not f or ident!=f.game.id:return
        self.enter_wild(i,f)

    def enter_wild(self,i,f,ai=False):
        """第二位训练家（真人或单人模式的 AI 同伴）带着自己的队伍进入这场野外对战。"""
        slots=active_slots(self,i)
        party=[unit(self.books[i][n]) for n in slots]
        if shop.active(self.life,i,'tonic',self.now):
            f.ally_tonic=self.life.effects[i].pop('tonic')
            for mon in party:mon['mult']=round(mon.get('mult',1)*shop.TONIC_RATE,6)
        self.stop(i)
        f.join(i,slots,party,ai)
        self.fights[i]=f
        self.players[i]['battling']=True
        self.changes[i]+=1

    def remove(self,i,m,caught,coins=True):
        coins = 3+m["rank"] if coins else 0
        self.life.coins[i] += coins
        if caught:
            # 投球收服由客户端的投球动画弹奖励（events），这里不再另记一次。
            self.add_mon(i,dict(member(m['key'],m['level'],m['region']),**traits(m)),source='throw')
        return coins

    def knock_down(self,i,m,team=None):
        """对战赢了：它趴在原地，只有赢的人能投球，过一会儿爬起来跑掉。"""
        # 结算画面还开着时先多留一会儿（DOWN_HOLD），玩家点「继续探索」后才开始 20 秒倒计时；
        # 掉线或一直不点，也会在 DOWN_HOLD 后爬起来。
        m.update(down=self.now+DOWN_HOLD, down_by=i, down_team=list(team or [i]), velocity=(0,0), until=0, next=self.now+DOWN_HOLD)
        self.wild[m['id']] = self.local[m['region']][m['id']] = m
        self.downed.add(m['id'])

    def close_result(self,i):
        """关掉结算画面：自己打趴的伙伴从这一刻开始 20 秒倒计时。掉线清结算也走这里。"""
        done=self.results[i]
        m=self.wild.get(done.get('downId')) if done and done.get('down') else None
        if m and i in m.get('down_team',[m['down_by']]) and m['down']>self.now:
            m['down']=m['next']=min(m['down'],self.now+DOWN_SECONDS)
        # 战后保护从关掉结算画面算起，在结算页看久了回到野外也不会马上被扑。
        self.grace[i] = max(self.grace[i], self.now + 10)
        self.changes[i] += 1
        self.results[i] = None
        self.gym_result(i)
        if done and done.get('tideStory'):
            self.tide_reveal(i)
        if done and done.get('lakeStory'):
            self.tide_open(i,done['lakeStory'])
        if done and done.get('fogStory'):
            self.tide_open(i,done['fogStory'])
        if done and done.get('schoolStory'):
            self.school_result_closed(i)
        if done and done.get('bayStory'):
            self.bay_after_result(i,done['bayStory'])
        if done and done.get('valleyStory'):
            self.valley_told.add(i)
            self.tide_open(i,VALLEY_FAREWELL)
        if done and done.get('ranchStory'):
            self.ranch_flee()
            self.tide_open(i, RETURN)
        if done and done.get('northStory'):
            self.tide_open(i, done['northStory'])
        if done and done.get('meadowStory'):
            self.close_road_result(i)

    def get_up(self):
        for ident in [n for n in self.downed if n not in self.wild or self.wild[n]['down'] <= self.now]:
            self.downed.discard(ident)
            m = self.wild.get(ident)
            if not m: continue
            self.take(m)
            if m['down_by'] is not None:
                self.notice(m['down_by'],FORMS[m['key']]+('扑通一声跳回了水里。' if m.get('hooked') or m.get('water') else '爬起来跑进了草丛。'))

    def finish(self,i,outcome):
        fight = self.fights[i]
        if not fight:
            return
        self.grace[i] = self.now + 10
        if isinstance(fight,Trial):return self.finish_trial(fight,outcome)
        fight.game.close()
        host=fight.host
        m=fight.target
        joined=fight.game.joined
        participants=fight.seats if joined else [host]
        if outcome=='victory':
            # 单人模式的 AI 同伴不投球，打趴的伙伴只留给玩家。
            capture_seats=[host] if m.get('hooked') or self.solo else participants
            self.knock_down(host,m,capture_seats)
        else:
            self.wild[m['id']]=self.local[m['region']][m['id']]=m
            if m.get('hooked'):m['hooked']=self.now+HOOK_STAY
        for seat in fight.seats:
            p=self.players[seat]
            self.grace[seat]=self.now+10
            p['battling']=False
            self.changes[seat]+=1
            self.fights[seat]=None
            if seat not in participants:
                if fight.ally_tonic is not None and fight.ally_tonic>self.now:
                    self.life.effects[seat]['tonic']=fight.ally_tonic
                self.notice(seat,'战斗已结束。')
                continue
            before=fight.partner if seat==host else self.books[seat][p['slot']]
            after=before
            coins=refill=0
            teammates,growth=[],[]
            if outcome=='victory':
                used=fight.used if seat==host else fight.ally_used
                teammates,growth=self.grow_team(seat,used,m)
                after=self.books[seat][p['slot']]
                self.stats[seat]['battles']+=1
                self.record(seat,'击败了'+FORMS[m['key']])
                coins=3+m['rank']
                self.life.coins[seat]+=coins
                if not self.life.bags[seat]['balls'] and not self.ch4_holding(seat):
                    refill=self.life.bags[seat]['balls']=1
            # AI 同伴照常拿经验，但没有人替它关结算画面：不留结算，免得它一直算「还没结束对战」。
            if self.solo and seat==1:continue
            if outcome!='retreat':
                self.results[seat]=dict(kind='wildResult',result=outcome,key=m['key'],level=m['level'],
                    before=before,after=after,gained=after['xp']-before['xp'],coins=coins,refill=refill,
                    teammates=teammates,down=DOWN_SECONDS if outcome=='victory' and seat in m['down_team'] else 0,afloat=bool(m.get('water')),
                    downId=m['id'],**self.growth_result(seat,growth,share_rule() if outcome=='victory' else NO_XP.get(outcome,'')))

    async def advance(self,i):
        fight=self.fights[i]
        if not fight or fight.host!=i:return
        outcome=await fight.tick(self.rng)
        if isinstance(fight,Encounter):
            for n,slots,used in ((0,fight.slots,fight.used),(1,fight.ally_slots,fight.ally_used)):
                if not slots:continue
                frame=fight.game.frame(n)
                if frame:
                    uid=frame['state'].get('active',{}).get(frame['side'])
                    if uid:used.add(slots[frame['state']['units'][uid]['slot']])
        if self.fights[i] is fight and outcome:self.finish(i,outcome)

    def notice(self,i,text):
        self.notices[i]=[self.now,text]

    def story_regions(self):
        """The shared adventure map reveals destinations as the current story is completed."""
        return self._story_regions()-self.roadworks

    def _story_regions(self):
        if not self.tide_story['active']:
            return set(range(OUTDOORS))
        meadow, ranch, lake = (Z(key) for key in ('windmill_meadow','ranch','starfall_lake'))
        opening = {TOWN, meadow, ranch, lake}
        # Keep places already reached in existing saves accessible.
        reached = {z for row in self.visited for z in row if 0 <= z < OUTDOORS}
        for p in self.players:
            z = p['region']
            reached.add(z if z < OUTDOORS else ROOMS[z-OUTDOORS][0])
        visible = {TOWN} | reached
        if self.tide_seen_gym() and any(self.tide_story['choice']):
            visible.add(meadow)
        if self.road_ready():
            visible.update((meadow,ranch))
        if FRAUD in self.flags:
            visible.update((meadow,ranch,lake))
        if self.lake_roads_open():
            visible.add(lake)
            # Beyond the authored opening, reveal the existing neighboring routes
            # as the shared expedition reaches them.
            for z in (reached-opening) | {lake}:
                visible.update(g['to'] for g in GATES[z] if g['kind']=='gate')
        return visible

    def road_ahead(self, revealed):
        """路牌找路用：现在开着的路，加上走到那里就会露出来的路（见 story_regions 的最后一段）。"""
        opening = {TOWN, *(Z(key) for key in ('windmill_meadow','ranch'))}
        def passable(a, b):
            if self.gate_open(a, b, revealed):
                return True
            return self.lake_roads_open() and a not in opening and not self.road_blocked(a, b)
        return passable

    def gate_open(self, source, dest, revealed=None):
        if source >= OUTDOORS or dest >= OUTDOORS:
            return True
        if revealed is None:
            revealed = self.story_regions()
        return source in revealed and dest in revealed and not self.road_blocked(source,dest)

    def under_works(self, source, dest):
        return dest in self.roadworks and source not in self.roadworks

    def road_blocked(self, source, dest):
        return (self.tide_story['active'] and {source,dest} == {Z('windmill_meadow'),Z('ranch')}
                and not self.road_ready())

    def walls(self,i,z):
        walls=set(FieldSkills.walls(self,i,z))
        walls.update(self.gym_walls(z))
        walls.update(self.school_walls(z))
        walls.update(self.north_walls(z))
        if z==VALLEY:walls|=self.valley_walls()
        if self.tide_story['active'] and z==Z('windmill_meadow') and not self.road_ready():
            road=SPOTS['road']
            walls.add((road['x'],road['y']))
        if z < OUTDOORS and (self.tide_story['active'] or self.roadworks):
            revealed = self.story_regions()
            walls.update((g['x'],g['y']) for g in GATES[z]
                         if g['kind']=='gate' and not self.gate_open(z,g['to'],revealed))
            # 修路的木栏有三格宽，两边也过不去。
            walls.update((g['x']+n,g['y']) for g in GATES[z] if g['kind']=='gate' and self.under_works(z,g['to']) for n in (-1,1))
        return walls | self.bay_walls(z)

    def wild_walls(self,z):
        # 野生伙伴不进赤岩谷的旧村子。
        walls=super().wild_walls(z)  # 逐层往下：北风山的断桥、砍树和石头都算
        return set(walls)|VILLAGE_CELLS if z==VALLEY else walls

    def interact(self,i,value):
        p=self.players[i]
        z=p['region']
        walls=self.walls(i,z)
        if isinstance(value,dict) and 'skill' in value:
            # 场景技能：走到障碍旁边，到了再用招式（skills.py）。
            found=self.skill_target(i,value['skill'])
            if not found: return
            dest,target=found
        elif isinstance(value,dict) and 'play' in value:
            # 坐下、堆沙堡这些小事：够得着就原地做，远一点先走过去。
            found=self.play_target(i,value['play'])
            if not found: return
            dest,target=found
            if dest==p['pos']:
                return self.play_use(i,target[1])
        elif type(value) is int and 0<=value<len(GATES[z]):
            gate=GATES[z][value]
            if gate['kind']=='gate' and self.road_blocked(z,gate['to']):
                if z==Z('windmill_meadow'):
                    return self.visit(i,'road')
                return self.notice(i,'麦田小径另一侧被卡比兽堵住了。')
            if gate['kind']=='gate' and self.under_works(z,gate['to']):
                return self.notice(i,'前面还在修路，过些日子再来吧。')
            if gate['kind']=='gate' and not self.gate_open(z,gate['to']):
                return
            dest=center(gate['x'],gate['y'])
            target=('gate',gate)
        elif value=='inspect' and z>=OUTDOORS:
            x,y=MAPS[z]['inspect']
            dest=center(x,y+1)
            target=('inspect',z)
        elif value=='counter' and z-OUTDOORS in GOODS:
            dest=center(5,3)
            target=('counter',z-OUTDOORS)
        elif isinstance(value,dict) and type(value.get('talk')) is int:
            n=value['talk']
            if not 0<=n<len(PEOPLE): return
            r,x,y=self.life.post(n)
            if r!=z: return
            choices=[center(*pt) for pt in neighbours(x,y) if clear(center(*pt),z,walls)]
            dest=min(choices,key=lambda pt:math.dist(p['pos'],pt))
            target=('talk',n)
        elif isinstance(value,dict) and type(value.get('prop')) is int:
            n=value['prop']
            if z<OUTDOORS or not 0<=n<len(FURNITURE[z-OUTDOORS]): return
            name,x,y,w,h,note=FURNITURE[z-OUTDOORS][n]
            choices=[center(*pt) for a in range(x,x+w) for b in range(y,y+h)
                     for pt in neighbours(a,b) if clear(center(*pt),z,walls)]
            dest=min(choices,key=lambda pt:math.dist(p['pos'],pt))
            target=('prop',name+' · '+note)
        elif value=='pier' and z in PIERS:
            x,y=PIERS[z]
            dest=center(x,y-1)
            target=('~',(z,x,y))
        elif isinstance(value,dict) and type(value.get('route')) is int and value['route'] in self.life.found:
            _,a,b,_=PASSAGES[value['route']]
            r,x,y=a if a[0]==z else b
            if r!=z: return
            dest=next(center(*pt) for pt in neighbours(x,y) if clear(center(*pt),z))
            target=('shortcut',(z,x,y))
        elif isinstance(value,list) and len(value)==2 and all(type(n) is int for n in value):
            x,y=value
            if z>=OUTDOORS or not (0<=x<WIDTH and 0<=y<HEIGHT): return
            kind=MAPS[z]['rows'][y][x]
            if kind not in 'TR~' or math.dist(p['pos'],center(x,y))>530: return
            choices=[center(*pt) for pt in neighbours(x,y) if clear(center(*pt),z,walls)]
            if not choices:
                return self.notice(i,'从边上靠近试试')
            dest=min(choices,key=lambda pt:math.dist(p['pos'],pt))
            target=(kind,(z,x,y))
        else:
            return
        self.stop(i)
        self.paths[i]=route(p['pos'],dest,z,travel=True,blocked=walls)
        if self.paths[i]:
            self.walk_to[i]=(dest,target)

    def arrive(self,i):
        p=self.players[i]
        dest,(kind,obj)=self.walk_to[i]
        self.stop(i)
        if math.dist(p['pos'],dest)>2: return
        if kind=='spot':return self.inspect(i,obj)
        if kind=='sign':return self.read_sign(i,obj)
        if kind=='skill':return self.use_skill(i,obj)
        if kind=='play':return self.play_use(i,obj)
        if kind=='gym':return self.gym_arrive(i,obj)
        if kind=='gate':
            return self.cross(i,obj)
        if kind in ('talk','counter'):
            if kind=='talk' and self.life.post(obj)[0]!=p['region']:
                return self.notice(i,'已经换地方了。')
            # 自助柜台朝北站；雾港的柜台屋里没有住户，不能按住户编号取位置。
            _,x,y=(obj+OUTDOORS,5,3) if kind=='counter' else self.life.post(obj)
            p['face']=4 if kind=='counter' else direction(x*TILE+12-dest[0],y*TILE+12-dest[1])
            return self.life.speak(self,i,obj,kind=='counter')
        if kind=='prop':
            return self.notice(i,obj)
        if kind=='inspect':
            self.finds[i].add(obj)
            p['face']=4
            if obj == HUT and self.ranch_evidence(i):
                return
            note=ROOMS[obj-OUTDOORS][6]
            clue=CLUE_HALVES.get(REGION_IDS[obj])
            if clue:
                # Two players each hold half of the evidence. Alone, you read both halves.
                extra='\n'.join(clue) if self.solo else clue[i]
                # 键里用房间的稳定 ID（旧存档的 evidence:16 在 saves.py 迁移时换成 ID）。
                self.seen[i]['evidence:'+REGION_IDS[obj]]=extra
                self.record(i,extra)
                note+='\n'+extra
            return self.notice(i,note)
        z,x,y=obj
        u,v=center(x,y)
        p['face']=direction(u-dest[0],v-dest[1])
        if self.life.passage(self,i,obj):
            return
        if kind=='~' and not ZONES[z].get('lava'):
            return self.life.cast(self,i,z,x,y)
        self.shakes[obj]=self.now
        if self.harvest.get(obj,0)>self.now:
            return self.notice(i,'刚刚找过了')
        self.harvest[obj]=self.now+45
        # 摇树、翻石头、拍水都会惊动附近的一只野生伙伴，让它朝你走过来。
        nearby=[m for m in self.local[z].values() if m['down']<=self.now and
                math.dist(m['pos'],dest)<285 and visible(m['pos'],dest,z)]
        if not nearby:
            return self.notice(i,{'T':'树叶沙沙响，什么也没掉下来。','R':'石头下有一道浅浅的爪印。'}.get(kind,'水下闪过一道银光。'))
        m=min(nearby,key=lambda m:math.dist(m['pos'],dest))
        a,b=m['pos']
        self.run(m,dest[0]-a,dest[1]-b,68)
        m.update(until=self.now+max(0,math.dist(m['pos'],dest)-28)/68,next=self.now+5)
        self.notice(i,FORMS[m['key']]+'听到了动静！')

    def companion_landing(self, origin, z, seat):
        """过门或传送时，在主角旁有路可走的地方给同行者留位。"""
        blocked = self.walls(seat,z)
        gap = INDOOR_COMPANION_GAP if z >= OUTDOORS else OUTDOOR_COMPANION_GAP
        x,y = origin
        for step in range(gap,0,-TILE):
            for dx,dy in ((1,0),(-1,0),(0,1),(0,-1)):
                point = [x+dx*step,y+dy*step]
                if clear(point,z,blocked) and visible(origin,point,z,blocked):
                    return point
        return origin.copy()

    def cross(self,i,obj):
        z=obj['to']
        if self.road_blocked(self.players[i]['region'],z):
            self.stop(i)
            return self.notice(i,'卡比兽堵住了麦田小径，先想办法让它挪开吧。')
        if not self.gate_open(self.players[i]['region'],z):
            self.stop(i)
            return
        if self.school_shut(i,z):
            return self.stop(i)
        if self.bay_hold_shut(z):
            self.stop(i)
            return self.notice(i,'黑衣人守着舱口，不让人进去。')
        if self.town_leaving(i,obj):
            return
        lake_entry = self.players[i]['region'] == Z('ranch') and z == LAKE
        leaving = self.players[i]['region'] == TOWN and z == Z('windmill_meadow')
        for seat in ([0,1] if self.solo else [i]):
            self.stop(seat)
            a=self.players[seat]
            a.update(region=z,pos=center(*obj['landing']),face=4 if z>=OUTDOORS else 0)
            if seat!=i:
                a['pos']=self.companion_landing(a['pos'],z,seat)
            self.events[seat]=self.notices[seat]=None
            self.changes[seat]+=1
            if z not in self.visited[seat]:self.visited[seat].append(z)
        if z == Z('ranch'):
            self.ranch_enter(i)
        if lake_entry and self.tide_story['active'] and self.lake_visible(LAKE_FIRST):
            self.tide_open(i,LAKE_FIRST)
        if (leaving and self.tide_story['active'] and self.tide_seen_gym()
                and not self.tide_story['departure'][i]):
            self.tide_open(i, 'tide_departure')

    def act(self,i,action,value):
        if type(action) is not str:
            return
        if action == 'title':
            return self.title_report(i,value)
        if self.lake_rides[i] or self.bay_held(i) or self.valley_watching(i) or self.town_act(i,action,value):
            return
        if action == 'run':
            # 「一直跑」是个人设置，对战中也能改。带布尔值时直接设定（客户端按本地记住的设置同步），否则切换。
            p = self.players[i]
            p['run'] = value if type(value) is bool else not p.get('run',False)
            return
        if self.fights[i]:
            fight=self.fights[i]
            if isinstance(fight,Trial):return fight.act(i,action,value)
            return fight.act(action,value,fight.seats.index(i))
        if self.results[i]:
            if action == 'ok':
                self.close_result(i)
            return
        if self.staff_approach[i]:
            if action=='gymReady':
                self.start_gym_staff(i,value)
            return
        p = self.players[i]
        z = p['region']
        self.ensure_wild_day(z)
        line = self.life.lines[i]
        if line and line['phase']=='fight' and action not in ('fish','reel'):
            # 拉线时只收按住 / 松开和剪线，走路、对战、交谈都不打断它。
            return
        if self.gym_act(i,action,value):return
        if self.ride_act(i,action,value):return
        if action=='joinWild':return self.join_wild(i,value)
        if action=='fish':
            return self.life.fish(self,i,value)
        if action=='reel':
            return self.life.reel(self,i,value)
        if action=='use':
            return self.life.use(self,i,value)
        if action=='rest':
            self.life.rest(self,i,value)
            return self.start_weather()
        if action=='buy':
            return self.life.buy(self,i,value)
        if action=='bye':
            self.life.talk[i]=None
            return
        if action == 'interact':
            return self.interact(i,value)
        if action == 'skill':
            return self.use_skill(i,value)
        if action == 'axis':
            # 第三个数可选：触屏摇杆推到底时为 1，这次移动按跑步速度走。
            if isinstance(value,list) and len(value) in (2,3) and all(type(n) in (int,float) and -1<=n<=1 for n in value):
                dx,dy = value[:2]
                if self.life.lines[i] and not (dx or dy): return
                self.stroll(i)
                length = max(1, math.hypot(dx,dy))
                if dx or dy:
                    self.axis[i] = (dx/length,dy/length,self.now+.34)
                    self.dash[i] = len(value)==3 and value[2]>0
        elif action == 'move':
            if isinstance(value,list) and len(value)==2 and all(type(n) is int and 0<=n<WIDTH*TILE for n in value):
                self.stroll(i)
                self.paths[i] = route(p['pos'],value,z,blocked=self.walls(i,z))
        elif action == 'approach' and type(value) is int:
            m = self.local[z].get(value)
            if m and math.dist(m['pos'],p['pos']) < 600:
                self.stop(i)
                self.paths[i] = route(p['pos'],m['pos'].copy(),z,blocked=self.walls(i,z))
                self.tracking[i] = value
        elif action == 'sneak':
            p['sneak'] = not p['sneak']
            self.quiet_at[i] = self.now+SNEAK_DELAY
        elif action == 'lead':
            if type(value) is int and 0 <= value < len(self.books[i]) and not self.books[i][value].get('released'):
                if value not in self.party[i] and len(self.party[i])<6:self.party[i].append(value)
                self.manage(i,['lead',value])
        elif action in ('throw','challenge') and type(value) is int and self.now >= self.cooldown[i]:
            m = self.local[z].get(value)
            info = self.capture(i,m) if m else None
            if not info:
                return
            if m.get('hooked') and m.get('owner')!=i:
                return self.notice(i,'这是好友钓上来的。')
            if action=='challenge' and info.down:
                return self.notice(i,'它已经趴下了。' if not info.reason else '这只是好友击倒的。')
            if action=='throw' and info.reason:
                return self.notice(i,info.reason if info.down else '先对战')
            if action=='throw' and self.ch4_holding(i):
                # 托球日：精灵球在归巢会会馆保管着（第四章），服务端直接拦下。
                return self.notice(i,HOLDING)
            bag = self.life.bags[i]
            if action=='throw':
                # 消耗当前球；用完后持久保存自动选中的下一种有库存的球。
                kind = shop.ball_kind(self.life,i)
                if not bag.get(kind):
                    return self.notice(i,'精灵球用完了。击败野生伙伴可补 1 个。')
                bag[kind] -= 1
                bag['ballPick'] = kind
                bag['ballPick'] = shop.ball_kind(self.life,i)
            self.stop(i)
            x,y = p['pos']
            u,v = m['pos']
            p['face'] = direction(u-x,v-y)
            if action == 'challenge':
                return self.start(i,m)
            coins = 0
            level, shiny, fresh = m['level'], bool(m.get('shiny')), False
            if self.rng.randrange(100) < info.rate:
                result = 'caught'
                self.take(m)
                self.downed.discard(m['id'])
                # 打趴下时金币已经给过了，收服时不再重复给。
                coins = self.remove(i,m,True,coins=not info.down)
                # 伙伴册里第一次出现这个物种：客户端弹出大号的收服奖励。
                fresh = sum(b['key']==m['key'] for b in self.books[i])==1
            elif info.down:
                # 趴着的伙伴挣脱了球，还趴在原地，倒计时照走。
                result = 'escaped'
            else:
                result = 'escaped'
                self.run(m,u-x,v-y,44)
                # One field attempt per trainer per spawn, even after switching partners.
                m['wary'] |= 1<<i
                m.update(until=self.now+1.1,next=self.now+1.6)
            self.cooldown[i] = self.now + 1.25
            self.events[i] = [self.now,result,m['key'],x,y,u,v,value,coins,
                              result=='caught' and len(self.books[i])-1 not in self.party[i],
                              # 10 新物种 11 等级 12 闪光 13 伙伴册总数（2 = 第一次自己收服）
                              fresh, level, shiny, len(self.books[i]),
                              # 14 稀有（钓上来的稀有伙伴、稀有档物种）：奖励弹窗更隆重
                              m['rank']>=5, partner_rarity(m['key'],m['rank'])]

        elif action in ('sign','warp','fly'):self.sign_act(i,action,value)
        else:self.trip_action(i,action,value)

    def run(self,m,dx,dy,speed):
        scale = speed/max(.01,math.hypot(dx,dy))
        m.update(velocity=(dx*scale,dy*scale),face=direction(dx,dy))

    def busy(self,i,include_walk=True):
        p=self.players[i]
        # 调查面板、屏息等待脚印、等好友回复邀请时也算忙：好斗的伙伴不会这时扑上来。
        # 单人模式的第二席是 AI 同伴，只会加入玩家开的野外对战（companion_joins），自己不能当发起人：
        # 好斗的伙伴扑它会开出一场没人载入的对战，最后以连接中断收场。
        return bool((self.solo and i==1) or (p.get('ride') or {}).get('ph') in ('on','off') or self.town_busy(i) or self.fights[i] or self.results[i] or p.get('battling') or (include_walk and self.walk_to[i]) or
                    self.life.talk[i] or self.life.lines[i] or self.offline[i] or
                    self.panel[i] or self.lurk[i] or self.invite or self.valley_watching(i))

    def temperament(self,m,near,dt,i):
        z=m['region']
        a=decide(m,near,Ctx(now=self.now,rng=self.rng,sky=self.sky,zone_is_town=z==TOWN or (z<OUTDOORS and bool(ZONES[z].get('town'))),indoor=z>=OUTDOORS,
                             player_busy=self.busy(i) or bool(self.rest[i]),grace_until=max(self.grace[i],self.cooldown[i]),
                             lead_level=self.books[i][near['slot']]['level'],
                             has_line_of_sight=visible(m['pos'],near['pos'],z)))
        m['emote']=EMOTE_CODES.get(a.emote,0)
        if a.kind=='engage':
            m['velocity']=(0,0)
            m.update(until=self.now,next=self.now+a.hold)
            return self.engage(i,m)
        if a.speed:self.run(m,a.dx,a.dy,a.speed)
        else:
            m['velocity']=(0,0)
            if a.dx or a.dy:m['face']=direction(a.dx,a.dy)
        m.update(until=self.now+a.hold,next=self.now+a.hold)
        self.step_wild(m,dt)

    def engage(self,i,m):
        """好斗的野生伙伴扑到身上：和点「对战」一样开一场。"""
        if self.busy(i) or self.rest[i] or self.now<max(self.grace[i],self.cooldown[i]):return
        # 驱兽香囊起效时好斗的伙伴不扑人。
        if shop.repelled(self,i):return
        info=self.capture(i,m)
        if not info or info.down:return
        self.stop(i)
        p=self.players[i]
        p['face']=direction(m['pos'][0]-p['pos'][0],m['pos'][1]-p['pos'][1])
        self.notice(i,FORMS[m['key']]+'扑了过来！')
        self.start(i,m)

    def step_wild(self,m,dt):
        x,y = m['pos']
        vx,vy = m['velocity']
        dest = [x+vx*dt,y+vy*dt]
        walls = self.wild_walls(m['region'])
        # 第一章的好斗物种追人也不会追到出入口跟前（验收第 5 条）。
        calm = m['key'] not in ROAMING_AGGRESSIVE or calm_spot(m['region'],dest)
        if calm and self.now < m['until'] and clear(dest,m['region'],walls) and visible(m['pos'],dest,m['region'],walls) and self.roomy(m,dest):
            m['pos'] = dest
        else:
            m['velocity'] = (0,0)

    def crowd(self,z):
        """z 区里会走动的人：住户和玩家（野生伙伴不往他们身边凑，也不在他们眼前补位）。"""
        return [r.pos for r in self.life.residents if r.z==z]+[p['pos'] for p in self.players if p['region']==z]

    def roomy(self,m,dest):
        """走动不扎堆、不钻到住户和地点跟前、不离家太远（spacing.roomy）。好斗的冲锋不受限。"""
        if m.get('temper_state',{}).get('mode')=='charge':
            return True
        z=m['region']
        return roomy(z,m['pos'],dest,m['home'],[o['pos'] for o in self.local[z].values() if o is not m],
                     [r.pos for r in self.life.residents if r.z==z])

    def wander(self,m,near,dt):
        if m['down'] > self.now or m.get('hooked'):
            # 趴下的、刚钓上岸的都待在原地。
            m['emote']=0
            return
        if m.get('water'):
            return self.swim(m,near,dt)
        x,y = m['pos']
        if m['next'] <= self.now:
            dx,dy = x-near['pos'][0], y-near['pos'][1]
            d = math.hypot(dx,dy)
            if m['key']=='ditto' and d>90:
                m['velocity']=(0,0)
                return
            seat=next((n for n,p in enumerate(self.players) if p is near),None)
            if m['key']=='weedle' and self.ambush.get(m['region'],0)>self.now and d<240:
                self.run(m,-dx,-dy,min(72,d))
            elif m['key']=='scyther' and d<95:
                # 飞天螳螂是常青林的伏击者：不亮感叹号直接扑过来，贴身就开战。
                if d<=20 and seat is not None:
                    m['velocity']=(0,0)
                    m.update(until=self.now,next=self.now+8)
                    return self.engage(seat,m)
                self.run(m,-dx,-dy,min(105,d*1.3))
            elif m['key']=='pichu' and self.sky in ('小雨','阵雨','雷雨') and m['region']<OUTDOORS and ZONES[m['region']].get('rain_pichu'):
                u,v=center(*ZONES[m['region']]['rain_pichu'])
                self.run(m,u-x,v-y,min(65,math.hypot(u-x,v-y)))
            elif seat is not None:
                # 每个物种的性格（胆小、亲人、好奇、好斗、慵懒、爱玩……）见 temperament.py。
                return self.temperament(m,near,dt,seat)
            else:
                self.run(m,self.rng.uniform(-1,1),self.rng.uniform(-1,1),12)
            m['emote']=0
            m.update(until=self.now+self.rng.uniform(.6,1.4),next=self.now+self.rng.uniform(2,4))
        self.step_wild(m,dt)

    def tick(self,dt):
        self.now += dt
        self.life.tick(self,dt)
        self.tick_trip()
        self.tick_skills()
        self.tick_ch2()
        self.tick_ch3()
        self.tick_ch4()
        self.tick_ch5()
        self.tick_north(dt)
        self.tick_lake()
        self.tick_gyms()
        self.tick_fog()
        rolling=self.tick_play(dt)
        self.tick_school()
        self.tick_bay()
        self.tick_valley()
        self.tick_town(dt)
        self.tick_mounts(dt)
        for i,p in enumerate(self.players):
            if self.lake_rides[i] or self.bay_held(i) or self.valley_watching(i) or self.town_hold(i) or self.gym_held(i) or p.get('ride'):
                continue
            x,y = p['pos']
            z=p['region']
            walls=self.walls(i,z)
            if self.walk_to[i] and not self.paths[i]:
                self.arrive(i)
                continue
            # 单人模式的同伴跟着玩家的跑步设置走，免得被甩在后面。
            run = p.get('run',False) or self.dash[i] or bool(self.solo and i and self.players[0].get('run',False))
            speed = walk_speed(p['sneak'], run, self.life.sprint[i]>self.now)
            if not p['sneak']:
                speed *= shop.equipped(self,0 if self.solo and i else i,'speed',1)
            if self.tracking[i] is not None:
                m = self.wild.get(self.tracking[i])
                if not m or (math.dist(m['pos'],p['pos']) < 62 and visible(m['pos'],p['pos'],z)):
                    self.stop(i)
                elif not self.paths[i]:
                    self.tracking[i] = None
            path = self.paths[i]
            if self.solo and i:
                leader=self.players[0]
                gap=INDOOR_COMPANION_GAP if z>=OUTDOORS else OUTDOOR_COMPANION_GAP
                target=leader['pos']
                same_region=z==leader['region']
                distance=math.dist(p['pos'],target) if same_region else 0
                if not same_region or (distance<=gap and visible(p['pos'],target,z,walls)):
                    path.clear()
                elif self.now>=self.brain:
                    self.brain=self.now+.4
                    if path or distance>gap+TILE or not visible(p['pos'],target,z,walls):
                        self.paths[i]=path=route(p['pos'],target,z,True,walls)
            elif self.offline[i] and not self.fights[i] and not self.results[i] and self.now>=self.brain:
                self.brain=self.now+.5
                partner=self.players[1-i]
                if z==partner['region'] and math.dist(p['pos'],partner['pos'])>56:
                    self.paths[i]=path=route(p['pos'],partner['pos'].copy(),z,True,walls)
            steering = bool(self.axis[i] and self.axis[i][2] > self.now)
            if steering:
                dx,dy,_ = self.axis[i]
                dx,dy = dx*speed*dt,dy*speed*dt
            elif path:
                u,v = path[-1]
                scale = min(1, speed*dt/max(.01,math.hypot(u-x,v-y)))
                dx,dy = (u-x)*scale,(v-y)*scale
                if scale == 1:
                    path.pop()
            else:
                p['moving'] = False
                continue
            slip = round_corner(x,y,dx,dy,z,walls) if steering else 0
            x,y = step_player(x,y,dx,dy,z,walls,slip,steering)
            p.update(pos=[x,y],face=direction(dx,dy),moving=True)
        # At rest avoid streaming the whole landscape at LAN movement rates.
        if self.now < self.refresh and not rolling and not any(p['moving'] for p in self.players):
            return False
        step = self.now - self.last_refresh
        self.last_refresh = self.now
        self.refresh = self.now+.12
        self.get_up()
        self.tick_hooked()
        for z in {p['region'] for p in self.players}:
            self.ensure_wild_day(z)
            visitors=[p for p in (self.players[:1] if self.solo else self.players) if p['region']==z and not p.get('battling')]
            if not visitors: continue
            # 用副本遍历：好斗的伙伴扑上来会开战，开战时会把它从 local 里拿走。
            for m in list(self.local[z].values()):
                if m['id'] not in self.local[z]:continue
                visitors=[p for p in visitors if not p.get('battling')]
                if not visitors:break
                x,y=m['pos']
                if any(abs(x-p['pos'][0])<520 and abs(y-p['pos'][1])<420 for p in visitors):
                    # A quiet trainer or a solo companion must not hide a running friend's approach.
                    near=min(visitors,key=lambda p:math.dist(p['pos'],m['pos']) +
                             (73 if p['sneak'] and m['key'] in SKITTISH else 0))
                    self.wander(m,near,step)
        if len(self.shakes)>12:
            self.shakes={k:t for k,t in self.shakes.items() if self.now-t<1}
        if len(self.harvest)>80:
            self.harvest={k:t for k,t in self.harvest.items() if t>self.now}
        return True

    def hook(self,i,key,level,rank):
        """钓上来的伙伴：落在钓鱼的人身边，只有他能对战、打倒后投球；没人理 HOOK_STAY 秒后跳回水里。"""
        p = self.players[i]
        z = p['region']
        if z >= OUTDOORS:
            return None
        if p.get('ride'):
            return self.hook_afloat(i,key,level,rank)
        cx,cy = cell(p['pos'])
        walls = self.wild_walls(z)
        spots = [center(cx+dx,cy+dy) for dx,dy in ((-1,0),(1,0),(-1,-1),(1,-1),(0,-1),(-1,1),(1,1),(0,1))]
        # 挑一格离两位训练家（含单人模式的同伴）最远的空地，别和人叠在一起。
        others = [o['pos'] for o in self.players if o['region']==z and o is not p]
        free = [q for q in spots if clear(q,z,walls)]
        # 别落在对战地点（霸主、道馆、劲敌……会挪到的格子）旁边一格以内，免得按钮和对战地点抢（spacing.battle_cells）。
        fights = battle_cells(z)
        free = [q for q in free if all(max(abs(cell(q)[0]-a),abs(cell(q)[1]-b))>1 for a,b in fights)] or free
        spot = max(free, key=lambda q: min([math.dist(q,o) for o in others] or [0])) if free else list(p['pos'])
        m = self.spawn(z,spot,key)
        m.update(key=key,level=level,rank=rank,hooked=self.now+HOOK_STAY,owner=i,velocity=(0,0),
                 until=0,next=self.now+HOOK_STAY,face=direction(p['pos'][0]-spot[0],p['pos'][1]-spot[1]))
        self.hooked.add(m['id'])
        return m

    def tick_hooked(self):
        for ident in list(self.hooked):
            m = self.wild.get(ident)
            if m is None:
                # 正在对战的不在野外；收服了、跑掉了就不用再管。
                if not any(f and getattr(f,'target',None) is not None and f.target.get('id')==ident for f in self.fights):
                    self.hooked.discard(ident)
                continue
            if m['down'] > self.now or m['hooked'] > self.now:
                continue
            self.hooked.discard(ident)
            self.take(m)
            self.notice(m['owner'],FORMS[m['key']]+'等不及，扑通一声跳回了水里。')

    def view(self,i):
        if self.fights[i]:
            f=self.fights[i]
            return dict(f.scene(i) if isinstance(f,Trial) else f.scene(), wallet=self.life.coins[i])
        if self.results[i]:
            return dict(self.results[i], wallet=self.life.coins[i])
        x,y = self.players[i]['pos']
        z = self.players[i]['region']
        self.ensure_wild_day(z)
        nearby = []
        with_ally = self.companion_joins(i)
        health = wild_health(len(active_slots(self,i)),self.books[i][self.players[i]['slot']]['level'])*(WILD_ALLY_HEALTH if with_ally else 1)
        strength = WILD_ALLY_STRENGTH if with_ally else 1
        for m in self.local[z].values():
            u,v = m['pos']
            if abs(x-u)<435 and abs(y-v)<335:
                info = self.capture(i,m)
                if not info:
                    info = Capture(0,'',0,0,False)
                # 下标 8：趴下剩余秒数；12：是不是自己打趴的。
                down = min(DOWN_SECONDS,max(0,math.ceil(m['down']-self.now)))
                nearby.append([m['id'],m['key'],round(u),round(v),m['face'],any(m['velocity']),
                               m['level'],info.rate,down,info.reason,
                               info.quiet,info.behind,int(bool(down) and i in m.get('down_team',[m['down_by']])),m['size'],m['shiny'],m['nature'],
                               0 if down else m.get('emote',0),
                               # 17 刚钓上岸（1 自己钓的，2 好友钓的）
                               (1 if m['owner']==i else 2) if m.get('hooked') else 0,
                               difficulty(self,i,m['key'],m['level'],health=health,strength=strength,ally=with_ally),
                               # 19 在水里（远处只看得到影子）
                               int(bool(m.get('water')))])
        gain=self.gains[i] if self.gains[i] and self.now-self.gains[i][1]<8 else None
        ally=self.nearby_wild_fight(i)
        return self.fog_mask(i, dict(kind='field', joinWild=dict(id=ally.game.id,name=FORMS[ally.target['key']]) if ally else None, wild=nearby, gymStaff=list(self.gym_staff(i)), gym=self.gym_scene(i), gymGreeting=self.gym_greeting(i), gain=gain, trip=self.trip_view(i),book=self.books[i].copy(),
                    events=[e if e and self.now-e[0]<1.6 and self.players[n]['region']==z
                            else None for n,e in enumerate(self.events)],
                    shakes=[[a,b] for (r,a,b),t in self.shakes.items() if r==z and self.now-t<.55],
                    finds=sorted(self.finds[i]),
                    notice=self.notices[i] if self.notices[i] and self.now-self.notices[i][0]<4 else None,
                    busy=self.now<self.cooldown[i], **self.life.view(self,i), **self.travel_view(i), **self.skills_view(i), **self.play_view(i)))
