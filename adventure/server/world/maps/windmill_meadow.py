"""Windmill Meadow: one farm between the harbour and the ranch.

One line of water ties it together: a sluice lets the river into a ditch that waters the fields,
fills the pond and runs back to the river as a brook. ',' is standing grain and nothing else here;
which crop it is comes from the 'grain' decals. The roads are curves (TRACKS), which the client
also needs for the wheel ruts.
"""
from math import hypot, sin

from world.zones import HEIGHT, WIDTH

# Cart tracks as points in cells; everything within the half width becomes road.
TRACKS = {
    'west': [(3, 24), (7, 24), (12, 23.4), (18, 23.6), (24, 25), (29, 25), (32, 24.6)],
    'east': [(32, 24.6), (34.5, 26), (38, 26), (41, 25), (45.5, 25), (49, 24.2), (52, 23.5), (61, 23.5)],
    'north': [(32, 4), (31.6, 8), (30.6, 12), (31.4, 16), (32.6, 20), (32, 24.6)],
    'south': [(32, 24.6), (30.4, 27), (30.2, 30), (30.6, 33), (31.4, 37), (32, 42)],
    'mill': [(36, 20.4), (35.6, 22), (33.4, 24)],
    'ferry': [(39, 26), (42, 29), (44, 32), (47, 33)],
}
WIDE = {'mill': .75, 'ferry': .75}
# Drawn on under the trees at the border, so that no road simply ends.
BEYOND = {'west': [(-1, 24)], 'north': [(32.6, -1)]}
ONWARD = {'east': [(65, 23.5)], 'south': [(32.4, 49)]}

# Standing grain: crop, corners of the field in cells.
FIELDS = [
    ('wheat', [(18, 2), (26, 1.6), (29, 4), (29.4, 8), (28, 11), (24, 12.6), (17.6, 12.6), (15, 11), (14.4, 7), (15.4, 4)]),
    ('barley', [(35, 5), (37, 3), (43, 2.6), (45, 6), (43.4, 9), (41, 11.6), (37, 12.4), (34, 11), (34, 7)]),
    ('wheat', [(5, 15), (10, 14.6), (11.4, 16.6), (11.4, 20), (8, 21.4), (4, 20.6), (3.4, 17)]),
    ('wheat', [(18, 28), (25, 26.6), (28.6, 28.6), (28.4, 33), (28, 36.4), (22, 37.4), (19.6, 36.8), (19.4, 34), (16.4, 32.4), (15.4, 30)]),
    ('flax', [(38, 28.4), (40.6, 28.6), (42.4, 31), (44, 34), (43, 36.6), (39, 37.2), (36.6, 35), (36.8, 30.4)]),
    ('wheat', [(52, 4), (55, 2), (60, 1.6), (61.4, 5), (61, 18), (58, 20.4), (53, 19.6), (49.6, 17), (49, 12), (51.6, 8)]),
]
# Footpaths: people have to get to their work somehow. No grain stands on them.
PATHS = [
    [(31, 9), (27, 8.4), (22, 6.8), (18, 7.4), (13, 9), (9, 9.4)],
    [(8, 19), (8, 21), (7, 23)],
    [(21, 23), (21, 21), (20.6, 19.6)],
    [(13, 31), (15, 32), (15.6, 34), (17.4, 36.4), (17, 38)],
    [(12, 31.6), (9, 34), (7.6, 35.4)],
    [(48, 24), (47.6, 20), (47.6, 12.6)],
    [(48, 25), (51, 30), (54, 32), (55, 36), (55, 40)],
    [(23, 41), (22, 43.4), (17, 41.4), (12, 42)], [(23, 40), (22.4, 38.4), (18, 37.6)],
    [(37, 13), (39, 12.8), (40.4, 13)],
]
# Where Snorlax used to sleep, and how it rolled from there to the narrow lane: (column, row, radius).
NEST = (54, 14, 3.1)
ROLLED = [(54, 14), (52.6, 16.4), (53, 19), (51.4, 23)]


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


