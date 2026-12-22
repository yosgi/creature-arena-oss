"""Optional encounters and persistent decisions. Nothing here gates the starting routes."""
from math import dist,atan2
import people
from tide_story import STORY_SPOTS, DRAGON_SPOTS
from lake_story import LAKE, FIRST as LAKE_FIRST, NET as LAKE_NET, LAPRAS as LAKE_LAPRAS, SHORE as LAKE_BANK, ISLAND as LAKE_DOCK, LEGEND as LAKE_LEGEND, STORY as LAKE_STORY, DRAGON as LAKE_DRAGON, DRAGON_SPOT, SITES as LAKE_SITES, RAIN as LAKE_RAIN
from regions import LAKE_SHORE, LAKE_ISLAND
import school_story
from school_story import STORY as SCHOOL_STORY, SPOT_KEYS as SCHOOL_SPOTS
from ranch_story import RANCH, FRAUD, SHEEP, SHEEP_HOME, STORY as RANCH_STORY, CHOICE as RANCH_CHOICE, EVIDENCE as RANCH_EVIDENCE, HERDER_LOOK as RANCH_HERDER_LOOK
import fog_story
from fog_story import STORY as FOG_STORY, SPOT_KEYS as FOG_SPOTS
from random import Random
from regions import MAPS,OUTDOORS,ROOMS,center,cell,clear,route,NAMES,neighbours,GYM_ROOMS,Z,STORM_ZONES,visible
from field_data import LINES,FORMS,ROOT,CATALOG,ability,POOLS,partner_rarity
from encounter import member,reward,capped
from growth import level_cap,legend_level,BENCH_SHARE,CHAMPION_CAP
import secrets
from trials import Trial,difficulty,POWER
from formation import suggest,verdict,advice
from release import Release
# 第三章由 chapter3.py 接管面板的地点（chapter3 不在模块顶层导入 journey，这里可以直接导入）。
import chapter3
from chapter3 import STORY as CH3_STORY
# 第四章由 chapter4.py 接管面板的地点（同样不在模块顶层导入 journey）。
import chapter4
from chapter4 import STORY as CH4_STORY, SEAT_SPOTS as CH4_SEAT_SPOTS, HELD_GAIN
import bay_story
from bay_story import STORY as BAY_STORY, QUIET as BAY_QUIET
# 第五章（chapter5.py）同理：接管面板的地点、可见性另判的地点、按人挡住的地点。
import chapter5
from chapter5 import STORY as CH5_STORY, VISIBLE as CH5_VISIBLE
# 北风山《断桥》（north_story.py）同理：接管面板的地点。
import north_story
from north_story import STORY as NORTH_STORY, SPOT_KEYS as NORTH_SPOTS, ACT as NORTH_ACT

SPOTS={}
def spot(key,z,x,y,name,kind='clue',form='',level=0,**extra):
    # Anchor interactions on reachable land, including those drawn over water.
    used={(s['x'],s['y']) for s in SPOTS.values() if s['z']==z}
    x,y=min(((a,b) for b,row in enumerate(MAPS[z]['rows']) for a,k in enumerate(row)
             if k in '.,=+' and (a,b) not in used),
            key=lambda q:dist(q,(x,y)))
    SPOTS[key]=dict(id=key,z=z,x=x,y=y,name=name,kind=kind,form=form,level=level,**extra)

# 沉船湾《烧起来的渔村》（bay_story.py）：暴鲤龙、三处小鲤鱼王、村民、屋子和底舱。
bay_story.register(spot)
spot('village',Z('red_rock_valley'),33,26,'没有影子的村庄','boss','ninetales',8,terrain='lava',ally='vulpix',power=4.5)
spot('road',Z('windmill_meadow'),59,24,'山路上的鼾声','boss','snorlax',5,terrain='grass',ally='teddiursa',power=1.4)
spot('tide',Z('tide_town'),36,29,'潮汐道馆','gym','wartortle',5,terrain='water',ally='marill',
     bench=['psyduck'],bench_level=3,power=1.1,badge='浪花徽章')
spot('wind',Z('room.wind_gym'),*GYM_ROOMS['room.wind_gym']['stage'],'牧风道馆','gym','ampharos',9,terrain='electric',ally='raichu',
     bench=['flaaffy','jolteon'],power=1.2,badge='风铃徽章')
spot(FRAUD,RANCH,33,29,'阿响','gym_staff','zubat',6,prize=0)
spot(SHEEP,RANCH,33,32,'小卷','clue','mareep')
spot(LAKE_FIRST,LAKE,7,23,'水君','boss','suicune',10,terrain='water',stand=('ampharos',14),prize=0)
spot(LAKE_NET,LAKE,31,32,'被网缠住的拉普拉斯','gym_staff','murkrow',7,prize=0)
spot(LAKE_BANK,LAKE,*LAKE_SHORE,'拉普拉斯渡口','story','lapras')
spot(LAKE_DOCK,LAKE,*LAKE_ISLAND,'返回湖岸','story','lapras')
# 保留旧地点 ID，让猫老大的追踪进度和战绩能从已有存档读取。
z=Z('tide_town')
spot('elite9',z,23,32,'隐秘足迹','elite','persian',3,terrain='grass',ally=POOLS[z][1],
     hint='一串湿脚印绕到了灯塔后面。',power=.6)
# ---- 第一章（枫树林、果园坡、枫桥镇）。剧情逻辑在 chapter1.py。----
# 进化故事霸主「守着树洞的獾」：可以直接打，也可以循着蜂蜜味找来蜜果把它引开（STEPS['hollow']）。
spot('hollow',Z('maple_wood'),12,13,'守着树洞的獾','boss','cragbadger',10,terrain='grass',ally='hollowbadger',power=1.6)
spot('honey',Z('maple_wood'),20,9,'淌蜜的老枫树')
spot('fruit',Z('orchard_slope'),43,30,'挂满蜜果的老树')
# 迷路的伙伴：绕圈的小枫 → 两串脚印 → 小满 → 归巢会帐篷。
spot('lost_pup',Z('maple_wood'),22,30,'原地绕圈的小伙伴','story','mapleling',transient=True)
spot('lost_prints0',Z('maple_wood'),30,19,'小小的脚印',transient=True)
spot('lost_prints1',Z('maple_wood'),36,13,'小小的脚印',transient=True)
spot('xiaoman',Z('maple_wood'),42,9,'小满','story',transient=True)
spot('xiaoman_tent',Z('room.homing_tent'),1,7,'小满','story')
spot('tent_keeper',Z('room.homing_tent'),4,4,'归巢会的苇姨','story')
spot('hatch_nest',Z('room.homing_tent'),7,5,'孵蛋箱','story')
# 枫桥镇车站的售票处、站台长椅和枫桥双人道馆由下面的 install_maple() 登记（坐标见 MAPLE_PLACES）。
# 小灯：序章里那只年迈的电龙。傍晚坐在灯塔下看海，读过足够多的旧物才会明白它在等什么。
spot('lamplight',Z('tide_town'),31,34,'灯塔下的电龙','story','ampharos')
# 主人和小咩利羊的旧照片（dragon_photo.py）。
spot('old_photo',Z('room.lighthouse'),9,6,'小桌上的旧照片','story')
# 小灯要读的旧物：先要灯塔，再凑齐灯塔、照相馆、沉船底舱三处（LAMP_KEY），一共读到四处。
LAMP_KEY={Z('room.lighthouse'),Z('room.photo_studio'),Z('room.wreck_hold')}
LAMP_ROOMS=LAMP_KEY|{Z('room.windmill'),Z('room.bakery'),Z('room.miner_shelter')}
LAMP=('年迈的电龙坐在灯塔台阶上，望着沉船湾的方向。尾巴尖的灯一下一下地亮着。',
      '你说起灯塔里的救援日志。电龙转过头，用鼻子碰了碰你的口袋，又回去看海。',
      '它一直盯着太阳，好像在等天黑。',
      '太阳沉进海里。电龙站起来，尾巴上的灯对准了沉船湾：三短，三长，再三短。',
      '电龙靠着你坐下，尾巴上的灯慢慢暗了。它好像没那么着急了。')
LAMP_END=('远处的海面上，好像有一点光回应了一下。也许只是浪花。'
          '电龙把一枚褪色的救援队徽章放进你手心。背面刻着两个字：白川。')
# 卡比兽被叫醒后挪到的格子；雷雨时雷公落在别的雷雨区的格子（locations 用，spacing.battle_cells 也读）。
ROAD_AWAKE=(58,27)
ROAD_WALK_TIME=2.4
STORM_SPOT=(32,24)
for row in [
    ('well','red_rock_valley',24,20,'没有倒影的井'),('flowers','red_rock_valley',38,32,'重复落下的花束'),
    ('flute','windmill_meadow',33,19,'磨坊外的竹笛'),('nest','evergreen_wood',38,21,'嗡嗡作响的蜂巢'),
    ('spring','starfall_lake',32,31,'发黑的泉眼'),('reed','tide_town',30,26,'芦苇中的小包'),
    ('rock','rocky_shore',30,24,'松动的岩壁'),('lamp','moonview_cave',34,26,'熄灭的矿灯'),
    ('ford','starfall_lake',33,27,'漂浮的木桶')]:
    key,zid,*rest=row
    spot(key,Z(zid),*rest)
LEGENDS={
    'raikou':('雷云下的影子','雷声刚落，它已经站在了高处。身上的电光把雨丝照得发白。'),
    'entei':('热浪里的影子','地面烫得冒烟。炎帝低吼一声，火山灰从它脚边腾了起来。'),
    'suicune':('泉边的影子','雨点落在清澈的泉面上。水君踏着水走过来，没有激起一点波纹。'),
    'mew':('林间的粉色光点','一团粉色的光绕着你转了一圈。梦幻歪着头，好像在等你说点什么。'),
    'ho-oh':('晨光里的彩虹','天边划过一道彩虹。凤王落在灯塔旁，羽毛把晨光染成了金色。'),
}
# 传说的等级按徽章档位走（progression.json 的 legend_tiers，见 growth.legend_level）：
# 雷公、炎帝、水君始终 10 级；2 枚徽章以后梦幻升到 14 级、凤王升到 13 级（凤王 14 级时探针单人胜率只有 33%）。
# 2 枚以下全部和原来一样是 10 级。
for key,zid,x,y,land in [('raikou','windmill_meadow',26,26,'electric'),('entei','red_rock_valley',52,19,'lava'),
                         ('suicune','starfall_lake',26,35,'water'),('mew','mist_pines',29,27,'grass'),
                         ('ho-oh','tide_town',26,29,'lava')]:
    spot(key,Z(zid),*( (42,29) if key==LAKE_LEGEND else (x,y) ),LEGENDS[key][0],'legend',key,10,terrain=land,ally='absol',
         **({'power':{'entei':2.8,'mew':1.6}[key]} if key in ('entei','mew') else {}))

# ---- 枫桥双人道馆（第一章收尾，见 docs/content_expansion_plan.md M1）----
# 馆主是车站便当铺的双胞胎：姐姐阿穗、弟弟阿麦，信条「两个人吃饭才香」。
# 阿穗领衔：红枫鹿的进化形炽枫鹿 Lv12，替补孵巢鸟、啄木小鹟 Lv10；阿麦带一只枫铃鼠坐第二席。
# 这座道馆只能两人一起打（duo）：双人时两位玩家都出牌，单人由 AI 同伴（劲敌）接第二席，
# 走的是 Trial 现成的合作席位（solo 时第二席自动托管）。
# 倍率由 balance_report.py --battles --only=maple 定：2v2 里玩家方有 6 只、馆方 4 只，1.25 起步时两种都是 100%。
# 探针（24 种子 × 4 组首发）：2.6 → 单人 100%；3.5 → 单人 88%、合作 92%；3.7 → 单人 75%、合作 82%。
# 单人（AI 第二席）和合作只差第二席低两级，胜率几乎一样，单人 50～75% 和合作 ≥90% 不能同时满足；
# 取 3.5，保住合作的下限，单人偏易。见 docs/content_expansion_plan.md M1 道馆。
MAPLE_GYM=dict(name='枫桥双人道馆',kind='gym',form='emberstag',level=12,terrain='grass',
               bench=['nestkeeper','tapwren'],bench_level=10,ally='mapleling',ally_level=10,ally_power=1.0,
               power=3.5,badge='枫叶徽章',duo=True,trainers=(7,11))
# 枫桥镇的两处钩子：拿到枫叶徽章后，售票处发回程票，站台长椅可以约劲敌战。
# 钩子完成的标志：纪念册里有对应的一页。
MAPLE_KEEPSAKE={'ticket_booth':'return_ticket','station_bench':'bench_duel'}
MAPLE_HOOKS={'ticket_booth':dict(name='售票处',kind='hook',form=''),
             'station_bench':dict(name='站台长椅',kind='hook',form='')}
