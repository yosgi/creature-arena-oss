"""Outdoor details: where each map keeps its landmarks, ground patches and small things to do.
Pure data without imports, because terrain.py and looks.py need it.
- GROUND changes the ground: (character, row, first column, last column). It only replaces open
ground and grass, never roads, water, trees or rocks.
- PROPS are standing things: (kind, column, row[, variant]) with the cell they stand on. SOLID
lists the cells they block; anything else does not block.
- DECALS are drawn on the ground: (kind, left, top, right, bottom[, variant]) and never affect
walking.
- PLAY lists small things to do (sit, swing, sand castle); the rules are in map_play.py.
web/map_props.js and web/map_detail.js draw them. After adding something, run test_map_detail.py
and walk_audit.py.
"""

# Blocked cells relative to the standing cell, as (column, row).
SOLID = {
    # White Sand
    'palm': [(0, 0)], 'hut': [(0, 0), (1, 0), (0, -1), (1, -1)], 'umbrella': [(0, 0)],
    'loungers': [(0, 0), (1, 0)],
    'castle': [(0, 0)], 'lookout': [(0, 0)], 'clam': [(0, 0), (1, 0)],
    'driftseat': [(0, 0), (1, 0)],
    'hammock': [(0, 0), (1, 0), (2, 0), (3, 0)], 'cooler': [(0, 0)],
    # Windmill Meadow
    'oak': [(0, 0), (1, 0)], 'windsock': [(0, 0)], 'hayroll': [(0, 0), (1, 0)],
    'haystack': [(0, 0), (1, 0), (0, -1), (1, -1)],
    # Orchard Slope
    'ladder': [(0, 0)], 'basket': [(0, 0)], 'stall': [(0, 0), (1, 0), (2, 0)],
    'scarecrow': [(0, 0)], 'pumpkin': [(0, 0)],
    'tub': [(0, 0), (1, 0)], 'barrels': [(0, 0), (1, 0)], 'hive': [(0, 0)],
    'cart': [(0, 0), (1, 0)],
    # Rocky Shore
    'arch': [(0, 0), (1, 0), (5, 0), (6, 0)], 'cairn': [(0, 0)], 'nets': [(0, 0), (1, 0), (2, 0)],
    'boat': [(0, 0), (1, 0), (2, 0)],
    'crabpots': [(0, 0)], 'beacon': [(0, 0)], 'windpine': [(0, 0)],
    # Maple Wood
    'bigmaple': [(0, 0), (1, 0), (0, -1), (1, -1)], 'logstack': [(0, 0), (1, 0)],
    'chopping': [(0, 0)], 'campfire': [(0, 0)],
    'logseat': [(0, 0)], 'pavilion': [(0, 0), (4, 0), (0, -3), (4, -3), (2, -1)],
    'lantern': [(0, 0)],
    # Evergreen Wood
    'biglog': [(n, 0) for n in range(8)] + [(n, -3) for n in range(8)], 'mushroom': [(0, 0)],
    'feeder': [(0, 0)],
    'stump': [(0, 0), (1, 0)], 'treehouse': [(0, 0), (1, 0), (0, -1), (1, -1)],
    # Moonview Cave
    'crystal': [(0, 0)], 'bigcrystal': [(0, 0), (1, 0)], 'chime': [(0, 0)],
    'minecart': [(0, 0), (1, 0)], 'stalagmite': [(0, 0)],
    # What a Rapidash rider can jump (steeds.LOW): low rails and fallen logs. Walkers go around,
    # so never place one on the only path.
    'lowrail': [(0, 0), (1, 0), (2, 0)], 'siderail': [(0, 0)], 'fallen': [(0, 0), (1, 0), (2, 0)],
    # Used anywhere
    'bench': [(0, 0), (1, 0)], 'telescope': [(0, 0)],
}

