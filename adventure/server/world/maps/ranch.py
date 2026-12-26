"""The ranch: a hill farm where the wind never stops. The farmyard is in the middle; dirt lanes
between dry stone walls and wattle fences lead to paddocks that each have a use. Two banks climb to
the Wind gym on the hill top in the north, and in the east the ground turns wet towards the lake.

Cells of the districts: hay meadow (3..13, 4..14), hill with the gym (17..29, 4..11), cheese terrace
(34..48, 4..14), orchard and vegetables (49..60, 4..16), night fold (14..19, 16..21), crossing with
the old dog (13, 25), yard (21..35, 21..27), herb garden (40..46, 24..27), pond (48..56, 29..34),
grazing paddock (8..18, 30..42), riding paddock (20..29, 31..42), lambs (37..48, 34..42).
"""
from math import hypot, sin

from i18n import say
from world import ranch_flock
from world.zones import HEIGHT, WIDTH



def curve(points):
    """A smooth line through points, sampled about three times per cell."""
    p, out = [points[0], *points, points[-1]], []
    for a, b, c, d in zip(p, p[1:], p[2:], p[3:]):
        n = max(2, round(hypot(c[0]-b[0], c[1]-b[1])*3))
        for i in range(n):
            t = i/n
            out.append(tuple(round((2*v+(w-u)*t+(2*u-5*v+4*w-x)*t*t+(3*v-u-3*w+x)*t**3)/2, 2)
                             for u, v, w, x in zip(a, b, c, d)))
    return [*out, tuple(points[-1])]


# Lanes trodden into the ground: points, and half the width in cells at both ends. In between the
# width swells and shrinks, see shape(). Carts use the first four and leave ruts.
LANES = [
    ([(2, 24), (7, 23.7), (11, 24.8), (15.4, 24.7), (19, 23.7), (22, 23.4)], 1.4, 1.4),  # west
    ([(34, 22.7), (38, 21.2), (42, 20.5), (46, 20.7), (50, 22.8), (54, 24.2), (58, 23.7), (62, 24)], 1.35, 1.35),
    ([(31, 26), (31, 30), (31.5, 34), (32.7, 38), (32.2, 43)], 1.35, 1.3),  # south, the drove road to the coast
    ([(31, 21), (31.9, 17), (31.5, 13), (31, 9.5), (32.4, 6), (32, 3)], 1.25, 1.2),  # north to the mine
    ([(22.6, 22), (23.3, 18.5), (23, 15), (23, 12)], 1.2, 1.2),              # up to the gym
    ([(9.6, 24), (9, 22.4), (9, 21)], 1.3, .8),                              # wool shed
    ([(15.5, 21), (15.7, 25), (15.2, 29), (14.8, 32), (13.6, 34)], 1.1, .8),  # the way of the flock
    ([(32, 14), (35, 13.4), (39, 14), (42, 13.5), (43.4, 13.2)], 1, .7),     # cheese house
    ([(38.6, 14), (39, 16.4), (38.3, 19), (39, 21)], .75, 1),                # and down the steps to the road
    ([(32, 28.4), (35, 28.8), (37.6, 28.5)], 1.1, .9),                       # herbalist
    ([(53.4, 24), (54, 22.6), (54, 21)], 1.3, .8),                           # dog house
]
# Where people only walk the grass is just worn; these lines begin where a lane ends and fade out.
PATHS = [
    [(33, 38), (36, 39.4), (38.6, 39), (41, 39.6), (43.4, 38), (45, 36.6)], [(37, 39.4), (38.4, 41), (40, 41.4)],
    [(4.6, 23), (3.8, 19.6), (5.2, 15.6), (7, 11.4), (8.6, 8.8), (12, 7)],
    [(48.6, 21.6), (50.2, 19), (49.8, 16), (52, 12.6), (55.6, 12.8), (56.6, 9), (56.4, 6.6)],
    [(13.6, 34), (13, 37.6), (13.6, 40), (15.4, 41.4)], [(23.6, 13.6), (25.6, 14.4), (28.4, 14.2)],
    [(37.6, 28.6), (40, 28.8), (42, 28.4), (45, 30), (47, 31)], [(12, 25.6), (11.4, 27), (8, 27.6), (5.4, 28)],
    [(15.6, 20.6), (16, 19), (17.6, 18)], [(43.4, 13.2), (45, 13.6), (47, 13.2)],
    [(59.6, 24.8), (58.6, 27.4), (59.6, 31), (58.4, 35.6), (56, 38.4), (54, 40.4)],
    [(49, 37), (51, 38.8), (54, 40.4)], [(31.6, 35), (33.4, 35.6), (34.4, 36.6)],
    [(17.4, 26), (18.6, 27.4), (20, 28)],
]
YARD = (28, 24, 7.6, 3.4)  # centre and half axes
COURT = (23, 11, 3.9, .9)
# Behind a house the row that its roof covers is closed too: (y, x, x). See SOLID for the sheds.
ROOFS = [(17, 7, 11), (17, 25, 29), (9, 40, 44), (17, 53, 55), (24, 35, 39),
         (27, 20, 20), (27, 22, 25)]  # the stable; a post stands between
