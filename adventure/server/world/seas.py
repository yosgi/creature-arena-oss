"""Water that can be crossed on a partner: which seas and lakes, how they connect, islets, rapids,
pier arches and things to find.
Data and geometry only; player state is in mounts.py. regions.py calls carve() once after building
the maps. What the client draws goes out unchanged in WORLD['mounts'], so it is not defined twice.
"""
from collections import deque
from math import ceil, dist, hypot

TILE = 24
WIDTH, HEIGHT = 64, 48
STEP = 12  # fine grid for routes on the water: half a cell
HALF = 15  # half the width of a mount: both sides need water, or it would ride half ashore
BACK = 10  # water needed behind the body (towards the top of the screen)

# Water a mount may enter. The seas form one coast, connected from west to east. The lake joins
# the bay only by a footpath, not by water.
SEAS = ('rocky_shore', 'tide_town', 'white_sand', 'shipwreck_bay', 'starfall_lake')
COAST = ('rocky_shore', 'tide_town', 'white_sand', 'shipwreck_bay')
# Rows where neighbouring seas are joined. Trees and rocks closed the two border columns there
# before.
MOUTH = range(41, 46)

# Islets that can only be reached by water: (x, y, width, height)
ISLETS = {
    'tide_town': [(49, 42, 3, 2)],
    'white_sand': [(24, 42, 3, 2)],
    'rocky_shore': [(15, 30, 3, 2)],
    'shipwreck_bay': [(6, 15, 3, 2)],
    'starfall_lake': [(45, 15, 3, 2)],
}

# Rapids: Lapras refuses to enter, Gyarados can. (x, y, width, height, push dx, dy)
RAPIDS = {
    'rocky_shore': [(10, 41, 3, 6, .9, .2)],
    'white_sand': [(31, 44, 8, 3, -1, 0)],
}
# Whirlpools: (centre x, y, radius) in cells.
WHIRLS = {
    'shipwreck_bay': [(7.5, 32.5, 3.2)],
}

# Arches under the piers: a mount ducks through while people walk on the deck above.
# (x, y, width, height, direction of travel: 'x' or 'y')
ARCHES = {
    'shipwreck_bay': [(10, 21, 4, 3, 'y')],
    'starfall_lake': [(13, 23, 4, 3, 'y'), (47, 24, 4, 3, 'y'), (36, 29, 2, 3, 'x')],
}

# Moored boats, swum around: (x, y of the waterline in pixels, half the width, half the depth). The
# ferry's row takes in the basin behind it, a narrow dead end between the landing stage and the gym.
MOORED = {'tide_town': [(1286, 974, 50, 12), (704, 950, 28, 9), (943, 920, 79, 56), (318, 950, 28, 9), (1262, 922, 28, 9)],
          'starfall_lake': [(396, 778, 56, 14)]}

# The same boats and a rowing boat as they are drawn, roofs and masts included: (left, top, right, bottom) in
# pixels. No float lands on them (activities/casting.py).
HULLS = {'tide_town': [(1234, 886, 1344, 980), (674, 924, 736, 952), (912, 878, 1036, 974), (286, 916, 350, 956)],
         'starfall_lake': [(338, 704, 456, 788), (928, 731, 1008, 772)]}

# Things to find in the water and on islets. Found once, and both players receive the item.
# id, zone, cell, look, item, count, text, keepsake title (none: only the item)
FINDS = [dict(zip(('id', 'zone', 'x', 'y', 'look', 'item', 'count', 'text', 'page'), row))
         for row in (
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
    ('lake_drift', 'starfall_lake', 22, 13, 'bottle', 'lure', 1, '瓶子里装着一小撮闪光的沙。湖边的人说，那是星星掉下来的地方。',
     ''),
    ('lake_shell', 'starfall_lake', 46, 15, 'nest', 'ball_night', 2, '小岛的草窝里藏着两个萤夜球，夜里大概会一闪一闪的。',
     ''),
)]
FIND = {f['id']: f for f in FINDS}