GROUND = {
    'white_sand': [
        # A lagoon in the palm grove
        ('~', 7, 15, 18), ('~', 8, 14, 20), ('~', 9, 14, 20), ('~', 10, 14, 19), ('~', 11, 16, 18),
        # Clear some beach grass around the bench and the sand castle
        ('.', 33, 22, 25), ('.', 34, 24, 26),
    ],
    'rocky_shore': [
        # Pools left by the tide
        ('~', 28, 4, 5), ('~', 31, 6, 7), ('~', 32, 6, 6), ('~', 34, 4, 4),
        ('~', 33, 43, 44), ('~', 34, 43, 43), ('~', 31, 46, 46), ('~', 35, 46, 47),
        ('.', 32, 42, 45), ('.', 33, 42, 42), ('.', 33, 45, 48), ('.', 34, 42, 42),
        ('.', 34, 44, 48), ('.', 35, 42, 45),
        ('.', 31, 44, 45), ('.', 31, 47, 48), ('.', 30, 44, 48),
    ],
    'evergreen_wood': [
        # Trodden grass around the fallen log; nothing grows inside the mushroom ring either
        *[('.', y, 34, 45) for y in (8, 9, 10, 11)],
        ('.', 6, 7, 10), ('.', 7, 6, 11), ('.', 8, 6, 11), ('.', 9, 6, 11), ('.', 10, 7, 10),
    ],
    'moonview_cave': [
        # Water like a mirror
        ('~', 6, 7, 9), ('~', 7, 6, 10), ('~', 8, 6, 10), ('~', 9, 7, 9),
        ('.', 5, 7, 9), ('.', 6, 5, 6), ('.', 6, 10, 11), ('.', 8, 5, 5), ('.', 8, 11, 11),
        ('.', 9, 6, 6), ('.', 9, 10, 10), ('.', 10, 5, 11), ('.', 7, 4, 5), ('.', 7, 11, 12),
        ('.', 8, 4, 4), ('.', 9, 4, 5), ('.', 9, 11, 12),
    ],
    'orchard_slope': [
        # Two neat blocks of fruit trees: clear the grass first, then plant in rows
        *[('.', y, 35, 46) for y in range(4, 14)],
        *[('T', y, x, x) for y in (4, 8, 12) for x in (37, 40, 43, 46)],
        *[('.', y, 5, 14) for y in range(30, 36)],
        *[('T', y, x, x) for y in (30, 34) for x in (6, 9, 12)],
        *[('.', y, 21, 27) for y in range(8, 12)],
    ],
    'maple_wood': [
        *[('.', y, 36, 41) for y in range(5, 10)],
        # The logging camp. Rows 29 and 30 are the railway, so it sits to the south
        ('.', 36, 22, 26), ('.', 37, 19, 26), ('.', 38, 21, 25),
    ],
    'windmill_meadow': [
        *[('.', y, 6, 21) for y in range(27, 31)],
        # The tadpoles' pond
        ('~', 37, 9, 12), ('~', 38, 8, 13), ('~', 39, 8, 14), ('~', 40, 9, 12),
    ],
    'ranch': [
        ('~', 14, 10, 12), ('~', 15, 9, 13), ('~', 16, 10, 11),
    ],
}


def rail(x, y, n=3):
    """A low vertical rail of n cells going south from (x, y). Each cell is its own prop so that
    the draw order is right.
    """
    return [('siderail', x, y+k, int(not k)) for k in range(n)]


