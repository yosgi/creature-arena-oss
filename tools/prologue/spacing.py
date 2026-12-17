"""野生伙伴怎么散开（wild.py 只在出生、补位、走动三处调用这里）。

- 出生：在可走的草地上做最远点采样，每只都放在离已放的伙伴最远的地方，空白和扎堆都降到最低。
- 留白：住户（站岗点和散步点）、剧情地点、脚印、门和通路、路牌、码头、捷径口、场景障碍周围
  CLEAR 格以内不刷野生伙伴，玩家走过去说话时按钮不会被旁边的伙伴抢走。
- 补位：被收服或跑掉后，在本区离现有伙伴最远的空地上补一只。
- 走动：不往别的伙伴身边凑（GAP 以内只许走远），不钻进互动点 KEEP_OUT 格以内，不往住户身边凑，离家不超过 ROAM。
- 住户（life.Resident）：停脚、发呆的格子离对战地点和门 REST 格以外；走路时能绕开对战地点就绕开。
"""
import math
from collections import deque
from functools import lru_cache

import journey
from journey import SPOTS, TRAILS
from life import PEOPLE, STROLLS, PIERS, PASSAGES
from regions import SITES, GATES, SIGNS, OUTDOORS, STORM_ZONES, TILE, cell, center, clear, neighbours, route
from skills import BY_ZONE

# 格（切比雪夫距离，和 regions.near_gate 一致）：这些地方周围不刷野生伙伴。
CLEAR = 3
# 格：走动时不从外面钻进这个范围。
KEEP_OUT = 2
# 像素：两只野生伙伴走动时至少隔开这么远，再近就只许往远处走。
GAP = 2*TILE
# 像素：离家最远走这么远。友好 / 好奇跟着玩家最多 130（temperament.LEASH_SOCIAL），好斗冲锋不受限。
ROAM = 150
# 格（切比雪夫距离）：住户不在对战地点和门这么近的地方停下（test_layout.py 也按这个量）。
REST = 2
# 住户为了绕开对战地点最多多走这么多倍的路（再加 4 格），再远就照常走。
DETOUR = 1.5
# 会开打的地点：霸主、道馆、精英（藏身处）、传说，以及约劲敌战的地方。
BATTLE_KINDS = ('boss', 'gym', 'elite', 'legend')
DUEL_SPOTS = ('rival2', 'rival3', 'station_bench')


@lru_cache(None)
def anchors(z):
    """z 区里玩家会走过去互动的格子。"""
    out = set()
    for n, person in enumerate(PEOPLE):
        outside = person[3]
        if outside[0] == z:
            out.add(tuple(outside[1:]))
            if n < len(STROLLS):
                out.add(tuple(STROLLS[n]))
    for k, s in SPOTS.items():
        if s['z'] == z:
            out.add((s['x'], s['y']))
            out.update(tuple(q) for q in TRAILS.get(k, ()))
    out.update((g['x'], g['y']) for g in GATES[z])
    out.update((x, y) for r, x, y, _ in SIGNS if r == z)
    if z in PIERS:
        out.add(tuple(PIERS[z]))
    for _, a, b, _ in PASSAGES:
        out.update(tuple(e[1:]) for e in (a, b) if e[0] == z)
    if z < OUTDOORS:
        out.update((o['x'], o['y']) for o in BY_ZONE[z])
    # 对战地点会挪到的位置（暴鲤龙解网后、卡比兽醒后、雷雨时雷公的落点、精英藏身处）也不刷野生伙伴。
    out |= battle_cells(z)
    return frozenset(out)


@lru_cache(None)
def guard(z):
    """格子 → 到最近互动点的切比雪夫距离（只记 CLEAR 以内的格子）。"""
    near = {}
    for x, y in anchors(z):
        for dy in range(-CLEAR, CLEAR+1):
            for dx in range(-CLEAR, CLEAR+1):
                d = max(abs(dx), abs(dy))
                if d < near.get((x+dx, y+dy), CLEAR+1):
                    near[(x+dx, y+dy)] = d
    return near


