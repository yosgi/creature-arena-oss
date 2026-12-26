"""Outdoor details: the landmarks, ground patches and small things to do of every map.

The rows themselves are in world/maps/, one file per map; its __init__.py explains the lists. This
module puts them together, with the props that several maps use. Pure data, because terrain.py and
looks.py need it. web/map_props.js, web/map_detail.js and web/maps/ draw them. After adding
something, run test_map_detail.py and walk_audit.py.
"""
from world import maps

# Blocked cells of the shared props relative to the standing cell, as (column, row).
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


GROUND, PROPS, DECALS = (maps.rows_of(t) for t in ('GROUND', 'PROPS', 'DECALS'))
SOLID = maps.merged('SOLID', SOLID)
COVERS = maps.merged('COVERS')

# Small things to do. `at` is the cell to walk to. `seats` lists the seated positions: pixels from
# the centre of `at` to the seat (dx, dy), pose, facing and draw order (pixels from `at`).
# `stand`: for things one works at, where player 1 and 2 stand: (dx, dy, facing); the map's `tools`
# draw what they hold. `aim`: the cell the thing is in, from `at`; the default is the one above.
# `shut`: there only while the road to that zone is closed, with the cells it blocks in `walls`.
# `closed`: (zone, lines), other words while the road to that zone is closed.
# Poses: sit, recline (deck chair), lie (sideways), swing, stomp (treading fruit), high (behind a
# railing). `pair` replaces the positions while both trainers are there: they sit side by side in
# the hammock instead of lying.
PLAY = maps.rows_of('PLAY')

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