PROPS = {
    'white_sand': [
        ('palm', 13, 8, 0), ('palm', 21, 7, 1), ('palm', 16, 6, 2), ('palm', 13, 12, 1),
        ('palm', 19, 12, 0), ('palm', 12, 10, 2),
        ('hammock', 22, 10),
        ('hut', 39, 10, 0), ('hut', 42, 10, 1), ('hut', 45, 10, 2),
        ('clam', 50, 5),
        ('umbrella', 14, 30, 0), ('umbrella', 21, 30, 1), ('umbrella', 27, 31, 2),
        ('loungers', 19, 31), ('cooler', 24, 30),
        ('castle', 29, 34), ('lookout', 36, 31), ('driftseat', 9, 33),
        ('palm', 39, 31, 0), ('palm', 47, 30, 2), ('palm', 57, 28, 1), ('palm', 24, 19, 2),
    ],
    'windmill_meadow': [
        ('oak', 21, 18), ('windsock', 15, 12),
        *[('pinwheel', x, y, n % 4) for n, (x, y) in enumerate(
            [(28, 32), (34, 33), (28, 35), (34, 39), (28, 39), (34, 41), (27, 30), (38, 23),
             (28, 19), (34, 13), (28, 13), (28, 8)])],
        ('hayroll', 53, 37), ('hayroll', 57, 40), ('hayroll', 52, 43), ('hayroll', 59, 44),
        ('haystack', 56, 34),
        ('picnic', 39, 11), ('windpine', 7, 36), ('windpine', 57, 8),
        ('lowrail', 50, 19), *rail(12, 18), ('fallen', 22, 37),
    ],
    'orchard_slope': [
        ('ladder', 41, 8), ('ladder', 10, 30), ('basket', 38, 5), ('basket', 44, 9),
        ('basket', 45, 12), ('basket', 8, 35), ('basket', 13, 31),
        ('stall', 37, 20), ('scarecrow', 24, 10),
        ('pumpkin', 21, 8, 0), ('pumpkin', 27, 9, 1), ('pumpkin', 22, 11, 2),
        ('pumpkin', 26, 11, 0),
        ('tub', 53, 33), ('barrels', 56, 31), ('cart', 58, 34),
        *rail(44, 20), ('lowrail', 23, 16),
        ('hive', 37, 41, 0), ('hive', 39, 41, 1), ('hive', 41, 41, 2), ('cart', 40, 31),
        ('basket', 38, 32),
        ('bench', 55, 12),
    ],
    'rocky_shore': [
        ('arch', 27, 10), ('cairn', 43, 19, 0), ('cairn', 24, 18, 1), ('cairn', 48, 12, 2),
        ('nets', 35, 29), ('boat', 38, 33), ('crabpots', 34, 28), ('beacon', 37, 9),
        ('windpine', 13, 11, 0), ('windpine', 9, 9, 1), ('windpine', 24, 12, 0),
        ('windpine', 52, 9, 1), ('windpine', 5, 38, 0),
        ('bench', 58, 36),
        ('sealrock', 25, 42), ('blowhole', 48, 41),
    ],
    'maple_wood': [
        ('bigmaple', 27, 25), ('fallen', 22, 12), ('fallen', 50, 19),
        *[('leafpile', x, y, n % 3) for n, (x, y) in enumerate(
            [(25, 25), (20, 20), (11, 20), (38, 32), (16, 43), (34, 25), (22, 17), (41, 32),
             (57, 27), (21, 41)])],
        ('logstack', 18, 35), ('logstack', 17, 38), ('chopping', 20, 38), ('campfire', 24, 36),
        ('logseat', 23, 37), ('logseat', 25, 37),
        ('pavilion', 36, 8), ('lantern', 27, 18), ('lantern', 34, 15), ('lantern', 28, 10),
        ('lantern', 34, 10), ('lantern', 43, 12),
    ],
    'evergreen_wood': [
        ('biglog', 36, 11), ('fallen', 51, 12), ('fallen', 8, 34),
        ('mushroom', 6, 6, 0), ('mushroom', 11, 6, 1), ('mushroom', 5, 9, 2),
        ('mushroom', 12, 9, 0), ('mushroom', 7, 11, 1), ('mushroom', 10, 11, 2),
        ('feeder', 28, 19), ('stump', 13, 31), ('treehouse', 57, 40),
        ('mushroom', 38, 6, 1), ('mushroom', 24, 23, 0), ('mushroom', 44, 43, 2),
    ],
    'moonview_cave': [
        ('bigcrystal', 28, 19, 0), ('bigcrystal', 5, 5, 1), ('crystal', 12, 7, 0),
        ('crystal', 4, 10, 1), ('crystal', 11, 11, 2),
        *[('chime', 38 + 2 * n, y, n) for n, y in enumerate((10, 9, 8, 9, 10))],
        ('minecart', 17, 20), ('crystal', 31, 19, 1), ('crystal', 24, 22, 2),
        ('stalagmite', 45, 36, 0), ('stalagmite', 58, 35, 1), ('stalagmite', 47, 38, 1),
        ('stalagmite', 8, 35, 0), ('stalagmite', 13, 36, 1),
        ('bench', 52, 36),
    ],
    'tide_town': [('bench', 37, 9)],
    'mist_pines': [('fallen', 42, 32)],
    'ranch': [('hayroll', 14, 18), ('hayroll', 4, 13), ('hayroll', 53, 39), ('hayroll', 57, 42),
              ('hayroll', 6, 38),
              *rail(19, 33), ('lowrail', 21, 39), ('lowrail', 7, 29), ('lowrail', 55, 28)],
    'starfall_lake': [('telescope', 10, 7), ('bench', 7, 8)],
}