# 三处地点的坐标：道馆在 room.maple_gym 里，售票处和长椅在枫桥镇北边的车站前。
MAPLE_PLACES={'maple':('room.maple_gym',*GYM_ROOMS['room.maple_gym']['stage']),'ticket_booth':('maple_bridge',29,15),
              'station_bench':('maple_bridge',36,15)}


def install_maple(places=None):
    """把枫桥三处地点登记进 SPOTS。区域还没画出来的跳过；返回登记了哪些。"""
    from regions import REGION_INDEX
    done=[]
    for key,(rid,x,y) in (places or MAPLE_PLACES).items():
        if rid not in REGION_INDEX:continue
        content=dict(MAPLE_GYM if key=='maple' else MAPLE_HOOKS[key])
        name,kind,form=content.pop('name'),content.pop('kind'),content.pop('form')
        level=content.pop('level',0)
        spot(key,Z(rid),x,y,name,kind,form,level,**content)
        done.append(key)
    return done


install_maple()
# 精英不会站在第一处足迹上。每只沿两处新痕迹走到藏身处，等它现身后才能挑战。
# 文案依次为：第二处痕迹、第三处痕迹、藏身处、现身，最后一项是现身条件未满足时的提示。
TRAIL_TEXT={
    'elite9':('脚印在鱼篓旁边转了一圈，篓里少了一条小鱼。','屋檐上传来轻轻的铃铛声，一闪就不见了。',
              '两个木箱之间的缝隙里，有一条尾巴在慢慢地摇。','猫老大从箱子后面踱出来，叼着的小鱼掉在了地上。',''),
}
TRAIL_STAY=(7,3.5)
TRAIL_COVER={'elite9':'TF'}
COMPASS=['东','东南','南','西南','西','西北','北','东北']
# 第一章由 chapter1.py 接管面板的地点（和 chapter1.STORY 一致；这里写一份，免得互相导入）。
# 售票处和站台长椅是道馆的钩子（kind='hook'，见 hook_text），不归 chapter1.py。
CH1_STORY={'lost_pup','lost_prints0','lost_prints1','xiaoman','xiaoman_tent','tent_keeper','hatch_nest'}
# 第二章（chapter2.py）接管面板 / 可见性的地点。chapter2 在本文件末尾导入时自己登记进来。
CH2_STORY=set()
CH2_VISIBLE=set()
# 牧场的三段小故事（ranch_life.py），同样由那边登记。
FARM_STORY=set()


def place_name(z):
    """野外或屋子的名字（剧情地点也可能在屋里）。"""
    return NAMES[z] if 0<=z<OUTDOORS else ROOMS[z-OUTDOORS][4]


def heading(a,b):
    from math import atan2,pi
    return COMPASS[round(atan2(b[1]-a[1],b[0]-a[0])/(pi/4))%8]


def plan_trail(key):
    """A second mark and then the den, each 8-13 tiles on, off the road and beside cover."""
    from math import atan2,pi
    s=SPOTS[key]
    z=s['z']
    rows=MAPS[z]['rows']
    rng=Random(key)
    avoid=[(t['x'],t['y']) for t in SPOTS.values() if t['z']==z and t['id']!=key]
    avoid+=[(g['x'],g['y']) for g in MAPS[z]['gates']]+[(x,y) for x,y,_ in MAPS[z]['buildings']]
    near=TRAIL_COVER.get(key,'TR')
    def cover(x,y):
        return sum((rows[y+dy][x+dx] in 'TR~')+2*(rows[y+dy][x+dx] in near) for dx in (-1,0,1) for dy in (-1,0,1))
    points=[(s['x'],s['y'])]
    bearing=rng.uniform(-pi,pi)
    for _ in range(2):
        px,py=points[-1]
        best=None
        for y in range(3,len(rows)-3):
            for x in range(3,len(rows[0])-3):
                d=dist((x,y),(px,py))
                if rows[y][x] not in '.,' or not 8<=d<=13 or cover(x,y)<3:continue
                if min(dist((x,y),q) for q in avoid+points)<5:continue
                walk=route(center(px,py),center(x,y),z,True)
                if not walk or len(walk)>2.2*d+4:continue
                turn=abs((atan2(y-py,x-px)-bearing+pi)%(2*pi)-pi)
                score=cover(x,y)-2.2*turn+rng.random()
                if not best or score>best[0]:best=(score,(x,y))
        points.append(best[1])
        bearing=atan2(best[1][1]-py,best[1][0]-px)
    return points


TRACKS=[[key,name,Z(a),Z(b)] for key,name,a,b in [
    ['bay','潮汐暗道','shipwreck_bay','starfall_lake'],['bridge','山脊石桥','north_wind','red_rock_valley'],
    ['road','牧场山径','windmill_meadow','ranch'],['village','褪色的古道','red_rock_valley','mist_pines'],
    ['school','放学小路','mist_pines','windmill_meadow'],['rock','穿岩隧道','rocky_shore','moonview_cave'],
    ['lamp','矿灯小径','moonview_cave','north_wind'],['ford','浅水航道','starfall_lake','white_sand']]]

# ---- 战后成长清单（结算画面逐只列出：谁拿了经验、谁升级、谁进化、谁卡在上限） ----
SHARE_WORD={0.5:'一半'}


def share_rule():
    """结算画面最下面那一行规则说明。"""
    if not BENCH_SHARE:
        return '只有上场的伙伴拿经验，没上场的不加。'
    part=SHARE_WORD.get(BENCH_SHARE,'%d%%'%round(BENCH_SHARE*100))
    return '上场的伙伴拿全额经验，队伍里没上场的拿'+part+'「跟队经验」。'


NO_XP={'loss':'没有打赢，这场不加经验。','draw':'平手，这场不加经验。','error':'连接中断，这场不算。',
       'repelled':'水君自己退走了，没有分出胜负，这场不加经验。',
       'duel':'劲敌对战是切磋，不加经验。','rematch':'先赢下原道馆，这场复赛才算数，不加经验。'}


def growth_row(n,before,after,fought,lead):
    """一只伙伴的战后变化。bar = [之前经验, 之前本级起点, 之前升级所需, 之后经验, 之后本级起点, 之后升级所需]，客户端据此画经验条动画。"""
    def mark(m):
        return [m.get('xp',0),m.get('floor',m.get('xp',0)),m.get('next')]
    return dict(slot=n,key=after.get('key'),old=before['form'],form=after['form'],
                prior=before['level'],level=after['level'],gained=after['xp']-before['xp'],
                fought=fought,lead=lead,levelled=after['level']>before['level'],
                evolved=after['form']!=before['form'],capped=after.get('next') is None,
                shiny=bool(after.get('shiny')),bar=mark(before)+mark(after))


def cap_hint(rows,cap):
    """有伙伴卡在等级上限时的一句提示。"""
    if not any(r['capped'] for r in rows):return ''
    if cap>=CHAMPION_CAP:return '已到最高等级 Lv.%d。'%cap
    return '已到等级上限 Lv.%d：再拿一枚徽章（或通过四天王）才能继续升级。'%cap


def result_id():
    """结算编号：客户端据此只播一次进化仪式（重连、重绘都不重播）。不动对战用的随机数。"""
    return secrets.token_hex(6)


DUEL=dict(id='duel',kind='duel',name='劲敌对战')
# 枫桥站台长椅上约的劲敌战：规则和手记里的「劲敌对战」一样，只是真实胜负另记进纪念册。
BENCH_DUEL=dict(id='bench_duel',kind='duel',name='站台长椅的劲敌战')
DUELS={'duel':DUEL,'bench_duel':BENCH_DUEL}
DUEL_COOLDOWN=30
def plain_duel(invite):
    # 野外随手约的劲敌战（不是根桥、铁索桥那样的剧情战，也不是长椅）。
    return invite['id']=='duel' and not invite.get('rival2') and not invite.get('rival3')
SKILLS={'rock':'碎岩','lamp':'照明','ford':'渡水','reed':'寻物'}
TRAILS={k:plan_trail(k) for k,v in SPOTS.items() if v['kind']=='elite'}
CLUES={
    'well':'井底只有天空。你明明就站在井边。',
    'flowers':'一枝花还没落地，另一枝一模一样的花又从她手里滑了下来。',
    'flute':'吹一下，山路那边的鼾声就停一阵。',
    'nest':'蜂巢里挤满了幼虫。树下的蜂群朝这边飞了过来。',
    'spring':'捞起泉眼里的废网。水底有一枚浅蓝色的脚印。',
    'honey':'树皮上淌着金黄的蜂蜜，甜味顺着风往东边飘。岩爪獾隔一会儿就抬起鼻子朝这边嗅。也许东边的果园坡有它更喜欢的东西。',
    'fruit':'老果树上挂着熟透的蜜果，蜂蜜味就是从这儿飘过去的。摘一颗带去枫树林，也许能把岩爪獾引开。',
}
STEPS={'bay':list(bay_story.SITES),'school':[],'bridge':['north_rope','stone','timber'],
       'village':['well','flowers'],'road':['flute'],'hollow':['honey','fruit']}
DETAIL={
    'village':'卖花人第三次从井旁经过，手里还是那一束花。',
    'road':'它在山口睡熟了。磨坊方向传来一声短笛。',
    'tide':'馆主海音合上潮汐表。「先别急着出招。听，潮水在往回涨。」',
    'wind':'风铃一下子全响了。馆主铃野从草垛上跳下来。「牧场的风不会停。三只轮流上，你接得住吗？」',
    'hollow':'岩爪獾堵在一个大树洞前，谁靠近就竖起宽宽的前爪。树洞深处隐约有一颗蛋，是归巢会走丢的那颗。',
    'maple':'便当的香味一直飘到道馆门口。双胞胎馆主一人捧着一只饭盒走出来。'
            '「两个人吃饭才香。」姐姐阿穗说。「所以我们只收两个人一起来的挑战者。」弟弟阿麦接上。',
}
GYM_DIALOGUE={
    'tide': [('海音','我小时候在码头替船家看潮。有人听见浪大就慌，我反倒怕它突然安静。'),
             ('海音','我想让镇上的孩子都学会看水，也学会等伙伴准备好。来，听听这场对战的潮声。')],
    'wind': [('铃野','我拿过一回牧场接力第一。奖杯呢？拿去垫歪草垛了，正合适。'),
             ('铃野','我更想看看，风都变了，你们还能不能接住彼此的步子。')],
    'maple': [('阿穗','小时候店里再忙，阿麦也会把最好吃的那口留给我。我就想，打双打也该这样。'),
              ('阿麦','她是说，我以前总抢先上场。今天我们带了两份便当，也留了两个挑战席。')],
    'sandstone': [('宿岩','年轻时我打碎过馆里最大的一块试石，得意了整整一年。后来才看懂，裂纹早就在那儿。'),
                  ('宿岩','我现在教的是先看清，再出手。别急着证明你有多大力气。')],
    'deepwood': [('苔衣','我把第一枚徽章挂在苗圃里了。刚来的伙伴听见金属响会害怕，后来倒常趴在它下面睡觉。'),
                 ('苔衣','我希望来到这儿的伙伴，连说“今天不想打”也可以。你和伙伴都准备好了，再来吧。')],
    'fog_gym': [('雾见','小时候我以为钟走得准，就能让该回来的人都赶上最后一班船。后来修了半辈子钟，才知道有些等待没法催。'),
                ('雾见','这里的伙伴都是自己走进来的。我想让它们随时也能自己走出去。对战时，你会替谁做决定？')],
    'canyon_gym': [('岚','我曾经为了追一道闪电，把观测本落在崖顶。回来一看，搭档还在原地替我压着纸。'),
                   ('岚','我要把峡谷里每条安全的路都记下来。今天先看看雷声响起来时，你会不会留心身边的伙伴。')],
    'afeng': [('阿枫','我当站长之前也四处挑战，最后记得最清楚的，是有人等我下车。'),
              ('阿枫','打一场友谊赛吧。茶在炉子上，我记得关火。')],
    'tide_rematch': [('海音','你上回赢了以后，我把那天的潮位圈了起来。'),
                     ('海音','今天是另一种潮。这回不发徽章，试试看你能听出多少不同。')],
    'wind_rematch': [('铃野','我把风铃挂高了一格，旧节拍已经不管用了。'),
                     ('铃野','上次是你跟着风跑。这回来试试让风跟着你。')],
}

ROAD_TRAINERS={
    'road_trainer_xiaoshu': ('windmill_meadow',36,30,'小树',6,'我跟风车比谁先转晕。输了三次，还是没学会它那招。'),
    'road_trainer_ayan': ('rocky_shore',27,24,'阿砚',9,'我把石头排成一条路，回头一看，我的伙伴全给搬回去了。'),
    'road_trainer_luxi': ('white_sand',30,24,'鹭汐',8,'朋友都在练第一招。我先练收招，省得一兴奋又打翻自己的水壶。'),
}
for key,(zone,x,y,name,look,line) in ROAD_TRAINERS.items():
    spot(key,Z(zone),x,y,name,'story',trainer=look)
    DETAIL[key]=line

