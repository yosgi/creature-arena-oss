"""The finished maps, and how to move on them: which cells are free, paths and the next exit.

The one module to import for anything about places. The tables come from zones.py, the ground from
terrain.py, the rooms from furniture.py and the looks from looks.py. Coordinates are local to a
zone or room, and all rooms of the server share the maps.
"""
from collections import deque
from math import ceil, dist

from i18n import say
from world import seas
from world.furniture import FURNITURE, interior  # noqa: F401
from world.looks import link_bend, zone_grid, zone_look  # noqa: F401
from world.maps.starfall_lake import GROUND_PLAN as LAKE_PLAN
from world.rooms import COUNTER, KEEPER
from world.terrain import (  # noqa: F401
    FENCES, VILLAGE_PIER, VILLAGE_RACKS, VILLAGE_WELL, landscape)
from world.zones import (  # noqa: F401
    GATES, GYM_ROOMS, HALLS, HEIGHT, HOME, LINKS, NAMES, OUTDOORS, PASSABLE, PLANS, REGION_IDS,
    REGION_INDEX, ROADWORKS, ROOMS, ROOM_POS, ROOM_TABLE, START, TILE, TOWN, UPSTAIRS, WIDTH, Z,
    ZONES, cell, center, neighbours, outside, region_id, region_index)

MAPS, SITES = map(list, zip(*(landscape(z) for z in range(OUTDOORS))))
# The island in the middle of Starfall Lake, which only its partners reach: Lapras waits at the end of the
# boardwalk (LAKE_SHORE) and lands on the beach (LAKE_ISLAND).
LAKE_SHORE = (32, 18)
LAKE_ISLAND = (30, 15)
LAKE_ISLAND_CELLS = frozenset((x, y) for y, row in enumerate(LAKE_PLAN) for x, k in enumerate(row) if k == 'i')
lake_rows = MAPS[Z('starfall_lake')]['rows']
for y in {y for _, y in LAKE_ISLAND_CELLS}:
    lake_rows[y] = ''.join('.' if (x, y) in LAKE_ISLAND_CELLS else k for x, k in enumerate(lake_rows[y]))
# The old village in the red rock valley (stories/valley.py): one east-west street with houses on
# both sides. The houses are not part of rows, because the same ground is sometimes a village and
# sometimes only foundations. The story decides which cells are blocked (Field.walls).
RED_ROCK = Z('red_rock_valley')
VILLAGE = dict(
    # cells of the village, both ends included; the dusk only covers this area
    rect=(5, 27, 31, 39),
    # the cell above the middle of each doorstep, from the far end to the entrance
    houses=((9, 37), (14, 31), (20, 31), (20, 37), (26, 37), (26, 31)),
    well=(16, 35), grave=(20, 29), bench=(30, 31), lamp=(31, 30), oven=(23, 35), rack=(23, 37),
    stone=(11, 33), field=(29, 28, 32, 30), track=(5, 32))
village_rows = [list(row) for row in MAPS[RED_ROCK]['rows']]
for x, y in ((18, 29), (19, 29), (20, 29), (19, 30), (20, 30), (9, 37), (11, 37)):
    village_rows[y][x] = '.'  # move some rocks so that the houses and the grave can be reached
for y, start, end in ((32, 5, 31), (33, 5, 31), (38, 18, 29)):
    village_rows[y][start:end] = '='*(end-start)
for y in range(34, 39):
    village_rows[y][17] = '='
MAPS[RED_ROCK]['rows'] = [''.join(row) for row in village_rows]
MAPS[RED_ROCK]['village'] = VILLAGE
# No wild spawns in the village: people talk at the grave, the well and in the street.
SITES[RED_ROCK][:] = [q for q in SITES[RED_ROCK]
                      if not (VILLAGE['rect'][0]-1 <= cell(q)[0] <= VILLAGE['rect'][2]+1
                              and VILLAGE['rect'][1]-1 <= cell(q)[1] <= VILLAGE['rect'][3]+1)]
# Riding at sea: join neighbouring seas and add islets that cannot be reached on foot (data in
# seas.py).
seas.carve(MAPS, REGION_INDEX)
MAPS.extend(interior(i) for i in range(len(ROOMS)))