DECALS = {
    'white_sand': [
        ('ripples', 24, 3, 28, 9), ('ripples', 44, 3, 53, 9), ('ripples', 9, 14, 19, 20),
        ('ripples', 34, 14, 47, 20),
        ('poolrim', 13, 6, 21, 12, 2), ('ripples', 5, 28, 14, 32), ('ripples', 50, 29, 60, 34),
        ('tideline', 2, 30, 61, 40),
        ('planks', 40, 11, 47, 12), ('planks', 43, 13, 43, 21), ('planks', 43, 28, 43, 32),
        ('towel', 15, 31, 15, 31, 0), ('towel', 28, 32, 28, 32, 1), ('towel', 22, 32, 22, 32, 2),
        ('moat', 28, 33, 30, 35),
    ],
    'windmill_meadow': [
        *[('tulips', 6, 27 + n, 12, 27 + n, n) for n in range(4)],
        *[('tulips', 14, 27 + n, 21, 27 + n, n + 1) for n in range(4)],
        ('petals', 16, 15, 27, 20), ('straw', 50, 33, 61, 45), ('poolrim', 6, 35, 16, 42),
        ('flowers', 4, 34, 18, 44), ('daisies', 50, 3, 61, 17), ('daisies', 34, 9, 43, 14),
        ('daisies', 8, 3, 20, 13),
    ],
    'orchard_slope': [
        ('furrows', 21, 8, 27, 11), ('windfall', 35, 4, 47, 13), ('windfall', 5, 30, 14, 35),
        ('daisies', 34, 40, 45, 44),
        ('daisies', 51, 5, 60, 18), ('straw', 51, 31, 60, 36), ('windfall', 34, 28, 45, 37),
        ('daisies', 18, 28, 29, 41),
    ],
    'rocky_shore': [
        ('slabs', 34, 3, 55, 12), ('slabs', 22, 14, 29, 20), ('slabs', 3, 26, 8, 36),
        ('slabs', 36, 28, 49, 36), ('tideline', 2, 28, 61, 40),
        ('poolrim', 3, 27, 8, 35), ('poolrim', 41, 30, 48, 36),
    ],
    'maple_wood': [
        ('leafcarpet', 21, 19, 34, 30), ('leafcarpet', 4, 17, 16, 23),
        ('leafcarpet', 36, 19, 41, 24), ('leafcarpet', 14, 38, 24, 45),
        ('straw', 16, 35, 28, 40), ('steps', 37, 9, 39, 12),
    ],
    'evergreen_wood': [
        ('fairyring', 6, 6, 11, 10), ('ferns', 24, 14, 33, 21), ('ferns', 2, 38, 20, 45),
        ('ferns', 44, 37, 61, 45), ('ferns', 12, 27, 20, 33),
        ('ferns', 33, 12, 47, 21), ('needles', 34, 9, 45, 10),
    ],
    'moonview_cave': [
        ('rails', 9, 20, 23, 20), ('glowmoss', 44, 33, 60, 38), ('glowmoss', 3, 5, 13, 11),
        ('glowmoss', 34, 8, 48, 11), ('sunpatch', 50, 34, 55, 38),
        ('glowmoss', 2, 31, 14, 37), ('glowmoss', 26, 17, 31, 24), ('poolrim', 5, 5, 11, 10, 1),
    ],
    'tide_town': [('flowers', 38, 5, 49, 9), ('flowers', 35, 12, 41, 14)],
    'ranch': [('daisies', 3, 10, 16, 20), ('poolrim', 8, 13, 14, 17), ('daisies', 49, 34, 61, 45),
              ('daisies', 3, 33, 14, 44)],
    'starfall_lake': [('daisies', 4, 4, 16, 11)],
}

