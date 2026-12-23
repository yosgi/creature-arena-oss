"""自动走一遍每张地图，找会卡人的地方。用法：python3 walk_audit.py [区域 ID ...]

1. 死角：能站人、却走不到任何出入口的格子（掉进去就出不来）。
2. 卡墙：像人一样推着摇杆（只有十六个方向，看着前方几格走），从每个出入口走到其他出入口和剧情点，
   一秒多没有前进就记下来。用的是游戏真正的走路代码（wild.round_corner / step_player）。
3. 水上（骑乘）：每一处骑得到的水面都要游得到能下来的岸，拉普拉斯和暴鲤龙各查一遍；
   再从一处岸边像人一样推着摇杆骑到别处的岸，用的是游戏真正的骑乘代码（mounts.tick_mount）。
4. 骑马：每张室外地图上，推摇杆、点地面各骑一遍，从每个出入口到最远的几处（steeds.tick_steed）；
   每一道矮栅栏、倒木从四面跳一次，落脚的地方必须走得到路牌，两边走着也本来就通。
只读地图，不碰存档。看不见的墙（画面上是空地、实际走不过去）查不出来，要靠截图。"""
import math
import sys
from collections import Counter, deque
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'server'))

from field.journey import SPOTS
from world.regions import MAPS, PASSABLE, REGION_IDS, cell, center
from field.wild import WALK, round_corner, step_player

DT, AHEAD, STALL, LOST = 1/30, 4, 1, 4  # LOST：这么多秒没有离终点更近