def river(y):
    """Column of the middle of the river. It keeps its distance from the mill."""
    bend = sin(y*.23)
    return 44+bend*(5 if bend > 0 else 1.2)


DITCH = [(x, 14) for x in range(13, 43)]+[(13, y) for y in range(14, 38)]
BROOK = ([(x, 39) for x in range(14, 20)]+[(19, 40)]+[(x, 40) for x in range(20, 27)]+[(26, 39)]
         + [(x, 39) for x in range(27, 38)]+[(37, 40)]+[(x, 40) for x in range(38, 40)]
         + [(39, 41)]+[(x, 41) for x in range(40, 44)])
# Boards over the ditch and the brook, besides those of the roads.
BOARDS = [(23, 14), (37, 14), (13, 18), (13, 31), (23, 40), (39, 40)]
# Clumps of trees; everything else that grows here was planted.
TREES = [(3, 13), (4, 13), (3, 14), (9, 3), (10, 2), (13, 2), (29, 2), (30, 2), (34, 2), (35, 2),
         (36, 24), (37, 24), (26, 17), (27, 17), (27, 18), (3, 26), (4, 27), (3, 27),
         (3, 34), (4, 35), (3, 36), (3, 41), (4, 42), (3, 43), (5, 44), (35, 43), (36, 44), (47, 19), (48, 19), (47, 20),
         (56, 21), (59, 28), (55, 27), (49, 38), (50, 41), (49, 42), (60, 27), (61, 28), (60, 45), (59, 45), (61, 38)]


def shape(rows, pave):
    keep = {(x, y): rows[y][x] for y in (2, 3) for x in (2, 3, 4)}  # the corner behind the small tree
    for y in range(2, HEIGHT-2):
        for x in range(2, WIDTH-2):
            rows[y][x] = '~' if abs(x-river(y)) < 2.2 else '.'
    for (x, y), char in keep.items():
        rows[y][x] = char
    for y in range(37, 41):
        for x in range(8, 15):
            if ((x-11)/3.6)**2+((y-38.5)/2)**2 <= 1:
                rows[y][x] = '~'
    for x, y in DITCH+BROOK:
        rows[y][x] = '~'
    for x, y in TREES:
        rows[y][x] = 'T'
    for _, corners in FIELDS:
        for y in range(2, HEIGHT-2):
            for x in range(2, WIDTH-2):
                if (rows[y][x] == '.' and inside(x, y, corners)
                        and hypot(x-NEST[0], y-NEST[1]) > NEST[2] and distance(x, y, ROLLED) > 1.1
                        and min(distance(x, y, line) for line in PATHS) > .9):
                    rows[y][x] = ','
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
        rows[y][x] = '+'


def quiet(x, y):
    """Nothing wild appears at the mill, on the kite hill or around the sleeper."""
    return (33 <= x <= 40 and 15 <= y <= 22 or 5 <= x <= 11 and 5 <= y <= 10
            or 50 <= x <= 61 and 20 <= y <= 29)


def row(kind, x0, x1, y):
    """One piece per cell; the variant says which end it is (1 first, 2 last, 0 between)
    and which of four variations."""
    return [(kind, x, y, (1 if x == x0 else 2 if x == x1 else 0)+3*(x*7 % 4)) for x in range(x0, x1+1)]


GROUND = []