def fence(z, gate, widest=7):
    """The cells of the roadworks fence at a closed road: a line across the road through its exit, over everything
    one can walk on. Where the open ground beside the road is wider than that, only the road itself. Other ways
    out, such as the door of a house at the road, and the cells around them stay free."""
    rows, x, y = MAPS[z]['rows'], gate['x'], gate['y']
    keep = {(g['x']+a, g['y']+b) for g in GATES[z] if g is not gate for a in (-1, 0, 1) for b in (-1, 0, 1)}
    gap = min((x, 'x'), (WIDTH-1-x, 'x'), (y, 'y'), (HEIGHT-1-y, 'y'))
    dx, dy = (0, 1) if gap[1] == 'x' else (1, 0)

    def line(ground):
        out = [(x, y)]
        for step in (-1, 1):
            n = 1
            while rows[y+dy*step*n][x+dx*step*n] in ground and (x+dx*step*n, y+dy*step*n) not in keep:
                out.append((x+dx*step*n, y+dy*step*n))
                n += 1
        return sorted(out)
    whole = line(PASSABLE)
    return whole if len(whole) <= widest else line('=+')


for zone in range(OUTDOORS):
    for road in GATES[zone]:
        if road['kind'] == 'gate' and road['to'] in ROADWORKS and zone not in ROADWORKS:
            road['fence'] = fence(zone, road)


def counter_cell(z):
    """Where one stands to buy in this shop."""
    return tuple(MAPS[z].get('room', {}).get('counter', COUNTER))


def keeper_cell(z):
    """Where whoever serves in this shop stands."""
    return tuple(MAPS[z].get('room', {}).get('keeper', KEEPER))


def clear(pos, z=TOWN, blocked=()):
    # blocked: cells of field-skill obstacles (small trees, cracked rocks, boulders); see
    # skills.py.
    x, y = cell(pos)
    rows = MAPS[z]['rows']
    return (0 <= y < len(rows) and 0 <= x < len(rows[0]) and rows[y][x] in PASSABLE
            and (x, y) not in blocked)


def visible(a, b, z=TOWN, blocked=()):
    n = ceil(dist(a, b)/5)
    return all(clear([x+(y-x)*k/n for x, y in zip(a, b)], z, blocked) for k in range(1, n))


def route(a, b, z=TOWN, travel=False, blocked=()):
    """Tap-to-walk stays local. Marked exits can be reached from across the region."""
    if not clear(b, z, blocked) or (not travel and dist(a, b) > 660):
        return []
    if visible(a, b, z, blocked):
        return [b]
    return route_by_cells(a, b, z, blocked)


def route_by_cells(a, b, z, blocked=()):
    """The same from the middle of one cell to the next, without straight lines across."""
    origin, goal = cell(a), cell(b)
    prev = {origin: None}
    todo = deque([origin])
    while todo:
        node = todo.popleft()
        if node == goal:
            path = [b]
            while node is not None:
                path.append(center(*node))
                node = prev[node]
            return path
        for point in neighbours(*node):
            if point not in prev and clear(center(*point), z, blocked):
                prev[point] = node
                todo.append(point)
    return []


def near_gate(z, x, y, r):
    """Whether (x, y) is within r cells (Chebyshev) of any road or door of z."""
    return any(max(abs(g['x']-x), abs(g['y']-y)) <= r for g in GATES[z])


# Signposts for fast travel: one per zone, on the grass beside the central crossroads. Region,
# column, row, name.
SIGNS = [(z, *a['sign'], say('{name}路牌', name=a['name'])) for z, a in enumerate(ZONES)]
# Zones selected by attribute, so a new zone only needs its entry in ZONES.
STORM_ZONES = [z for z, a in enumerate(ZONES) if a.get('storm')]


def sign_landing(z):
    """Cell to stand on beside a signpost: below it, then left, right and above; on the signpost
    itself if all are blocked.
    """
    _, x, y, _ = SIGNS[z]
    for dx, dy in ((0, 1), (-1, 0), (1, 0), (0, -1)):
        if clear(center(x+dx, y+dy), z):
            return x+dx, y+dy
    return x, y


def next_gate(z, dest, passable=None):
    """Index into GATES[z] of the exit to take from z towards dest, or None when it is the same
    zone or cannot be reached.
    passable(a, b) tells whether a road is open now; without it every road counts.
    """
    if z == dest:
        return None
    first = {}
    todo = deque()
    for n, g in enumerate(GATES[z]):
        if g['to'] not in first and g['to'] != z and (passable is None or passable(z, g['to'])):
            first[g['to']] = n
            todo.append(g['to'])
    while todo:
        r = todo.popleft()
        if r == dest:
            return first[r]
        for g in GATES[r]:
            if g['to'] not in first and g['to'] != z and (passable is None or passable(r, g['to'])):
                first[g['to']] = first[r]
                todo.append(g['to'])
    return None