# Small things to do. `at` is the cell to walk to. `seats` lists the seated positions: pixels from
# the centre of `at` to the seat (dx, dy), pose, facing and draw order (pixels from `at`).
# Poses: sit, recline (deck chair), lie (sideways), swing, stomp (treading fruit), high (behind a
# railing). `pair` replaces the positions while both trainers are there: they sit side by side in
# the hammock instead of lying.
PLAY = {
    'white_sand': [
        dict(id='sand_castle', at=(29, 35), do='build', verb='堆一堆', name='沙堡', top=5),
        dict(id='sand_loungers', at=(20, 32), do='seat', verb='躺下', name='沙滩躺椅',
             seats=[(-24, -20, 'recline', 0, -14), (0, -20, 'recline', 0, -14)]),
        dict(id='sand_hammock', at=(24, 11), do='seat', verb='躺下', name='吊床',
             seats=[(-12, -29, 'lie', 0, -14)]*2,
             pair=[(-25, -27, 'sit', 0, -14), (1, -27, 'sit', 0, -14)]),
        dict(id='sand_lookout', at=(36, 32), do='seat', verb='爬上去', name='瞭望椅',
             seats=[(-12, -63, 'sit', 0, -14), (12, -63, 'sit', 0, -14)]),
        dict(id='sand_clam', at=(51, 6), do='look', verb='听一听', name='大贝壳'),
        dict(id='sand_drift', at=(10, 34), do='seat', verb='坐下', name='漂来的木头',
             seats=[(-24, -28, 'sit', 0, -14), (2, -28, 'sit', 0, -14)]),
    ],
    'windmill_meadow': [
        dict(id='mead_swing', at=(22, 19), do='seat', verb='荡秋千', name='大橡树',
             seats=[(-58, -37, 'swing', 0, 8), (34, -37, 'swing', 0, 8)]),
        dict(id='mead_hay', at=(56, 35), do='seat', verb='爬上去', name='干草堆',
             seats=[(-1, -50, 'sit', 0, -14), (24, -50, 'sit', 0, -14)]),
        dict(id='mead_picnic', at=(39, 12), do='seat', verb='坐下', name='野餐垫',
             seats=[(-9, -24, 'sit', 0, -10), (36, -24, 'sit', 0, -10)]),
    ],
    'orchard_slope': [
        dict(id='orch_stall', at=(38, 21), do='treat', verb='拿一个', name='自取果摊'),
        dict(id='orch_tub', at=(53, 34), do='seat', verb='踩一踩', name='果酱大桶',
             seats=[(0, -28, 'stomp', 0, -14), (24, -28, 'stomp', 0, -14)]),
        dict(id='orch_crow', at=(24, 11), do='look', verb='扶一扶', name='稻草人'),
        dict(id='orch_bench', at=(55, 13), do='seat', verb='坐下', name='坡顶长椅',
             seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)]),
    ],
    'rocky_shore': [
        dict(id='rock_cairn', at=(43, 20), do='build', verb='叠一块', name='石堆', top=6),
        dict(id='rock_beacon', at=(37, 10), do='look', verb='看一看', name='守夜石灯'),
        dict(id='rock_bench', at=(58, 37), do='seat', verb='坐下', name='看海长椅',
             seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)]),
    ],
    'maple_wood': [
        dict(id='maple_fire', at=(24, 37), do='seat', verb='烤一烤', name='火堆和红薯',
             seats=[(-24, 1, 'sit', 6, 10), (24, 1, 'sit', 2, 10)]),
        dict(id='maple_ring', at=(27, 26), do='seat', verb='坐下', name='大枫树',
             seats=[(-1, -22, 'sit', 0, -1), (25, -22, 'sit', 0, -1)]),
        dict(id='maple_tea', at=(38, 8), do='seat', verb='坐下', name='茶亭',
             seats=[(-23, -10, 'sit', 6, -2), (23, -10, 'sit', 2, -2)]),
    ],
    'evergreen_wood': [
        dict(id='ever_feed', at=(28, 20), do='feed', verb='撒一把', name='鸟食台'),
        dict(id='ever_stump', at=(13, 32), do='seat', verb='坐下', name='大树桩',
             seats=[(0, -32, 'sit', 0, -14), (24, -32, 'sit', 0, -14)]),
        dict(id='ever_tree', at=(57, 41), do='seat', verb='爬上去', name='观鸟树屋',
             seats=[(-14, -80, 'high', 0, -14), (38, -80, 'high', 0, -14)]),
    ],
    'moonview_cave': [
        dict(id='cave_chime', at=(42, 9), do='ring', verb='敲一敲', name='会唱歌的水晶', top=5),
        dict(id='cave_pool', at=(8, 10), do='look', verb='照一照', name='镜子池'),
        dict(id='cave_bench', at=(52, 37), do='seat', verb='坐下', name='天光下的长椅',
             seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)]),
    ],
    'tide_town': [
        dict(id='town_bench', at=(37, 10), do='seat', verb='坐下', name='花边长椅',
             seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)]),
    ],
    'starfall_lake': [
        dict(id='lake_scope', at=(10, 8), do='look', verb='看一看', name='望远镜'),
        dict(id='lake_bench', at=(7, 9), do='seat', verb='坐下', name='湖边长椅',
             seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)]),
    ],
}

# Where the beach ball starts.
BALL = ('white_sand', 25, 32)


def footprint(kind, x, y):
    return [(x + dx, y + dy) for dx, dy in SOLID.get(kind, ())]


def apply(name, rows):
    """Write this map's details into its cells. Called by regions.landscape before it computes
    what is reachable. A coordinate on a road, water or a tree is a mistake in the data and
    raises.
    """
    for char, y, x0, x1 in GROUND.get(name, ()):
        for x in range(x0, x1 + 1):
            if rows[y][x] in '.,':
                rows[y][x] = char
            elif char != '.':
                raise ValueError(('地面', name, char, x, y, rows[y][x]))
    for kind, x, y, *_ in PROPS.get(name, ()):
        for a, b in footprint(kind, x, y):
            if rows[b][a] not in '.,':
                raise ValueError(('物件', name, kind, a, b, rows[b][a]))
            rows[b][a] = '#'


def look(name):
    """The part the client draws: standing props and ground decals."""
    out = {}
    if name in PROPS:
        out['things'] = [list(p) for p in PROPS[name]]
    if name in DECALS:
        out['decals'] = [list(d) for d in DECALS[name]]
    return out
