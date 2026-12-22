"""自动走一遍每张地图，找会卡人的地方。用法：python3 walk_audit.py [区域 ID ...]

1. 死角：能站人、却走不到任何出入口的格子（掉进去就出不来）。
2. 卡墙：像人一样推着摇杆（只有十六个方向，看着前方几格走），从每个出入口走到其他出入口和剧情点，
   一秒多没有前进就记下来。用的是游戏真正的走路代码（wild.round_corner / step_player）。
只读地图，不碰存档。看不见的墙（画面上是空地、实际走不过去）查不出来，要靠截图。"""
import math
import sys
from collections import Counter, deque

from journey import SPOTS
from regions import MAPS, PASSABLE, REGION_IDS, cell, center
from wild import WALK, round_corner, step_player

DT, AHEAD, STALL, LOST = 1/30, 4, 1, 4   # LOST：这么多秒没有离终点更近


def flood(rows, start):
    seen, todo = {start: None}, deque([start])
    while todo:
        x, y = c = todo.popleft()
        for n in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
            if n not in seen and 0 <= n[1] < len(rows) and 0 <= n[0] < len(rows[0]) and rows[n[1]][n[0]] in PASSABLE:
                seen[n] = c
                todo.append(n)
    return seen


def pockets(rows, doors):
    open_ = {(x, y) for y, r in enumerate(rows) for x, c in enumerate(r) if c in PASSABLE}
    found = set().union(*(flood(rows, d) for d in doors)) if doors else set()
    left, out = open_-found, []
    while left:
        group = set(flood(rows, next(iter(left))))
        out.append(sorted(group))
        left -= group
    return out


def walk(z, rows, start, goal):
    """从 start 推着摇杆走到 goal。返回 (怎么了, 位置)；顺利到达是 None，本来就走不到是 False。"""
    back = flood(rows, goal)
    if start not in back:
        return False
    depth = {}
    for c in back:                     # flood 按远近排好了，父格一定先算过
        depth[c] = depth[back[c]]+1 if back[c] else 0
    x, y = center(*start)
    best, better, mark, moved, t = depth[start], 0, (x, y), 0, 0
    while cell((x, y)) != goal:
        here = cell((x, y))
        if depth[here] < best:
            best, better = depth[here], t
        if math.dist((x, y), mark) > 8:
            mark, moved = (x, y), t
        if t-moved > STALL:
            return '推不动', here
        if t-better > LOST:
            return '绕圈', here
        # 人不会贴着格子走：看前面几格里最远的、直线走得到的一格。
        aim, c = here, here
        for _ in range(AHEAD):
            c = back[c]
            if not c:
                break
            u, v = center(*c)
            if aim != here and not all(rows[int((y+(v-y)*k/16)//24)][int((x+(u-x)*k/16)//24)] in PASSABLE for k in range(17)):
                break
            aim = c
        u, v = center(*aim)
        a = round(math.atan2(v-y, u-x)*8/math.pi)*math.pi/8
        dx, dy = math.cos(a)*WALK*DT, math.sin(a)*WALK*DT
        x, y = step_player(x, y, dx, dy, z, (), round_corner(x, y, dx, dy, z, ()), True)
        t += DT
    return None


def audit(z):
    rows, gates = MAPS[z]['rows'], MAPS[z]['gates']
    beside = lambda x, y: [(i, j) for j in (y, y+1, y-1, y+2) for i in (x, x-1, x+1)
                           if 0 <= j < len(rows) and 0 <= i < len(rows[0]) and rows[j][i] in PASSABLE][:1]
    doors = [d for g in gates for d in beside(g['x'], g['y'])]
    goals = doors+[d for s in SPOTS.values() if s['z'] == z for d in beside(s['x'], s['y'])]
    stuck, cut = Counter(), []
    for a in dict.fromkeys(doors):
        for b in dict.fromkeys(goals):
            if a != b:
                r = walk(z, rows, a, b)
                if r is False:cut.append((a, b))
                elif r:stuck[r] += 1
    return pockets(rows, doors), stuck, cut


if __name__ == '__main__':
    pick = sys.argv[1:] or REGION_IDS
    for z, rid in enumerate(REGION_IDS):
        if rid not in pick:
            continue
        holes, stuck, cut = audit(z)
        if holes or stuck or cut:
            print(f'{rid}：死角 {[(len(h), h[0]) for h in holes]}　卡墙 {dict(stuck)}　走不到 {cut[:4]}', flush=True)
        else:
            print(f'{rid}：没有问题', flush=True)