VIEW = (0, 29, 6, 47)  # left, top, right, bottom
POND = (52.4, 31.4, 4.3, 2.7)
YARD_ROSE = (29.2, 24.7, 1.9)  # laid into the cobbles: centre and radius
RING = (25, 36.2, 2.8, 2.1)  # sand round the post of the riding paddock
POOL = (57.6, 41.6, 2.7, 1.25)  # ankle-deep water where the ducks come ashore
# Trees inside the map, besides the edge of the wood.
TREES = [
    # what is left of the old hedge in the hay meadow
    (3, 8), (4, 8), (5, 8), (6, 8), (7, 8), (3, 9),
    # shelter belts at the ends of the hill
    (14, 4), (14, 5), (15, 4), (15, 5), (14, 7), (14, 8), (15, 10), (14, 11), (14, 13), (15, 7),
    (49, 14), (48, 4), (48, 6), (47, 7), (48, 9), (49, 8), (48, 11), (35, 4), (36, 4), (40, 5),
    # between yard and lambs, by the pond and along the southern edge
    (35, 31), (61, 29), (61, 33), (60, 41), (60, 37),
    (34, 43), (29, 44), (27, 43), (30, 44), (37, 17), (59, 18), (60, 19), (60, 20), (60, 21),
]
ROCKS = [(28, 4), (29, 3), (35, 5), (34, 3), (29, 5), (30, 3), (36, 6), (16, 9), (61, 22),
         (48, 36), (48, 38)]
# Tall grass where no scythe and no sheep goes: centre and half axes.
THICKETS = [(10, 12.5, 3.2, 1.6), (11.5, 5.5, 1.8, 1.8), (45, 6, 2, 1.6), (37, 19, 1.4, 1), (57.5, 35.6, 2.4, 1.6),
            (54, 42.4, 3, 1), (56, 27, 1.6, 1), (27, 6, 1.4, 1.4), (18, 6, 1.4, 1.6)]


def within(x, y, oval, wobble=0):
    cx, cy, a, b = oval
    return ((x-cx)/a)**2+((y-cy)/b)**2 < 1+wobble*sin(x*1.7+y*2.3)


def shape(rows, pave):
    for y in range(HEIGHT):
        for x in range(WIDTH):
            wood = (2+(sin(x*.55)+sin(x*.23+2) > .5) if y < 8 else
                    2+(sin(x*.5+1)+sin(x*.27) > .2)+(sin(x*.31+4) > .8) if y > 39 else 2)
            side = 2+(sin(y*.6)+sin(y*.21+1) > .7)
            edge = min(y, HEIGHT-1-y) < wood or WIDTH-1-x < side
            if edge or y > 43 and abs(x-32) > 3 or x < side and y < VIEW[1]:
                kind = 'T'
            elif any(within(x, y, q, .3) for q in THICKETS):
                kind = ','
            else:
                kind = '.'
            rows[y][x] = kind
    for x, y in TREES:
        rows[y][x] = 'T'
    for x, y in ROCKS:
        rows[y][x] = 'R'
    for y in range(26, 37):
        for x in range(46, 59):
            if within(x, y, POND):
                rows[y][x] = '~'
    for y in range(3, HEIGHT-3):
        for x in range(2, WIDTH-2):
            if within(x, y, YARD, .05) or within(x, y, COURT):
                rows[y][x] = '='
    for n, (points, start, end) in enumerate(LANES):
        line = curve(points)
        for i, (u, v) in enumerate(line):
            half = (start+(end-start)*i/len(line))*(1+.13*sin(i*.47+n*2)+.07*sin(i*1.13+n))
            for y in range(max(3, int(v-2)), min(HEIGHT-3, int(v+3))):
                for x in range(max(2, int(u-2)), min(WIDTH-2, int(u+3))):
                    if hypot(x-u, y-v) < half:
                        rows[y][x] = '='
    # The roads that are not open from the beginning leave between two rocks and between two trees, where
    # one gate closes each of them (ROAD_ENDS in zones.py). Behind it only the road goes on into the wood.
    for x in range(26, 39):
        rows[1][x] = rows[2][x] = '=' if x == 32 else 'T'
    for x in (28, 29, 30, 31, 33, 34, 35):
        rows[43][x] = rows[44][x] = rows[45][x] = 'T'
    rows[3][31] = rows[3][33] = 'R'
    # The barn of the gym is higher than its cells: nobody walks about behind its roof.
    for y in (5, 6, 7):
        rows[y][20:27] = '#'*7
    for y, x0, x1 in ROOFS:
        rows[y][x0:x1+1] = '#'*(x1-x0+1)
    # In the south-west the hill drops to the windmill meadow: a view, not ground to walk on.
    for y in range(VIEW[1], VIEW[3]+1):
        rows[y][VIEW[0]:VIEW[2]+1] = '#'*(VIEW[2]-VIEW[0]+1)


