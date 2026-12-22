"""北风山的地形：在 regions.landscape 生成的雪山上，切出一道深谷，摆好小路、羊圈和山坡（《断桥》，见 north_story.py）。

只有坐标和改格子的函数，不导入别的模块；regions.py 建图时调用 shape()，客户端 web/north.js 里有同一份坐标。
- 'V' 是山谷：走不过去，也不是水（不能钓鱼）。谷北沿是一整面看得见的岩壁，谷底有雾。
- 桥面三列在地图上一直是路（'='），桥没搭好时由 north_story 当成墙挡住，搭好就放开。
- 西边贴着岩壁的小路一直走得通，所以去枫树林从来不用等桥。
"""
WIDTH, HEIGHT = 64, 48
DEPTH = 5

# 桥：三列，从谷北沿到谷南沿。
BRIDGE_X = (31, 32, 33)
BRIDGE_TOP = 9
BRIDGE = frozenset((x, y) for x in BRIDGE_X for y in range(BRIDGE_TOP, BRIDGE_TOP+DEPTH))
SOUTH, NORTH = (32, 14), (32, 8)

# 房子：门口下面一格是路（regions 的 landmarks）。
SHED, FARM, FORGE, STALL, HOME = (39, 18), (7, 18), (52, 16), (25, 31), (41, 6)
HOUSES = ((*SHED, 'north_shed'), (*FARM, 'north_farm'), (*FORGE, 'north_forge'),
          (*STALL, 'north_stall'), (*HOME, 'north_home'))

# 羊圈：一圈栅栏，东边两格是圈门；圈门外是羊跑来跑去的雪地。
PEN = (11, 15, 18, 20)
PEN_GATE = ((18, 17), (18, 18))
FIELD = (19, 14, 30, 21)
# 毽子草被吹到的山坡，和茶棚门口。
SLOPE = (5, 26, 29, 38)
TEA = (25, 33)


def gorge_top(x):
    """这一列的谷北沿在第几行：西边靠上，往东慢慢落到路口北边。"""
    if x < 14:
        return 6
    if x < 23:
        return 6+(x-13)//3
    return BRIDGE_TOP


def gorge(x, y):
    return x >= 4 and gorge_top(x) <= y < gorge_top(x)+DEPTH


def quiet(x, y):
    """不刷野生伙伴的地方：羊圈和赶羊的雪地、桥头、放铁锅的空地。"""
    x0, y0, x1, y1 = PEN
    a0, b0, a1, b1 = FIELD
    return (x0 <= x <= x1 and y0 <= y <= y1 or a0 <= x <= a1 and b0 <= y <= b1
            or 28 <= x <= 38 and 13 <= y <= 17 or 46 <= x <= 52 and 27 <= y <= 32)


def shape(rows):
    """rows 是一张字符表（列表的列表），就地改。"""
    def clear(x0, y0, x1, y1, keep='=#'):
        for y in range(y0, y1+1):
            for x in range(x0, x1+1):
                if rows[y][x] not in keep:
                    rows[y][x] = '.' if (x*7+y*5) % 11 else ','

    def pave(x, y):
        if rows[y][x] != '#':
            rows[y][x] = '='

    # 人家周围、羊圈外的雪地、山坡先清出来。
    clear(5, 13, 30, 21)
    clear(34, 14, 45, 20)
    clear(47, 13, 59, 21)
    clear(*SLOPE)
    clear(34, 3, 50, 8)
    clear(26, 14, 38, 15)
    clear(41, 24, 52, 31)
    for x, y in ((9, 32), (18, 28), (13, 37), (20, 36)):
        if rows[y][x] != '=':
            rows[y][x] = 'R'
    # 深谷。
    for y in range(HEIGHT):
        for x in range(WIDTH):
            if gorge(x, y):
                rows[y][x] = 'V'
    # 贴着岩壁的小路：两格宽，绕过谷的西头，沿北岸通到垭口。
    for y in range(3, 23):
        rows[y][0] = rows[y][1] = 'R'
        for x in (2, 3):
            rows[y][x] = '.'
        pave(3, y)
        if y % 5 == 0:
            pave(2, y)
    for x in range(3, 31):
        for y in (3, 4):
            if rows[y][x] == 'R':
                rows[y][x] = '.'
        pave(x, 4)
    for x in range(4, 31):
        pave(x, 14 if x >= 9 else 12)
    for y in range(12, 15):
        pave(9, y)
    # 桥头两边留一小片平地，桥面一直算路。
    for x in range(30, 35):
        for y in (7, 8, 14, 15):
            pave(x, y)
    for x, y in BRIDGE:
        rows[y][x] = '='
    # 小棠家门口到桥头。
    for x in range(34, 42):
        pave(x, 7)
    # 羊圈：栅栏挡人也挡羊，圈门那两格是空的。
    x0, y0, x1, y1 = PEN
    for y in range(y0, y1+1):
        for x in range(x0, x1+1):
            rows[y][x] = '#' if x in (x0, x1) or y in (y0, y1) else '.'
    for x, y in PEN_GATE:
        rows[y][x] = '.'
    # 各家门口接到大路。
    for y in range(19, 23):
        pave(7, y)
        pave(39, y)
        pave(52, y-1)
    for x in range(26, 32):
        pave(x, 32)
