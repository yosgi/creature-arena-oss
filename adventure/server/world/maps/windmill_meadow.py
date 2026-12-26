"""Windmill Meadow: one farm between the harbour and the ranch.

One line of water ties it together: a sluice lets the river into a ditch that waters the fields,
fills the pond and runs back to the river as a brook. One road carries the farm: from the harbour
past the mill and over the bridge to the ranch. The others join it one after the other. Fields are
large rough shapes (FIELDS) from which roads, water, paths and clearings are taken away with a
margin, so that their edges follow them. ',' is standing grain and nothing else here;
web/maps/windmill_meadow_fields.js applies the same rule to every pixel.
"""
from math import hypot, sin

from world.zones import HEIGHT, WIDTH

# Cart tracks as points in cells; everything within the half width becomes road.
TRACKS = {
    'main': [(32, 42), (31.8, 38.6), (30.7, 35.4), (30.4, 32.4), (31.8, 29.8), (34.6, 27.6), (37.8, 25.6), (41, 25),
             (45.5, 25), (49, 24.2), (52, 23.5), (61, 23.5)],
    'west': [(3, 24), (7, 24.2), (12, 22.9), (17, 22.9), (21.4, 24.4), (25, 27.2), (28.2, 29.4), (31, 30.6)],
    'north': [(32, 4), (31, 8), (29.8, 12), (30.2, 16), (31.9, 19.6), (33, 22.6), (33.4, 25), (34.2, 27.8)],
    'mill': [(36, 20.4), (35.4, 22), (33.2, 23.4)],
    'ferry': [(39.6, 25.6), (41.4, 28.4), (43.6, 31.6), (47, 33)],
}
WIDE = {'mill': .75, 'ferry': .75}
# Drawn on under the trees at the border, so that no road simply ends.
BEYOND = {'west': [(-1, 24)], 'north': [(32.6, -1)], 'main': [(32.4, 49)]}
ONWARD = {'main': [(65, 23.5)]}

# Footpaths: people have to get to their work somehow. No grain stands on them.
PATHS = [
    # to the kites, and along the ditch
    [(30.4, 10), (27, 8.8), (22, 6.8), (18, 7.4), (13.4, 9.2), (9.4, 9.8), (8.6, 9.4)],
    [(29, 12.8), (25.6, 13.4), (22, 13.1), (18, 13.5), (15, 13), (13, 10), (12.6, 9.4)],
    # to the scarecrow; over the wall to the swings; what everybody walks to the mill
    [(8, 18.6), (8.2, 20.8), (7, 23)],
    [(21, 23.4), (21, 21), (21.4, 19.8), (23.4, 18.6), (26, 18.2), (28.6, 18.4), (31, 18.6)],
    [(22.6, 24.6), (25.4, 23.4), (28.6, 22.6), (32, 21.8)],
    # bees, picnic, pond, pumpkins, vegetables
    [(6.4, 24.6), (4.4, 28), (4.2, 32), (6, 34.8), (9, 34.6), (12.4, 32.6), (13, 30.9), (15, 30.7), (16.2, 33), (17.4, 36), (18.6, 38)],
    [(6, 34.8), (5.4, 37.4), (6.6, 41.2), (10.6, 41.4), (14, 41.2), (20.6, 41.2)],
    [(18.6, 38), (20.6, 38.4), (20.6, 43.4)], [(20.6, 41.2), (26, 41), (31, 40.6)],
    # past the nest to the ruin; into the harvest; to the sluice; to the pier
    [(48, 24.4), (47.8, 20.6), (47.9, 16.4), (49.4, 13.6), (50.6, 11), (53.6, 9.6), (57, 9.2)],
    [(48.4, 25), (48.6, 28.6), (50.4, 31), (54, 32), (55, 35.6), (54.2, 37.6), (54.4, 41)],
    [(33.2, 11), (35.6, 12.6), (40, 13)],
    [(34, 28.6), (36, 30), (36.4, 33), (35.6, 36.6), (38.6, 37.4), (42, 38.6), (45, 38)],
]
# Where Snorlax used to sleep, and how it rolled from there to the narrow lane.
NEST = (54, 13.3, 4.5, 2.9)
ROLLED = [(54, 14), (53.4, 17), (53.6, 19.4), (52, 23)]
# Clearings without grain: column, row, half width, half height.
CLEARINGS = [NEST, (57, 7.4, 3, 1.9), (8.4, 9, 2.6, 1.8), (17.8, 35.2, 2.4, 1.7), (36, 30, 1.7, 1.5),
             (16, 13, 1.3, 1), (28, 13, 1.3, 1), (12.4, 18.5, 1.5, 1.4), (53, 10.6, 2.8, 1.2), (55, 21, 7, 1.2), (51, 39, 1.4, 1)]