def quiet(x, y):
    """No wild creatures where people and sheep are, nor on the last stretch of the road east."""
    return (20 <= x <= 47 and 19 <= y <= 33 or 11 <= x <= 20 and 15 <= y <= 30
            or 16 <= x <= 30 and 7 <= y <= 15 or 36 <= x <= 49 and 33 <= y <= 43
            or 3 <= x <= 19 and 27 <= y <= 43 or 40 <= x <= 48 and 9 <= y <= 17
            or x >= 50 and 21 <= y <= 28
            or 33 <= x <= 36 and 33 <= y <= 38)  # at the sheepwash one would seem to stand in the water


def wall(kind, x0, x1, y):
    """A wall or fence from west to east, one prop per cell. Variants 3 and 4 are its ends."""
    return [(kind, x, y, 3 if x == x0 else 4 if x == x1 else x % 3) for x in range(x0, x1+1)]


def bank(x0, x1, y, open_ends=''):
    """The face of a terrace. An open end ('w', 'e') sinks into the slope over two cells (5, 6 and
    7, 8); the others (3, 4) stop at steps."""
    ends = {x0: 3, x1: 4}
    if 'w' in open_ends:
        ends.update({x0: 5, x0+1: 6})
    if 'e' in open_ends:
        ends.update({x1-1: 7, x1: 8})
    return [('bank', x, y, ends.get(x, x % 3)) for x in range(x0, x1+1)]


def woven(*runs):
    """A wattle fence along straight runs (x0, y0, x1, y1). Every piece knows its neighbours, so
    corners meet: 10 plus 1 for east, 2 for west, 4 for north and 8 for south."""
    cells = {(x, y) for a, b, c, d in runs for x in range(a, c+1) for y in range(b, d+1)}
    return [('wattle', x, y, 10+sum(bit for bit, dx, dy in ((1, 1, 0), (2, -1, 0), (4, 0, -1), (8, 0, 1))
                                    if (x+dx, y+dy) in cells)) for x, y in sorted(cells)]


def upright(kind, x, y0, y1, joined=False):
    """The same going south; 5 is the northern end unless it hangs on something above."""
    return [(kind, x, y, 5 if y == y0 and not joined else 6) for y in range(y0, y1+1)]


def rail(x, y, n=3):
    """Red and white: whatever a horse can jump here is painted (steeds.LOW). 1 is the northern end."""
    return [('jumpside', x, y+k, 1 if not k else 2 if k == n-1 else 0) for k in range(n)]


