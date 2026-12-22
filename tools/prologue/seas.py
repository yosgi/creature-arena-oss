"""水面：哪些海和湖可以骑着伙伴出去、海与海怎么相连、礁石小岛、急流、栈桥桥洞和水里的东西。

只放数据和几何，不碰玩家状态（那部分在 mounts.py）。regions.py 建完地图后调用一次 carve()。
客户端要画的（急流、桥洞、小岛）经 WORLD['mounts'] 原样发过去，两边不各写一份。"""
from collections import deque
from math import ceil, dist, hypot

TILE = 24
WIDTH, HEIGHT = 64, 48
STEP = 12          # 水上寻路和体检用的细格：半格
HALF = 15          # 坐骑身体半宽：两边都得是水，不会半个身子骑上岸
BACK = 10               # 身子后面（画面上方）留多宽的水

# 能下水的地方。海是一整条海岸线，西到东依次相连；星落湖只有泄洪渠的步道连着沉船湾，水不通。
SEAS = ('rocky_shore', 'tide_town', 'white_sand', 'shipwreck_bay', 'starfall_lake')
COAST = ('rocky_shore', 'tide_town', 'white_sand', 'shipwreck_bay')
# 相邻的海在这几行打通：岸边两列原来是树和石头，挡着视线也挡着路。
MOUTH = range(41, 46)

# 礁石小岛：走路到不了，靠水才能上去。(x, y, 宽, 高)
ISLETS = {
    'tide_town': [(49, 42, 3, 2)],
    'white_sand': [(24, 42, 3, 2)],
    'rocky_shore': [(15, 30, 3, 2)],
    'shipwreck_bay': [(6, 15, 3, 2)],
    'starfall_lake': [(20, 20, 3, 2)],
}

# 急流：拉普拉斯不肯进去，暴鲤龙能闯。(x, y, 宽, 高, 水往哪边推 dx, dy)
RAPIDS = {
    'rocky_shore': [(10, 41, 3, 6, .9, .2)],
    'white_sand': [(31, 44, 8, 3, -1, 0)],
}
# 漩涡：(中心 x, y, 半径)，单位是格。
WHIRLS = {
    'shipwreck_bay': [(7.5, 32.5, 3.2)],
}

# 栈桥的桥洞：水从木板底下过去，坐骑低着头钻过去；岸上的人照样在桥面上走。
# (x, y, 宽, 高, 穿过去的方向：'x' 东西向、'y' 南北向)
ARCHES = {
    'shipwreck_bay': [(10, 21, 4, 3, 'y')],
    'starfall_lake': [(30, 16, 5, 3, 'x'), (30, 32, 4, 2, 'x'), (16, 21, 3, 6, 'y'), (43, 22, 4, 5, 'y')],
}

