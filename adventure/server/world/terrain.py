"""Draws the ground of an outdoor zone, cell by cell, from its entry in world/zones.py.

The result only depends on the tables and the seed of the zone, so every server builds the same
map. Maple town and the gorge draw their own ground in town_map.py and north_map.py.
"""
from collections import deque
from math import atan2, cos, hypot, sin
from random import Random

from world import map_detail, maps, north_map, town_map
from world.zones import (GATES, HEIGHT, OUTDOORS, PASSABLE, REGION_IDS, ROOMS, TOWN, UPSTAIRS, WIDTH,
                         ZONES, center, neighbours)

# Leave (39,31) free in front of the Tide gym; the fence goes on beside it.
FENCES = [(24, 25, 5), (36, 25, 5), (26, 18, 4), (35, 18, 4), (22, 31, 4), (41, 31, 3)]
# The grass north of Tide town where a new journey starts.
MEADOW_COLUMNS = range(35, 51)
MEADOW_ROWS = range(5, 18)


def in_square(x, y):
    """The town square of Tide town, which belongs to its people."""
    return hypot(x-32, y-24) <= 5.5


def base(z, x, y, rng):
    # The waterline, ridges and vegetation follow each region's geography.
    zone = ZONES[z]
    shape = zone.get('shape')
    ridge = sin(x*.38+y*.21)+cos(y*.56-x*.2)+cos(x*.27+y*.11)
    stone = zone.get('stone', False)
    coast = zone.get('coast', False)
    if min(x, y, WIDTH-1-x, HEIGHT-1-y) < 2:
        return '~' if coast and y > HEIGHT-3 else 'R' if stone else 'T'
    if coast and y > 38+sin(x*.22)*2+cos(x*.53):
        return '~'
    if shape == 'river' and abs(x-zone['river_x']-sin(y*.23)*5) < 2.2:
        return '~'
    if shape == 'lake' and ((x-32)/22)**2+((y-22)/13)**2 < 1+.09*sin(x*.55):
        return '~'
    if shape == 'lava' and abs(y-17-5*sin(x*.22)) < 2.4:
        return '~'
    if shape == 'bands' and (y+int(4*sin(x*.24)))%14 in (0, 1, 2):
        return 'R'
    if shape == 'ridges' and (y+int(2*cos(x*.26)))%11 == 0 and x%13 < 10:
        return 'R'
    if shape == 'hedges' and x%16 in (0, 1) and y%12 < 9:
        return 'T'
    if shape == 'pond' and (x-16)**2+(y-30)**2 < 58:
        return '~'
    if shape == 'inlet' and x < 19+sin(y*.32)*5 and y > 12:
        return '~'
    if shape == 'grove':
        # A wide clearing under the old tree, dense forest around it.
        if ((x-32)/13)**2+((y-20)/9)**2 < 1:
            return ',' if (x+y)%5 == 0 else '.'
    if shape == 'stones':
        # Rings of wind-worn stones with sand between them.
        for cx, cy in ((17, 14), (47, 33), (15, 33), (48, 13)):
            d = hypot(x-cx, y-cy)
            if 4.3 < d < 5.5 and int((atan2(y-cy, x-cx)+3.1416)*8/3.1416)%2 == 0:
                return 'R'
    if (shape == 'pillars' and x%9 in (0, 1) and y%9 in (0, 1) and 3 < x < WIDTH-4
        and 3 < y < HEIGHT-4):
        return 'R'
    if shape == 'canyon':
        # The gorge: high rock walls on both sides and a winding brook on the floor.
        if abs(y-24-4*sin(x*.17)) > 15+2*sin(x*.5):
            return 'R'
        if abs(y-29-3*sin(x*.21)) < 1.1 and 6 < x < WIDTH-7:
            return '~'
    if shape == 'ledges' and (x+2*y+int(3*sin(y*.4)))%17 in (0, 1) and x%11 < 7:
        # The wind pass: slanted ridges with gaps between them.
        return 'R'
    if (shape == 'yard' and ((x%14 in (0, 1) and y%11 < 5) or (y%11 == 0 and x%14 < 6))
        and 4 < x < WIDTH-5 and 4 < y < HEIGHT-5):
        # The research yard: pieces of collapsed walls.
        return 'R'
    if ridge+rng.random()*1.4 > zone['density']:
        return 'R' if stone else 'T'
    return ',' if ridge < -.5 else '.'