# What one cell of a wall blocks; it stops horses as well. Only the wooden rails can be jumped.
# Behind a shed the cells its roof covers are closed too, or somebody would seem to stand on the shingles.
SOLID = {
    'stonewall': [(0, 0)], 'wattle': [(0, 0)], 'bank': [(0, 0)],
    'jumprail': [(0, 0), (1, 0), (2, 0)], 'jumpside': [(0, 0)], 'ringpole': [(0, 0)],
    'loneoak': [(0, 0), (1, 0)], 'stable': [(x, y) for x in range(6) for y in (-2, -1, 0)],
    'fieldgate': [(0, 0)], 'windbird': [(0, 0)], 'woolheap': [(0, 0), (1, 0)], 'shearing': [(0, 0), (1, 0)],
    'linepost': [(0, 0)], 'milkcans': [(0, 0), (1, 0)], 'yardlamp': [(0, 0)], 'haycart': [(0, 0), (1, 0), (2, 0)],
    'windharp': [(0, 0), (1, 0)], 'feedpost': [(0, 0)], 'churn': [(0, 0)], 'cheeserack': [(0, 0), (1, 0)],
    'cellar': [(0, 0), (1, 0)], 'hayrack': [(0, 0), (1, 0)], 'appletree': [(0, 0)], 'herbbed': [(0, 0), (1, 0)],
    'herbtable': [(0, 0)], 'leanto': [(x, y) for x in range(3) for y in (-1, 0)], 'bedshed': [(x, y) for x in range(3) for y in (-1, 0)], 'bottles': [(0, 0)], 'kitetree': [(0, 0)],
    'kennel': [(0, 0)], 'milestone': [(0, 0)], 'trough': [(0, 0), (1, 0)], 'vegetables': [(0, 0), (1, 0)],
    'willow': [(0, 0)], 'reeds': [(0, 0)], 'sheepwash': [(0, 0), (1, 0), (0, -1), (1, -1)],
    'clamp': [(0, 0), (1, 0)], 'hurdles': [(0, 0)], 'reedbench': [(0, 0), (1, 0)], 'stook': [(0, 0)],
    'napstack': [(0, 0), (1, 0)], 'haycock': [(0, 0)], 'lambstep': [(0, 0), (1, 0)],
    'duckhouse': [(0, 0), (1, 0)], 'fleeces': [(0, 0), (1, 0)], 'punt': [(0, 0), (1, 0)], 'windpump': [(0, 0)],
}
SIZE = {'gym_wind': 4, 'ranch_wool': 2, 'ranch_herder': 2, 'ranch_herbs': 2, 'ranch_dog': 2, 'ranch_cheese': 2}

BANKS = [*bank(13, 21, 15, 'w'), *bank(25, 29, 15, 'e'), *bank(34, 37, 15, 'w'), *bank(40, 42, 15),
         *bank(45, 48, 15, 'e'), *bank(16, 21, 12, 'w'), *bank(25, 30, 12, 'e')]