# Wild partners in the water: (form, weight, level, depth, time, rarity, behaviour)
# depth any / deep / shallow; time any / day / night;
# behaviour: shy hides, follow swims along, bump rams you, drift floats by.
# Whoever is in this table lives in the water only: on no map does one appear, wander or come home on land, not
# even where the list of the zone (creatures/field_data.py) names it (SWIMMERS, field/population.py).
LIFE = {
    'starfall_lake': [
        ('poliwag', 5, (4, 7), 'shallow', 'any', 0, 'shy'),
        ('goldeen', 5, (4, 7), 'any', 'day', 1, 'follow'),
        ('horsea', 3, (5, 8), 'deep', 'any', 2, 'follow'),
        ('staryu', 4, (5, 8), 'any', 'night', 2, 'drift'),
        ('magikarp', 4, (4, 6), 'any', 'any', 0, 'bump'),
        ('dratini', .5, (8, 10), 'deep', 'any', 5, 'shy'),
        ('lapras', .5, (8, 10), 'deep', 'any', 6, 'follow')],
    'tide_town': [
        ('magikarp', 6, (4, 7), 'any', 'any', 0, 'bump'),
        ('goldeen', 4, (5, 8), 'any', 'day', 1, 'follow'),
        ('horsea', 3, (6, 9), 'deep', 'any', 2, 'shy'),
        ('tentacool', 3, (6, 9), 'deep', 'any', 1, 'drift'),
        ('chinchou', 5, (6, 9), 'deep', 'night', 2, 'follow')],
    'white_sand': [
        ('shellder', 5, (5, 8), 'shallow', 'any', 0, 'drift'),
        ('dratini', .5, (8, 10), 'deep', 'any', 5, 'shy'),
        ('tentacool', 5, (6, 9), 'any', 'any', 1, 'drift'),
        ('corsola', 4, (6, 9), 'shallow', 'day', 2, 'drift'),
        ('horsea', 3, (6, 10), 'deep', 'any', 2, 'shy'),
        ('staryu', 4, (6, 9), 'any', 'night', 2, 'drift'),
        ('mantine', 1.4, (9, 12), 'deep', 'day', 4, 'follow'),
        ('chinchou', 4, (7, 10), 'deep', 'night', 2, 'follow')],
    'rocky_shore': [
        ('magikarp', 4, (7, 9), 'any', 'any', 0, 'bump'),
        ('qwilfish', 4, (8, 11), 'any', 'any', 3, 'bump'),
        ('staryu', 3, (8, 11), 'any', 'night', 2, 'drift'),
        ('horsea', 3, (8, 11), 'deep', 'any', 2, 'shy'),
        ('corsola', 3, (8, 10), 'shallow', 'day', 2, 'drift')],
    'shipwreck_bay': [
        ('tentacool', 5, (8, 11), 'any', 'any', 1, 'drift'),
        ('chinchou', 5, (8, 12), 'any', 'night', 2, 'follow'),
        ('qwilfish', 3, (9, 12), 'any', 'any', 3, 'bump'),
        ('mantine', 1.4, (10, 13), 'deep', 'day', 4, 'follow'),
        ('horsea', 3, (8, 11), 'any', 'any', 2, 'shy'),
        ('dratini', .5, (10, 12), 'deep', 'any', 5, 'shy'),
        ('shellder', 4, (8, 11), 'any', 'any', 1, 'drift'),
        ('lapras', .5, (10, 12), 'deep', 'any', 6, 'follow')],
}
SWIMMERS = frozenset(row[0] for rows in LIFE.values() for row in rows)
# Kept out of a sea until the story there is over: (zone, form) -> the method of the field that says so. The
# Lapras in the net is the only one at the lake until she travels with the team.
AWAITED = {('starfall_lake', 'lapras'): 'lake_sails'}

_rows = {}  # zone index -> map rows (the same list, kept by carve)
_ids = {}  # zone index -> zone id
_index = {}  # zone id -> zone index
_cache = {}


def carve(maps, index):
    """Join neighbouring seas and place the islets. regions.py calls this once the maps exist."""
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
    """Zone id of the sea to the west (-1) or east (1) of z, or None."""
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
    """Whether cell (x, y) is under an arch."""
    return next((a for a in ARCHES.get(_ids.get(z), ()) if in_box(x, y, a)), None)


def water(z, x, y):
    """Whether a cell can be crossed on the water: water, or under an arch."""
    rows = _rows.get(z)
    if rows is None or not (0 <= y < HEIGHT and 0 <= x < WIDTH):
        return False
    kind = rows[y][x]
    return kind == '~' or kind == '+' and arch(z, x, y) is not None