def lane(rows, pave):
    """Persimmon lane: an east-west street (row 24), one crossing lane, and persimmon trees every
    few houses.
    """
    for y in range(14, 35):
        for x in range(6, 58):
            rows[y][x] = '=' if y == 24 or (x == 32 and y >= 17) else '.'
    for x in range(3, 61):
        pave(x, 24)
    for x, y in [(12, 21), (20, 21), (28, 21), (46, 21), (52, 21), (14, 27), (22, 27), (36, 27),
                 (44, 27), (52, 27)]:
        rows[y][x] = 'T'


def railyard(rows, pave):
    """Railside waste: old rails (rows 30 to 32) across the whole map, with a switch platform in
    the middle.
    """
    for y in range(29, 34):
        for x in range(3, WIDTH-3):
            rows[y][x] = '.'
    for y in range(26, 29):
        for x in range(40, 49):
            rows[y][x] = '.'
    # A gravel path from the old signal tower to the crossroads.
    for x in range(20, 33):
        pave(x, 22)


# The fishing village in shipwreck bay (stories/bay.py): no wild spawns inside, plus the cells of
# the well and the drying racks, and the pier into the sea.
BAY_VILLAGE = (40, 25, 61, 37)
VILLAGE_WELL = (51, 32)
VILLAGE_RACKS = ((54, 33), (55, 33))
VILLAGE_PIER = [(47, y) for y in range(36, 41)]


def village(rows, pave):
    """The fishing village east of shipwreck bay: three wooden houses face the street, and two in
    the south stand on both sides of a small inlet where Gyarados is.
    The inlet reaches into the middle of the village, so that it and the houses are visible
    together from the entrance.
    """
    x0, y0, x1, y1 = BAY_VILLAGE
    for y in range(y0, y1+1):
        for x in range(x0, x1+1):
            if rows[y][x] != '=' and not (x <= 42 and y <= 26):
                rows[y][x] = '.'
    # The village road from the crossroads, past the street and every door.
    for x in range(36, 60):
        pave(x, 30)
    for x in range(44, 50):
        pave(x, 31)
    for x, y in ((45, 29), (51, 29), (57, 29), (43, 36), (44, 36), (45, 36), (46, 36), (59, 35),
                 (47, 32), (47, 33), (47, 34), (47, 35), (56, 31), (56, 32), (56, 33), (56, 34),
                 (56, 35), (57, 35), (58, 35)):
        pave(x, y)
    # The inlet and the sea south of the village.
    for y in range(35, HEIGHT-2):
        for x in range(46, 57):
            if y >= 38 or x >= 49+(y == 35) and x <= 55-(y == 35):
                rows[y][x] = '~'
    for x in range(41, 46):
        for y in range(39, 42):
            rows[y][x] = '~'
    for x, y in ((46, 37), (48, 37), (48, 36), (56, 37), (57, 38), (57, 39), (57, 40), (58, 40)):
        rows[y][x] = '~'
    # The broken mast leans on the sand spit, with the cage in the water below it.
    for x, y in ((37, 38), (38, 38), (39, 38), (40, 38), (38, 39), (39, 39), (40, 39)):
        rows[y][x] = '.'
    # Sand on the east shore, where the barrel stands.
    for x in range(58, 62):
        for y in range(36, 40):
            rows[y][x] = '.'
    # The west beach: the net lies on the sand by the water.
    for x in range(16, 24):
        for y in range(33, 36):
            rows[y][x] = '.'
    for x, y in VILLAGE_PIER:
        rows[y][x] = '+'
    for x, y in (VILLAGE_WELL, *VILLAGE_RACKS):
        rows[y][x] = '#'


def canals(rows, pave):
    """Mist Harbour: two north-south canals (columns 18-19 and 44-45) reach the southern sea,
    joined by stone bridges, with a paved square in the middle. All bridges are on roads, so
    every bank can be reached.
    """
    for y in range(6, 40):
        for x in (18, 19, 44, 45):
            rows[y][x] = '~'
    for y in range(16, 33):
        for x in range(22, 42):
            rows[y][x] = '=' if 22 <= y <= 26 or 29 <= x <= 34 else '.'
    for x, y in [(24, 18), (39, 18), (24, 30), (39, 30), (28, 27), (36, 27)]:
        rows[y][x] = 'T'
    # Three bridges over each canal, with paving at both ends.
    for by in (12, 24, 33):
        for x in range(16, 22):
            pave(x, by)
    for by in (14, 24, 34):
        for x in range(42, 48):
            pave(x, by)
    # Long streets along the canals meet the bridges; the central cross street leads to the city
    # gate and the boatyard.
    for y in range(9, 37):
        for x in (15, 16, 21, 22, 41, 42, 47, 48):
            pave(x, y)
    for y in (23, 24, 25):
        for x in range(6, 60):
            if x not in (18, 19, 44, 45) or y == 24:
                pave(x, y)
    # The boatyard is on the east shore; a path from its door joins the east bridge.
    for y in range(24, 35):
        pave(50, y)