PROPS = [
    # ---- The hill: two banks with steps, the gym on top ----
    *BANKS, ('cellar', 43, 15),
    ('windharp', 27, 13), ('windbird', 19, 14, 1), ('windbird', 21, 13, 0), ('windbird', 25, 14, 2),
    ('chimepost', 17, 11, 0), ('chimepost', 29, 11, 1),
    # ---- Night fold and shearing, under the hill ----
    *upright('stonewall', 13, 16, 21), *wall('stonewall', 13, 14, 22), *wall('stonewall', 17, 20, 22),
    *upright('stonewall', 20, 16, 21), ('fieldgate', 17, 21), ('woolheap', 17, 17), ('shearing', 14, 17),
    ('fleeces', 5, 19), ('milestone', 11, 22),
    # ---- The crossing and the long view ----
    ('linepost', 17, 27, 0), ('linepost', 21, 27, 1), ('woolline', 17, 27), ('valleylights', 0, 29), ('lakerope', 61, 23), ('loneoak', 8, 42),
    ('stonewall', 7, 29, 3), ('jumprail', 8, 29), *wall('stonewall', 11, 13, 29),
    *wall('stonewall', 17, 19, 29), ('fieldgate', 13, 30, 1),
    # ---- Grazing paddock ----
    *upright('stonewall', 7, 30, 42, True), *wall('stonewall', 7, 18, 43),
    *upright('stonewall', 19, 30, 32, True), *rail(19, 33), *upright('stonewall', 19, 36, 36, True),
    *upright('stonewall', 19, 41, 43), ('feedpost', 18, 31), ('trough', 16, 42), ('hayrack', 15, 39),
    # ---- Yard, stable and riding paddock ----
    ('stable', 20, 30), ('yardlamp', 34, 27), ('milkcans', 33, 20), ('haycart', 27, 29),
    ('jumprail', 21, 39), *rail(29, 40),
    ('windbird', 29, 36, 1), ('ringpole', 25, 36),
    # ---- Along the drove road: where the flocks are washed, and the turnips for the winter ----
    ('sheepwash', 34, 35), ('clamp', 29, 38), ('hurdles', 35, 41),
    # ---- Bees between the herbs and the lambs ----
    ('hive', 37, 31, 0), ('hive', 42, 31, 1),
    # ---- Lambs ----
    *woven((36, 33, 48, 33), (36, 33, 36, 35), (48, 33, 48, 35)), *rail(36, 36),
    *woven((36, 43, 48, 43), (36, 41, 36, 43), (48, 39, 48, 43)),  # rocks and a boulder (field_skills 12) fill the hole
    ('bottles', 45, 35), ('trough', 38, 42), ('leanto', 45, 40), ('lambstep', 41, 41),
    # ---- Herb garden and the straw bed of the old sheep ----
    *woven((40, 23, 45, 23)),
    ('herbbed', 41, 24, 0), ('basket', 43, 24), ('herbbed', 44, 24, 1), ('herbtable', 41, 27), ('bedshed', 43, 27),
    # ---- Cheese terrace and mine road ----
    ('windpump', 38, 7), ('trough', 40, 8), ('churn', 46, 12), ('cheeserack', 37, 11), ('milkcans', 38, 10), ('windbird', 34, 12, 3),
    # ---- Hay meadow ----
    ('hayrack', 5, 6), ('hayrack', 9, 5), ('hayrack', 11, 10), ('hayroll', 8, 13), ('hayroll', 11, 14),
    ('haycock', 11, 7), ('napstack', 3, 13),
    # ---- Orchard corner and vegetables ----
    ('appletree', 51, 6, 0), ('appletree', 55, 5, 1), ('appletree', 59, 6, 2), ('appletree', 51, 10, 1),
    ('appletree', 59, 14, 0), ('appletree', 54, 14, 2),
    ('vegetables', 53, 8, 0), ('vegetables', 58, 9, 1), ('vegetables', 53, 11, 1), ('vegetables', 58, 11, 0),
    ('hive', 50, 13, 0), ('ladder', 52, 7), ('basket', 57, 7), ('windbird', 48, 17, 2),
    # ---- Dog house ----
    ('kennel', 58, 20), ('jumprail', 44, 18),
    # ---- Pond and the wet way to the lake ----
    # Whatever is tall grows south of the water, so nobody can stand behind it; 3 and 4 are short.
    ('kitetree', 57, 30), ('willow', 51, 35), ('punt', 55, 35),
    ('reeds', 49, 34, 1), ('reeds', 50, 34, 2), ('reeds', 51, 34, 0), ('reeds', 54, 34, 1), ('reeds', 53, 35, 2),
    ('reeds', 50, 29, 3), ('reeds', 55, 28, 4), ('reeds', 53, 27, 3), ('reeds', 61, 26, 4), ('reeds', 57, 26, 3),
    ('reeds', 59, 34, 4), ('reeds', 60, 35, 1),
    # ---- Reed cutting: thatch for every roof of the farm, and a house for the ducks ----
    ('reedbench', 54, 39), ('stook', 51, 39, 0), ('stook', 52, 41, 2), ('stook', 56, 37, 1),
    ('duckhouse', 58, 39), ('reeds', 60, 43, 0), ('reeds', 59, 42, 2), ('reeds', 61, 40, 1), ('reeds', 49, 42, 3),
]

