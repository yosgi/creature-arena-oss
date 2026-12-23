"""Terrain of the north mountain: cuts a gorge into the generated snow map and lays out paths, the
sheep pen and the slope for the broken-bridge story (stories/north.py).
Only coordinates and functions that edit cells, without imports. regions.py calls shape();
web/north.js holds the same coordinates.
- 'V' is the gorge: impassable but not water, so no fishing. Its north side is a visible rock
face, its floor is in mist.
- The three bridge columns are always road ('=') on the map. The story treats them as a wall until
the bridge stands.
- The path along the cliff in the west is always open, so nobody has to wait for the bridge to
reach the maple wood.
"""
WIDTH, HEIGHT = 64, 48
DEPTH = 5

# The bridge: three columns from the north rim to the south rim.
BRIDGE_X = (31, 32, 33)
BRIDGE_TOP = 9
BRIDGE = frozenset((x, y) for x in BRIDGE_X for y in range(BRIDGE_TOP, BRIDGE_TOP+DEPTH))
SOUTH, NORTH = (32, 14), (32, 8)

# Houses. The cell below each door is road (`landmarks` in regions).
SHED, FARM, FORGE, STALL, HOME = (39, 18), (7, 18), (52, 16), (25, 31), (41, 6)
HOUSES = ((*SHED, 'north_shed'), (*FARM, 'north_farm'), (*FORGE, 'north_forge'),
          (*STALL, 'north_stall'), (*HOME, 'north_home'))

# The sheep pen: a fence with a two-cell gate in the east; outside it is the snow where the sheep
# run.
PEN = (11, 15, 18, 20)
PEN_GATE = ((18, 17), (18, 18))
FIELD = (19, 14, 30, 21)
# The slope where Hoppip gets blown to, and the front of the tea stall.
SLOPE = (5, 26, 29, 38)
TEA = (25, 33)


def gorge_top(x):
    """Row of the north rim in this column: high in the west, falling slowly to just north of the
    crossroads.
    """
    if x < 14:
        return 6
    if x < 23:
        return 6+(x-13)//3
    return BRIDGE_TOP


def gorge(x, y):
    return x >= 4 and gorge_top(x) <= y < gorge_top(x)+DEPTH


def quiet(x, y):
    """Where no wild partners spawn: the pen and its snow, the bridge heads and the place for the
    iron pot.
    """
    x0, y0, x1, y1 = PEN
    a0, b0, a1, b1 = FIELD
    return (x0 <= x <= x1 and y0 <= y <= y1 or a0 <= x <= a1 and b0 <= y <= b1
            or 28 <= x <= 38 and 13 <= y <= 17 or 46 <= x <= 52 and 27 <= y <= 32)


def shape(rows):
    """Edit rows, a list of character lists, in place."""
    def clear(x0, y0, x1, y1, keep='=#'):
        for y in range(y0, y1+1):
            for x in range(x0, x1+1):
                if rows[y][x] not in keep:
                    rows[y][x] = '.' if (x*7+y*5) % 11 else ','

    def pave(x, y):
        if rows[y][x] != '#':
            rows[y][x] = '='

    # Clear the ground around the homes, the snow outside the pen and the slope first.
    clear(5, 13, 30, 21)
    clear(34, 14, 45, 20)
    clear(47, 13, 59, 21)
    clear(*SLOPE)
    clear(34, 3, 50, 8)
    clear(26, 14, 38, 15)
    clear(41, 24, 52, 31)
    for x, y in ((9, 32), (18, 28), (13, 37), (20, 36)):
        if rows[y][x] != '=':
            rows[y][x] = 'R'
    # The gorge.
    for y in range(HEIGHT):
        for x in range(WIDTH):
            if gorge(x, y):
                rows[y][x] = 'V'
    # The cliff path: two cells wide, around the west end of the gorge and along the north rim to
    # the pass.
    for y in range(3, 23):
        rows[y][0] = rows[y][1] = 'R'
        for x in (2, 3):
            rows[y][x] = '.'
        pave(3, y)
        if y % 5 == 0:
            pave(2, y)
    for x in range(3, 31):
        for y in (3, 4):
            if rows[y][x] == 'R':
                rows[y][x] = '.'
        pave(x, 4)
    for x in range(4, 31):
        pave(x, 14 if x >= 9 else 12)
    for y in range(12, 15):
        pave(9, y)
    # Level ground at both bridge heads; the bridge itself always counts as road.
    for x in range(30, 35):
        for y in (7, 8, 14, 15):
            pave(x, y)
    for x, y in BRIDGE:
        rows[y][x] = '='
    # From Xiaotang's door to the bridge.
    for x in range(34, 42):
        pave(x, 7)
    # The pen: its fence stops people and sheep, and the two gate cells are open.
    x0, y0, x1, y1 = PEN
    for y in range(y0, y1+1):
        for x in range(x0, x1+1):
            rows[y][x] = '#' if x in (x0, x1) or y in (y0, y1) else '.'
    for x, y in PEN_GATE:
        rows[y][x] = '.'
    # From each door to the main road.
    for y in range(19, 23):
        pave(7, y)
        pave(39, y)
        pave(52, y-1)
    for x in range(26, 32):
        pave(x, 32)