def flood(rows, start):
    seen, todo = {start: None}, deque([start])
    while todo:
        x, y = c = todo.popleft()
        for n in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
            if (n not in seen and 0 <= n[1] < len(rows) and 0 <= n[0] < len(rows[0])
                and rows[n[1]][n[0]] in PASSABLE):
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
    for c in back:  # flood 按远近排好了，父格一定先算过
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
            if (aim != here
                and not all(rows[int((y+(v-y)*k/16)//24)][int((x+(u-x)*k/16)//24)] in PASSABLE
                            for k in range(17))):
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
                           if 0 <= j < len(rows) and 0 <= i < len(rows[0])
                           and rows[j][i] in PASSABLE][:1]
    doors = [d for g in gates for d in beside(g['x'], g['y'])]
    goals = doors+[d for s in SPOTS.values() if s['z'] == z for d in beside(s['x'], s['y'])]
    stuck, cut = Counter(), []
    for a in dict.fromkeys(doors):
        for b in dict.fromkeys(goals):
            if a != b:
                r = walk(z, rows, a, b)
                if r is False:
                    cut.append((a, b))
                elif r:
                    stuck[r] += 1
    # 水里的小岛本来就只有骑着才到得了，不算死角。
    from world import seas
    return [h for h in pockets(rows, doors)
            if not all(seas.islet(z, x, y) for x, y in h)], stuck, cut


def sea_field():
    """一位训练家，带着两只坐骑。"""
    from battle.encounter import member
    from creatures.field_data import ROOT
    from rooms.session import Adventure
    game = Adventure()
    game.solo = True
    game.open_picker()
    game.choose(0, [0])
    f = game.field
    f.tide_story['active'] = False
    f.panel[:] = [None, None]
    for form in ('lapras', 'gyarados'):
        f.add_mon(0, dict(member(ROOT[form], 20, 0), form=form, bond=form))
        f.gains[0] = None
    return f


def steer(f, z, form, start, goal):
    """从水面 start 推着摇杆骑到 goal。返回 (怎么了, 位置)；顺利到达是 None，没有路是 False。"""
    from world import seas
    from activities.mounts import RIDES
    wild = RIDES[form]['wild']
    way = seas.sea_route(z, start, goal, wild)
    if not way:
        return False
    n = next(n for n in f.party[0] if f.books[0][n]['form'] == form)
    p = f.players[0]
    p.update(region=z, pos=list(start))
    aim = math.atan2(way[-1][1]-start[1], way[-1][0]-start[0])
    p['ride'] = f.seat(p, form, n, 0, list(start), aim, f.books[0][n])
    p['ride'].update(ph='ride', k=1)
    f.players[1].pop('ride', None)
    r, t, mark, moved = p['ride'], 0, list(start), 0
    limit = 12+4*sum(math.dist(a, b)
                     for a, b in zip([start]+way[::-1], way[::-1]))/RIDES[form]['speed']
    while math.dist(r['at'], goal) > 30:
        while (len(way) > 1
               and (math.dist(r['at'], way[-1]) < 8 or seas.straight(z, r['at'], way[-2], wild))):
            way.pop()
        if r['z'] != z:
            return '游到隔壁去了', cell(r['at'])
        if math.dist(r['at'], mark) > 10:
            mark, moved = list(r['at']), t
        if t-moved > 2.5:
            return '推不动', cell(r['at'])
        if t > limit:
            return '绕圈', cell(r['at'])
        u, v = way[-1]
        a = round(math.atan2(v-r['at'][1], u-r['at'][0])*8/math.pi)*math.pi/8
        f.axis[0] = (math.cos(a), math.sin(a), f.now+1)
        f.tick_mount(0, DT)
        t += DT
    return None


def audit_water(z, f):
    """返回 [(坐骑, 下不来的水面数, 卡住的地方, 没有路的两处)]。
    被急流隔开、只有暴鲤龙进得去的水面，拉普拉斯到不了，不算它的。"""
    from world import seas
    from activities.mounts import RIDES
    out = []
    f.players[0]['region'] = z
    for form, ride in RIDES.items():
        if ride['kind'] != 'water':
            continue
        nodes = {n for n in seas.nodes(z) if ride['wild'] or not seas.rough(z, seas.node_pos(n))}
        docks = {n for n in nodes if f.land_spot(0, seas.node_pos(n))}
        # 从隔壁的海游进来的地方也要查。
        doors = {n for n in nodes if n[0] == 0 and seas.side_of(z, -1) or n[0] == 2*seas.WIDTH-1
                 and seas.side_of(z, 1)}
        seen, todo = set(docks), deque(docks)
        while todo:
            i, j = todo.popleft()
            for n in ((i+1, j), (i-1, j), (i, j+1), (i, j-1)):
                if n in nodes and n not in seen:
                    seen.add(n)
                    todo.append(n)
        # 互相离得最远的几处停靠点，两两骑一趟。
        far = [min(docks)] if docks else []
        while docks and len(far) < 7:
            far.append(max(docks, key=lambda n: min(math.dist(n, m) for m in far)))
        stuck, cut = Counter(), []
        for a in far:
            for b in far:
                if a != b:
                    r = steer(f, z, form, seas.node_pos(a), seas.node_pos(b))
                    if r is False:
                        cut.append((a, b))
                    elif r:
                        stuck[r] += 1
        out.append((form, len(doors-seen)+(len(nodes-seen) if ride['wild'] else 0), dict(stuck),
                    cut))
    f.players[0].pop('ride', None)
    return out


def land_field():
    """剧情走完的一位训练家，带着烈焰马。"""
    from battle.encounter import member
    from creatures.field_data import ROOT
    from activities.mounts import NEED
    from rooms.session import Adventure
    game = Adventure()
    game.solo = True
    game.open_picker()
    game.choose(0, [0])
    f = game.field
    f.tide_story['active'] = False
    f.panel[:] = [None, None]
    f.add_mon(0, dict(member(ROOT['rapidash'], 20, 0), form='rapidash', walked=NEED))
    f.gains[0] = None
    f.grace[:] = [1e9, 1e9]
    f.steed_country = lambda i, z: True  # 剧情没到的地方也查：以后都会骑过去
    return f


def gallop(f, z, start, goal, push):
    """从 start 骑到 goal（像素）。push：推摇杆；否则是点了一下终点让它自己跑。返回同 steer。"""
    from world.regions import route
    from activities.steeds import wide
    p, walls = f.players[0], f.walls(0, z)
    way = (f.steed_way(start, goal, z, walls) if push else route(start, goal, z, True, walls))
    if not way:
        return False
    n = next(n for n in f.party[0] if f.books[0][n]['form'] == 'rapidash')
    p.update(region=z, pos=list(start))
    aim = math.atan2(way[-1][1]-start[1], way[-1][0]-start[0])
    p['ride'] = f.seat(p, 'rapidash', n, 0, list(start), aim, f.books[0][n])
    p['ride'].update(ph='ride', k=1, rear=0, jumps=0)
    f.players[1].pop('ride', None)
    f.stop(0)
    f.axis[0] = None
    if not push:
        f.paths[0] = list(way)
    r, t, mark, moved = p['ride'], 0, list(start), 0
    limit = 6+4*sum(math.dist(a, b) for a, b in zip([start]+way[::-1], way[::-1]))/200
    while math.dist(r['at'], goal) > 26:
        if math.dist(r['at'], mark) > 10:
            mark, moved = list(r['at']), t
        if t-moved > 2:
            return '推不动' if push else '自己跑停了', cell(r['at'])
        if t > limit:
            return '绕圈', cell(r['at'])
        if push:
            while (len(way) > 1
                   and (math.dist(r['at'], way[-1]) < 12 or wide(r['at'], way[-2], z, walls))):
                way.pop()
            u, v = way[-1]
            a = round(math.atan2(v-r['at'][1], u-r['at'][0])*8/math.pi)*math.pi/8
            f.axis[0] = (math.cos(a), math.sin(a), f.now+1)
        f.now += DT
        f.tick_steed(0, DT)
        t += DT
    return None


def audit_land(z, f):
    """返回 (卡住的地方, 没有路的, 跳得过去的次数, 有问题的跳)。"""
    from world.regions import clear, sign_landing
    from activities.steeds import JUMPS
    f.players[0]['region'] = z
    main, walls, gates = f.dry_land(0, z), f.walls(0, z), MAPS[z]['gates']
    near = lambda x, y: min((c for c in main if abs(c[0]-x)+abs(c[1]-y) < 4),
                            key=lambda c: math.dist(c, (x, y)), default=None)
    doors = [c for c in (near(g['x'], g['y']) for g in gates) if c]
    spots = [c for c in (near(s['x'], s['y']) for s in SPOTS.values() if s['z'] == z) if c]
    far = [sign_landing(z)]
    pool = sorted(main)
    while len(far) < 5:
        far.append(max(pool, key=lambda n: min(math.dist(n, m) for m in far)))
    goals = list(dict.fromkeys(doors+spots+far))
    stuck, cut = Counter(), []
    for n, a in enumerate(dict.fromkeys(doors+far)):
        for m, b in enumerate(goals):
            if a != b:
                r = gallop(f, z, center(*a), center(*b), bool((n+m) % 2))
                if r is False:
                    cut.append((a, b))
                elif r:
                    stuck[r] += 1
    jumps, bad = 0, []
    for x, y in JUMPS.get(z, ()):
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            here = x-dx, y-dy
            if not clear(center(*here), z, walls):
                continue
            r = dict(z=z, at=center(*here), v=150, form='rapidash')
            if f.steed_jump(0, r, math.atan2(dy, dx), 150, 40):
                jumps += 1
                there = cell(r['hop'][3:5])
                if there not in main or here not in main:
                    bad.append((here, there))
    f.players[0].pop('ride', None)
    return dict(stuck), cut, jumps, bad


if __name__ == '__main__':
    pick = sys.argv[1:] or REGION_IDS
    for z, rid in enumerate(REGION_IDS):
        if rid not in pick:
            continue
        holes, stuck, cut = audit(z)
        if holes or stuck or cut:
            print(f'{rid}：死角 {[(len(h), h[0]) for h in holes]}　卡墙 {dict(stuck)}　走不到 {cut[:4]}',
                  flush=True)
        else:
            print(f'{rid}：没有问题', flush=True)
        from world import seas
        from world.regions import OUTDOORS
        if z < OUTDOORS:
            stuck, cut, jumps, bad = audit_land(z, land_field())
            print('  骑马：'+(f'卡住 {stuck}　没有路 {cut[:4]}　跳进死路 {bad}' if stuck or cut or bad
                           else f'没有问题（能跳 {jumps} 处方向）'), flush=True)
        if rid in seas.SEAS:
            for form, lost, stuck, cut in audit_water(z, sea_field()):
                bad = lost or stuck or cut
                print(f'  水上 {form}：'+(f'下不来 {lost}　卡住 {stuck}　没有路 {cut[:4]}' if bad else '没有问题'),
                      flush=True)