# Standing grain: crop, outline in cells. Neighbours share their points.
FIELDS = [
    ('wheat', [(13.4, 1), (20, .6), (31.6, .6), (31.4, 14), (22, 13.6), (16.4, 13), (14, 11.4), (14.8, 7), (13.2, 4)]),
    ('barley', [(31, .6), (50, .6), (50, 8), (46, 10), (41, 9.8), (37, 10.8), (34.4, 11.2), (32.6, 10.4), (31.4, 6)]),
    ('wheat', [(2.6, 16.4), (7, 14.6), (11, 14.4), (14.6, 14.8), (13.8, 18), (14, 24), (2, 24.4), (3.2, 20)]),
    ('buckwheat', [(14.6, 23.4), (21.8, 23.6), (23.6, 26.8), (21, 30), (20.4, 33.4), (17.4, 34), (15.8, 33.4), (15.4, 30)]),
    ('wheat', [(21.8, 23.6), (32, 31), (32, 38), (26, 38.6), (22, 38.4), (20.4, 33.4), (21, 30), (23.6, 26.8)]),
    ('flax', [(37, 27), (41, 26), (46.6, 27.6), (50, 32.6), (48, 37), (44, 37.6), (40, 37), (37, 36.4), (36.9, 33), (36.8, 30)]),
    ('wheat', [(48.6, 1), (62, .6), (62.4, 8), (62.4, 21), (56, 20.9), (50, 20.6), (48.6, 19), (48.8, 13), (48.4, 8)]),
    # What is left standing of the harvest.
    ('wheat', [(48, 40.1), (51, 40.2), (53.2, 40.9), (54, 42.6), (56.6, 43.4), (58.4, 45.4), (58, 47), (47, 47), (47, 42)]),
]
STUBBLE = [(48.6, 29.8), (52, 28.6), (58, 29.2), (61.6, 28.4), (62.4, 36), (62, 46), (48, 46), (47.6, 40), (50.6, 35)]
TULIPS = [(5, 26.2), (8.4, 25.2), (12.4, 25.8), (13.6, 28), (13.4, 31), (11, 32.2), (6.6, 31.8), (4.6, 29.4)]
THRESHING = (53.6, 30.6, 3.1, 2.1)  # the roller stands in its groove, straight below


def distance(x, y, line):
    """From a cell to a line of points, in cells."""
    best = 99
    for (a, b), (c, d) in zip(line, line[1:]):
        u, v = c-a, d-b
        k = max(0, min(1, ((x-a)*u+(y-b)*v)/((u*u+v*v) or 1)))
        best = min(best, hypot(x-a-u*k, y-b-v*k))
    return best


def inside(x, y, corners):
    odd = False
    for (a, b), (c, d) in zip(corners, corners[1:]+corners[:1]):
        if (b > y) != (d > y) and x < a+(y-b)*(c-a)/(d-b):
            odd = not odd
    return odd


def rounded(line, closed=False, times=2):
    """The line with its corners cut off, for shapes that nobody drew with a ruler."""
    for _ in range(times):
        cut = [q for (a, b), (c, d) in zip(line, line[1:]+line[:1] if closed else line[1:])
               for q in ((a*.75+c*.25, b*.75+d*.25), (a*.25+c*.75, b*.25+d*.75))]
        line = cut if closed else [line[0], *cut[1:-1], line[-1]]
    return [(round(x, 2), round(y, 2)) for x, y in line]


def river(y):
    """Column of the middle of the river. It keeps its distance from the mill."""
    bend = sin(y*.23)
    return 44+bend*(5 if bend > 0 else 1.2)