PROPS = [
    # The mill and what belongs to its door
    ('millcart', 39, 22), ('sacks', 34, 21), ('millrope', 40, 17), ('postlamp', 30, 22),
    *row('gardenfence', 34, 38, 16), ('beanpoles', 37, 15), ('sunflower', 39, 20, 1),
    # The sluice and its ditch
    ('sluice', 41, 13), ('oldpump', 7, 36),
    # Kite hill
    ('windsock', 12, 5), ('kitebench', 8, 8),
    ('strawman', 8, 17), ('oak', 21, 18),
    # A wall along the west road; it has steps in the middle
    *row('drywall', 15, 20, 21), ('stile', 21, 21), *row('drywall', 22, 25, 21),
    # Flowers, bees, pond
    *[('hive', x, 33, n) for n, x in enumerate((7, 9, 11))],
    ('picnic', 17, 35), ('windpine', 5, 40),
    # Pinwheels along the south road, planted by whoever comes by
    ('pinrow', 34, 35),
    *[('pinwheel', x, y, n % 4) for n, (x, y) in enumerate([(28, 21), (29, 8), (34, 10), (30, 12)])],
    ('postlamp', 34, 28),  ('postlamp', 29, 27), ('postlamp', 46, 22),
    # The lane where Snorlax lies
    *row('drywall', 56, 61, 22), *row('hedge', 56, 57, 25), *row('hedge', 57, 61, 26),
    ('oldmill', 57, 7), ('strawman', 58, 16, 1),
    # The mown field
    *[('sheaves', x, y, n % 2) for n, (x, y) in enumerate(
        [(52, 30), (56, 30), (59, 32), (60, 38), (52, 36), (56, 43), (52, 43)])],
    ('stook', 55, 39), ('haystack', 56, 34), ('haywagon', 58, 40), ('hayroll', 53, 34), ('oldpump', 47, 43),
    # A vegetable plot by the brook
    ('beanpoles', 21, 44), ('barrels', 29, 43), ('strawman', 13, 44, 2), ('hayroll', 58, 37),
    # Low things a rider can jump
    ('lowrail', 24, 38), ('fallen', 7, 43), ('siderail', 47, 15, 1), ('siderail', 47, 16), ('siderail', 47, 17),
    *[('sunflower', x, y, (x+y) % 3) for y in (42, 43) for x in range(38, 41)],
]

SOLID = {
    'millcart': [(0, 0), (1, 0)], 'haywagon': [(0, 0), (1, 0), (2, 0)],
    'sacks': [(0, 0)], 'millrope': [(0, 0)], 'postlamp': [(0, 0)],
    'gardenfence': [(0, 0)], 'beanpoles': [(0, 0), (1, 0)], 'sunflower': [(0, 0)],
    'sluice': [(0, 0)], 'oldpump': [(0, 0)], 'strawman': [(0, 0)], 'drywall': [(0, 0)],
    'hedge': [(0, 0)], 'oldmill': [(-1, 0), (0, 0), (1, 0), (-1, -1), (0, -1), (1, -1)],
    'sheaves': [(0, 0)], 'stook': [(0, 0)], 'kitebench': [(0, 0), (1, 0)],
}
SIZE = {'meadow_mill': 2}

DECALS = [
    ('knoll', 32, 12, 41, 21), ('knoll', 3, 4, 13, 11),
    ('ruts', 1, 1, 62, 46, [[WIDE.get(k, 1.15), [*BEYOND.get(k, []), *line, *ONWARD.get(k, [])]] for k, line in TRACKS.items()]),
    ('grain', 14, 2, 30, 13, 'wheat'), ('grain', 33, 2, 46, 13, 'barley'), ('grain', 3, 14, 12, 22, 'wheat'),
    ('grain', 14, 26, 29, 38, 'wheat'), ('grain', 36, 28, 45, 37, 'flax'), ('grain', 48, 2, 61, 21, 'wheat'),
    ('stubble', 49, 29, 60, 44),
    *[('tulips', 5, 26+n, 12, 26+n, n % 5) for n in range(6)],
    ('poppies', 3, 14, 12, 22), ('poppies', 14, 2, 30, 13), ('poppies', 15, 27, 29, 38), ('poppies', 48, 2, 61, 21),
    ('footpath', 2, 2, 61, 45, PATHS), ('flattened', 50, 10, 58, 22, [[*NEST], ROLLED]),
    *[('beds', x, y, x+4, y+1) for x in (15, 23) for y in (43,)],
    ('banks', 2, 2, 61, 45), ('flow', 13, 14, 41, 39, [(41, 14), (13, 14), (13, 38), (11, 38.4)]), ('beds', 35, 15, 36, 15),
    ('poolrim', 7, 36, 15, 41), ('flowers', 4, 34, 13, 42), ('daisies', 33, 28, 38, 38),
    ('daisies', 14, 15, 29, 20), ('petals', 16, 15, 27, 20),
]