# 水里、小岛上能找到的东西，每位玩家各一份。
# id, 区域, 格子, 样子, 道具, 数量, 捡到时说的话, 纪念册标题（没有就只给道具）
FINDS = [dict(zip(('id', 'zone', 'x', 'y', 'look', 'item', 'count', 'text', 'page'), row)) for row in (
    ('tide_bottle', 'tide_town', 30, 44, 'bottle', 'bait', 3,
     '漂流瓶里卷着一张画：两个小人坐在一只大大的伙伴背上。背面写着「等我们长大，也要这样出海」。', '漂流瓶里的画'),
    ('tide_shell', 'tide_town', 50, 42, 'shell', 'ball_feather', 2, '礁石缝里卡着一串贝壳，底下压着两个青羽球。', ''),
    ('sand_drift', 'white_sand', 8, 43, 'drift', 'bread', 2, '浮木上绑着个油纸包，里面的蜂蜜面包居然还是干的。', ''),
    ('sand_shell', 'white_sand', 25, 42, 'shell', 'compass', 1,
     '小岛背风的一面，有人用贝壳拼了一只拉普拉斯，拼得歪歪扭扭，脖子特别长。', '贝壳拼的拉普拉斯'),
    ('sand_crate', 'white_sand', 34, 45, 'crate', 'ball_crown', 2, '急流中间卡着一只货箱，暴鲤龙用尾巴一拨就开了。', ''),
    ('rock_nest', 'rocky_shore', 16, 30, 'nest', 'snack', 2, '小岛上有个空鸟窝，窝边整整齐齐摆着果干，像是谁留的谢礼。', ''),
    ('rock_drift', 'rocky_shore', 46, 43, 'drift', 'balls', 3, '一段旧桅杆漂了过来，网兜里还挂着三个精灵球。', ''),
    ('rock_reef', 'rocky_shore', 5, 43, 'crate', 'tonic', 2, '急流后头的水静得像镜子，水底躺着一只没开过的箱子。', ''),
    ('wreck_shell', 'shipwreck_bay', 7, 15, 'chest', 'ball_dream', 2,
     '栈桥后面的小岛上，立着一块木牌：「船沉了，人都在。谢谢那条蓝色的大家伙。」', '小岛上的木牌'),
    ('wreck_whirl', 'shipwreck_bay', 7, 32, 'chest', 'ball_crown', 2,
     '漩涡正中间反而很静。旧罗盘躺在箱子里，指针还稳稳指着海湾。', '漩涡眼里的旧罗盘'),
    ('wreck_drift', 'shipwreck_bay', 30, 43, 'drift', 'bait', 3, '漂着的渔网里缠着一小罐香饵，盖子拧得紧紧的。', ''),
    ('lake_drift', 'starfall_lake', 18, 17, 'bottle', 'lure', 1, '瓶子里装着一小撮闪光的沙。湖边的人说，那是星星掉下来的地方。', ''),
    ('lake_shell', 'starfall_lake', 21, 20, 'nest', 'ball_night', 2, '小岛的草窝里藏着两个萤夜球，夜里大概会一闪一闪的。', ''),
)]
FIND = {f['id']: f for f in FINDS}

# 水里的野生伙伴：(形态, 权重, 等级, 深浅, 时段, 稀有档, 脾气)
# 深浅 any / deep / shallow；时段 any / day / night；
# 脾气 shy 见了就躲、follow 好奇跟着游、bump 会来撞一下、drift 随水漂。
LIFE = {
    'starfall_lake': [
        ('poliwag', 5, (4, 7), 'shallow', 'any', 0, 'shy'), ('goldeen', 5, (4, 7), 'any', 'day', 1, 'follow'),
        ('horsea', 3, (5, 8), 'deep', 'any', 2, 'follow'), ('staryu', 4, (5, 8), 'any', 'night', 2, 'drift'),
        ('magikarp', 4, (4, 6), 'any', 'any', 0, 'bump'), ('dratini', .5, (8, 10), 'deep', 'any', 5, 'shy')],
    'tide_town': [
        ('magikarp', 6, (4, 7), 'any', 'any', 0, 'bump'), ('goldeen', 4, (5, 8), 'any', 'day', 1, 'follow'),
        ('horsea', 3, (6, 9), 'deep', 'any', 2, 'shy'), ('tentacool', 3, (6, 9), 'deep', 'any', 1, 'drift'),
        ('chinchou', 5, (6, 9), 'deep', 'night', 2, 'follow')],
    'white_sand': [
        ('tentacool', 5, (6, 9), 'any', 'any', 1, 'drift'), ('corsola', 4, (6, 9), 'shallow', 'day', 2, 'drift'),
        ('horsea', 3, (6, 10), 'deep', 'any', 2, 'shy'), ('staryu', 4, (6, 9), 'any', 'night', 2, 'drift'),
        ('mantine', 1.4, (9, 12), 'deep', 'day', 4, 'follow'), ('chinchou', 4, (7, 10), 'deep', 'night', 2, 'follow')],
    'rocky_shore': [
        ('magikarp', 4, (7, 9), 'any', 'any', 0, 'bump'), ('qwilfish', 4, (8, 11), 'any', 'any', 3, 'bump'),
        ('staryu', 3, (8, 11), 'any', 'night', 2, 'drift'), ('horsea', 3, (8, 11), 'deep', 'any', 2, 'shy'),
        ('corsola', 3, (8, 10), 'shallow', 'day', 2, 'drift')],
    'shipwreck_bay': [
        ('tentacool', 5, (8, 11), 'any', 'any', 1, 'drift'), ('chinchou', 5, (8, 12), 'any', 'night', 2, 'follow'),
        ('qwilfish', 3, (9, 12), 'any', 'any', 3, 'bump'), ('mantine', 1.4, (10, 13), 'deep', 'day', 4, 'follow'),
        ('horsea', 3, (8, 11), 'any', 'any', 2, 'shy'), ('dratini', .5, (10, 12), 'deep', 'any', 5, 'shy')],
}