def cells(line):
    """The cells a small stream takes, each beside the one before, never only at a corner."""
    out = []
    for (a, b), (c, d) in zip(line, line[1:]):
        n = max(1, int(hypot(c-a, d-b)*8))
        for k in range(n+1):
            x, y = round(a+(c-a)*k/n), round(b+(d-b)*k/n)
            if out and x != out[-1][0] and y != out[-1][1]:
                out.append((x, out[-1][1]))
            if not out or out[-1] != (x, y):
                out.append((x, y))
    return out


# From the river through the sluice, behind the mill, around the oak and down to the pond.
DITCH = cells(rounded([(45, 11), (41, 11), (41, 13.8), (37.6, 14.2), (34.6, 14.1), (31, 14), (28.4, 14), (24.4, 14.1),
                       (21, 14.3), (17.4, 14.6), (15.6, 16.6), (14.2, 19), (15, 22), (14.6, 25), (14, 28), (14.4, 31),
                       (15.2, 33.4), (14, 36), (12, 38)]))
BROOK = cells(rounded([(12, 38.6), (15.6, 38.8), (18.4, 39.9), (21.6, 40), (24.4, 38.8), (27.6, 38.3), (30.6, 38.6),
                       (34, 38.2), (36.8, 39.6), (39.6, 41), (45, 41)]))
# Boards over the ditch and the brook, besides those of the roads.
BOARDS = [(14, 30), (14, 31), (20, 40), (21, 40), (37, 14), (38, 14)]
# Clumps of trees; everything else that grows here was planted.
TREES = [(3, 12), (4, 12), (3, 13), (9, 3), (10, 2), (12, 2), (36, 24), (37, 23), (27, 16), (28, 16), (28, 17),
         (3, 26), (3, 27), (2, 26), (2, 27), (2, 28), (2, 33), (2, 34), (2, 37), (3, 42), (2, 43), (4, 45), (34, 44), (35, 45), (36, 45), (37, 45), (38, 45), (39, 45), (40, 45), (2, 35), (2, 36),
         (46, 19), (46, 20), (56, 21), (56, 27), (59, 28), (60, 27), (61, 28), (48, 37), (49, 36), (60, 45),
         (61, 44), (61, 39)]
# Nobody walks through the vegetables: (row, first, last column).
BEDS = [(42, 14, 19), (43, 14, 19), (42, 22, 27), (43, 22, 27)]

# Lines that grain keeps away from, with the distance in cells.
AWAY = ([(WIDE.get(k, 1.15)+(.95 if k == 'main' else .42), rounded(line)) for k, line in TRACKS.items()]
        + [(1.25, w[::2]+w[-1:]) for w in (DITCH, BROOK)]
        + [(2.95, [(round(river(y), 2), y) for y in range(-1, 50)])]
        + [(.62, rounded(line)) for line in PATHS] + [(1.15, rounded(ROLLED))])
SHAPES = [rounded(corners, closed=True) for _, corners in FIELDS]


def free(x, y):
    """Whether no road, water, path, tree or clearing is in the way of grain."""
    return (all(distance(x, y, line) > away for away, line in AWAY)
            and all(hypot((x-a)/p, (y-b)/q) > 1 for a, b, p, q in CLEARINGS)
            and all(hypot(x-a, y-b) > .9 for a, b in TREES))


def crop_at(x, y):
    """What grows in the middle of this cell, or None."""
    for (crop, _), corners in zip(FIELDS, SHAPES):
        if inside(x, y, corners):
            return crop if free(x, y) else None
    return None


def shape(rows, pave):
    keep = {(x, y): rows[y][x] for y in (2, 3) for x in (2, 3, 4)}  # the corner behind the small tree
    for y in range(2, HEIGHT-2):
        for x in range(2, WIDTH-2):
            rows[y][x] = '~' if abs(x-river(y)) < 2.2 else '.'
    for (x, y), char in keep.items():
        rows[y][x] = char
    for y in range(36, 42):
        for x in range(7, 15):
            if ((x-10.8)/3.5)**2+((y-38.4)/2)**2 <= 1:
                rows[y][x] = '~'
    for x, y in DITCH+BROOK:
        rows[y][x] = '~'
    for x, y in TREES:
        rows[y][x] = 'T'
    for name, line in TRACKS.items():
        for y in range(3, HEIGHT-3):
            for x in range(2, WIDTH-2):
                if distance(x, y, line) <= WIDE.get(name, 1.15):
                    pave(x, y)
    # The lane to the ranch is two cells wide, between a wall and a hedge.
    for x in range(53, 62):
        for y in (22, 25, 26):
            rows[y][x] = '.'
        for y in (23, 24):
            rows[y][x] = '='
    for x, y in BOARDS:
        if rows[y][x] == '~':
            rows[y][x] = '+'
    for y in range(2, HEIGHT-2):
        for x in range(2, WIDTH-2):
            if rows[y][x] == '.' and crop_at(x, y):
                rows[y][x] = ','