# 枫桥镇钩子的台词。{other} 是同行的人（好友，或单人时的 AI 劲敌）。
MAPLE_TEXT={
    'booth_before':'售票处的窗口半开着。售票员推了推眼镜：「回程票？等你们从道馆出来再说吧。'
                   '阿穗他们家的饭，可不是那么好吃的。」',
    'booth_ready':'售票员看见你胸前的枫叶徽章，笑了。「双胞胎那边打过电话了。'
                  '喏，六点十分那班，最后一趟回海边的车。」',
    'booth_done':'回程票夹在纪念册里。六点十分，最后一趟回海边的车。',
    'bench_before':'站台长椅上落了几片红叶，远处传来车站的钟声。等道馆那边的事办完，再来坐一会儿吧。',
    'bench_ready':'长椅还带着太阳晒过的温度。{other}在你旁边坐下：「刚才那场我们是一伙的。现在……要不要比一比？」',
    'bench_busy':'站台上正打得热闹，等这一场结束吧。',
}
# 纪念册（keepsakes）：每人一份，按 id 去重，存进存档 data.keepsakes。
KEEPSAKE_LIMIT=40

# 第一次赢下之后写进手记的一句话。精英、道馆与传说各有自己的反应。
AFTER={
    'tide':'海音把浪花徽章放进你手心。「下回涨潮的时候，再来听听。」',
    'wind':'铃野摘下一枚风铃徽章。「风会记住你的。下次换我去找你。」',
    'maple':'阿穗和阿麦一人一边，把枫叶徽章放进你们手心。「第一枚双人徽章，要两个人一起收好。」'
            '「饭凉了就不香了，记得常回来。」',
    'raikou':'雷公仰头长啸，雷光一闪，它已经站在了远处的山脊上。',
    'entei':'炎帝看了你很久，地面的热气渐渐散了。',
    'suicune':'水君轻轻点了点泉面，泉水比刚才更清了。',
    'mew':'梦幻咯咯笑着绕你转了一圈，像是玩得很开心。',
    'ho-oh':'凤王展开双翼，一根闪着虹光的羽毛飘落下来。',
    'hollow':'岩爪獾抖了抖身上的土，退到一边，让出了树洞。',
}
# ---- 第三章（常青深林、古树之心、风蚀石阵、沙下回廊）：地点、精英足迹、碑文和文案登记在 chapter3.register。----
import sys as _sys
chapter3.register(_sys.modules[__name__])
# ---- 第四章（雾港古城、钟楼区、城外雾林）：地点、精英足迹、齿轮线索和文案登记在 chapter4.register。----
chapter4.register(_sys.modules[__name__])
# ---- 第五章（雷鸣峡谷、断崖风道、废弃研究所外院）：地点、精英足迹和文案登记在 chapter5.register。----
chapter5.register(_sys.modules[__name__])
# ---- 城外雾林《雾是谁的家》：地点登记在 fog_story.register。----
fog_story.register(_sys.modules[__name__])
# ---- 雾松林《数到十》：旧校舍的地点登记在 school_story.register。----
school_story.register(_sys.modules[__name__])
# ---- 北风山《断桥》：地点登记在 north_story.register。----
north_story.register(_sys.modules[__name__])
SKY=['晴','薄雾','晴','小雨','晴','雷雨']
# 每种天气持续的真实秒数：5–10 分钟换一次，不会玩几分钟就变好几回。一轮 45 分钟，
# 大部分时间是晴天（三段共 30 分钟），薄雾、小雨、雷雨各 5 分钟，算偶尔的特别天气。
SKY_SPAN=[600,300,600,300,600,300]
# 雷公只在雷雨天出现，而且每场雷雨只有 20% 的机会（一轮天气 45 分钟，雷雨占其中 5 分钟）。
RAIKOU_CHANCE=.2
STORM_ROLL='storm-roll'
ENTEI_CHANCE=.2      # 炎帝：九尾村子的事了结以后，每段晴天掷一次
SUN_ROLL='sun-roll'
SKY_START=160  # 新存档 08:00 开局时正好在第一段「晴」的开头
TEMPER=['好奇','谨慎','悠闲','活泼']
def traits(m):
    return {k:m[k] for k in ('size','nature','shiny') if k in m}


# 只有初始伙伴上场的那一战（第四章伙伴自愿战）结算里的规则说明。
STARTER_ONLY_RULE='这一战只有初始伙伴上场，经验只给它。'

# Staff battle records use the same per-player diary as leaders, without adding story goals.
GYM_STAFF={}
for leader,room,terrain,crew in (
    ('wind','room.wind_gym','electric',[('禾声','mareep',7,'我的羊听得出哪只风铃松了。你可别让它听出你在紧张。'),
                                      ('小蓬','flaaffy',8,'我今天练的是先笑再出招。好了，现在少出一招也值了！')]),
    ('maple','room.maple_gym','grass',[('米栗','tapwren',9,'便当剩最后一盒，别争。赢了我，你们一人一半。'),
                                    ('栖舟','nestkeeper',11,'我有个坏习惯，搭档说等一等，我就想抢先。今天改给你看。')]),
    ('sandstone','room.sandstone_gym','sand',[('砾青','dunemole',12,'踩过石板的声音很诚实。你重心在哪儿，我一听就知道。'),
                                            ('岑石','dunedelver',14,'馆主说我太急。你数到三我再出手……一、二，三！')]),
    ('deepwood','room.deepwood_gym','grass',[('苔米','skiploom',12,'别踩我刚补好的小苗。对战输了可以再来，小苗可没有第二条命。'),
                                          ('柚枝','barkling',14,'我每天记下伙伴肯不肯上场。今天它在本子上盖了三个爪印。')]),
    ('fog_gym','room.fog_gym','',[('乌白','xatu',16,'我守门也修钟。今天钟慢两分，但我出手可没跟着慢。'),
                                ('阿檐','lanternshade',18,'钟台陪练阿檐。要是听见铃响了，就当是我给你加油。')]),
    ('canyon_gym','room.gorge_gym','electric',[('岳听','electrode',19,'雷到之前会先起风。对战也一样，总有人先露出一点破绽。'),
                                             ('飞砾','dodrio',21,'我的嘟嘟利有三个主意。要不你来看看，今天是谁说了算？')]),
):
    for n,((name,form,level,line),(x,y)) in enumerate(zip(crew,GYM_ROOMS[room]['checkpoints'])):
        key=f'gym_staff:{leader}:{n}'
        GYM_STAFF[key]=dict(id=key,z=Z(room),name=name,line=line,form=form,level=level,kind='gym_staff',
                            leader=leader,x=x,y=y-1,look=[7,9][n],terrain=terrain,prize=8)

