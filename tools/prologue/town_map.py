"""枫桥镇的地形：四个街区、一圈小火车轨道、河和红叶桥。只算格子，不依赖别的模块（regions.py 会导入这里）。

坐标都是格；轨道中心线用像素（一格 24）。小火车顺时针绕圈：
中央站（北）→ 晨芽站（东）→ 游乐园站（南）→ 红叶桥站（西）→ 回到中央站。
"""
from math import hypot, pi, cos, sin

TILE = 24
W, H = 64, 48
# ---- 环线 ----
LEFT, TOP, RIGHT, BOTTOM = 8, 16, 56, 32
RADIUS = 2          # 转角半径（格）
SPEED = 104          # 像素 / 秒（比走路快一点，坐车抄近路才划算）
DWELL = 7           # 每站停多久（秒）
# 站：id、站名、停车时车头所在的格、候车点（SPOTS 的位置）、下车站人的格。
STATIONS = [
    dict(id='central', name='中央站', stop=(31, TOP), wait=(30, 17), land=(30, 18)),
    dict(id='sprout', name='晨芽站', stop=(RIGHT, 22), wait=(55, 21), land=(54, 22)),
    dict(id='park', name='游乐园站', stop=(38, BOTTOM), wait=(40, 33), land=(40, 34)),
    dict(id='market', name='红叶桥站', stop=(LEFT, 26), wait=(9, 27), land=(10, 27)),
]
# ---- 不能进屋的大建筑：门的列、底边的行、外观（web/town_art.js 按外观画）。----
# 占格：宽 2*SIZE+1，高 3。
SIZE = dict(town_clock=1, sprout=3)
LANDMARKS = [
    (5, 13, 'town_tea'), (11, 13, 'town_candy'), (19, 13, 'town_post'), (40, 13, 'town_flower'),
    (46, 13, 'town_star'), (58, 13, 'town_flats'), (5, 20, 'town_lantern'), (27, 30, 'town_clock'),
    (45, 30, 'town_toy'), (51, 30, 'town_depot'), (59, 20, 'town_green'),
    (37, 28, 'town_stage'), (23, 43, 'town_wheel'), (28, 38, 'town_drums'), (57, 36, 'town_carousel'),
]
# 摊位：中间那格的列、行、样子；一排三格挡路。
STALLS = [(11, 20, 'koi'), (19, 20, 'ring'), (19, 28, 'sugar'), (11, 29, 'fruit'), (36, 34, 'ice')]
FOUNTAIN = (32, 21)               # 三格宽两格高
DOCK = [(54, 19), (54, 20)]       # 晨芽生物后门的装卸位
RACE = dict(x=43, y=39.5, rx=7.2, ry=3.4)   # 跑道中心线（椭圆）
BRIDGE = range(23, 26)            # 红叶老桥
BOARDWALK = range(34, 36)
RIVER = range(14, 17)
LAGOON = (15, 40, 5.6, 4.6)
# 枫树林里横穿林子的一条铁轨。
WOOD_RAIL = 30


def rail_cells():
    """环线经过的格子（转角按直角算，圆角在里面）。"""
    out = {(x, y) for x in range(LEFT, RIGHT+1) for y in (TOP, BOTTOM)}
    return out | {(x, y) for y in range(TOP, BOTTOM+1) for x in (LEFT, RIGHT)}


RAILS = rail_cells()


def in_lagoon(x, y):
    cx, cy, rx, ry = LAGOON
    return ((x-cx)/rx)**2+((y-cy)/ry)**2 < 1


def on_track(x, y):
    """跑道的格子：离中心线一格左右。"""
    a = ((x-RACE['x'])/(RACE['rx']+1.1))**2+((y-RACE['y'])/(RACE['ry']+1.1))**2
    b = ((x-RACE['x'])/(RACE['rx']-1.1))**2+((y-RACE['y'])/(RACE['ry']-1.1))**2
    return a <= 1 <= b