@lru_cache(None)
def open_sites(z):
    """可以刷野生伙伴的出生点：草地上离互动点超过 CLEAR 格。"""
    near = guard(z)
    return tuple(tuple(q) for q in SITES[z] if cell(q) not in near)


@lru_cache(None)
def lattice(z, ox, oy):
    """出生候选：可刷的出生点里隔一格取一格（ox、oy 是网格的错位）。"""
    sites = open_sites(z) or tuple(map(tuple, SITES[z]))
    grid = [q for q in sites if (cell(q)[0]+ox) % 2 == 0 and (cell(q)[1]+oy) % 2 == 0]
    taken = {cell(q) for q in grid}
    # 一格宽的小路、角落正好落在网格缝里时补上，免得整条漏掉、永远空着。
    for q in sites:
        x, y = cell(q)
        if not any((x+dx, y+dy) in taken for dx in (-1, 0, 1) for dy in (-1, 0, 1)):
            grid.append(q)
            taken.add((x, y))
    return grid


def spread(z, n, rng):
    """z 区 n 个出生点：在隔一格取一格的网格上做最远点采样。

    每一只都放在离已放的伙伴最远的地方，所以最大的空白和最近的两只都比随机挑好得多，
    而且不依赖运气（原来从 24 个随机候选里挑，约四成的种子会有两只挤在一起）。"""
    grid = lattice(z, rng.randrange(2), rng.randrange(2))
    first = rng.choice(grid)
    # 平方距离；同样远的几格里加一点随机（不到半格），免得每局都一模一样。
    jitter = [rng.random()*TILE/2 for _ in grid]
    chosen, far = [first], [(x-first[0])**2+(y-first[1])**2 for x, y in grid]
    while len(chosen) < min(n, len(grid)):
        score = [f**.5+j for f, j in zip(far, jitter)]
        u, v = q = grid[score.index(max(score))]
        chosen.append(q)
        far = [f if f < (d := (x-u)**2+(y-v)**2) else d for f, (x, y) in zip(far, grid)]
    chosen = [list(q) for q in chosen]
    while len(chosen) < n:
        chosen.append(open_spot(z, chosen, rng))
    return chosen


def open_spot(z, others, rng, people=(), sites=None, tries=160):
    """补位：在本区离 others（像素坐标）最远的空地上挑一格，避开 people 周围 CLEAR 格。

    sites 给了就只在这些格子里挑（栖木一带、好斗物种能待的地方），其中离互动点够远的优先。"""
    if sites is None:
        sites = open_sites(z) or tuple(map(tuple, SITES[z]))
    else:
        near = guard(z)
        sites = [q for q in sites if cell(q) not in near] or list(sites)
    pool = rng.sample(sites, min(tries, len(sites)))
    reach = (CLEAR+.5)*TILE
    free = [q for q in pool if all(math.dist(q, p) > reach for p in people)] or pool
    return list(max(free, key=lambda q: min((math.dist(q, o) for o in others), default=0)+rng.random()*TILE/2))


def roomy(z, pos, dest, home, others, people=(), roam=ROAM):
    """野生伙伴从 pos 走到 dest 行不行：不越走越挤、不钻进互动点、不离家太远。往外、往空处走总是可以的。"""
    if math.dist(dest, home) > roam and math.dist(dest, home) > math.dist(pos, home):
        return False
    near = guard(z)
    # 从外面走进互动点 KEEP_OUT 格以内不行；本来就在里面的（新手教程那几只、点名刷在那儿的）照常走。
    if near.get(cell(dest), CLEAR+1) <= KEEP_OUT < near.get(cell(pos), CLEAR+1):
        return False
    keep = (KEEP_OUT+.5)*TILE
    for p in people:
        d = math.dist(dest, p)
        if d < keep and d < math.dist(pos, p):
            return False
    for o in others:
        d = math.dist(dest, o)
        if d < GAP and d < math.dist(pos, o):
            return False
    return True