def floats(z, pos):
    """Whether a mount can float here: water on both sides and inside this sea."""
    x, y = pos
    if y > 46*TILE+14:
        return False
    if x < 2*TILE+HALF and side_of(z, -1) is None or x > 62*TILE-HALF and side_of(z, 1) is None:
        return False
    if any(abs(x-u) < w+HALF and abs(y-v) < h for u, v, w, h in MOORED.get(_ids.get(z), ())):
        return False
    # Some water is needed behind it too, so that near a north shore the ripples and the body are
    # not drawn on the sand.
    return all(water(z, max(0, min(WIDTH-1, int((x+dx)//TILE))), j)
               for j in {int(y//TILE), int((y-BACK)//TILE)} for dx in (-HALF, 0, HALF))


def clear_water(z, pos):
    """Whether something that swims by itself can be here: open water, and none of it under a pier or a bridge,
    where it would look as if it lay on the planks."""
    rows = _rows.get(z)
    return open_water(z, pos) and all(
        rows[int((pos[1]+dy)//TILE)][max(0, min(WIDTH-1, int((pos[0]+dx)//TILE)))] == '~'
        for dy in (0, -BACK) for dx in (-HALF, 0, HALF))


def current(z, pos):
    """Push of a rapid or whirlpool here as (x, y), or None in calm water."""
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
            # Push around the circle and slightly inwards.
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
    """Fine cells a mount can reach: only the largest body of water on the map. Ponds and lagoons
    do not count.
    """
    if z not in _cache:
        free = {(i, j) for i in range(WIDTH*2) for j in range(HEIGHT*2)
                if floats(z, node_pos((i, j)))}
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


def nearest(z, pos, wild=False):
    """The nearest place on the sea of this map, for a mount that is not on the water."""
    spots = [p for p in map(node_pos, sorted(nodes(z))) if wild or not rough(z, p)]
    return min(spots, key=lambda p: dist(p, pos), default=list(pos))


def open_water(z, pos):
    return node(pos) in nodes(z) and floats(z, pos)


def straight(z, a, b, wild=False):
    """Whether the straight line between two points stays on water. wild: rapids are allowed."""
    n = max(1, ceil(dist(a, b)/6))
    for k in range(1, n+1):
        p = [u+(v-u)*k/n for u, v in zip(a, b)]
        if not floats(z, p) or not wild and rough(z, p) and not rough(z, a):
            return False
    return True


def sea_route(z, a, b, wild=False):
    """Route over water to a clicked point. Like regions.route it lists the destination first."""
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
            # Straighten: skip corners that are in direct sight. path runs from the goal to the
            # start.
            path.reverse()
            out, k = [], 0
            here = list(a)
            while k < len(path):
                far = next((m for m in range(min(len(path)-1, k+40), k, -1)
                            if straight(z, here, path[m], wild)), k)
                here = path[far]
                out.append(here)
                k = far+1
            return out[::-1]
        i, j = n
        for m in ((i+1, j), (i-1, j), (i, j+1), (i, j-1)):
            if (m in field and m not in prev
                and (wild or not rough(z, node_pos(m)) or rough(z, node_pos(n)))):
                prev[m] = n
                todo.append(m)
    return []


def depth(z, pos):
    """Distance from the shore in cells, up to 4: shallow near the shore, deep further out."""
    rows = _rows[z]
    x, y = int(pos[0]//TILE), int(pos[1]//TILE)
    for r in range(1, 5):
        for i in range(x-r, x+r+1):
            for j in (y-r, y+r) if abs(i-x) < r else range(y-r, y+r+1):
                if 0 <= i < WIDTH and 0 <= j < HEIGHT and rows[j][i] not in '~+':
                    return r-1
    return 4


def world():
    """Static data for the client, by zone index."""
    return dict(
        rapids={_index[k]: v for k, v in RAPIDS.items()},
        whirls={_index[k]: v for k, v in WHIRLS.items()},
        arches={_index[k]: v for k, v in ARCHES.items()},
        islets={_index[k]: v for k, v in ISLETS.items()},
        coast=[_index[k] for k in COAST], seas=[_index[k] for k in SEAS])