def quiet(x, y):
    """Nothing wild appears where there is something to do, at the mill or around the sleeper."""
    return (33 <= x <= 40 and 15 <= y <= 22 or 50 <= x <= 61 and 20 <= y <= 29
            or any(max(abs(x-p['at'][0]), abs(y-p['at'][1])) <= 4 for p in PLAY))


def row(kind, x0, x1, y):
    """One piece per cell; the variant says which end it is (1 first, 2 last, 0 between)
    and which of four variations."""
    return [(kind, x, y, (1 if x == x0 else 2 if x == x1 else 0)+3*(x*7 % 4)) for x in range(x0, x1+1)]


def along(line, start, gap, n, off):
    """n points beside a road, `gap` cells apart, `off` cells to the right of who walks it."""
    out, left = [], start
    for (a, b), (c, d) in zip(line, line[1:]):
        size = hypot(c-a, d-b)
        while left <= size and len(out) < n:
            k = left/size
            out.append((round(a+(c-a)*k-(d-b)/size*off, 2), round(b+(d-b)*k+(c-a)/size*off, 2)))
            left += gap
        left -= size
    return out


# Where the pinwheels are stuck into the ground, from the barrel towards the bridge; the verge of
# this road is wide enough for them.
PINS = along(rounded(TRACKS['main']), 6.6, 1.95, 8, 1.65)

GROUND = [('#', y, a, b) for y, a, b in BEDS]

PROPS = [
    # The mill and what belongs to its door
    ('millcart', 39, 22), ('sacks', 34, 21), ('millrope', 40, 17),
    *row('gardenfence', 34, 38, 16), ('beanpoles', 35, 15), ('sunflower', 39, 20, 1),
    ('sluice', 41, 12), ('oldpump', 6, 39),
    # Kite hill
    ('windsock', 12, 4), ('kitebench', 8, 8),
    ('strawman', 8, 17),
    # The paddock of the oak: ditch on two sides and a wall with steps from its bank;
    # open to the east, where Snorlax may sleep
    ('oak', 21, 18), *row('drywall', 16, 20, 21), ('stile', 21, 21), *row('drywall', 22, 25, 21),
    ('well', 28, 24),
    # Flowers, bees, pond
    *[('hive', x, 33, n) for n, x in enumerate((7, 9, 11))],
    ('honeycart', 3, 35), ('picnic', 17, 35), ('windpine', 4, 8),
    # A barrel of pinwheels for whoever comes by; some stand along the roads already
    ('pinrow', 33, 36),
    *[('pinwheel', x, y, n % 4) for n, (x, y) in enumerate([(28, 8), (32, 11), (28, 20), (5, 22)])],
    ('postlamp', 30, 24), ('postlamp', 40, 23), ('postlamp', 46, 22), ('postlamp', 19, 25),
    # The lane where Snorlax lies
    *row('drywall', 56, 61, 22), *row('hedge', 57, 57, 25), *row('hedge', 57, 61, 26),
    ('oldmill', 57, 7), ('strawman', 60, 15, 1),
    # The mown field: a rick, a barn, a wagon being loaded, sheaves set up in rows
    ('rick', 56, 34), ('haybarn', 58, 31), ('haywagon', 58, 41), ('hayroll', 59, 37),
    *[('sheaves', x, y, n) for x, y, n in ((52, 35, 0), (51, 37, 2), (51, 36, 1), (59, 34, 1), (56, 37, 3),
                                           (57, 39, 2), (60, 43, 0), (58, 44, 1), (61, 36, 3))],
    ('stookmat', 55, 39), ('oldpump', 47, 44),
    # Vegetables and pumpkins south of the brook
    ('beanpoles', 28, 43), ('strawman', 12, 43, 2),
    # Somebody waters the Oddish that sleep among the carrots as if they grew there, too
    ('wateringcan', 19, 43), ('vegbasket', 22, 42), ('gardenfork', 26, 43),
    *row('gardenfence', 14, 19, 44), *row('gardenfence', 22, 27, 44),
    *[('pumpkin', x, y) for x, y in ((4, 44), (8, 44), (9, 42), (10, 44))],
    # The smallest of them has a stand of its own
    ('champion', 6, 42),
    # Low things a rider can jump
    ('lowrail', 34, 42), ('fallen', 9, 12), ('siderail', 47, 16, 1), ('siderail', 47, 17),  # no pocket at the bank
    *[('sunflower', x, y, (x+y) % 3) for x, y in ((38, 43), (39, 43), (40, 43), (37, 44), (39, 44), (41, 44))],
]

