"""Immutable maps and two-way crossings shared by all rooms. Coordinates are local."""
from collections import deque
from math import cos, sin, hypot, dist, ceil
from random import Random

TILE = 24
WIDTH, HEIGHT = 64, 48
TOWN = 9
PASSABLE = '.=+,'
NAMES = ['雾松林','北风山','月见洞','赤岩谷','常青林','风车草原',
         '牧场','星落湖','岩岸','潮汐镇','白沙滩','沉船湾']
# Each end has its own approach point. Some routes cross the coast by boat.
LINKS = [
    (0,1,'松针坡'), (1,2,'矿车道'), (2,3,'熔岩隧道'),
    (4,5,'溪上桥'), (5,6,'麦田小径'), (6,7,'芦苇径'),
    (8,9,'西崖路'), (9,10,'贝壳小路'), (10,11,'断桅栈道'),
    (0,4,'林间古道'), (1,5,'北风栈道'), (2,6,'牧场井道'), (3,7,'温泉坡'),
    (4,8,'树根阶梯'), (5,9,'风车路'), (6,10,'牧羊道'), (7,11,'泄洪渠'),
    (9,11,'潮汐渡口',(35,37),(25,37)), (9,4,'护林小径',(19,13),(48,35)),
    (0,2,'旧矿道',(45,12),(17,12)), (5,7,'湖上渡船',(47,33),(16,34)),
]
# region, column, row, facade, interior, object, note
ROOMS = [
    (9,28,22,'red','海风研究所','观察手册','咩利羊喜欢树下的甜果。它吃东西时，你可以再走近一点。'),
    (9,37,22,'blue','旧照相馆','底片','照片上有两个小孩，把脸贴在灯塔的窗户上。'),
    (9,23,28,'blue','渔具铺','潮汐表','退潮后，灯塔东边的栈桥通往沉船湾。'),
    (9,41,28,'red','面包房','纸袋','袋子上写着「给小灯的，别放葡萄干」。'),
    (9,28,31,'light','旧灯塔','救援日志','最后一页只有一行字。\n「灯还亮着，船就找得到家。」'),
    (5,36,19,'mill','风车磨坊','磨坊账本','十年前的秋天，磨坊给海边送了整整六车面粉。'),
    (6,27,20,'red','牧人小屋','羊铃','铃铛里塞了棉花，旁边的纸条写着「小家伙刚睡着」。'),
    (6,37,27,'blue','草药房','压花簿','夹着一片来自雾松林的叶子。翻面能看见小小的脚印。'),
    (11,37,35,'wreck','沉船底舱','黄铜铭牌','盐渍下面刻着一座灯塔。它的窗户和镇上的一模一样。'),
    (2,37,20,'cave','矿工避难所','旧头灯','电池早就没电了。头灯里面，一颗小石头还在发光。'),
]
OUTDOORS = len(NAMES)
FENCES = [(24,25,5),(36,25,5),(26,18,4),(35,18,4),(22,31,4),(39,31,4)]


