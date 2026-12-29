"""Walk every map automatically and look for places where people get stuck.

Usage: python3 walk_audit.py [region id ...]

1. Dead ends: cells one can stand on that lead to no exit.
2. Walls: push the stick like a person (sixteen directions, aiming a few cells ahead) from every
exit to the other exits and story places, and note where nothing moves for more than a second.
Uses the real walking code of the game (field.movement).
3. On water: every cell that can be ridden has to lead to a landing, checked for Lapras and
Gyarados; then ride between landings with the real riding code (mounts.tick_mount).
4. On horseback: on every outdoor map ride from each exit to the farthest places, by stick and by
pressing the ground (steeds.tick_steed). Jump every low fence and log from four sides: the landing
cell has to lead to the signpost, and walking has to connect both sides anyway.

Only reads maps and never touches saves. Invisible walls (drawn as open ground but closed) cannot
be found this way and need screenshots.
"""
from collections import Counter, deque
import math
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'server'))

from world.places import SPOTS
from world.regions import MAPS, PASSABLE, REGION_IDS, cell, center
from field.movement import WALK, round_corner, step_player

DT, AHEAD, STALL, LOST = 1/30, 4, 1, 4  # LOST: seconds without getting closer to the goal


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
    """Push the stick from start to goal. Returns (what happened, position), None on arrival, and
    False if there is no way at all.
    """
    back = flood(rows, goal)
    if start not in back:
        return False
    depth = {}
    for c in back:  # flood is sorted by distance, so the parent cell always comes first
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
        # People do not follow the cells: aim at the farthest of the next few that can be reached
        # in a straight line.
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
    # Islets in the water, and the island of Starfall Lake, can only be reached by riding and are not dead ends.
    from world import seas
    from world.regions import LAKE_ISLAND_CELLS
    island = LAKE_ISLAND_CELLS if REGION_IDS[z] == 'starfall_lake' else ()
    return [h for h in pockets(rows, doors)
            if not all(seas.islet(z, x, y) or (x, y) in island for x, y in h)], stuck, cut


def sea_field():
    """One trainer with both water mounts."""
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
    """Ride from the water cell start to goal with the stick. Returns (what happened, position),
    None on arrival, and False if there is no way.
    """
    from world import seas
    from activities.mount_rules import RIDES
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
    """Returns [(mount, number of water cells without a landing, stuck places, pairs without a
    way)]. Water behind a rapid that only Gyarados can enter does not count for Lapras.
    """
    from world import seas
    from activities.mount_rules import RIDES
    out = []
    f.players[0]['region'] = z
    for form, ride in RIDES.items():
        if ride['kind'] != 'water':
            continue
        nodes = {n for n in seas.nodes(z) if ride['wild'] or not seas.rough(z, seas.node_pos(n))}
        docks = {n for n in nodes if f.land_spot(0, seas.node_pos(n))}
        # Places where one swims in from the neighbouring sea are checked as well.
        doors = {n for n in nodes if n[0] == 0 and seas.side_of(z, -1) or n[0] == 2*seas.WIDTH-1
                 and seas.side_of(z, 1)}
        seen, todo = set(docks), deque(docks)
        while todo:
            i, j = todo.popleft()
            for n in ((i+1, j), (i-1, j), (i, j+1), (i, j-1)):
                if n in nodes and n not in seen:
                    seen.add(n)
                    todo.append(n)
        # Ride between every two of the landings that are farthest apart.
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
    """A trainer who finished the story, with Rapidash."""
    from battle.encounter import member
    from creatures.field_data import ROOT
    from activities.mount_rules import NEED
    from rooms.session import Adventure
    game = Adventure()
    game.solo = True
    game.open_picker()
    game.choose(0, [0])
    f = game.field
    f.stepped_out = lambda *a: None  # the ground is tested here, not the way out
    f.tide_story['active'] = False
    f.panel[:] = [None, None]
    f.add_mon(0, dict(member(ROOT['rapidash'], 20, 0), form='rapidash', walked=NEED))
    f.gains[0] = None
    f.grace[:] = [1e9, 1e9]
    # places the story has not opened yet are checked too: people will ride there later
    f.steed_country = lambda i, z: True
    return f


def gallop(f, z, start, goal, push):
    """Ride from start to goal (pixels). push: with the stick; otherwise press the goal once and
    let it run. Returns the same as steer.
    """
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
    """Returns (stuck places, no way, number of possible jumps, jumps with a problem)."""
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

    def free(c):
        """This cell, or the nearest beside whoever stands on it just now, like a guest before a stall."""
        taken = f.people_cells(z)
        return min((q for q in main if q not in taken), key=lambda q: math.dist(q, c)) if c in taken else c

    for n, a in enumerate(dict.fromkeys(doors+far)):
        for m, b in enumerate(goals):
            here, there = free(a), free(b)
            if here != there:
                r = gallop(f, z, center(*here), center(*there), bool((n+m) % 2))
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