SOLID = {
    'millcart': [(0, 0), (1, 0)], 'haywagon': [(0, 0), (1, 0), (2, 0)],
    'sacks': [(0, 0)], 'millrope': [(0, 0)], 'postlamp': [(0, 0)],
    'gardenfence': [(0, 0)], 'beanpoles': [(0, 0), (1, 0)], 'sunflower': [(0, 0)],
    'sluice': [(-1, 0), (1, 0)], 'oldpump': [(0, 0)], 'strawman': [(0, 0)], 'drywall': [(0, 0)],
    'hedge': [(0, 0)], 'champion': [(0, 0)], 'oldmill': [(-1, 0), (0, 0), (1, 0), (-1, -1), (0, -1), (1, -1)],
    'sheaves': [(0, 0)], 'stookmat': [(0, 0)], 'kitebench': [(0, 0), (1, 0)],
    'well': [(0, 0)], 'pinrow': [(0, 0)], 'honeycart': [(0, 0), (1, 0), (2, 0)],
    'rick': [(0, 0), (1, 0), (0, -1), (1, -1)], 'haybarn': [(x, y) for x in range(3) for y in (-1, 0)],
}
SIZE = {'meadow_mill': 2}


def around(corners):
    """The cells a shape can touch: left, top, right, bottom."""
    xs, ys = zip(*corners)
    return max(2, int(min(xs))-1), max(2, int(min(ys))-1), min(WIDTH-3, int(max(xs))+1), min(HEIGHT-3, int(max(ys))+1)


def oval(x, y, a, b):
    return int(x-a), int(y-b), int(x+a)+1, int(y+b)+1


def middle(stream):
    """The way of the water without corners, still on its own cells."""
    return [stream[0], *[((a+c)/2, (b+d)/2) for (a, b), (c, d) in zip(stream, stream[1:])], stream[-1]]


DECALS = [
    ('knoll', 32, 12, 41, 21), ('knoll', 3, 4, 13, 11),
    ('mead_ruts', 1, 1, 62, 46, [[WIDE.get(k, 1.15), [*BEYOND.get(k, []), *line, *ONWARD.get(k, [])]]
                                 for k, line in TRACKS.items()]),
    # Not painted: the outlines of all plots and what they keep away from. The others name a plot.
    ('land', 0, 0, 63, 47, dict(away=AWAY, clear=CLEARINGS+[(x, y, .9, .9) for x, y in TREES],
                                plots=[[crop, edge] for (crop, _), edge in zip(FIELDS, SHAPES)]
                                + [['stubble', rounded(STUBBLE, closed=True)], ['tulips', rounded(TULIPS, closed=True)]])),
    ('mead_stubble', *around(STUBBLE), len(FIELDS)),
    *[('grain', *around(edge), n) for n, edge in enumerate(SHAPES)],
    ('tulipfield', *around(TULIPS), len(FIELDS)+1),
    ('poppies', 2, 2, 61, 45),
    ('yard', *oval(57, 7.4, 3.4, 2.2), [57, 7.4, 3, 1.8]), ('mead_path', 2, 2, 61, 45, PATHS),
    ('threshing', *oval(*THRESHING), THRESHING), ('flattened', 48, 10, 59, 23, [NEST, ROLLED]),
    *[('beds', a, 42, b, 43) for a, b in ((14, 19), (22, 27))], ('vines', 5, 41, 11, 44),
    ('banks', 2, 2, 61, 45), ('flow', 11, 11, 45, 39, middle(DITCH)), ('pins', 0, 0, 0, 0, PINS),
    ('poolrim', 6, 35, 15, 41), ('flowers', 3, 33, 12, 41), ('daisies', 22, 19, 33, 29),
    ('daisies', 16, 15, 25, 20), ('petals', 16, 15, 25, 20), ('daisies', 33, 39, 44, 45), ('flowers', 49, 25, 58, 28),
]