PLAY = [
    dict(id='mead_swing', at=(22, 19), do='seat', verb='荡秋千', name='大橡树',
         seats=[(-58, -37, 'swing', 0, 8), (34, -37, 'swing', 0, 8)]),
    dict(id='mead_hay', at=(56, 35), do='seat', verb='爬上去', name='干草堆',
         seats=[(-1, -50, 'sit', 0, -14), (24, -50, 'sit', 0, -14)]),
    dict(id='mead_picnic', at=(17, 36), do='seat', verb='坐下', name='野餐垫',
         seats=[(-9, -24, 'sit', 0, -10), (36, -24, 'sit', 0, -10)]),
    dict(id='mead_kite', at=(8, 9), do='seat', verb='放风筝', name='风筝坡',
         seats=[(0, -26, 'sit', 0, -14), (26, -26, 'sit', 0, -14)],
         lines=dict(day='线一松，它就自己爬上去了。手里轻轻的，像牵着一小块风。',
                    night='风筝看不见了，线还在手里一跳一跳的。', rain='风筝淋湿了，飞得慢吞吞的，还是不肯下来。')),
    dict(id='mead_nest', at=(54, 15), do='seat', verb='躺进去', name='好大的窝',
         seats=[(-30, 2, 'lie', 0, 4), (6, 2, 'lie', 0, 4)],
         lines=dict(day='麦子压得平平的，还有点热。这么大一块，十个人躺着都不挤。', night='躺下来，四边都是麦子，中间是一整块星星。',
                    rain='麦秆底下还是干的。雨声沙沙的，越听越困。')),
    dict(id='mead_sluice', at=(40, 13), do='look', verb='开水闸', name='小水闸',
         lines=dict(day='水哗啦一下进了水渠，草编的小船跟着跑了！', night='小船顺着水漂走了，只听见哗啦哗啦的。',
                    rain='水涨了，这一只跑得比谁都快！')),
    dict(id='mead_rope', at=(40, 18), do='look', verb='拉绳子', name='风帆绳',
         lines=dict(day='拉住……拉住……松手！四片大帆呼地转了起来，门口飞出一团面粉。',
                    night='帆停了一会儿，又慢慢转起来。磨坊里有人打了个喷嚏。')),
    dict(id='mead_bees', at=(9, 34), do='look', verb='听一听', name='蜂箱',
         lines=dict(day='嗡——它们排成一队，在头顶上写了个「8」。', night='耳朵贴上去，里面小声地哼着歌。', rain='都躲在家里呢，挤得暖暖的。')),
    dict(id='mead_crow', at=(8, 18), do='build', verb='打扮它', name='稻草人', top=5,
         steps=('草帽戴上了。有点歪，歪着好看。', '围巾系好啦，风一吹就飘起来。', '胸口别了一朵虞美人。',
                '给它一只风车拿着，这下不无聊了。', '两只小鸟落在它胳膊上，不走了！'),
         full='它今天已经够神气了。明早风一吹，又得重新打扮。'),
    dict(id='mead_pins', at=(34, 36), do='build', verb='插风车', name='一桶风车', top=8,
         steps=('第一只，插在路边。', '第二只，转得比第一只快。', '第三只！', '第四只，风从这头跑到那头。', '第五只，换个颜色。',
                '第六只，还差一点点。', '第七只！', '第八只！一整排都转起来了，呼啦啦的。'),
         full='路边插满啦。跑过去试试，它们会一只接一只地转。'),
    dict(id='mead_sheaf', at=(55, 40), do='build', verb='捆麦子', name='麦捆', top=6,
         steps=('抱一把麦子，绕一圈绳子，拉紧。', '第二捆，靠着第一捆站住了。', '第三捆，扎得圆滚滚的。', '第四捆，袖子里全是麦芒。',
                '第五捆，一个扶着，一个绑。', '第六捆！顶上系一条红带子，收工！'),
         full='这一堆够磨一整袋面粉了。'),
]