def lakeside(rows, pave):
    """The west end of the misty woods. The lake reaches in here, and the misty bridge (its exit
    cell is on the deck) comes over the water and lands in column 6.
    """
    for y, reach in zip(range(18, 32), (2, 3, 4, 5, 6, 6, 6, 6, 6, 6, 5, 4, 3, 2)):
        for x in range(reach):
            rows[y][x] = '+' if 23 <= y <= 25 else '~'
    # Keep the bridge head clear: pines used to hide whoever stood there.
    for y in range(22, 27):
        for x in range(6, 14):
            if rows[y][x] == 'T':
                rows[y][x] = ','
    # The bridge railing flares out here; walkers pass beside it.
    for x in (6, 7, 8):
        rows[21][x] = '#'


def belfry(rows, pave):
    """Clock district: a paved square with stone lamps at its corners, the stopped clock tower in
    the north-west and the gym in the south-east. The middle of the north side stays free.
    """
    for y in range(18, 32):
        for x in range(20, 45):
            rows[y][x] = '=' if 22 <= y <= 26 or 29 <= x <= 34 else '.'
    for x, y in [(22, 20), (42, 20), (22, 30), (42, 30)]:
        rows[y][x] = 'R'
    for x in range(17, 32):
        pave(x, 17)
    for y in range(24, 30):
        pave(44, y)


def carve(rows, x, y, w, h, ox, oy, wall):
    """Carve a corner: a clear w x h area with trees or rocks around it and one opening at (ox,
    oy), where a field-skill obstacle goes.
    The cell outside the opening is cleared too, so that the opening can be reached.
    """
    for v in range(y-1, y+h+1):
        for u in range(x-1, x+w+1):
            inside = x <= u < x+w and y <= v < y+h
            rows[v][u] = '.' if inside else wall
    rows[oy][ox] = '.'
    dx = (ox >= x+w)-(ox < x)
    dy = (oy >= y+h)-(oy < y)
    rows[oy+dy][ox+dx] = '.'


def schoolyard(rows, pave, x, y):
    """The yard of the old school: overgrown, with a stone path to the crossroads, a few trees,
    and room for the crooked tree and the swing.
    """
    for v in range(y-3, y+5):
        for u in range(x-8, x+6):
            if rows[v][u] in 'TR':
                rows[v][u] = ','
    for v in range(y+1, y+8):
        pave(x, v)