class Expedition(Release):
    def init_journey(self,seed):
        self.eco=Random(seed)
        self.party=[[0],[0]]
        for p in self.players:p.update(shiny=False,scale=1)
        self.flags={}
        self.seen=[{},{}]
        self.log=[['在潮汐镇领到了'+FORMS[b[0]['key']]+'。'] for b in self.books]
        self.stats=[dict(wins=0,losses=0,duels=0,coops=0,rescues=0,battles=0) for _ in range(2)]
        self.panel=[None,None]
        self.offline=[False,False]
        self.invite=None
        # 劲敌战邀请被婉拒或过期后，30 秒内不能再约（两人一组，只有一对）。客户端的动作键也看 duelWait 藏起来。
        self.duel_cool=0
        self.markers=[None,None]
        self.next_ai=48
        self.sky_step=-1
        self.storm_rng=Random(seed)
        self.entei_near=False
        self.sky='晴'
        self.tide=False
        self.visited=[[9],[9]]
        self.busy_sites=set()
        self.ticket=0
        self.ambush={}
        self.build_at=0   # 只为读旧存档留着：旧版铺桥时的完工时刻（north_story.north_load）
        self.road_move=None
        self.ballots={}
        self.next_search=[0,0]
        self.lurk=[None,None]
        self.staff_approach=[None,None]
        self.staff_retry=[{},{}]
        self.keepsakes=[[],[]]
        self.init_release()
        self.start_weather()
        for m in self.wild.values():self.give_traits(m)

    def give_traits(self,m):
        m.update(size=self.eco.choice([.82,.94,1,1,1,1.12,1.22]),nature=self.eco.choice(TEMPER),
                 shiny=self.eco.randrange(128)==0)

    def record(self,i,line):
        self.log[i].append(line)
        self.log[i]=self.log[i][-100:]

    # ---- 纪念册 ----
    def keep(self,i,key,title,text,**extra):
        """写一页纪念册。同一 id 只留一页（再写就覆盖原位），返回这一页。"""
        book=self.keepsakes[i]
        page=dict(id=key,title=title,text=text,at=round(self.now,1),**extra)
        for n,old in enumerate(book):
            if old.get('id')==key:
                book[n]=page
                return page
        book.append(page)
        del book[:-KEEPSAKE_LIMIT]
        return page

    def keepsake(self,i,key):
        return next((p for p in self.keepsakes[i] if p.get('id')==key),None)

    def partner_name(self,i):
        return self.players[1-i].get('name') or ('同伴' if self.solo else '好友')

    # ---- 枫桥镇：售票处与站台长椅 ----
    def maple_badge(self,i):
        return self.seen[i].get('maple')=='胜利'

    def hook_text(self,i,key,add):
        if key=='ticket_booth':
            if not self.maple_badge(i):return MAPLE_TEXT['booth_before']
            if self.keepsake(i,'return_ticket'):return MAPLE_TEXT['booth_done']
            add('ticket','收下回程票')
            return MAPLE_TEXT['booth_ready']
        if key=='station_bench':
            if not self.maple_badge(i):return MAPLE_TEXT['bench_before']
            if 'bench_duel' in self.busy_sites:return MAPLE_TEXT['bench_busy']
            add('bench','约一场劲敌战')
            text=MAPLE_TEXT['bench_ready'].format(other=self.partner_name(i))
            page=self.keepsake(i,'bench_duel')
            if page:text+='\n纪念册 · '+page['text']
            return text
        return ''

    def claim_ticket(self,i):
        """六点十分的回程票：拿到枫叶徽章以后才发，每人一张。"""
        if not self.maple_badge(i) or self.keepsake(i,'return_ticket'):return
        self.keep(i,'return_ticket','六点十分的回程票','枫桥站 → 潮汐镇，18:10 发车。票根上盖着一枚小小的枫叶章。')
        self.record(i,'收下了六点十分的回程票。')
        self.want_save=True
        self.notice(i,'六点十分的回程票收进了纪念册。')

    def bench_result(self,i,result):
        """站台长椅劲敌战的真实胜负：第一场记下来，之后累计战绩。"""
        page=self.keepsake(i,'bench_duel') or {}
        old=page.get('tally')
        tally=[n if type(n) is int and n>=0 else 0 for n in (old if isinstance(old,list) else [])][:3]
        tally+=[0]*(3-len(tally))
        tally[{'victory':0,'loss':1,'draw':2}[result]]+=1
        word={'victory':'胜利','loss':'落败','draw':'平手'}[result]
        first=page.get('first') or word
        other=self.partner_name(i)
        self.keep(i,'bench_duel','站台长椅的劲敌战',
                  '第一场 · %s。和%s在长椅前一共比了 %d 场：%d 胜 %d 负 %d 平。'%(first,other,sum(tally),*tally),
                  tally=tally,first=first,last=word)

    # ---- 徽章与等级上限 ----
    def badge_count(self,i):
        """已获徽章数：带 badge 的地点（道馆）在 seen 里记为「胜利」就算一枚（潮汐、牧风……）。"""
        return sum(1 for k,s in SPOTS.items() if s.get('badge') and self.seen[i].get(k)=='胜利')

    def level_cap(self,i):
        return level_cap(self.badge_count(i),bool(self.seen[i].get('champion')))

    def refresh_caps(self,i):
        """拿到新徽章后上限可能变高：重算伙伴册里每只的「下一级所需经验」。"""
        cap=self.level_cap(i)
        self.books[i]=[capped(m,cap) for m in self.books[i]]

    def spot_level(self,i,s):
        """地点的等级。传说按这位训练家的徽章档位（growth.legend_level），其余就是地点本身的等级。"""
        if s.get('kind')=='legend':
            return legend_level(s['id'],s['level'],self.badge_count(i))
        return s['level']

    def story_claimed(self,i,key):
        return 'caught:'+key in self.seen[i] or any(m.get('bond') == key for m in self.books[i])

    def shared_story_claimed(self,key):
        if key==LAKE_LAPRAS and key in self.flags:return True
        if key==bay_story.GYARADOS and bay_story.JOINED in self.flags:return True
        return any(self.story_claimed(i,key) for i in range(len(self.books)))

    def add_mon(self,i,m,source='gift',rare=False):
        """伙伴入册。source 记下是怎么得到的（throw 投球 / fish 钓鱼 / befriend 邀请同行 / gift 其他），
        除了投球（投球动画自己弹奖励），都记进 gains，客户端弹出同一个收服奖励大弹窗。"""
        m=capped(m,self.level_cap(i))
        self.books[i].append(m)
        n=len(self.books[i])-1
        if len(self.party[i])<6:self.party[i].append(n)
        self.record(i,('异色 · ' if m.get('shiny') else '')+FORMS[m['form']]+('加入队伍' if n in self.party[i] else '传送到电脑箱'))
        if source!='throw' and hasattr(self,'gains'):
            self.gain_serial+=1
            book=self.books[i]
            # [编号, 时刻, 形态, 等级, 闪光, 伙伴册新物种, 送去电脑箱, 伙伴册总数, 来源, 稀有]
            self.gains[i]=[self.gain_serial,self.now,m['form'],m['level'],bool(m.get('shiny')),
                           sum(b['key']==m['key'] for b in book)==1,n not in self.party[i],len(book),source,
                           bool(rare),partner_rarity(m['form'], 5 if rare else None)]

    # 每种整理操作带几个伙伴编号：[op, n]，换位 / 换下是 [op, a, b]。
    TEAM_ARGS={'auto':0,'box':1,'up':1,'down':1,'in':1,'lead':1,'swap':2,'replace':2}

    def manage(self,i,v):
        """整理队伍。v 是 [op, 编号…, (发出时看到的队伍)]，自动编队是 ['auto'] 或 ['auto', 队伍]。

        最后一项可选：客户端发出操作时看到的队伍顺序。和现在的不一样就整条丢掉——
        连点两下、网络重发或旧面板发来的操作只会生效一次，不会把伙伴多挪一格。
        不管哪种操作，队伍都保持 1～6 只、不重复，随行（slot）永远是队伍第一只。"""
        if not isinstance(v,list) or not v:return
        # 放生（release / quote）的参数是一组编号，规则另见 release.py。
        if v[0] in ('release','quote'):return self.release(i,v)
        team=self.party[i]
        book=self.books[i]
        op=v[0]
        size=self.TEAM_ARGS.get(op) if isinstance(op,str) else None
        if size is None or len(v) not in (size+1,size+2):return
        ids=v[1:size+1]
        if not all(type(n) is int and 0<=n<len(book) for n in ids):return
        # 已经放生的伙伴不在册里出现，任何整理操作都不能再碰它。
        if any(book[n].get('released') for n in ids):return
        if len(v)==size+2 and v[-1]!=team:return
        if op=='auto':
            ordered=sorted(self.kept(i),key=lambda n:(book[n]['level'],sum(CATALOG[book[n]['form']][3:6])),reverse=True)
            team[:]=ordered[:6]
        else:
            n=ids[0]
            if op=='box' and n in team and len(team)>1:team.remove(n)
            elif op=='up' and n in team and team.index(n):
                # 和前一位互换。（以前写成 team[j-1],team[j]=team[j],n，两格都成了 n，队伍里出现两只一样的伙伴。）
                j=team.index(n)
                team[j-1],team[j]=team[j],team[j-1]
            elif op=='down' and n in team and team.index(n)<len(team)-1:
                j=team.index(n)
                team[j],team[j+1]=team[j+1],team[j]
            elif op=='in' and n not in team:
                if len(team)>=6:return self.notice(i,'队伍已满，先选一只换下来。')
                team.append(n)
            elif op=='lead' and n in team:
                team.remove(n)
                team.insert(0,n)
            elif op=='swap' and n in team and ids[1] in team and n!=ids[1]:
                # 两只队伍里的伙伴互换位置。
                a,b=team.index(n),team.index(ids[1])
                team[a],team[b]=team[b],team[a]
            elif op=='replace' and n not in team and ids[1] in team:
                # 电脑箱里的 n 顶替队伍里的 ids[1]，站到它原来的位置；被换下的回电脑箱。
                team[team.index(ids[1])]=n
            else:return
        self.sync_lead(i)

    def sync_lead(self,i):
        """随行的伙伴就是队伍第一只：地图上跟着走的、对战首发的都看 slot。"""
        team=self.party[i]
        mon=self.books[i][team[0]]
        self.players[i].update(slot=team[0],lead=mon['form'],shiny=mon.get('shiny',False),scale=mon.get('size',1))

    def clean_party(self):
        """读档时修队伍：去掉重复和越界的编号（旧版「上移」会把同一只写进两格），空了就放回初始伙伴。
        随行也跟着对齐到队伍第一只，免得存档里的 slot 指向一只已经不在队伍里的伙伴。"""
        self.migrate_lake_claims()
        self.migrate_bay()
        self.clean_release()
        for i in range(2):
            book=self.books[i]
            seen=[]
            for n in self.party[i] if isinstance(self.party[i],list) else []:
                # 放生的伙伴不能留在队伍里（初始伙伴不能放生，所以兜底的 [0] 总是有效的）。
                if type(n) is int and 0<=n<len(book) and n not in seen and not book[n].get('released'):seen.append(n)
            self.party[i]=seen[:6] or [0]
            if self.players[i].get('slot')!=self.party[i][0] or self.players[i].get('lead')!=book[self.party[i][0]]['form']:
                self.sync_lead(i)

    def suggested(self,i,key):
        s=SPOTS[key]
        return suggest(self.books[i],[s['form']]+s.get('bench',[]),pool=self.kept(i))

    def helped(self,key):
        return key in self.flags or (key=='bay' and any(n in self.flags for n in STEPS['bay']))

    def road_ready(self):
        return 'road' in self.flags and self.road_move is None

    def start_road_move(self,i=None,wait_for_result=False):
        if self.road_move is None:
            self.road_move = dict(start=None if wait_for_result else self.now,
                                  deadline=self.now+10,seats=[])
        move=self.road_move
        if i is not None and i not in move['seats']:
            move['seats'].append(i)
        if move['start'] is None and not wait_for_result:
            move['start']=self.now

    def close_road_result(self,i):
        if self.road_move is None:
            self.tide_open(i,'meadow_result')
        else:
            self.start_road_move(i)

    def tick_road_move(self):
        move=self.road_move
        if move is None:
            return
        if move['start'] is None:
            if self.now>=move['deadline']:
                move['start']=self.now
            return
        if self.now-move['start']<ROAD_WALK_TIME:
            return
        self.road_move=None
        self.flags['road']='卡比兽走到路边睡着了。'
        self.want_save=True
        self.announce('卡比兽在路边睡着了，通往牧场的道路开放了。')
        for i in move['seats']:
            if self.players[i]['region']==Z('windmill_meadow') and not self.fights[i] and not self.results[i]:
                self.tide_open(i,'meadow_result')

    def open_track(self,key):
        if key=='road' and self.tide_story['active']:
            return self.road_ready()
        return key in self.flags and self.flags[key]!='保留幻境'

    def start_weather(self):
        h=self.life.hour(self.now)
        self.tide=int(h)%6<3
        cycle,left=divmod(self.life.offset+self.now-SKY_START,sum(SKY_SPAN))
        k=0
        while left>=SKY_SPAN[k]:
            left-=SKY_SPAN[k]
            k+=1
        # 湖心的水君只在雨里现身：救下拉普拉斯以后、水君加入之前，有人在湖区就一直下雨，不用干等天气（见 lake_waiting）。
        wet=self.lake_waiting()
        step=(int(cycle)*len(SKY)+k,wet)
        if step==self.sky_step:return
        self.sky_step=step
        self.sky='小雨' if wet and SKY[k] not in LAKE_RAIN else SKY[k]
        if self.sky=='雷雨' and self.raikou_comes(int(cycle)):
            self.storm_zone=STORM_ZONES[int(cycle)%len(STORM_ZONES)]
        else:self.storm_zone=-1
        # 九尾和村子的故事没了结之前，炎帝不来，免得它站在村边抢戏。
        self.entei_near=self.sky=='晴' and 'village' in self.flags and self.legend_comes(SUN_ROLL,step[0],ENTEI_CHANCE)

    def raikou_comes(self,cycle):
        return self.legend_comes(STORM_ROLL,cycle,RAIKOU_CHANCE)

    def legend_comes(self,roll,span,chance):
        """这一段天气里传说来不来。每段只掷一次，结果随存档保存，重开游戏不会重掷。"""
        last,_,came=str(self.flags.get(roll,'')).partition(':')
        if last!=str(span):
            came='1' if self.storm_rng.random()<chance else '0'
            self.flags[roll]=str(span)+':'+came
            self.want_save=True
        return came=='1'

    def visible_spot(self,s):
        k=s['id']
        if k in CH1_STORY:return self.ch1_visible(k)
        if k in CH2_VISIBLE:return self.ch2_visible(k)
        if k in FARM_STORY:return self.farm_visible(k)
        if k in CH3_STORY:return self.ch3_visible(k)
        if k in CH4_STORY:return self.ch4_visible(k)
        if k in FOG_SPOTS:return self.fog_visible(k)
        if k in CH5_STORY or k in CH5_VISIBLE:return self.ch5_visible(k)
        if k in SCHOOL_SPOTS:return self.school_visible(k)
        if k in NORTH_SPOTS:return self.north_visible(k)
        if k in LAKE_SITES or k == LAKE_LEGEND and self.tide_story['active']:
            return self.tide_story['active'] and self.lake_visible(k)
        if k=='old_photo':return self.tide_story['active']
        if k=='lamplight' and self.lake_dragon_here():return False
        if k in BAY_STORY:return self.bay_visible(k)
        if k=='lamplight':return self.tide_story['active'] or 15<=self.life.hour(self.now)<21
        if s['kind']=='legend':
            return {'raikou':self.sky=='雷雨','entei':self.entei_near and not self.life.night(self.now),
                    'suicune':'spring' in self.flags and self.sky in ('小雨','阵雨'),
                    'mew':self.life.night(self.now) and 'school' in self.flags,
                    'ho-oh':'bay' in self.flags and 'road' in self.flags and 6<=self.life.hour(self.now)<12,
                    'elderheart':self.ch3_legend_ready(),'thundrel':self.ch5_legend_ready()}[k]
        return True

    def locations(self,z):
        out=[]
        for s in SPOTS.values():
            k=s['id']
            if (self.storm_zone if k=='raikou' else s['z'])!=z or not self.visible_spot(s):continue
            point=dict(s)
            if k in FARM_STORY:
                out.append(self.farm_point(point))
                continue
            if k in FOG_SPOTS:
                out.append(self.fog_spot(point))
                continue
            if k=='hall_keeper':point.update(self.ch4_host())
            if k in SCHOOL_SPOTS:
                out.append(self.school_spot(point))
                continue
            if k in BAY_STORY:
                out.append(self.bay_point(point))
                continue
            if k in NORTH_SPOTS:
                out.append(self.north_point(point))
                continue
            if k == LAKE_NET:
                point.update(kind='story',form='lapras',label='废网')
            if k == LAKE_FIRST:
                point.update(kind='story')
            if k == LAKE_BANK:
                point['rainbow'] = self.sky in ('小雨','阵雨','雷雨') and self.lake_visible(LAKE_DOCK)
            if k in (FRAUD, SHEEP) and not self.ranch_visible(k) and not (k == FRAUD and self.ranch_run):
                continue
            if k == FRAUD:
                # call：该找他说话的时候，头上冒一个感叹号（刚遇到，或查完小屋回来拆穿）。
                point.update(kind='story', form='', trainer=8,
                             call=FRAUD not in self.flags and
                             (RANCH_CHOICE not in self.flags or RANCH_EVIDENCE in self.flags))
                flee=self.ranch_running()
                if flee:point['flee']=flee
            if k == SHEEP and FRAUD in self.flags and not self.ranch_stay:
                point.update(x=SHEEP_HOME[0], y=SHEEP_HOME[1])
            if k=='raikou' and z!=s['z']:point.update(x=STORM_SPOT[0],y=STORM_SPOT[1],z=z)
            if k=='road' and k in self.flags:
                if self.road_move is not None:
                    start=self.road_move['start']
                    progress=0 if start is None else min(1,(self.now-start)/ROAD_WALK_TIME)
                    point.update(x=s['x']+(ROAD_AWAKE[0]-s['x'])*progress,
                                 y=s['y']+(ROAD_AWAKE[1]-s['y'])*progress,
                                 roadMoving=True,roadWalking=start is not None)
                else:
                    point.update(x=ROAD_AWAKE[0],y=ROAD_AWAKE[1])
            if k=='hollow' and k in self.flags:point.update(x=s['x']+2)
            if k=='village' and self.flags.get(k)=='散去幻境':point['form']=''
            if k == 'spring' and self.tide_story['active']:
                point['lakeSpring'] = 'clear' if LAKE_NET in self.flags else 'dark'
                out.append(point)
                continue
            if k in self.flags and s['kind']=='clue' and k not in SKILLS:
                if k!='nest' or self.ambush.get(z,0)<=self.now:continue
            out.append(point)
        if z==LAKE and self.lake_dragon_here():
            out.append(dict(id=LAKE_DRAGON,name='电龙',label='电龙',kind='story',form='ampharos',z=z,level=0,
                            x=DRAGON_SPOT[0],y=DRAGON_SPOT[1]))
        return out

    def elite_week(self):
        return self.life.day(self.now) // 7

    def elite_captured_this_week(self,key):
        return self.flags.get('elite-week:'+key) == self.elite_week()

    def trail_stage(self,i,key):
        """0 first footprint, 1-2 following, 3 den found, 4 revealed. Older saves reveal what was seen.

        足迹是地图上的东西，同一房间的训练家共用一份进度：谁往前追了一步，另一位看到的也是同一处痕迹。
        同屏合屏时左右两半由两个座位各自画，进度各算各的就会一边有脚印、一边没有。
        这里取两人里走得最远的那一份，旧存档里已经分叉的进度读出来也会对齐；收服后两边一起清零（见 finish_trial）。"""
        def stage(seen):
            if 'trail:'+key in seen:return seen['trail:'+key]
            return 4 if key in seen else 0
        return max(stage(seen) for seen in self.seen)

    def spots_for(self,i,z):
        out=[]
        for s in self.locations(z):
            # 两座馆各自共用首战和复赛擂台，按自己的战绩切换。
            gym=s['id'].removesuffix('_rematch')
            if gym in ('tide','wind') and (s['id']==gym)==(self.seen[i].get(gym)=='胜利'):
                continue
            # 第四章：自己的记号、自己还没看过的无名者，只有这一位训练家看得见。
            if s['id'] in CH4_SEAT_SPOTS and not self.ch4_seat_visible(i,s['id']):continue
            # 城外雾林走散的时候，一人只碰得到一处会面。
            if s['id'] in FOG_SPOTS and not self.fog_seat_visible(i,s['id']):continue
            if s['kind']=='elite':
                k=s['id']
                if self.elite_captured_this_week(k):continue
                n=self.trail_stage(i,k)
                x,y=TRAILS[k][min(n,2)]
                s=dict(s,x=x,y=y,stage=n)
                if n<4:
                    s.update(form='',level=0)
                    for f in ('power','ally','terrain','bench','bench_level'):s.pop(f,None)
                # Footprints stay off the journal list. The trainer finds them on the ground.
                s['hidden']=n<4
            elif s['kind']=='legend':
                s=dict(s,hidden=s['id'] not in self.seen[i],level=self.spot_level(i,s))
            out.append(s)
        out.extend(self.north_acts(i,z))
        return out

    def nearest(self,i,key):
        p=self.players[i]
        return next((s for s in self.spots_for(i,p['region']) if s['id']==key),None)

    def visit(self,i,key):
        s=self.nearest(i,key)
        # 北风山的动作键就在脚下，按了马上生效，不停步。
        if key==NORTH_ACT:return self.north_touch(i,key)
        if not s:return self.notice(i,'刚才的动静消失了。')
        if s.get('roadMoving'):return self.notice(i,'卡比兽正在让开道路。')
        if key==FRAUD and FRAUD in self.flags:return self.notice(i,'阿响和小芒头也不回地跑了。')
        p=self.players[i]
        dest=center(s['x'],s['y'])
        if s['kind']=='elite' and s['stage']<4 and dist(p['pos'],dest)>120:
            bearing=heading(p['pos'],dest)
            return self.notice(i,'痕迹在你的'+bearing+'边，走到附近后自己找。')
        self.stop(i)
        if dist(p['pos'],dest)<=42:return self.inspect(i,key)
        # Stand beside the discovery, leaving its sprite and the trainer visible.
        choices=[center(x,y) for x,y in neighbours(s['x'],s['y'])
                 if clear(center(x,y),p['region'],self.walls(i,p['region'])) and (x==s['x'] or y==s['y'])]
        if choices:
            dest=min(choices,key=lambda q:dist(q,p['pos'])-15*(q[1]>dest[1]))
        self.paths[i]=route(p['pos'],dest,p['region'],travel=True,blocked=self.walls(i,p['region']))
        if self.paths[i]:self.walk_to[i]=(dest,('spot',key))

    def inspect(self,i,key):
        s=self.nearest(i,key)
        if not s or dist(self.players[i]['pos'],center(s['x'],s['y']))>46:
            return self.notice(i,'这里已经没有动静了。')
        if key in BAY_QUIET:return self.bay_inspect(i,key)
        if key in NORTH_SPOTS and self.north_touch(i,key):return
        if key=='road' and self.tide_story['active'] and 'meadow_met' not in self.flags:
            self.flags['meadow_met']='发现卡比兽挡住去牧场的路。'
            self.want_save=True
        # 旧校舍里拍课桌、推秋千、摇铃：当场就有动静，不弹对话。
        if key in SCHOOL_SPOTS and self.school_touch(i,key):return
        if key not in self.seen[i]:
            self.seen[i][key]=s['name']
            self.record(i,'在'+place_name(self.players[i]['region'])+'发现了'+(s['hint'] if s['kind']=='elite' else s['name']))
        if s['kind']=='elite' and s['stage']<4:
            # Each mark points to the next one. The trainer still has to walk there and look.
            # 到了藏身处（3）也要写下自己的进度：进度是两人共用的，好友可能直接走到藏身处；
            # 只记了 seen[key] 没有 trail 键时，trail_stage 会按旧存档当成「已现身」（4），跳过蹲守。
            self.seen[i]['trail:'+key]=s['stage']+(s['stage']<3)
        if key in BAY_STORY:return self.bay_inspect(i,key)
        self.ticket+=1
        self.panel[i]=(key,self.ticket)
        if key in FARM_STORY:self.farm_met(i,key)
        if key in FOG_SPOTS:self.fog_inspected(i,key)
        if key in NORTH_SPOTS:self.north_inspected(i,key)

    def actions(self,i):
        key,ticket=self.panel[i]
        if key in LAKE_STORY and self.tide_story['active']:
            return self.lake_point(i,key,ticket)
        if key in RANCH_STORY:
            return self.ranch_point(i,key,ticket)
        if key in FOG_STORY:
            return self.fog_point(i,key,ticket)
        if key in SCHOOL_STORY:
            return self.school_point(i,key,ticket)
        if key in FARM_STORY:
            return self.farm_panel(i,key,ticket)
        if key in NORTH_STORY:
            return self.north_panel(i,key,ticket)
        if key in BAY_STORY:
            return self.bay_panel(i,key,ticket)
        if self.tide_story['active'] and (key in STORY_SPOTS or key in DRAGON_SPOTS):
            point=self.tide_point(i,key,ticket)
            return self.bay_lamp_button(point) if key=='lamplight' else point
        s=SPOTS[key]
        kind=s['kind']
        text=DETAIL.get(key,s.get('hint',CLUES.get(key,'')))
        buttons=[]
        add=lambda cmd,label:buttons.append([cmd,label])
        stage=self.trail_stage(i,key) if kind=='elite' else 4
        if key in CH1_STORY:return self.ch1_panel(i,key,ticket)
        if key in CH2_STORY:return self.ch2_panel(i,key,ticket)
        if s.get('after') and self.seen[i].get(s['after'])!='胜利':
            # 复赛：先赢过原来的道馆才能挑战。
            return dict(ticket=ticket,id=key,title=s['name'],text='先赢下'+SPOTS[s['after']]['name']+'，再来复赛吧。',
                        buttons=[],form=s['form'],level=s['level'])
        if key in CH3_STORY:return self.ch3_panel(i,key,ticket)
        if key in CH4_STORY:return self.ch4_panel(i,key,ticket)
        if s.get('code') and not self.ch4_code_ok(i):return self.ch4_code_panel(i,key,ticket)
        if key in CH5_STORY:return self.ch5_panel(i,key,ticket)
        if self.tide_story['active'] and key in ('tide','tide_rematch') and self.tide_story['met'] and not self.tide_story['heard'] and self.tide_seen_gym():
            return dict(ticket=ticket,id=key,title='馆主海音',text='「你们想问灯塔下的电龙吧？」',buttons=[['ask_dragon','打听电龙的事情']],form='',level=0)
        if self.gym_staff_remaining(i,key):
            return dict(ticket=ticket,id=key,title=s['name'],text=self.gym_staff_notice(i,key),
                        buttons=[],form=s['form'],level=s['level'])
        gated=self.ch5_gate(i,key,ticket)
        if gated:return gated
        if key=='elderheart' and not self.ch3_both(i):
            # 千年心木按人：两座第三章道馆都赢过的人才能挑战、邀请同行（好友先通关时它也会出现）。
            return dict(ticket=ticket,id=key,title=s['name'],text=chapter3.LEGEND_WAIT,buttons=[],form=s['form'],
                        level=self.spot_level(i,s))
        if key=='lamplight' and self.nearest(i,key):
            read=len(LAMP_ROOMS & self.finds[i])
            if self.seen[i].get('lamplight')=='done':text=LAMP[4]
            elif read<2 or Z('room.lighthouse') not in self.finds[i]:text=LAMP[0]
            elif read<4 or not LAMP_KEY <= self.finds[i]:
                text=LAMP[1]+'\n（灯塔、照相馆和沉船里的旧物，也许能说明它在等谁。）'
            elif not self.life.night(self.now):text=LAMP[2]
            else:
                text=LAMP[3]
                add('stay','陪它坐一会儿')
            return self.bay_lamp_button(dict(ticket=ticket,id=key,title='电龙',text=text,buttons=buttons,form='ampharos',level=0))
        if not self.nearest(i,key):
            text='动静消失了。'
        elif stage<4:
            lines=TRAIL_TEXT[key]
            pts=TRAILS[key]
            if stage<3:
                # The panel opens after inspect() has already advanced the trail.
                text=[s['hint'],lines[0]+lines[1]][stage-1]+'　痕迹往'+heading(pts[stage-1],pts[stage])+'去了。'
            elif self.lurk[i] and self.lurk[i][0]==key:
                text=lines[2]+'　你屏住呼吸，一动不动。'
            else:
                text=lines[2]+'　它就在附近。别出声，等它出来。'
                add('wait','屏息等待')
            return dict(ticket=ticket,id=key,title='追踪足迹' if stage<3 else '藏身处',text=text,
                        buttons=buttons,form='',level=0,stage=stage)
        elif key=='nest' and key in self.flags:
            text='蜂群追来了！快离开巢穴。'
        elif kind=='hook':
            text=self.hook_text(i,key,add)
        elif kind=='clue':
            if key in SKILLS:
                tag=SKILLS[key]
                text='这里能用上「'+tag+'」。随行伙伴擅长'+ability(self.players[i]['lead'])+'。'
                if key in self.flags:text='路已经通了。' if key!='reed' else '只剩几根芦苇。'
                elif tag==ability(self.players[i]['lead']):add('help',tag)
            else:add('help',{'spring':'清理泉眼','stone':'搬石料','timber':'收集木料','flute':'拾起竹笛',
                             'honey':'记下蜜味','fruit':'摘一颗蜜果',
                             'glyph0':'拓下碑文','glyph1':'拓下碑文','glyph2':'拓下碑文',
                             'gear0':'捡起齿轮','gear1':'捡起齿轮'}.get(key,'仔细查看'))
        else:
            if kind=='legend':text=LEGENDS[key][1]
            if key in STEPS:
                steps=STEPS[key]
                score=sum(n in self.flags for n in steps)
                if key in self.flags:text=self.flags[key]
                elif key=='road':
                    if self.life.bags[i]['bread']>=1:add('snack','引开它 · 蜂蜜面包 ×1')
                    if score:add('help','吹响竹笛')
                elif key=='hollow':
                    # 蜜味和蜜果都找到了才能引开它；随时都可以直接挑战。
                    if score==len(steps):add('help','用蜜果引开它')
                    elif score:text+='　蜜果线索 '+str(score)+' / '+str(len(steps))
                    else:text+='\n空气里有一股淡淡的蜂蜜味，它时不时抬起鼻子嗅一嗅。'
                elif key=='stele':
                    # 三段碑文都拓下来了才能念；随时都可以直接挑战（沙暴里会难一些）。
                    if score==len(steps):add('help','念出三段碑文')
                    elif score:text+='　碑文 '+str(score)+' / '+str(len(steps))
                    else:text+='\n石台边缘刻着一行小字：「碑文在风里。」也许和地面上的石阵有关。'
                elif key=='clocktower':
                    # 两枚齿轮找到、阿岸修好以后才能拨回指针；随时都可以直接挑战。
                    if score==len(steps):add('help','把指针往回拨一格')
                    elif all(g in self.flags for g in chapter4.GEARS):text+='\n两枚旧齿轮都找到了。修船坊的阿岸也许修得好。'
                    elif score:text+='　齿轮 '+str(score)+' / 2'
                    else:text+='\n钟面后面少了两枚齿轮。听说一枚掉进了运河，一枚被雾林里的伙伴叼走了。'
                elif key=='village' and score==2:
                    text='留下村庄，或让古道重现。决定会一直保留。'
                    add('keep','保留幻境')
                    add('reveal','散去幻境')
                elif score:text+='　已找到 '+str(score)+' / '+str(len(steps))
                if self.flags.get(key)=='保留幻境':text='卖花人递来一束新花。这次她没有松手。'
            if s['form'] and not (key=='village' and self.flags.get(key)=='散去幻境'):
                lead=self.players[i]['lead']
                text+='\n首发'+FORMS[lead]+'对它'+verdict(lead,s['form'])+'：'+advice(lead,s['form'])+'。'
            if key not in self.busy_sites and not (key=='village' and self.flags.get(key)=='散去幻境'):
                if len(self.kept(i))>1 and self.party[i]!=self.suggested(i,key):add('recommend','推荐编队')
                if s.get('duo'):
                    # 双人道馆没有「独自挑战」：单人或好友离线时由 AI 同伴接第二席。
                    add('coop','和 AI 同伴一起挑战' if self.solo or self.offline[1-i] else '邀请好友一起挑战')
                else:
                    # 合作战（coop_only）只能邀请同伴；单人时由 AI 同伴接第二席。
                    if not s.get('coop_only'):add('fight','独自挑战')
                    # 第五章：同伴自己没查完 A 线时，鸣霆不显示「邀请同伴」（接受、离线代打另有检查）。
                    # 精英没有按合作调过平衡（COOP_TUNING 里没有它们，评审 B1）：只能独自挑战。
                    if s['kind']!='elite' and not self.ch5_partner_blocked(i,key):
                        add('coop','邀请同伴' if self.solo or self.offline[1-i] else '邀请好友')
                if s.get('feed') and key not in self.flags and self.life.bags[i]['bread']>=1:add('feed',s['feed'])
            elif key in self.busy_sites:text='这里已经有人在挑战了。'
            if key in self.seen[i] and self.seen[i][key]=='胜利':text+='　已战胜'
            if kind in ('legend','boss') and self.shared_story_claimed(key):text+='　已经加入了队伍。'
            if kind in ('legend','boss') and self.seen[i].get(key)=='胜利' and not self.shared_story_claimed(key) and key not in self.busy_sites \
                    and not s.get('no_catch') and not self.ch4_holding(i):
                add('befriend','邀请同行 · 1 球')
        point=dict(ticket=ticket,id=key,title=s['name'],text=text,buttons=buttons,form=s['form'],level=self.spot_level(i,s))
        if self.tide_story['active'] and key=='road' and key not in self.flags:
            rows=(('A','穿过这片草原，应该就能到下一座道馆了。'), ('B','等等，前面好像有什么东西。'), ('旁白','一只卡比兽躺在麦田小径的入口，呼呼大睡。'), ('A','这么大一只宝可梦？正好检验一下我们最近的训练成果！'), ('B','可它又没有攻击我们。能不能想办法叫醒它？'))
            point['text']=self.tide_lines(rows)+'\n'+text
            return self.story_panel(point)
        if self.tide_story['active'] and key=='flute':
            point['text']=CLUES['flute']
            return self.story_panel(point)
        return point

    def resolve(self,i,value):
        if not self.panel[i] or not isinstance(value,list) or len(value)!=2:return
        key,ticket=self.panel[i]
        if value[0]!=ticket or not any(a==value[1] for a,b in self.actions(i)['buttons']):return
        cmd=value[1]
        self.panel[i]=None
        if key in LAKE_STORY and cmd != 'befriend' and self.tide_story['active']:
            return self.lake_resolve(i,key,cmd)
        if key in RANCH_STORY:
            return self.ranch_resolve(i,key,cmd)
        if key in FOG_STORY:
            return self.fog_resolve(i,key,cmd)
        if key in SCHOOL_STORY:
            return self.school_resolve(i,key,cmd)
        if key in FARM_STORY:
            return self.farm_resolve(i,key,cmd)
        if key in NORTH_STORY:
            return self.north_resolve(i,key,cmd)
        if key=='lamplight' and cmd=='give_photo':
            return self.bay_give_photo(i) if self.nearest(i,key) else None
        if key in BAY_STORY:
            return self.bay_resolve(i,key,cmd)
        if self.tide_story['active'] and (key in STORY_SPOTS or key in DRAGON_SPOTS and cmd!='stay'):
            return self.tide_resolve(i,key,cmd)
        s=self.nearest(i,key)
        if not s or s.get('roadMoving') or dist(center(s['x'],s['y']),self.players[i]['pos'])>46:return
        if cmd=='ask_dragon' and self.tide_story['active'] and self.tide_seen_gym():return self.tide_reveal(i)
        if key in CH1_STORY:return self.ch1_resolve(i,key,cmd)
        if key in CH2_STORY:return self.ch2_resolve(i,key,cmd)
        if cmd=='feed':return self.ch2_feed(i,key)
        if key in CH3_STORY:return self.ch3_resolve(i,key,cmd)
        if key in CH4_STORY or cmd=='code':return self.ch4_resolve(i,key,cmd)
        if key in CH5_STORY:return self.ch5_resolve(i,key,cmd)
        if cmd=='stay':
            self.seen[i]['lamplight']='done'
            bag=self.life.bags[i]
            # 第四章托球日里收到的球先寄到归巢会，取回时一起还。
            if not self.ch4_gain_balls(i,3):bag['balls']=min(30,bag['balls']+3)
            self.life.coins[i]+=20
            self.record(i,'灯塔的约定 · '+LAMP_END)
            self.notice(i,LAMP_END+'\n精灵球 +3　金币 +20')
            return self.inspect(i,key)
        if cmd=='wait':
            stay=TRAIL_STAY[bool(self.players[i]['sneak'])]
            self.lurk[i]=(key,self.now+stay,list(self.players[i]['pos']))
            return self.notice(i,'你屏住呼吸，等它出来……' if not self.players[i]['sneak'] else '你压低身子，悄悄等着……')
        if cmd in ('fight','coop'):return self.request(i,key,cmd=='coop')
        if cmd=='ticket':return self.claim_ticket(i)
        if cmd=='bench':return self.request(i,'bench_duel')
        if cmd=='recommend':
            team=self.suggested(i,key)
            self.party[i][:]=team
            self.manage(i,['lead',team[0]])
            self.notice(i,'已调整编队，首发'+FORMS[self.players[i]['lead']]+'。')
            return self.inspect(i,key)
        if cmd=='befriend':
            if self.shared_story_claimed(key):return
            # 第四章：无球道馆、伙伴自愿战不能邀请同行；托球日精灵球不在身边。
            if s.get('no_catch'):return self.notice(i,chapter4.NO_CATCH)
            if self.ch4_holding(i):return self.notice(i,chapter4.HOLDING)
            bag=self.life.bags[i]
            if not bag['balls']:return self.notice(i,'还差一个精灵球。')
            bag['balls']-=1
            self.seen[i]['caught:'+key]=True
            self.want_save = True
            # 按挑战时的等级收服（2 枚徽章后梦幻、凤王是 14 级，评审 R2）。
            # bond：结缘来的首领 / 传说，不能放生（release.py）。
            self.add_mon(i,dict(member(ROOT[s['form']],self.spot_level(i,s),s['z']),form=s['form'],bond=key),source='befriend',rare=True)
            return self.notice(i,FORMS[s['form']]+'愿意同行了。')
        if key in self.flags or key in self.busy_sites:return
        if key=='village' and not self.solo:
            self.ballots[i]=cmd
            if self.ballots.get(1-i)!=cmd:
                self.notice(1-i,'好友想'+('保留幻境' if cmd=='keep' else '散去幻境')+'，来村口看看吧。')
                return self.notice(i,'等好友也做出相同的决定。')
        if cmd=='snack':
            if self.life.bags[i]['bread']<1:return
            self.life.bags[i]['bread']-=1
        note={'road':'它翻了个身，挪到路边睡着了。','village':'保留幻境' if cmd=='keep' else '散去幻境',
              'reed':'芦苇里捡到 3 个精灵球。','spring':'泉水清了，雨天再来吧。',
              'honey':'蜂蜜的甜味飘向东边的果园坡。','fruit':'摘到了一颗熟透的蜜果，甜味能飘出好远。',
              'hollow':'岩爪獾闻着蜜果的香味走开了。树洞里滚出一颗沾着落叶的蛋。',
              'glyph0':'拓下了北边石环的碑文。','glyph1':'拓下了东南石环的碑文。','glyph2':'拓下了西南石环的碑文。',
              'stele':'三段碑文念完，回廊里的沙暴停了。阳光从顶上的裂缝照了进来，碑王蛇慢慢睁开了眼睛。',
              **chapter4.GEAR_NOTE,'clocktower':chapter4.CLOCK_NOTE}.get(key,s['name']+' · 已调查')
        if key=='reed':
            bag=self.life.bags[i]
            if self.ch4_gain_balls(i,3):
                note='芦苇里捡到 3 个精灵球。'+HELD_GAIN.format(n=3)
            else:
                n=min(30-bag['balls'],3)
                if not n:return self.notice(i,'背包已经装满了。')
                bag['balls']+=n
                note='芦苇里捡到 %d 个精灵球。'%n
        if key=='nest':
            self.ambush[s['z']]=self.now+14
            note='蜂群追来了！快离开巢穴。'
        if key=='road' and self.tide_story['active']:
            note='卡比兽慢慢站起身，开始往路边走。'
        self.flags[key]=note
        if key=='road' and self.tide_story['active']:
            self.flags['road_method']='bread' if cmd=='snack' else 'flute'
            self.want_save=True
            self.start_road_move(i)
        self.record(i,note)
        self.announce(note)
        if key=='hollow':self.ch1_rescue(i,'lure')

    def announce(self,note):
        for i in range(2):self.notice(i,note)

    def travel_track(self,i,k):
        if type(k)!=int or not 0<=k<len(TRACKS):return
        key,_,a,b=TRACKS[k]
        z=self.players[i]['region']
        if not self.open_track(key) or z not in (a,b):return
        self.cross(i,dict(to=b if z==a else a,landing=(32,24)))

    def request(self,i,key,team=True,rival2=False,rival3=False):
        # rival2：从根桥发起的第二次劲敌战（chapter3）。标记跟着邀请走到 Trial 上，只有带标记的对战才记成剧情战。
        # rival3：从断崖铁索桥发起的第三次劲敌战（chapter5），同样跟着邀请走。
        duel=key in DUELS
        rival2=rival2 and key=='duel'
        rival3=rival3 and key=='duel'
        # 双人道馆只能两人一起打。
        if SPOTS.get(key,{}).get('duo'):team=True
        if self.fights[i] or self.results[i] or key in self.busy_sites:return
        # 城外雾林走散的时候，约不到同伴。
        if (team or duel) and self.fog_apart():return self.notice(i,fog_story.FAR)
        if self.gym_staff_remaining(i,key):return self.notice(i,self.gym_staff_notice(i,key))
        # 精英只能独自挑战（面板上也不给「邀请同伴」）：手改的请求同样拒绝，不悄悄改成单挑。
        if team and SPOTS.get(key,{}).get('kind')=='elite':return self.notice(i,'这只精英只能独自挑战。')
        j=1-i
        if duel and self.ch3_rival_away():return self.notice(i,'劲敌去峡谷练习了，过一阵才回来。')
        # 第四章：雾港道馆先立规矩；伙伴自愿战只能由正在托球、记号都找到的人发起。
        if not duel and not self.ch4_request_ok(i,key):return
        # 雾港道馆：共同挑战时同伴也要答应过规矩（单人模式的 AI 同伴不算）。
        if not duel and team and not self.ch4_team_ok(i,key,j):return
        if team and (self.fights[j] or self.results[j] and not self.offline[j]):
            return self.notice(i,'同伴还没结束对战。')
        if self.results[j] and team:return self.notice(i,'等同伴看完上场战果吧。')
        # 第五章：鸣霆按人挡，同伴自己没查完 A 线就不能被邀请一起挑战（离线时下面 begin_trial 改成单挑）。
        if team and not self.offline[j] and self.ch5_partner_blocked(i,key):
            return self.notice(i,chapter5.PARTNER_WAIT)
        if not team or self.solo or self.offline[j]:
            if duel and self.offline[j] and not self.solo:return self.notice(i,'等好友回来再约战吧。')
            return self.begin_trial(i,key,team,rival2,rival3)
        if self.invite and self.invite['until']>self.now:return self.notice(i,'还有邀请在等待回应。')
        self.ticket+=1
        self.invite=dict(host=i,id=key,ticket=self.ticket,until=self.now+35,rival2=rival2,rival3=rival3,
                         name=DUELS[key]['name'] if duel else '共同挑战 · '+SPOTS[key]['name'])
        self.notice(i,'邀请已送到。')

    def reply(self,i,value):
        v=self.invite
        if (not v or not isinstance(value,list) or len(value)!=2 or v['ticket']!=value[0]
                or type(value[1])!=bool or v['until']<=self.now):return
        if value[1] and v['host']==i:return
        self.invite=None
        if not value[1]:
            if plain_duel(v):self.duel_cool=self.now+DUEL_COOLDOWN
            return self.announce('邀请已取消。')
        if any(self.fights) or any(self.results) or v['id'] in self.busy_sites:return
        if self.gym_staff_remaining(v['host'],v['id']):
            return self.notice(v['host'],self.gym_staff_notice(v['host'],v['id']))
        # 第四章：接受时再查一遍（发起人的托球可能已经结束、同伴可能还没答应雾港规矩）。
        if v['id'] not in DUELS and not self.ch4_team_ok(v['host'],v['id'],i):
            return self.announce('这次共同挑战已经开不了了。')
        # 接受邀请时再按人检查一次（邀请发出后条件可能变了，或者邀请是旧版本留下的）。
        if self.ch5_partner_blocked(v['host'],v['id']):return self.announce(chapter5.PARTNER_WAIT)
        if v['id'] not in DUELS:
            s=self.nearest(v['host'],v['id'])
            if not s or dist(center(s['x'],s['y']),self.players[v['host']]['pos'])>46:
                return self.announce('发起人离开了挑战地点。')
        self.begin_trial(v['host'],v['id'],True,v.get('rival2',False),v.get('rival3',False))

    def begin_trial(self,i,key,team,rival2=False,rival3=False):
        if SPOTS.get(key,{}).get('kind')=='elite' and self.elite_captured_this_week(key):return
        if key=='road' and self.road_move is not None:return
        if key==LAKE_LEGEND and self.tide_story['active'] and (not self.lake_visible(LAKE_LEGEND) or self.shared_story_claimed(key)):return
        site=DUELS.get(key) or GYM_STAFF.get(key) or SPOTS[key]
        # 最后一道保险：鸣霆的第二席没查完 A 线时只算发起人一个人（拿不到胜利、金币、经验和结交）。
        if team and self.ch5_partner_blocked(i,key):team=False
        if site.get('kind')=='legend':
            # 传说按发起人的徽章档位定等级。
            site=dict(site,level=self.spot_level(i,site))
        site=self.north_site(site)
        trial=Trial(self,i,site,team)
        trial.rival2=bool(rival2)
        trial.rival3=bool(rival3)
        # 单人第三次劲敌战：劲敌换上在峡谷练出来的队伍（chapter5.RIVAL_TEAM）。
        if trial.rival3 and self.solo:self.ch5_rival_team(trial)
        self.invite=None
        self.busy_sites.add(key)
        for n in trial.seats:self.notices[n]=None
        for n in trial.seats:
            self.stop(n)
            self.fights[n]=trial
            self.players[n]['battling']=True
            self.changes[n]+=1
        self.set_presence(self.offline)

    def set_presence(self,offline):
        self.offline=offline[:]
        for i,f in enumerate(self.fights):
            if not f or getattr(f,'duel',False) or (not isinstance(f,Trial) and len(f.seats)<2):continue
            side=f.seats.index(i)
            was=f.game.assist[side]
            ai=offline[i] or self.solo and i==1
            if ai or was:
                for k in ('mounted','loaded'):f.game.meta[k][side]=ai
            f.game.assist[side]=ai

    def finish_trial(self,trial,outcome):
        trial.game.close()
        site=trial.site
        k=site['id']
        elite = site['kind']=='elite'
        first_road = k=='road' and 'road' not in self.flags and self.tide_story['active']
        self.busy_sites.discard(k)
        for i in trial.seats:
            self.players[i]['battling']=False
            self.changes[i]+=1
            self.fights[i]=None
            if site['kind']=='gym_staff' and outcome!='A':
                self.staff_retry[i][k]=self.now+10
            if outcome=='retreat':
                self.notice(i,'对战已结束，双方回到原处。')
                continue
            won=outcome==('B' if trial.duel and i!=trial.host else 'A')
            result=outcome if outcome in ('draw','error') else 'victory' if won else 'loss'
            if won and site.get('stand'):
                # 对面是被逼退的：不算打赢，不发金币、经验，也不记胜利。
                won,result=False,'repelled'
            badge=None
            captured=None
            book=self.books[i]
            # 出战的第一只（一般就是首发；伙伴自愿战只有初始伙伴，是伙伴册第 0 只）。
            n=trial.slots[i][0]
            before=book[n]
            prize=lost=0
            if result=='loss' and trial.locked_gym and not (self.solo and i==1):
                lost=self.life.coins[i]//2
                self.life.coins[i]-=lost
                self.want_save=True
            teammates=[]
            growth=[]
            rule=NO_XP['duel'] if trial.duel else NO_XP.get(result,'')
            title=FORMS[site['form']] if site.get('kind') in ('elite','legend') else site['name']
            line=title+' · '+{'draw':'平手','error':'连接中断','victory':'胜利','loss':'落败','repelled':'击退'}[result]
            if result!='error':
                self.stats[i]['battles']+=1
                if trial.duel:
                    self.stats[i]['duels']+=1
                    if result!='draw':self.stats[i]['wins' if won else 'losses']+=1
                    if 'firstDuel' not in self.seen[i]:self.seen[i]['firstDuel']=line
                if trial.coop:self.stats[i]['coops']+=1
                if k=='bench_duel':self.bench_result(i,result)
            need=site.get('after')
            if won and not trial.duel and need and self.seen[i].get(need)!='胜利' and not (self.solo and i==1):
                # 复赛只算给赢过原道馆的人：被好友邀进来的那位照样打完，但不记胜利、不发金币（评审 C3）。
                line+=' · 先赢下'+SPOTS[need]['name']+'，复赛才算数'
                rule=NO_XP['rematch']
            elif won and not trial.duel:
                fresh=self.seen[i].get(k)!='胜利'
                self.seen[i][k]='胜利'
                if site['kind']=='gym_staff':self.want_save=True
                # 单人时第二席是 AI 劲敌：它照常记下胜利（徽章数、上限跟着算），只是不写纪念页、不刷新「下一级」显示（评审 R7/R9）。
                bot=self.solo and i==1
                if site.get('badge') and fresh and not bot:
                    badge=site['badge']
                    line+=' · 获得'+badge
                    self.refresh_caps(i)
                    # 好友掉线、由 AI 代打的那一席不写纪念页：等真的一起打赢再记。
                    if site.get('duo') and not self.offline[i]:
                        # 单人时就是劲敌本人（有名字）；联机时好友掉线、由 AI 代打，就不写好友的名字。
                        mate='AI 同伴' if not self.solo and self.offline[1-i] else self.partner_name(i)
                        self.keep(i,'maple_badge','第一枚双人徽章',
                                  site['badge']+' · 和'+mate+'一起在'+site['name']+'拿到。')
                    self.want_save=True
                if fresh and k in AFTER:self.record(i,AFTER[k])
                prize=site.get('prize',18) if fresh else 4
                self.life.coins[i]+=prize
                # 第四章伙伴自愿战只有初始伙伴上场，留在家里的不算跟队，不分经验。
                alone=bool(trial.site.get('starter_only'))
                teammates,growth=self.grow_team(i,trial.used[i],trial.foe,n,bench=not alone)
                rule=STARTER_ONLY_RULE if alone else share_rule()
                if k=='road' and k not in self.flags:
                    self.flags[k]='山路已经让开了。'
                    if self.tide_story['active']:
                        self.flags['road_method']='fight'
                        self.want_save=True
                if k=='hollow':
                    if k not in self.flags:self.flags[k]='岩爪獾让开了树洞。洞里有一颗沾着落叶的蛋。'
                    self.ch1_rescue(i,'fight')
                self.ch2_won(i,k)
                if elite and i==trial.host and not self.elite_captured_this_week(k):
                    form=site['form']
                    self.flags['elite-week:'+k]=self.elite_week()
                    self.add_mon(i,dict(member(ROOT[form],trial.foe['level'],site['z']),form=form,bond=k),source='throw')
                    captured=dict(level=trial.foe['level'],boxed=len(book)-1 not in self.party[i])
                    self.want_save=True
                    for seat in range(len(self.players)):
                        self.seen[seat]['trail:'+k]=0
                        if self.panel[seat] and self.panel[seat][0]==k:self.panel[seat]=None
                        if self.lurk[seat] and self.lurk[seat][0]==k:self.lurk[seat]=None
            self.record(i,line)
            after=book[n]
            if self.solo and i==1:continue
            self.results[i]=dict(kind='wildResult',result=result,trial=line,key=trial.foe['form'],
                before=before,after=after,gained=after['xp']-before['xp'],coins=prize,coinsLost=lost if result=='loss' and trial.locked_gym else None,teammates=teammates,badge=badge,
                **self.growth_result(i,growth,rule))
            if captured:self.results[i]['eliteCapture']=captured
        if k in (LAKE_FIRST, LAKE_NET, LAKE_LEGEND):
            self.lake_trial_result(trial.host,k,outcome)
        if k == FRAUD and outcome == 'A':
            self.ranch_won(trial.host)
        if k in BAY_STORY:
            self.bay_trial_result(trial,k,outcome)
        if first_road and outcome=='A':
            self.start_road_move(wait_for_result=True)
            for seat in trial.seats:
                if self.results[seat]:self.results[seat]['meadowStory']=True
        if self.tide_story['active'] and k=='tide' and outcome=='A' and self.tide_story['met'] and not self.tide_story['heard']:
            self.tide_story['heard']=True
            for seat in ([0] if self.solo else [0,1]):
                self.record(seat,'海音说：电龙的训练家一周前出海，至今没有回来。')
            for seat in trial.seats:
                if self.results[seat]:self.results[seat]['tideStory']=True
            self.want_save=True
        # 第三章：从根桥发起的劲敌对战记成第二次劲敌战。
        self.ch3_after_trial(trial,outcome)
        # 第四章：从雾林深处发起的伙伴自愿战打完，还球、记结果。
        self.ch4_after_trial(trial,outcome)
        # 城外雾林：和双弹瓦斯那一场。
        self.fog_after_trial(trial,outcome)
        # 第五章：铁索桥上发起的劲敌对战记成第三次劲敌战；编号 07 打赢算结束。
        self.ch5_after_trial(trial,outcome)
        # 旧校舍：陪阿影闹着玩的那一场，输赢都算比过了。
        self.school_after_trial(trial,outcome)
        # 北风山：从盔甲鸟嘴里拿回绳子。
        self.north_after_trial(trial,outcome)

    def grow_team(self,i,used,target,lead=None,bench=True):
        """打赢以后给队伍发经验。上场过的（used）拿全额，同队没上场的拿 BENCH_SHARE 倍的跟队经验。
        lead 默认是随行的那只；第四章伙伴自愿战里上场的是初始伙伴，可能不在队里，由调用方传进来。
        返回 (teammates, growth)：teammates 是旧格式（只含上场的非领队），growth 是结算画面的逐只清单，领队排第一。"""
        rows=[]
        growth=[]
        lead=self.players[i]['slot'] if lead is None else lead
        party=self.party[i]
        for n in sorted(set(party)|set(used),key=lambda n:(n!=lead,n not in party,party.index(n) if n in party else n)):
            fought=n in used
            if not fought and not bench:continue
            before=self.books[i][n]
            after=self.grow(i,n,target,1 if fought else BENCH_SHARE)
            growth.append(growth_row(n,before,after,fought,n==lead))
            if fought and n!=lead:
                rows.append(dict(form=after['form'],old=before['form'],level=after['level'],
                                 prior=before['level'],gained=after['xp']-before['xp']))
        return rows,growth

    def growth_result(self,i,growth,rule):
        """结算里和成长清单有关的几个字段。没打赢时 growth 为空，rule 说明为什么没经验。"""
        cap=self.level_cap(i)
        return dict(id=result_id(),growth=growth,rule=rule,cap=cap,capHint=cap_hint(growth,cap))

    def grow(self,i,n,target,share=1):
        if share<=0:return self.books[i][n]
        before=self.books[i][n]
        after=reward(before,target,LINES[before['key']],self.level_cap(i),share)
        return self.settle_growth(i,n,before,after)

    def settle_growth(self,i,n,before,after):
        """写回成长后的伙伴：随行的形态跟着变，进化写进手记。打赢（grow）和放生（release.py）共用。"""
        self.books[i][n]=after
        if self.players[i]['slot']==n:self.players[i]['lead']=after['form']
        if before['form']!=after['form']:
            line=FORMS[before['form']]+'进化成了'+FORMS[after['form']]+'！'
            self.seen[i].setdefault('evolution',line)
            self.record(i,line)
        return after

    def gym_staff_remaining(self,i,key):
        if self.seen[i].get(key)=='胜利':
            return []
        return [s['name'] for n,s in GYM_STAFF.items() if s['leader']==key and self.seen[i].get(n)!='胜利']

    def gym_staff_notice(self,i,key):
        names=self.gym_staff_remaining(i,key)
        return '挑战馆主前，请先战胜馆员：'+'、'.join(names)+'。靠近馆员就能开始。'

    def gym_greeting(self,i):
        pending=self.staff_approach[i]
        if pending:
            key,started=pending
            staff=GYM_STAFF[key]
            return dict(id=key,started=started,name=staff['name'],text=staff['line'])
        return None

    def start_gym_staff(self,i,key):
        pending=self.staff_approach[i]
        if not pending or key!=pending[0]:
            return
        self.staff_approach[i]=None
        if key not in self.busy_sites and not self.busy(i,include_walk=False):
            self.begin_trial(i,key,False)

    def gym_staff(self,i):
        z=self.players[i]['region']
        pending=self.staff_approach[i]
        for key,s in GYM_STAFF.items():
            if s['z']!=z:
                continue
            cleared=self.seen[i].get(key)=='胜利' or self.seen[i].get(s['leader'])=='胜利'
            pos=center(s['x'],s['y'])
            approach=bool(pending and pending[0]==key)
            if approach:
                target=self.players[i]['pos']
                progress=min(1,max(0,(self.now-pending[1])/.52))
                fraction=progress*max(0,1-22/max(22,dist(pos,target)))
                pos=[a+(b-a)*fraction for a,b in zip(pos,target)]
            yield dict(id=key,name=s['name'],pos=pos,look=s['look'],approach=approach,cleared=cleared)

    def tick_gym_staff(self,i,p):
        pending=self.staff_approach[i]
        if self.busy(i,include_walk=False):
            self.staff_approach[i]=None
            return
        for npc in self.gym_staff(i):
            key=npc['id']
            if npc['cleared'] or key in self.busy_sites or self.now<self.staff_retry[i].get(key,0):
                continue
            s=GYM_STAFF[key]
            pos=center(s['x'],s['y'])
            if dist(p['pos'],pos)>46 or not visible(p['pos'],pos,p['region']):
                continue
            if not pending or pending[0]!=key:
                self.stop(i)
                self.staff_approach[i]=(key,self.now)
            elif self.now>=pending[1]+15:
                self.start_gym_staff(i,key)
            return
        self.staff_approach[i]=None

    def tick_trip(self):
        self.start_weather()
        self.tick_road_move()
        self.tick_ranch()
        self.tick_dragon()
        if self.invite and self.invite['until']<=self.now:
            if plain_duel(self.invite):self.duel_cool=self.now+DUEL_COOLDOWN
            self.invite=None
        for i,wait in enumerate(self.lurk):
            if not wait:continue
            key,until,spot=wait
            p=self.players[i]
            if self.fights[i] or p['region']!=SPOTS[key]['z'] or dist(p['pos'],spot)>30:
                self.lurk[i]=None
                self.notice(i,'脚步声惊动了它。再回去等一等吧。')
            elif self.now>=until:
                self.lurk[i]=None
                self.seen[i]['trail:'+key]=4
                self.record(i,TRAIL_TEXT[key][3])
                self.notice(i,TRAIL_TEXT[key][3])
                if dist(p['pos'],center(*TRAILS[key][2]))<=46:self.inspect(i,key)
        for i,p in enumerate(self.players):
            if self.offline[i] and self.results[i]:
                self.close_result(i)
            if p['region'] not in self.visited[i]:self.visited[i].append(p['region'])
            self.tick_title(i)
            self.tick_gym_staff(i,p)
        # 第三章的劲敌暂时离队时，不在你身边收服、练级。
        if self.solo and self.now>=self.next_ai and not self.fights[1] and not self.ch3_rival_away():
            self.next_ai=self.now+60
            z=self.players[0]['region']
            if z>=OUTDOORS:return
            book=self.books[1]
            if len(book)<6:
                key=self.eco.choice(POOLS[z][:5])
                self.add_mon(1,member(key,min(5,1+len(book)),z))
                self.notice(0,'同行的劲敌收服了'+FORMS[key]+'。')
            self.grow(1,self.players[1]['slot'],dict(key=POOLS[z][0],rank=1,level=4))

    def trip_action(self,i,action,value):
        if action in ('mark','meet','share') and self.fog_apart():return self.notice(i,fog_story.FAR)
        if action=='team':self.manage(i,value)
        elif action=='site' and isinstance(value,str) and (value in SPOTS or value==LAKE_DRAGON):self.visit(i,value)
        elif action=='resolve':self.resolve(i,value)
        elif action=='dismiss':
            self.tide_dismiss(i)
            self.bay_dismiss(i)
            self.panel[i]=None
        elif action=='shortcut':self.travel_track(i,value)
        elif action=='duel':
            # 动作键 / 手记里的普通劲敌战：婉拒或过期后冷却 30 秒（剧情里的劲敌战不受影响）。
            if self.now<getattr(self,'duel_cool',0):return self.notice(i,'刚约过劲敌战，过一会儿再邀请吧。')
            self.request(i,'duel')
        elif action=='reply':self.reply(i,value)
        elif action=='mark':
            p=self.players[i]
            self.markers[i]=[p['region'],*cell(p['pos'])]
            self.notice(1-i,'好友标记了一处位置。')
            self.notice(i,'当前位置已标记。')
        elif action=='meet':
            mark=self.markers[1-i]
            p=self.players[i]
            if mark and mark[0]==p['region']:
                self.stop(i)
                self.paths[i]=route(p['pos'],center(*mark[1:]),mark[0],travel=True,blocked=self.walls(i,mark[0]))
        elif action=='share':
            note=self.last_clue(i)
            if note:
                self.seen[1-i]['shared']=note
                self.notice(1-i,'好友传来线索 · '+note)
                self.record(1-i,'好友传来 · '+note)
                self.notice(i,'线索已分享。')
        elif action=='search':
            if self.now<self.next_search[i]:return
            self.next_search[i]=self.now+5
            p=self.players[i]
            if p['region']>=OUTDOORS:return
            spots=self.spots_for(i,p['region'])
            targets=[s for s in spots if not s.get('quiet') and (s['id'] not in self.seen[i] or s.get('stage') in (1,2,3))]
            if targets:
                s=min(targets,key=lambda s:dist(p['pos'],center(s['x'],s['y'])))
                there=center(s['x'],s['y'])
                if not s.get('hidden'):
                    self.notice(i,'附近有动静 · '+s['name'])
                    return self.visit(i,s['id'])
                # Hidden trails and sightings only give a bearing. Finding them is the player's job.
                far=dist(p['pos'],there)
                where='就在附近' if far<120 else '在'+heading(cell(p['pos']),(s['x'],s['y']))+'边'+('不远处' if far<360 else '')
                self.notice(i,('隐约有新的痕迹，' if s.get('stage') else '有什么东西留下了足迹，')+where+'。')
            else:self.notice(i,'这附近的足迹都看过了。')

    def last_clue(self,i):
        # 只认 seen 里的 evidence: 记录（第二章）。第五章的 A / B 线证据存在 chapter5 自己的状态里，这里拿不到：
        # 本章两条线不能通过手记分享（STORY：到第八章才合并）。
        clues=[v for k,v in self.seen[i].items() if k.startswith('evidence:')]
        return clues[-1] if clues else ''

    def trip_view(self,i):
        z=self.players[i]['region']
        spots=[dict(s) for s in self.spots_for(i,z)]
        for s in spots:
            k=s['id']
            s['done']=k in self.flags or self.seen[i].get(k) in ('胜利','done')
            if self.tide_story['active'] and k=='lamplight':
                s['done']=bool(self.tide_story['choice'][i])
                s['fed']='give' in self.tide_story['choice']
                s['act']=self.dragon_moment()
            if k in DRAGON_SPOTS:s['photo']=bool(self.dragon_photo())
            # 售票处拿到回程票、长椅打过一场劲敌战才算完成（它们不写 seen，评审 R6）。
            if k in MAPLE_KEEPSAKE:s['done']=bool(self.keepsake(i,MAPLE_KEEPSAKE[k]))
            if s['kind']=='elite':
                n=s['stage']
                s['name']=[s['hint'],'新的足迹','新的足迹','可疑的动静',FORMS[s['form']] if s['form'] else ''][n]
                s['label']=['查看足迹','查看足迹','查看足迹','查看动静','查看'+s['name']][n]
                if n in (1,2):s['trace']='痕迹往'+heading(TRAILS[k][n-1],TRAILS[k][n])+'去了'
                if n<3:
                    # Prints point toward the next mark, so a careful look already hints the way.
                    (x0,y0),(x1,y1)=TRAILS[k][min(n,1)],TRAILS[k][min(n,1)+1]
                    s['angle']=round(atan2(y1-y0,x1-x0),2)
                s.pop('hint',None)
        self.ch1_decorate(i,spots)
        self.ch2_decorate(i,spots)
        self.ch3_decorate(i,spots)
        self.ch4_decorate(i,spots)
        self.ch5_decorate(i,spots)
        self.fog_decorate(i,spots)
        self.school_decorate(i,spots)
        self.north_decorate(i,spots)
        for s in spots:
            if s['kind'] in POWER and s.get('form') and s.get('level') and not s.get('hidden'):
                s['difficulty'] = difficulty(self,i,s['form'],s['level'],site=s,coop=bool(s.get('duo') or s.get('coop_only')))
                if s['kind'] != 'elite':
                    s['coopDifficulty'] = difficulty(self,i,s['form'],s['level'],site=s,coop=True)
        invitation=self.invite
        if invitation:invitation=dict(invitation,left=max(0,round(invitation['until']-self.now)))
        point=self.actions(i) if self.panel[i] else None
        if point and point['id'] in GYM_DIALOGUE and any(cmd in ('fight','coop') for cmd,_ in point['buttons']):
            point['speech']=GYM_DIALOGUE[point['id']]
        return dict(party=self.party[i].copy(),sky=self.bay_sky(z) or self.sky,low=self.tide,spots=spots,point=point,
                    roads=[n for n,(key,*_) in enumerate(TRACKS) if self.open_track(key)],
                    swarm=self.ambush.get(z,0)>self.now,stats=self.stats[i].copy(),log=self.log[i][-30:],marks=self.markers,
                    badges=[s['badge'] for k,s in SPOTS.items() if s.get('badge') and self.seen[i].get(k)=='胜利'],
                    dragonPhoto=self.dragon_photo(),bayPhoto='bay_photo' in self.flags,people=people.met(self,i),
                    invited=invitation,duelWait=max(0,round(getattr(self,'duel_cool',0)-self.now)),clue=self.last_clue(i),visited=self.visited[i],title=self.title_view(i),
                    **self.lake_view(z), **self.bay_view(i,z),
                    story={k:self.flags[k] for k in STEPS if k in self.flags},
                    first=self.seen[i].get('firstDuel'),
                    evolution=self.seen[i].get('evolution'),observer=self.seen[i].get('shared'),
                    bot=self.offline[1-i] or self.solo, keepsakes=[dict(p) for p in self.keepsakes[i]], **self.trip_story(i), **self.fog_view(i), **self.release_view(i), **self.ch3_view(i), **self.ch4_view(i), **self.ch5_view(i), **self.school_view(i), north_scarf=self.north_scarf(), **self.north_view(i))

    def trip_story(self,i):
        """第一、二章给客户端的剧情字段。

        escort 是旧字段（只有一个随行位：送小枫回帐篷时优先小枫，之后是同行的栗子）；
        escorts 按人给：每人身边最多一位，小枫跟着 0 号、栗子跟着 1 号时两只都画（评审 C6）。"""
        out={**self.ch1_view(i),**self.ch2_view(i)}
        # 牧场的阿牧是人不是伙伴，写成 '@外观号'；跟着谁时先画他。城外雾林里找到的雾面狐同样排在前面。
        herder=self.ranch_follow()
        aron=self.north_follow()
        fox=self.fog_follow()
        escorts=[e for e in (herder is not None and ['@'+str(RANCH_HERDER_LOOK),herder],
                             fox is not None and ['hazefox',fox],
                             aron is not None and ['aron',aron],
                             out.get('escort'),out.get('follower')) if e]
        out['escorts']=[e for n,e in enumerate(escorts) if all(e[1]!=x[1] for x in escorts[:n])]
        if not out.get('escort') and out.get('follower'):out['escort']=out['follower']
        return out


# 第二章的地点、精英足迹和文案在 chapter2.py 里登记（它要用到上面的 spot / plan_trail）。
import chapter2  # noqa: E402,F401