DECALS = [
    ('fray', 2, 3, 62, 44), *(('footpath', 2, 3, 62, 44, curve(p)[::2]) for p in PATHS),
    ('hillside', 13, 3, 49, 15), ('terrace', 12, 9, 51, 17, [(k[1], k[2]) for k in BANKS]+[(43, 15), (44, 15)]), ('hillsteps', 22, 15, 24, 15), ('hillsteps', 22, 12, 24, 12),
    ('hillsteps', 38, 15, 39, 15), ('hillramp', 30, 15, 33, 15),
    ('hoofs', 2, 21, 62, 26), ('hoofs', 13, 26, 17, 34), ('hoofs', 29, 28, 34, 43), ('hoofs', 30, 3, 34, 20),
    *(('ruts', 2, 3, 62, 44, curve(p)[::2]) for p, *_ in LANES[:4]),
    ('cobbles', 21, 21, 35, 27), ('cobbles', 19, 10, 27, 11), ('windrose', 26, 22, 32, 27, YARD_ROSE),
    ('cropped', 8, 30, 18, 42), ('cropped', 14, 16, 19, 21), ('cropped', 37, 34, 48, 42),
    ('strawbed', 14, 16, 19, 21), ('strawbed', 43, 28, 48, 31), ('strawbed', 44, 40, 47, 41), ('strawbed', 20, 31, 26, 32),
    ('swaths', 3, 4, 13, 14), ('tracks', 20, 31, 29, 42), ('arena', 21, 33, 28, 41, RING),
    ('herbsoil', 41, 24, 46, 26), ('furrows', 53, 8, 59, 12), ('petals', 49, 4, 61, 16),
    ('daisies', 34, 5, 48, 14), ('daisies', 34, 16, 48, 20), ('daisies', 24, 13, 30, 14), ('daisies', 34, 30, 43, 32), ('daisies', 3, 10, 6, 14), ('daisies', 9, 6, 13, 8), ('daisies', 40, 39, 44, 42),
    ('marsh', 47, 25, 62, 45), ('stubble', 50, 37, 60, 42), ('reedpool', 54, 39, 61, 44, POOL), ('valley', *VIEW),
]

# `work` is where the hands are while something is done: pixels from the middle of `at`, and the way to
# look, for each of the two; ranch_motion.js draws the arms. `hours` are words for a part of the day.
def bucket_words(minutes):
    """The bucket speaks by the sheep that can hear it; None (`turns`) when all eleven come."""
    n, evening = ranch_flock.grazing(minutes), minutes > 720
    if n == ranch_flock.COUNT:
        return None
    if n:
        return (say('哗啦。{n} 只羊跑了过来，别的已经走在回家的路上了。' if evening else
                    '哗啦。{n} 只羊跑了过来，别的还在来的路上。', n=n),)
    if ranch_flock.on_the_way(minutes):
        return ('哗啦。羊回头看了看，接着往家走。' if evening else '哗啦。羊刚出圈，还没走到呢。再等一等。',)
    return '哗啦。羊都回家了，只有风来听。', '桶底还有几颗豆子，留给明早第一只。'