_rows = {}         # 区域编号 -> 地图行（carve 时记下，是同一份引用）
_ids = {}          # 区域编号 -> 区域 ID
_index = {}        # 区域 ID -> 区域编号
_cache = {}


def carve(maps, index):
    """regions.py 建完地图后调用：打通相邻的海，放上小岛。"""
    for rid in SEAS:
        z = index[rid]
        rows = _rows[z] = maps[z]['rows']
        _ids[z] = rid
        _index[rid] = z
        for x, y, w, h in ISLETS.get(rid, ()):
            for j in range(y, y+h):
                assert set(rows[j][x-1:x+w+1]) == {'~'}, (rid, x, j)
                rows[j] = rows[j][:x]+'.'*w+rows[j][x+w:]
        if rid in COAST:
            for y in MOUTH:
                row = rows[y]
                if side_of(z, -1):
                    row = '~~'+row[2:]
                if side_of(z, 1):
                    row = row[:-2]+'~~'
                rows[y] = row


def sea(z):
    return _ids.get(z)


def side_of(z, sign, rid=None):
    """z 的西边（-1）或东边（1）是哪片海；没有连着的海返回 None。返回区域 ID。"""
    rid = rid or _ids.get(z)
    if rid not in COAST:
        return None
    n = COAST.index(rid)+sign
    return COAST[n] if 0 <= n < len(COAST) else None


def beside(z, sign):
    rid = side_of(z, sign)
    return _index[rid] if rid else None


def in_box(x, y, box):
    return box[0] <= x < box[0]+box[2] and box[1] <= y < box[1]+box[3]


def arch(z, x, y):
    """这一格是不是桥洞（x, y 是格子）。"""
    return next((a for a in ARCHES.get(_ids.get(z), ()) if in_box(x, y, a)), None)


def water(z, x, y):
    """这一格水面能不能过：水，或者桥洞底下。"""
    rows = _rows.get(z)
    if rows is None or not (0 <= y < HEIGHT and 0 <= x < WIDTH):
        return False
    kind = rows[y][x]
    return kind == '~' or kind == '+' and arch(z, x, y) is not None