def layout(rows):
    """整张镇子从头铺一遍：rows 是 48 行、每行 64 个字符的列表，原地改。"""
    def fill(x0, x1, y0, y1, k):
        for y in range(y0, y1+1):
            for x in range(x0, x1+1):
                rows[y][x] = k

    for y in range(H):
        for x in range(W):
            edge = min(x, y, W-1-x, H-1-y) < 2
            rows[y][x] = 'T' if edge else ',' if (x*7+y*13) % 11 == 0 else '.'
    # 镇子外圈的林子：北边铁路外、东南角、西南角。
    for y in range(2, 6):
        for x in range(2, 62):
            if (x*5+y*3) % 7 < 3 and not 46 < x < 54:
                rows[y][x] = 'T'
    for x, y in [(3, 23), (3, 27), (4, 30), (11, 17), (12, 31), (18, 17), (21, 17), (18, 31), (23, 26), (21, 31),
                 (35, 21), (35, 17), (34, 27), (41, 28), (30, 30), (45, 17), (45, 21), (46, 26), (60, 27), (60, 31),
                 (59, 29), (22, 34), (25, 35), (33, 36), (34, 43), (34, 45), (52, 36), (53, 44), (60, 40), (60, 44),
                 (20, 45), (28, 45), (8, 44), (3, 36), (3, 42), (9, 35), (4, 33), (31, 45), (59, 33), (12, 11), (52, 12)]:
        rows[y][x] = 'T'
    # 河从北边进镇，穿过市集，在乐园旁边汇成一片小湖，再往南流走。
    for y in range(H):
        for x in RIVER:
            rows[y][x] = '~'
        for x in range(2, 30):
            if in_lagoon(x, y):
                rows[y][x] = '~'
    # 主街和广场。
    fill(9, 59, 23, 25, '=')
    fill(27, 37, 17, 22, '=')
    fill(29, 42, 26, 31, '=')
    fill(31, 33, 14, 41, '=')
    fill(17, 60, 14, 15, '=')
    fill(3, 13, 14, 15, '=')
    fill(17, 55, 31, 31, '=')
    fill(17, 21, 21, 30, '=')
    fill(9, 13, 17, 31, '=')
    fill(5, 6, 21, 41, '=')
    fill(7, 7, 23, 25, '=')
    fill(46, 55, 21, 22, '=')
    fill(54, 55, 17, 31, '=')
    fill(57, 60, 21, 22, '=')
    fill(24, 24, 21, 22, '=')
    fill(40, 40, 21, 22, '=')
    fill(43, 53, 26, 27, '=')
    fill(43, 43, 28, 30, '=')
    # 乐园：入口大道、摩天轮和鼓台前的小路、湖边木栈道。
    fill(18, 58, 33, 34, '=')
    fill(26, 31, 39, 40, '=')
    fill(20, 31, 44, 44, '=')
    fill(20, 20, 35, 44, '=')
    fill(31, 33, 41, 44, '=')
    fill(55, 59, 37, 37, '=')
    fill(59, 59, 33, 37, '=')
    # 去雾林小火车站台的路、车站背后看长途火车的站台。
    fill(50, 51, 8, 14, '=')
    fill(3, 60, 7, 9, '.')
    fill(50, 50, 7, 9, '=')
    fill(36, 37, 10, 15, '=')
    fill(27, 27, 10, 15, '=')
    fill(27, 37, 10, 10, '=')
    for y in range(34, 46):
        for x in range(33, 53):
            if on_track(x, y):
                rows[y][x] = '='
    for y in list(BRIDGE)+list(BOARDWALK):
        for x in RIVER:
            rows[y][x] = '+'
    fill(7, 13, 34, 35, '=')
    fill(17, 19, 34, 35, '=')
    # 铁轨：平地上能走过去（道口），河上是栈桥，走不了人。
    for x, y in RAILS:
        rows[y][x] = '~' if x in RIVER else '='
    for x, y, _ in STALLS:
        fill(x-1, x+1, y, y, '#')
    x, y = FOUNTAIN
    fill(x-1, x+1, y-1, y, '#')
    for x, y in DOCK:
        rows[y][x] = '#'


def wood_line(rows):
    """枫树林的铁轨：把那一行（和上下各半格）清出来；河还是河，火车从栈桥上过。"""
    for y in (WOOD_RAIL-1, WOOD_RAIL):
        for x in range(W):
            if rows[y][x] in 'TR' and 2 <= x < W-2:
                rows[y][x] = '.'


# ---- 环线的几何 ----
def track():
    """环线拆成直线和圆角：[(长度, 起点, 方向角)] 或 [(长度, 圆心, 起始角)]，从左上圆角之后开始，顺时针。"""
    l, t, r, b = (v*TILE+12 for v in (LEFT, TOP, RIGHT, BOTTOM))
    q = RADIUS*TILE
    arc = q*pi/2
    return [('line', r-l-2*q, (l+q, t), 0), ('arc', arc, (r-q, t+q), -pi/2),
            ('line', b-t-2*q, (r, t+q), pi/2), ('arc', arc, (r-q, b-q), 0),
            ('line', r-l-2*q, (r-q, b), pi), ('arc', arc, (l+q, b-q), pi/2),
            ('line', b-t-2*q, (l, b-q), -pi/2), ('arc', arc, (l+q, t+q), pi)]


TRACK = track()
LENGTH = sum(s[1] for s in TRACK)


def at(d):
    """沿环线走 d 像素的位置和朝向：(x, y, 角度)。"""
    d %= LENGTH
    for kind, size, (x, y), a in TRACK:
        if d <= size:
            if kind == 'line':
                return x+cos(a)*d, y+sin(a)*d, a
            q = RADIUS*TILE
            k = a+d/q
            return x+cos(k)*q, y+sin(k)*q, k+pi/2
        d -= size
    raise AssertionError(d)


def along(x, y):
    """环线上离 (x, y) 像素最近的位置（从起点量的距离）和离开多远。"""
    best = min(range(int(LENGTH)), key=lambda d: hypot(at(d)[0]-x, at(d)[1]-y))
    p = at(best)
    return best, hypot(p[0]-x, p[1]-y)


STOPS = [along(s['stop'][0]*TILE+12, s['stop'][1]*TILE+12)[0] for s in STATIONS]