@lru_cache(None)
def battle_cells(z):
    """z 区里对战地点会出现的所有格子：原位、暴鲤龙解网后挪到的几处、卡比兽醒后的位置、
    霸主让开后的位置、雷雨时雷公的落点、精英的藏身处。和 journey.locations / spots_for 一致。"""
    out = set()
    for k, s in SPOTS.items():
        if s['kind'] not in BATTLE_KINDS and k not in DUEL_SPOTS:
            continue
        if k == 'raikou' and z in STORM_ZONES and z != s['z']:
            out.add(journey.STORM_SPOT)
        if s['z'] != z:
            continue
        if s['kind'] == 'elite':
            out.add(tuple(TRAILS[k][2]))
            continue
        out.add((s['x'], s['y']))
        if k == 'bay':
            out.update(journey.BAY_PATH)
        elif k == 'road':
            out.add(journey.ROAD_AWAKE)
        elif k == 'hollow':
            out.add((s['x']+2, s['y']))
    return frozenset(out)


def _ring(points, r):
    return frozenset((x+dx, y+dy) for x, y in points for dx in range(-r, r+1) for dy in range(-r, r+1))


@lru_cache(None)
def no_rest(z):
    """住户不在这些格子停下：对战地点和出入口（通路、门）REST 格以内。"""
    return _ring(battle_cells(z) | {(g['x'], g['y']) for g in GATES[z]}, REST)


@lru_cache(None)
def rest_spot(z, x, y):
    """住户要在 (x, y) 停下：落在 no_rest 里就换成最近的、走得过去的空格（按步数找），找不到原样返回。"""
    avoid = no_rest(z)
    if (x, y) not in avoid:
        return x, y
    seen = {(x, y)}
    todo = deque([(x, y)])
    while todo:
        q = todo.popleft()
        if q not in avoid:
            return q
        for n in neighbours(*q):
            if n not in seen and clear(center(*n), z):
                seen.add(n)
                todo.append(n)
    return x, y


def _length(pos, path):
    """route 的路径（终点在前）有多长，像素。"""
    return sum(math.dist(a, b) for a, b in zip([pos]+path[::-1], path[::-1]))


def _walls(fights, ends, near):
    """绕行时挡住的格子：对战地点 REST 格以内。near=True 时离起点、终点两格以内的格子只挡对战地点一格以内
    （住户进出门口时门边往往就挨着对战地点，整圈都挡就出不了门）。对战地点本身总是挡住，起点终点不挡。"""
    out = set()
    for c in _ring(fights, REST):
        if c in ends:
            continue
        gap = min(max(abs(c[0]-f[0]), abs(c[1]-f[1])) for f in fights)
        edge = min(max(abs(c[0]-e[0]), abs(c[1]-e[1])) for e in ends)
        if gap <= (min(REST, max(1, edge-1)) if near else REST):
            out.add(c)
    return out


def stroll_route(pos, x, y, z):
    """住户走路：绕开对战地点 REST 格以内（软约束）。先整圈绕；不行就让起点、终点（多半是门口）旁边的圈缩到一格；
    再不行只绕开对战地点本身；绕路超过 DETOUR 倍加 4 格或都绕不开就照常走。"""
    dest = center(x, y)
    plain = route(pos, dest, z, travel=True)
    fights = battle_cells(z)
    if not plain or not fights:
        return plain
    ends = {cell(pos), (x, y)}
    limit = DETOUR*_length(pos, plain)+4*TILE
    for walls in (_walls(fights, ends, False), _walls(fights, ends, True), set(fights)-ends):
        around = route(pos, dest, z, travel=True, blocked=walls)
        if around and _length(pos, around) <= limit:
            return around
    return plain