def floats(z, pos):
    """坐骑能不能浮在这里：身体左右都在水上，不出这片海的边。"""
    x, y = pos
    if y > 46*TILE+14:
        return False
    if x < 2*TILE+HALF and side_of(z, -1) is None or x > 62*TILE-HALF and side_of(z, 1) is None:
        return False
    # 身后也要留一点水：贴着北岸时，水圈和身子不会画到沙滩上。
    return all(water(z, max(0, min(WIDTH-1, int((x+dx)//TILE))), j) for j in {int(y//TILE), int((y-BACK)//TILE)} for dx in (-HALF, 0, HALF))


def current(z, pos):
    """这里的急流或漩涡：返回 (推力 x, 推力 y)；平静的水返回 None。"""
    x, y = pos[0]/TILE, pos[1]/TILE
    rid = _ids.get(z)
    for box in RAPIDS.get(rid, ()):
        if in_box(x, y, box):
            return box[4], box[5]
    for cx, cy, r in WHIRLS.get(rid, ()):
        dx, dy = x-cx, y-cy
        d = hypot(dx, dy)
        if d < r:
            if d < .8:
                return 0, 0
            # 绕着圈推，稍微往里吸。
            return -dy/d*.9-dx/d*.25, dx/d*.9-dy/d*.25
    return None


def rough(z, pos):
    return current(z, pos) is not None


def islet(z, x, y):
    return any(in_box(x, y, box) for box in ISLETS.get(_ids.get(z), ()))


def node_pos(n):
    return [n[0]*STEP+STEP/2, n[1]*STEP+STEP/2]


def node(pos):
    return int(pos[0]//STEP), int(pos[1]//STEP)


def nodes(z):
    """能骑到的细格：只有这张图上最大的那一片水。池塘、泻湖不算海，坐骑不下去。"""
    if z not in _cache:
        free = {(i, j) for i in range(WIDTH*2) for j in range(HEIGHT*2) if floats(z, node_pos((i, j)))}
        keep = set()
        while free:
            todo = deque([free.pop()])
            group = set(todo)
            while todo:
                i, j = todo.popleft()
                for n in ((i+1, j), (i-1, j), (i, j+1), (i, j-1)):
                    if n in free:
                        free.discard(n)
                        group.add(n)
                        todo.append(n)
            if len(group) > len(keep):
                keep = group
        _cache[z] = keep
    return _cache[z]


def open_water(z, pos):
    return node(pos) in nodes(z) and floats(z, pos)


def straight(z, a, b, wild=False):
    """两点之间一路都是能骑的水。wild：能不能进急流。"""
    n = max(1, ceil(dist(a, b)/6))
    for k in range(1, n+1):
        p = [u+(v-u)*k/n for u, v in zip(a, b)]
        if not floats(z, p) or not wild and rough(z, p) and not rough(z, a):
            return False
    return True


def sea_route(z, a, b, wild=False):
    """水上的路：点水面让坐骑游过去。返回的路和 regions.route 一样是倒着放的（先走最后一个）。"""
    if straight(z, a, b, wild):
        return [list(b)]
    field = nodes(z)
    start, goal = node(a), node(b)
    if goal not in field:
        return []
    if start not in field:
        start = min(field, key=lambda n: dist(node_pos(n), a))
    prev = {start: None}
    todo = deque([start])
    while todo:
        n = todo.popleft()
        if n == goal:
            path = [list(b)]
            while n is not None:
                path.append(node_pos(n))
                n = prev[n]
            # 拉直：能一眼看到的就不拐弯。path 是从终点到起点。
            path.reverse()
            out, k = [], 0
            here = list(a)
            while k < len(path):
                far = next((m for m in range(min(len(path)-1, k+40), k, -1) if straight(z, here, path[m], wild)), k)
                here = path[far]
                out.append(here)
                k = far+1
            return out[::-1]
        i, j = n
        for m in ((i+1, j), (i-1, j), (i, j+1), (i, j-1)):
            if m in field and m not in prev and (wild or not rough(z, node_pos(m)) or rough(z, node_pos(n))):
                prev[m] = n
                todo.append(m)
    return []


def depth(z, pos):
    """离岸多远（格，最多算到 4）：近岸是浅水，再往外是深水。"""
    rows = _rows[z]
    x, y = int(pos[0]//TILE), int(pos[1]//TILE)
    for r in range(1, 5):
        for i in range(x-r, x+r+1):
            for j in (y-r, y+r) if abs(i-x) < r else range(y-r, y+r+1):
                if 0 <= i < WIDTH and 0 <= j < HEIGHT and rows[j][i] not in '~+':
                    return r-1
    return 4


def world():
    """发给客户端的静态数据，按区域编号。"""
    return dict(
        rapids={_index[k]: v for k, v in RAPIDS.items()},
        whirls={_index[k]: v for k, v in WHIRLS.items()},
        arches={_index[k]: v for k, v in ARCHES.items()},
        islets={_index[k]: v for k, v in ISLETS.items()},
        coast=[_index[k] for k in COAST], seas=[_index[k] for k in SEAS])