PLAY = [
    dict(id='ranch_wall', at=(12, 28), do='seat', verb='坐下', name='矮墙',
         seats=[(-12, 14, 'sit', 0, 36), (12, 14, 'sit', 0, 36)],
         hours=[(17, ranch_flock.HOME/60, '羊排着队，从你们旁边回家去了。一只，又一只。')],
         lines=dict(day='石头晒得暖暖的，坐着正好。脚在墙这边一晃一晃。',
                    night='羊都回棚了。风还在，草一层一层地响。', rain='雨落在石头上，一颗一颗的。')),
    dict(id='ranch_view', at=(5, 28), wide=(-1, 1), do='look', verb='看看', name='山下', face=1, eye=(3, 30),
         work=[(-13, 9, 1), (13, 9, 1)], hold=5.9,
         lines=dict(day='山下的风车只有指甲盖那么大，还在转。', night='山下亮着几点灯。哪一盏是小穗的磨坊呢？',
                    rain='山下白茫茫的，风车藏进雨里了。')),
    dict(id='ranch_wool', at=(17, 18), do='seat', verb='跳进去', name='羊毛堆',
         seats=[(-2, -12, 'recline', 0, -14), (24, -12, 'recline', 0, -14)],
         lines=dict(day='噗。整个人都陷进去了，只剩脑袋在外面。', night='羊毛里还留着白天的太阳。',
                    rain='噗。外面一层有点潮，往里钻，还是暖烘烘的。')),
    dict(id='ranch_line', at=(19, 28), wide=(-1, 2), do='build', verb='挂一团', name='晒毛绳', top=5,
         work=[(-14, -11, 6), (50, -11, 2)],
         steps=('挂上一团。风一吹，它自己转了个圈。', '第二团，夹紧一点。', '第三团。衣服上也沾了一团。',
                '第四团，滴了你一鞋水。', '挂满了！一整排小云，全往东边飘。'),
         full='绳子挂满了。靠边那团已经干了。',
         full_rain='绳子挂满了，一团一团都在滴水。没关系，雨停了接着晒。'),
    dict(id='ranch_bucket', at=(17, 32), wide=(-1, 1), do='try', verb='摇一摇', name='食桶',
         work=[(-4, -8, 6), (24, 18, 2)], first=True,
         turns=('哗啦哗啦。十一只羊同时抬起了头。', '哗啦。来了来了，全来了！', '桶里就剩一把了，它们还是都来了。'),
         pair='一人摇桶，一人撒豆子。羊把你们围在了中间。',
         words=bucket_words),
    dict(id='ranch_harp', at=(27, 14), wide=(0, 1), do='try', verb='拨一下', name='风琴架',
         work=[(-12, -11, 6), (38, -11, 2)],
         turns=('嗡……风接着往下弹。', '叮。这一声让风拖得好长。', '你弹一下，风回一下。'),
         pair='你们俩一高一低，风在中间唱了一段。'),
    dict(id='ranch_churn', at=(46, 13), wide=(-1, 1), do='build', verb='捣一捣', name='黄油桶', top=5,
         work=[(-17, -22, 6), (17, -22, 2)],
         steps=('咕咚。里头全是水声。', '咕咚咕咚。胳膊有点酸。', '变稠了！听声音就知道。', '沉甸甸的，快好了。',
                '好了！一块圆圆的黄油，团嫂准你先舔勺子。'),
         full='今天的黄油做好了，盖着布呢。明天再来捣。'),
    dict(id='ranch_cheese', at=(43, 16), wide=(-1, 0), do='try', verb='敲一敲', name='奶酪窖',
         work=[(-5, -7, 4), (29, -7, 4)],
         turns=('咚。声音闷闷的，还没熟。', '咚咚。这块也没熟。', '噔！脆的。这块可以吃了。', '……里面也敲了两下？'),
         pair='你敲一下，对面敲一下。窖里嗡嗡响了好一会儿。'),
    dict(id='ranch_herbs', at=(41, 28), wide=(-1, 1), do='try', verb='闻一闻', name='草药架',
         work=[(-25, -13, 6), (26, -13, 2)],
         turns=('薄荷。鼻子一下子凉到了脑门。', '薰衣草。眼皮有点沉……', '这个是……阿嚏！'),
         pair='你们俩同时打了个喷嚏。'),
    dict(id='ranch_bottle', at=(45, 36), wide=(-1, 1), do='try', verb='喂奶', name='奶瓶架',
         work=[(-15, 0, 2), (15, 0, 6)], hold=5.9, face=0,
         turns=('三只小羊一起冲过来，尾巴甩成了小风车。', '咕嘟咕嘟，一眨眼就见底了。', '喝饱了还不走，又拱了拱你。'),
         pair='一人喂一只，还有一只在中间急得直转圈。',
         # (the hours in which web/maps/ranch_flock.js has them asleep; nobody kneels down with a bottle then)
         still=True, hours=[(18.2, 5.8, ('小羊挤在草堆里睡着了。明天再喂吧。', '嘘。最小的那只在梦里咂了咂嘴。'))]),
    dict(id='ranch_stones', at=(47, 31), wide=(-1, 0), do='try', verb='打水漂', name='小石片',
         work=[(9, -13, 6), (-13, 14, 6)], first=True, face=6,
         after=(1.7, 1, 2.1, 1.3, 2.7, 1.9),  # when the last hop is over, HOPS in ranch_motion.js
         turns=('一、二、三。三下！', '扑通。一下。', '一、二、三、四、五！五下！', '两下。水里有谁吐了个泡泡。',
                '七下！！快到对岸了！', '四下，不赖。'),
         turns_rain=('三下。水面全是雨点的圈圈，分不清哪几个是你的。', '扑通。一下。', '五下！！雨都没它跳得快。',
                     '两下。剩下的全是雨点跳的。', '七下！！连雨点都让开了。', '四下，还不赖。'),
         pair='两块石片一前一后，跳成了两串圈圈。'),
    dict(id='ranch_reeds', at=(54, 40), wide=(0, 1), do='build', verb='扎一捆', name='芦苇', top=5,
         work=[(-14, 2, 6), (38, 2, 2)],
         steps=('沙沙沙。第一捆有点松，凑合。', '第二捆。绳子要绕两圈。', '第三捆。里面掉出来一只小青蛙。',
                '第四捆，扎得像模像样了。', '五捆齐了！够补羊毛棚漏雨的那一角。'),
         full='今天的芦苇都扎好了。风一吹，沙沙的。'),
    dict(id='ranch_hay', at=(11, 8), wide=(-1, 1), do='build', verb='耙一耙', name='干草', top=5,
         work=[(-25, -11, 6), (25, -11, 2)],
         steps=('耙拢第一把。草香扑了一脸。', '第二把。里面滚出一只迷路的手套。', '第三把，堆起来了！',
                '第四把。阿嚏！又吹散了一点。', '五把齐了！插上小风车，这堆就算你们的。'),
         full='小风车呼呼地转。这堆草，小羊今晚就吃得上。',
         full_rain='草堆盖上了油布，小风车淋着雨，还在转。'),
    dict(id='ranch_boots', at=(3, 14), wide=(0, 1), do='try', verb='逗一逗', name='草堆里的靴子',
         work=[(-8, -11, 6), (31, -11, 2)],
         turns=('靴子缩回去，又伸了出来。', '草堆里有人嘟囔，「再晒五分钟……」', '呼噜停了一下，接着又响了。'),
         turns_rain=('雨打在草堆上，沙沙的。靴子往里缩了缩，呼噜照打。', '草堆里有人嘟囔，「是谁在浇花……」'),
         pair='两只靴子一起缩了回去。草堆笑得直掉草。',
         hours=[(19, 5, ('靴子还在，旁边多了一盏小灯。谁给他留的呀。',))]),
    # Closed roads: only there while the way is shut.
    dict(id='ranch_north', at=(32, 4), wide=(-1, 1), do='look', verb='看看', name='关着的栅栏',
         until='moonview_cave',
         lines=dict(day='栅栏闩着。山上的井道还没通，风倒是从缝里挤过去了。', night='栅栏后面黑黑的，风从山上下来，凉凉的。')),
    dict(id='ranch_south', at=(32, 42), wide=(-1, 1), do='look', verb='看看', name='关着的栅栏', face=0,
         until='white_sand',
         lines=dict(day='栅栏闩着，上面挂了一只羊铃。等羊群要去海边了，才会打开。', night='羊铃轻轻响了一下。去海边的路，还在睡觉。')),
    dict(id='ranch_east', at=(60, 24), wide=(0, 0), do='look', verb='看看', name='拦路的绳子', face=6,
         until='starfall_lake',
         lines=dict(day='绳上挂着块木片，「芦苇径水深，先别走」。再过去全是芦苇，看不见路。',
                    night='布条在风里轻轻地拍。绳子那头黑乎乎的，只听见芦苇响。',
                    rain='绳上挂着块木片，「芦苇径水深，先别走」。这么大的雨，水更深了。')),
    # Things people walk up to: a word each.
    dict(id='ranch_milestone', at=(11, 23), wide=(-1, 1), do='look', verb='看看', name='石头路标',
         lines=dict(day='石头上刻着一个箭头，「牧风道馆，往东走，看见台阶往上」。底下还有一行小字，「别跟着羊走，它们不去」。',
                    night='石头凉凉的，箭头还看得清。「牧风道馆，往东走，看见台阶往上。」')),
    dict(id='ranch_hive', at=(42, 32), wide=(-1, 1), do='look', verb='听一听', name='蜂箱',
         lines=dict(day='嗡嗡嗡。蜜蜂刚从草药地回来，腿上沾着两团黄粉。', night='蜜蜂都睡了，蜂箱里还有一点点响，像谁在小声哼歌。',
                    rain='蜜蜂全在家，挤得嗡嗡的。')),
    dict(id='ranch_wash', at=(34, 36), wide=(-1, 1), do='look', verb='看看', name='洗羊池',
         lines=dict(day='水凉凉的。底下沉着一层细细的羊毛。', night='池子里有一个月亮，风一吹，它就散了。',
                    rain='雨点在池子里跳来跳去，也算给它洗了个澡。')),
    dict(id='ranch_kennel', at=(58, 21), wide=(0, 1), do='look', verb='看看', name='狗窝',
         lines=dict(day='垫子拍得松松的，上面一根狗毛也没有。', night='窝里黑黑的，没有谁在睡。')),
    dict(id='ranch_pump', at=(38, 8), wide=(-1, 0), do='look', verb='看看', name='抽水风车',
         lines=dict(day='风车转几圈，水槽里就咕嘟一声。', night='看不清叶片，只听见它吱呀吱呀，水还在咕嘟。')),
]