def landscape(z):
    rng = Random(409+ZONES[z]['seed'])
    rows = [[base(z, x, y, rng) for x in range(WIDTH)] for y in range(HEIGHT)]
    buildings = [(x, y, k) for n, (r, x, y, k, *_) in enumerate(ROOMS) if r == z
                 and REGION_IDS[OUTDOORS+n] not in UPSTAIRS]+[tuple(b)
                                                              for b in ZONES[z].get(
                                                                  'landmarks', ())]
    def pave(x, y):
        rows[y][x] = '+' if rows[y][x] in '~+' else '='

    # The fishing huts stand on the village's own street, laid out further down.
    huts = {(x, y+1) for x, y, k in buildings if k == 'bay_hut'}
    for gate in GATES[z]:
        gx, gy = gate['x'], gate['y']
        if (gx, gy) in huts:
            continue
        length = max(abs(gx-32), abs(gy-24), 1)
        for i in range(length+1):
            t = i/length
            bend = sin(t*6.28)*2 if length > 10 else 0
            x = round(32+(gx-32)*t+(bend if abs(gx-32) < length else 0))
            y = round(24+(gy-24)*t+(bend if abs(gx-32) == length else 0))
            for u, v in [(x, y), *neighbours(x, y)]:
                pave(u, v)
    own_shape = maps.shape(ZONES[z]['id'])
    if own_shape:
        own_shape(rows, pave)
    elif z == TOWN:
        for y in range(17, 34):
            for x in range(21, 44):
                rows[y][x] = '=' if y == 24 or x == 32 or (y == 30 and 28 <= x <= 32) else '.'
        for x, y in [(25, 22), (49, 21), (26, 26), (38, 26), (29, 28), (23, 19), (41, 19)]:
            rows[y][x] = 'T'
        for col, row, count in FENCES:
            for x in range(col, col+count):
                rows[row][x] = 'F'
        # Shops stand on different stretches of road, and short branches connect their doors.
        for x, y0, y1 in ((17, 24, 29), (46, 22, 24), (49, 24, 29)):
            for y in range(y0, y1+1):
                pave(x, y)
        for x in range(26, 32):
            pave(x, 13)
        # A new journey starts on the grass north of town; the dirt road joins the main road
        # there.
        for y in MEADOW_ROWS:
            for x in MEADOW_COLUMNS:
                if rows[y][x] in 'TR':
                    rows[y][x] = '.'
        for x in range(32, 44):
            y = 16-(x-32)//4
            pave(x, y)
            if x in (36, 40):
                pave(x, y+1)
        for y in range(13, 15):
            pave(43, y)
        for y in range(30, 39):
            pave(35, y)
        # The road to the Tide gym joins the main road by the lighthouse and the path to the
        # ferry.
        for x in range(32, 40):
            pave(x, 30)
        for x in range(28, 33):
            pave(x, 32)
    if own_shape:
        pass
    elif ZONES[z].get('layout') == 'maple_town':
        town_map.layout(rows)
    elif ZONES[z].get('layout') == 'lane':
        lane(rows, pave)
    elif ZONES[z].get('layout') == 'railyard':
        railyard(rows, pave)
    elif ZONES[z].get('layout') == 'canals':
        canals(rows, pave)
    elif ZONES[z].get('layout') == 'belfry':
        belfry(rows, pave)
    elif ZONES[z]['id'] == 'fog_woods':
        lakeside(rows, pave)
    elif ZONES[z].get('layout') == 'village':
        village(rows, pave)
    elif ZONES[z].get('layout') == 'gorge':
        north_map.shape(rows)
    if ZONES[z].get('layout') in ('canals', 'belfry') or ZONES[z]['id'] == 'ranch':
        x, y = ZONES[z]['sign']
        rows[y][x] = '.'  # A grass patch for the signpost, on the square or beside the dairy path
    own_sizes = maps.merged('SIZE')
    for x, y, k in buildings:
        size = (own_sizes[k] if k in own_sizes else town_map.SIZE[k] if k in town_map.SIZE else 4 if k == 'school' else 1
                if k in ('mill', 'light', 'signal', 'clocktower') else 3 if k.startswith('gym_')
                or k in ('station', 'elder_tree', 'city_hall', 'city_gym', 'city_exchange',
                         'city_market') else 2)
        if k == 'school':
            schoolyard(rows, pave, x, y)
        for yy in range(y-2, y+1):
            for xx in range(x-size, x+size+1):
                rows[yy][xx] = '#'
        pave(x, y+1)

    if ZONES[z]['id'] == 'maple_wood':
        town_map.wood_line(rows)
    if z == TOWN and not own_shape:
        carve(rows, 49, 6, 2, 2, 51, 6, 'T')
    for nook in ZONES[z].get('nooks', ()):
        carve(rows, *nook)
    map_detail.apply(ZONES[z]['id'], rows)

    reached = {(32, 24)}
    todo = deque(reached)
    while todo:
        for x, y in neighbours(*todo.popleft()):
            if (x, y) not in reached and rows[y][x] in PASSABLE:
                reached.add((x, y))
                todo.append((x, y))
    for gate in GATES[z]:
        if (gate['x'], gate['y']) not in reached:
            raise ValueError((z, gate))
    sites, own_quiet = [], maps.quiet(ZONES[z]['id'])
    for y, row in enumerate(rows):
        for x, kind in enumerate(row):
            if kind in PASSABLE and (x, y) not in reached:
                row[x] = 'R'
            elif kind in '.,':
                if own_quiet and own_quiet(x, y):
                    continue
                if z == TOWN and (in_square(x, y) or x in MEADOW_COLUMNS and y in MEADOW_ROWS):
                    continue
                if (ZONES[z].get('layout') == 'village' and BAY_VILLAGE[0] <= x <= BAY_VILLAGE[2]
                    and BAY_VILLAGE[1] <= y <= BAY_VILLAGE[3]+3):
                    continue
                if ZONES[z].get('layout') == 'gorge' and north_map.quiet(x, y):
                    continue
                sites.append(center(x, y))
    return dict(rows=[''.join(r) for r in rows], buildings=buildings, gates=GATES[z],
                fences=maps.fences(ZONES[z]['id']) if own_shape else FENCES if z == TOWN else []), sites