PLAY = [
    dict(id='mead_swing', at=(22, 20), do='seat', verb='荡秋千', name='大橡树', wide=(-3, 2),
         seats=[(-58, -61, 'swing', 0, -16), (34, -61, 'swing', 0, -16)]),
    dict(id='mead_hay', at=(56, 35), do='seat', verb='爬上去', name='干草堆', wide=(-1, 1),
         seats=[(-1, -68, 'sit', 0, -14), (24, -68, 'sit', 0, -14)]),
    dict(id='mead_picnic', at=(17, 36), do='seat', verb='坐下', name='野餐垫',
         seats=[(-9, -24, 'sit', 0, -10), (36, -24, 'sit', 0, -10)]),
    dict(id='mead_kite', at=(8, 10), do='seat', verb='放风筝', name='风筝坡', wide=(-1, 2),
         seats=[(0, -50, 'sit', 0, -38), (26, -50, 'sit', 0, -38)],
         lines=dict(day='线一松，它就自己爬上去了。手里轻轻的，像牵着一小块风。',
                    night='风筝还在天上，黑黑的一小块，挡住一颗星星，又放出来。', rain='风筝淋湿了，飞得慢吞吞的，还是不肯下来。')),
    # From the middle of the empty pit as well as from its edge, when Snorlax lies in it.
    dict(id='mead_nest', at=(54, 14), do='seat', verb='躺进去', name='好大的窝', wide=(-2, 2),
         seats=[(-30, 26, 'lie', 0, 28), (6, 26, 'lie', 0, 28)], lift=(56, 'nest_empty'),
         lines=dict(day='麦子压得平平的，还有点热。这么大一块，十个人躺着都不挤。', night='躺下来，四边都是麦子，中间是一整块星星。',
                    rain='麦秆底下还是干的。雨声沙沙的，越听越困。')),
    dict(id='mead_sluice', at=(40, 13), do='look', verb='开水闸', name='小水闸', wide=(-2, 0),
         work=[(-14, -14, 6), (-34, -13, 6)], first=True,
         lines=dict(day='水哗啦一下进了水渠，草编的小船跟着跑了！', night='小船顺着水漂走了，只听见哗啦哗啦的。',
                    rain='水涨了，这一只跑得比谁都快！')),
    dict(id='mead_rope', at=(40, 18), do='look', verb='拉绳子', name='风帆绳', wide=(-1, 0),
         work=[(0, -10, 6), (-20, -9, 6)], first=True, hold=2.7,
         lines=dict(day='绳子往下一沉，又弹了回去。四片大帆呼地转了起来，门口飞出一团面粉。',
                    night='帆停了一会儿，又慢慢转起来。磨坊里有人打了个喷嚏。')),
    dict(id='mead_bees', at=(9, 34), do='look', verb='听一听', name='蜂箱', wide=(-2, 2),
         lines=dict(day='嗡——它们排成一队，在头顶上写了个「8」。', night='耳朵贴上去，里面小声地哼着歌。', rain='都躲在家里呢，挤得暖暖的。')),
    dict(id='mead_crow', at=(8, 18), do='build', verb='打扮它', name='稻草人', top=5, wide=(-1, 1),
         work=[(-23, -8, 6), (23, -8, 2)],
         steps=('草帽戴上了。有点歪，歪着好看。', '围巾系好啦，风一吹就飘起来。', '胸口别了一朵虞美人。',
                '给它一只风车拿着，这下不无聊了。', '两只小鸟落在它胳膊上，不走了！'),
         full='它今天已经够神气了。明早风一吹，又得重新打扮。'),
    dict(id='mead_pins', at=(33, 37), do='build', verb='插风车', name='一桶风车', top=8, wide=(0, 1),
         work=[(-15, -9, 6), (15, -9, 2)],
         steps=('第一只，插在路边。', '第二只，转得比第一只快。', '第三只！', '第四只，风从这头跑到那头。', '第五只，换个颜色。',
                '第六只，还差一点点。', '第七只！', '第八只！一整排都转起来了，呼啦啦的。'),
         full='路边插满啦。跑过去试试，它们会一只接一只地转。'),
    dict(id='mead_strawlady', at=(60, 16), do='look', verb='看看', name='稻草人',
         lines=dict(day='草帽、围巾、紫外套。整片麦田里，数它穿得最体面。', night='天黑了，它也不下班。口袋里塞着半块饼干，不知道是谁给的。',
                    rain='雨水顺着草帽往下滴。它一声也没抱怨。')),
    dict(id='mead_sock', at=(12, 5), do='look', verb='听一听', name='风向袋',
         lines=dict(day='呼啦啦，呼啦啦。今天的风，嗓门真大。', night='它轻轻拍了两下。风也快睡着了。',
                    rain='它喝饱了水，沉甸甸的，还在使劲给风指路。')),
    dict(id='mead_log', at=(10, 13), do='look', verb='看看', name='倒下的木头', wide=(-1, 1),
         lines=dict(day='一圈，两圈，三圈……数到九十多，数乱了。它比镇上谁都老。', night='把耳朵贴上去，里面有小虫子在说悄悄话。',
                    rain='木头吸饱了水，闻起来像一整片森林。')),
    dict(id='mead_barn', at=(59, 32), do='look', verb='看看', name='草棚', wide=(-1, 1),
         lines=dict(day='干草一直堆到屋顶。凑近一闻，全是太阳的味道。', night='棚子里黑黑的，干草窸窸窣窣。有谁翻了个身。',
                    rain='雨打在屋顶上，叮叮咚咚。棚子里还是夏天的味道。')),
    dict(id='mead_honey', at=(4, 36), do='look', verb='闻一闻', name='蜂蜜车', wide=(-1, 1),
         lines=dict(day='一排排小罐子，太阳一照，整辆车都是金黄色的。', night='灯还亮着。小罐子一闪一闪，像装着萤火虫。',
                    rain='雨点敲着绿车顶，咚咚咚。罐子在里面轻轻地碰杯。')),
    dict(id='mead_green', at=(12, 44), do='look', verb='打个招呼', name='绿稻草人', wide=(-1, 1), face=0,
         lines=dict(day='它晃了两下，浑身沙沙响，像在说「你好你好」。', night='月亮底下，它站得比白天还直。',
                    rain='帽檐滴滴答答地漏水。它一声不吭，还在替南瓜站岗。')),
    dict(id='mead_champion', at=(6, 43), do='look', verb='加个油', name='最小的南瓜', wide=(-1, 1),
         work=[(-27, -9, 6), (27, -9, 2)],
         lines=dict(day='最小的那只，偏偏戴着蓝花结。牌子上写着「明年的冠军」。它晃了晃，像是听见了。',
                    night='有人给它盖了块手帕，怕它夜里着凉。别的南瓜都没有。',
                    rain='别的南瓜都在淋雨，就它头上顶着一片大叶子。冠军嘛，得好好养着。')),
    dict(id='mead_oldmill', at=(57, 8), do='look', verb='看一看', name='旧风车', wide=(-1, 1),
         lines=dict(day='帆布破了两个洞，风从洞里钻过去。它吱呀一声，像是答应了。', night='门缝里亮着两只小眼睛，眨了一下，又没了。',
                    rain='雨顺着帆往下淌。它要是还能转，准能甩出一圈水花。')),
    dict(id='mead_sheaf', at=(55, 40), do='build', verb='捆麦子', name='麦捆', top=6, wide=(-1, 1),
         work=[(-34, -8, 6), (34, -8, 2)],
         steps=('抱一把麦子，绕一圈绳子，拉紧。', '第二捆，靠着第一捆站住了。', '第三捆，扎得圆滚滚的。', '第四捆，袖子里全是麦芒。',
                '第五捆，一个扶着，一个绑。', '第六捆！顶上系一条红带子，收工！'),
         full='这一堆够磨一整袋面粉了。'),
]