def cell(pos):
    return tuple(int(v // TILE) for v in pos)


def center(x, y):
    return [x*TILE+12, y*TILE+12]


HOME = center(32,24)


def neighbours(x, y):
    yield x+1, y
    yield x-1, y
    yield x, y+1
    yield x, y-1


def gates():
    result = [[] for _ in NAMES]
    for a,b,name,*ends in LINKS:
        if not ends:
            ends = [(59,24),(4,24)] if b-a==1 else [(32,41),(32,5)]
        for source,dest,(x,y),landing in [(a,b,*ends),(b,a,*ends[::-1])]:
            result[source].append(dict(x=x,y=y,to=dest,landing=landing,name=name,kind='gate'))
    for i,(z,x,y,kind,name,*_) in enumerate(ROOMS):
        result[z].append(dict(x=x,y=y+1,to=i+OUTDOORS,landing=(5,7),name=name,kind='door'))
        result.append([dict(x=5,y=8,to=z,landing=(x,y+1),name='出门',kind='exit')])
    return result


GATES = gates()


def base(z,x,y,rng):
    # The waterline, ridges and vegetation follow each region's geography.
    ridge = sin(x*.38+y*.21)+cos(y*.56-x*.2)+cos(x*.27+y*.11)
    stone = z in (1,2,3,8,10,11)
    if min(x,y,WIDTH-1-x,HEIGHT-1-y)<2:
        return '~' if z>=8 and y>HEIGHT-3 else 'R' if stone else 'T'
    if z>=8 and y>38+sin(x*.22)*2+cos(x*.53):
        return '~'
    if z in (0,4,5) and abs(x-(23 if z!=5 else 44)-sin(y*.23)*5)<2.2:
        return '~'
    if z==7 and ((x-32)/22)**2+((y-22)/13)**2 < 1+.09*sin(x*.55):
        return '~'
    if z==3 and abs(y-17-5*sin(x*.22))<2.4:
        return '~'
    if z==2 and (y+int(4*sin(x*.24)))%14 in (0,1,2):
        return 'R'
    if z==1 and (y+int(2*cos(x*.26)))%11==0 and x%13<10:
        return 'R'
    if z==6 and x%16 in (0,1) and y%12<9:
        return 'T'
    if z==8 and (x-16)**2+(y-30)**2<58:
        return '~'
    if z==11 and x<19+sin(y*.32)*5 and y>12:
        return '~'
    density = [1.65,2.5,1.95,2.05,1.85,3.05,3.12,2.55,2.1,2.38,3.4,2.77][z]
    if ridge+rng.random()*1.4>density:
        return 'R' if stone else 'T'
    return ',' if ridge<-.5 else '.'


def landscape(z):
    rng = Random(409+z)
    rows = [[base(z,x,y,rng) for x in range(WIDTH)] for y in range(HEIGHT)]
    buildings = [(x,y,k) for r,x,y,k,*_ in ROOMS if r==z]
    def pave(x,y):
        rows[y][x] = '+' if rows[y][x] in '~+' else '='

    for gate in GATES[z]:
        gx,gy=gate['x'],gate['y']
        length=max(abs(gx-32),abs(gy-24),1)
        for i in range(length+1):
            t=i/length
            bend=sin(t*6.28)*2 if length>10 else 0
            x=round(32+(gx-32)*t+(bend if abs(gx-32)<length else 0))
            y=round(24+(gy-24)*t+(bend if abs(gx-32)==length else 0))
            for u,v in [(x,y),*neighbours(x,y)]:
                pave(u,v)
    if z==TOWN:
        for y in range(17,34):
            for x in range(21,44):
                rows[y][x]='=' if y==24 or x==32 or (y==30 and 28<=x<=32) else '.'
        for x,y in [(25,22),(40,22),(26,26),(38,26),(29,28),(35,28),(23,19),(41,19)]:
            rows[y][x]='T'
        for col,row,count in FENCES:
            for x in range(col,col+count):
                rows[row][x]='F'
        for y in range(29,39):
            pave(35,y)
        for x in range(28,33):
            pave(x,32)
    for x,y,k in buildings:
        size=1 if k in ('mill','light') else 2
        for yy in range(y-2,y+1):
            for xx in range(x-size,x+size+1):
                rows[yy][xx]='#'
        pave(x,y+1)

    reached={(32,24)}
    todo=deque(reached)
    while todo:
        for x,y in neighbours(*todo.popleft()):
            if (x,y) not in reached and rows[y][x] in PASSABLE:
                reached.add((x,y))
                todo.append((x,y))
    for gate in GATES[z]:
        if (gate['x'],gate['y']) not in reached:
            raise ValueError((z,gate))
    sites=[]
    for y,row in enumerate(rows):
        for x,kind in enumerate(row):
            if kind in PASSABLE and (x,y) not in reached:
                row[x]='R'
            elif kind in '.,' and (z!=TOWN or hypot(x-32,y-24)>5.5):
                sites.append(center(x,y))
    return dict(rows=[''.join(r) for r in rows],buildings=buildings,gates=GATES[z],fences=FENCES if z==TOWN else []),sites


# Tile footprints double as inspection hit boxes and stop characters crossing furniture.
FURNITURE = [
    [('水族箱',1,3,2,1,'蓝色刻度旁写着「第一天长出了鳍」。'),('标本柜',7,3,3,1,'一整排空瓶，最小的一只装着乳牙。'),('实验台',7,5,2,2,'显微镜下面是一片闪亮的鳞。')],
    [('暗房',1,3,2,3,'红灯下晾着昨天的底片。'),('相机',4,5,1,1,'取景框正对着窗外的灯塔。'),('长凳',7,6,3,1,'坐垫上有两道浅浅的爪印。')],
    [('鱼篓',1,4,1,2,'篓子空了，里面还滴着水。'),('水族箱',6,3,4,1,'一只小贝壳悄悄合上了。'),('渔网',7,5,3,2,'网眼太大，小鱼都能从这儿溜走。')],
    [('烤炉',1,3,3,2,'那一炉是给灯塔留的。'),('面包架',8,3,2,3,'最下面一层专放烤糊的小面包。'),('长桌',2,6,3,1,'面粉里留着一个歪歪的小掌印。')],
    [('楼梯',1,3,3,2,'越往上，风声越响。'),('透镜',7,3,3,3,'转动玻璃，墙上出现一排彩虹。'),('海图',1,6,2,2,'红线一直通到沉船湾。')],
    [('磨盘',1,3,3,3,'麦粒从中间落下，面粉从边上流出来。'),('谷仓',8,3,2,2,'袋口缝着面包房的名字。'),('齿轮',6,6,3,2,'小齿轮一转，屋顶就吱呀一声。')],
    [('羊毛床',1,3,2,1,'毯子还是热的。'),('草垛',7,3,3,2,'干草里藏着半个苹果。'),('壁炉',1,5,2,3,'火边挂着一双小雨靴。')],
    [('花圃',1,3,3,2,'叶子背面停着一只瓢虫。'),('花圃',2,6,3,2,'土里冒出几颗白芽。'),('药柜',8,3,2,4,'小抽屉里装着晒干的甜树果。')],
    [('木箱',1,3,2,3,'箱底的邮票还没湿。'),('破舱口',6,3,4,2,'海水一下一下拍着船底。'),('铜钟',7,6,2,2,'钟舌用布紧紧包住了。')],
    [('矿晶',1,3,3,3,'这石头到夜里会发光。'),('矿车',6,6,4,2,'车轮上全是海盐。'),('镐架',8,3,2,2,'木柄上刻着工友们的名字。')],
]


def interior(i):
    z,x,y,kind,name,item,note=ROOMS[i]
    rows=[list(row) for row in ['###########']*3+['#.........#']*5+['#####.#####','###########']]
    for _,x,y,w,h,_ in FURNITURE[i]:
        for v in range(y,y+h):
            rows[v][x:x+w]=['#']*w
    return dict(rows=[''.join(row) for row in rows],furniture=[f[:5] for f in FURNITURE[i]],
                buildings=[],gates=GATES[OUTDOORS+i],item=item,style=kind,home=z)


MAPS, SITES=map(list,zip(*(landscape(z) for z in range(OUTDOORS))))
MAPS.extend(interior(i) for i in range(len(ROOMS)))


def clear(pos,z=TOWN,blocked=()):
    # blocked：场景技能的障碍格（小树、裂岩、大石头），见 skills.py。
    x,y=cell(pos)
    rows=MAPS[z]['rows']
    return 0<=y<len(rows) and 0<=x<len(rows[0]) and rows[y][x] in PASSABLE and (x,y) not in blocked


def visible(a,b,z=TOWN,blocked=()):
    n=ceil(dist(a,b)/5)
    return all(clear([x+(y-x)*k/n for x,y in zip(a,b)],z,blocked) for k in range(1,n))




def route(a,b,z=TOWN,travel=False,blocked=()):
    """Tap-to-walk stays local. Marked exits can be reached from across the region."""
    if not clear(b,z,blocked) or (not travel and dist(a,b)>660):
        return []
    if visible(a,b,z,blocked):
        return [b]
    origin,goal=cell(a),cell(b)
    prev={origin:None}
    todo=deque([origin])
    while todo:
        node=todo.popleft()
        if node==goal:
            path=[b]
            while node is not None:
                path.append(center(*node))
                node=prev[node]
            return path
        for point in neighbours(*node):
            if point not in prev and clear(center(*point),z,blocked):
                prev[point]=node
                todo.append(point)
    return []



# ---- 路牌（快速旅行）：每片野外一块，立在中央路口旁边的草地上，不挡路。----
# region, column, row, name
SIGNS = [(z,x,y,NAMES[z]+'路牌') for z,(x,y) in enumerate([
    (34,22),(32,27),(30,22),(29,23),(32,21),(32,27),(35,23),(28,37),(32,21),(33,21),(32,21),(32,21)])]


def sign_landing(z):
    """路牌旁边站人的格子：优先路牌正下方，其次左右、上方；都不通就站在路牌上。"""
    _,x,y,_=SIGNS[z]
    for dx,dy in ((0,1),(-1,0),(1,0),(0,-1)):
        if clear(center(x+dx,y+dy),z):
            return x+dx,y+dy
    return x,y


def next_gate(z,dest):
    """从 z 走到 dest 时，本区该走哪个出入口（GATES[z] 的下标）。同区或走不到返回 None。"""
    if z==dest:
        return None
    first={}
    todo=deque()
    for n,g in enumerate(GATES[z]):
        if g['to'] not in first and g['to']!=z:
            first[g['to']]=n
            todo.append(g['to'])
    while todo:
        r=todo.popleft()
        if r==dest:
            return first[r]
        for g in GATES[r]:
            if g['to'] not in first and g['to']!=z:
                first[g['to']]=first[r]
                todo.append(g['to'])
    return None
