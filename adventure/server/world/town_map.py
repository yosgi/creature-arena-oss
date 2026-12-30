"""Terrain of Maple town: four blocks, the loop line, the river and the old bridge. Only cells,
without imports, because zones.py and terrain.py import it.
Coordinates are cells; the centre line of the track is in pixels (24 per cell). The train runs
clockwise: Central (north), Sprout (east), Park (south), Market (west), Central.
"""
from math import hypot, pi, cos, sin

TILE = 24
W, H = 64, 48
# The loop line.
LEFT, TOP, RIGHT, BOTTOM = 8, 16, 56, 32
RADIUS = 2  # corner radius (cells)
SPEED = 104  # pixels per second, a little faster than walking so that the ride is worth it
DWELL = 7  # seconds at each stop
# Stops: id, name, cell of the engine when it stands, waiting place (position in SPOTS), cell to
# get off.
STATIONS = [
    dict(id='central', name='中央站', stop=(31, TOP), wait=(30, 17), land=(30, 18)),
    dict(id='sprout', name='晨芽站', stop=(RIGHT, 22), wait=(55, 21), land=(54, 22)),
    dict(id='park', name='游乐园站', stop=(38, BOTTOM), wait=(40, 33), land=(40, 34)),
    dict(id='market', name='红叶桥站', stop=(LEFT, 26), wait=(9, 27), land=(10, 27)),
]
# Large structures without an interior: door column, bottom row, look (drawn in web/town_art.js).
# They cover 2*SIZE+1 columns and 3 rows. The houses one can enter are in zones.ROOM_TABLE.
SIZE = dict(town_clock=1, sprout=3)
LANDMARKS = [(37, 28, 'town_stage'), (23, 43, 'town_wheel'), (28, 38, 'town_drums'),
             (57, 36, 'town_carousel')]
# Stalls: column and row of the middle cell, look. Each blocks three cells.
STALLS = [(11, 20, 'koi'), (19, 20, 'ring'), (19, 28, 'sugar'), (11, 29, 'fruit'), (36, 34, 'ice')]
# People who sit all day: cell, look, outfit and the partner beside them, or None (web/town.js).
SITTERS = [(29.2, 20.3, 3, 'blue_dress', 'eevee'), (35.2, 20.4, 6, 'fisher', 'psyduck'),
           (4, 15.4, 7, 'granny', None), (18.6, 36.3, 1, 'fisher', 'marill'),
           (49.6, 19.4, 2, 'labcoat', None), (52.4, 24.6, 1, 'explorer', 'growlithe'),
           (24.6, 24.6, 5, 'rose_dress', 'togepi'), (36, 35.2, 4, 'trainer', 'vulpix'),
           (39.5, 39.6, 6, 'festival', 'jigglypuff'), (46, 39.6, 2, 'baker', 'sentret')]
# Who minds a game stands beside its place, pixels from the middle of it (web/town.js).
KEEPERS = dict(game_koi=(-26, -2), game_ring=(26, -2), game_contest=(-22, 2), game_ferris=(26, -2),
               game_race=(-20, 0), game_drums=(24, 0), game_photo=(24, 2), game_delivery=(-20, -2))
FOUNTAIN = (32, 21)  # three cells wide, two high
DOCK = [(54, 19), (54, 20)]  # loading bay behind Sprout Biotech
RACE = dict(x=43, y=39.5, rx=7.2, ry=3.4)  # centre line of the race track (an ellipse)
BRIDGE = range(23, 26)  # the old red-leaf bridge
BOARDWALK = range(34, 36)
RIVER = range(14, 17)
LAGOON = (15, 40, 5.6, 4.6)
# The freight line leaves the main line, passes the siding where the wagon waits, and turns north through
# a cut in the wood. Only a signal at its end stands in the way (maps/maple_bridge.py).
CUT = 58
# The railway that crosses the maple wood.
WOOD_RAIL = 30


def rail_cells():
    """Cells of the loop line, with corners as right angles (the curve lies inside)."""
    out = {(x, y) for x in range(LEFT, RIGHT+1) for y in (TOP, BOTTOM)}
    return out | {(x, y) for y in range(TOP, BOTTOM+1) for x in (LEFT, RIGHT)}


RAILS = rail_cells()


def in_lagoon(x, y):
    cx, cy, rx, ry = LAGOON
    return ((x-cx)/rx)**2+((y-cy)/ry)**2 < 1


def on_track(x, y):
    """Cells of the race track: about one cell around the centre line."""
    a = ((x-RACE['x'])/(RACE['rx']+1.1))**2+((y-RACE['y'])/(RACE['ry']+1.1))**2
    b = ((x-RACE['x'])/(RACE['rx']-1.1))**2+((y-RACE['y'])/(RACE['ry']-1.1))**2
    return a <= 1 <= b


def layout(rows):
    """Lay out the whole town in place. rows holds 48 lists of 64 characters."""
    def fill(x0, x1, y0, y1, k):
        for y in range(y0, y1+1):
            for x in range(x0, x1+1):
                rows[y][x] = k

    for y in range(H):
        for x in range(W):
            edge = min(x, y, W-1-x, H-1-y) < 2
            rows[y][x] = 'T' if edge else ',' if (x*7+y*13) % 11 == 0 else '.'
    # Woods around the town: north of the railway and in the two southern corners.
    for y in range(2, 6):
        for x in range(2, 62):
            if (x*5+y*3) % 7 < 3 and not 46 < x < 54:
                rows[y][x] = 'T'
    for x, y in [(3, 23), (3, 27), (4, 30), (11, 17), (12, 31), (18, 17), (21, 17), (18, 31),
                 (23, 26), (21, 31), (35, 21), (35, 17), (34, 27), (41, 28), (30, 30), (45, 17),
                 (45, 21), (46, 26), (60, 27), (60, 31), (59, 29), (22, 34), (25, 35), (33, 36),
                 (34, 43), (34, 45), (52, 36), (53, 44), (60, 40), (60, 44), (20, 45), (28, 45),
                 (8, 44), (3, 36), (3, 42), (9, 35), (4, 33), (59, 33), (12, 11),
                 (52, 12)]:
        rows[y][x] = 'T'
    # The river enters from the north, crosses the market, widens to a small lake beside the park
    # and leaves south.
    for y in range(H):
        for x in RIVER:
            rows[y][x] = '~'
        for x in range(2, 30):
            if in_lagoon(x, y):
                rows[y][x] = '~'
    # Main street and square.
    fill(9, 61, 23, 25, '=')
    fill(62, 62, 24, 24, '=')  # the lane to the east leaves between two trees
    fill(27, 37, 17, 22, '=')
    fill(29, 42, 26, 31, '=')
    fill(31, 33, 14, 41, '=')
    fill(17, 60, 14, 15, '=')
    fill(3, 13, 14, 15, '=')
    fill(17, 55, 31, 31, '=')
    fill(17, 21, 21, 30, '=')
    fill(9, 13, 17, 31, '=')
    fill(5, 6, 21, 41, '=')
    fill(7, 7, 23, 25, '=')
    fill(46, 55, 21, 22, '=')
    fill(54, 55, 17, 31, '=')
    fill(57, 60, 21, 22, '=')
    fill(24, 24, 21, 22, '=')
    fill(40, 40, 21, 22, '=')
    fill(43, 53, 26, 27, '=')
    fill(43, 43, 28, 30, '=')
    # The park: the avenue, paths to the Ferris wheel and the drums, and the boardwalk by the
    # lake.
    fill(18, 58, 33, 34, '=')
    fill(26, 31, 39, 40, '=')
    fill(20, 31, 44, 44, '=')
    fill(20, 20, 35, 44, '=')
    fill(31, 33, 41, 45, '=')
    fill(32, 32, 46, 46, '=')  # the road to the orchards, closed at its last three cells (zones.ROAD_ENDS)
    fill(55, 59, 37, 37, '=')
    fill(59, 59, 33, 37, '=')
    # The road to the small platform for the misty woods, and the platform for the long-distance
    # train.
    fill(50, 51, 8, 14, '=')
    fill(3, 60, 7, 9, '.')
    fill(CUT-1, CUT+1, 1, 6, '.')
    fill(50, 50, 7, 9, '=')
    # The canal runs on under the main line, which crosses it on a trestle that nobody can walk on. In the west the
    # line comes out of a tunnel, in the east it leaves the picture through a gap in the trees.
    fill(RIVER[0], RIVER[-1], 7, 9, '~')
    fill(62, 63, 7, 9, 'R')
    fill(36, 37, 10, 15, '=')
    fill(27, 27, 10, 15, '=')
    fill(27, 37, 10, 10, '=')
    for y in range(34, 46):
        for x in range(33, 53):
            if on_track(x, y):
                rows[y][x] = '='
    for y in list(BRIDGE)+list(BOARDWALK):
        for x in RIVER:
            rows[y][x] = '+'
    fill(7, 13, 34, 35, '=')
    fill(17, 19, 34, 35, '=')
    # Rails can be crossed on level ground; over the river they are a trestle that nobody can walk
    # on.
    for x, y in RAILS:
        rows[y][x] = '~' if x in RIVER else '='
    for x, y, _ in STALLS:
        fill(x-1, x+1, y, y, '#')
    x, y = FOUNTAIN
    fill(x-1, x+1, y-1, y, '#')
    for x, y in DOCK:
        rows[y][x] = '#'


def wood_line(rows):
    """Railway through the maple wood: clear its row. The river stays, and the train crosses on a
    trestle.
    """
    for y in (WOOD_RAIL-1, WOOD_RAIL):
        for x in range(W):
            if rows[y][x] in 'TR' and 2 <= x < W-2:
                rows[y][x] = '.'


def track():
    """The loop as straight lines [(length, start, heading)] and arcs [(length, centre, start
    angle)], clockwise from after the top-left corner.
    """
    l, t, r, b = (v*TILE+12 for v in (LEFT, TOP, RIGHT, BOTTOM))
    q = RADIUS*TILE
    arc = q*pi/2
    return [('line', r-l-2*q, (l+q, t), 0), ('arc', arc, (r-q, t+q), -pi/2),
            ('line', b-t-2*q, (r, t+q), pi/2), ('arc', arc, (r-q, b-q), 0),
            ('line', r-l-2*q, (r-q, b), pi), ('arc', arc, (l+q, b-q), pi/2),
            ('line', b-t-2*q, (l, b-q), -pi/2), ('arc', arc, (l+q, t+q), pi)]


TRACK = track()
LENGTH = sum(s[1] for s in TRACK)


def at(d):
    """Position and heading (x, y, angle) after d pixels along the loop."""
    d %= LENGTH
    for kind, size, (x, y), a in TRACK:
        if d <= size:
            if kind == 'line':
                return x+cos(a)*d, y+sin(a)*d, a
            q = RADIUS*TILE
            k = a+d/q
            return x+cos(k)*q, y+sin(k)*q, k+pi/2
        d -= size
    raise AssertionError(d)


def along(x, y):
    """Nearest point of the loop to pixel (x, y): distance along the loop from its start, and how
    far away it is.
    """
    best = min(range(int(LENGTH)), key=lambda d: hypot(at(d)[0]-x, at(d)[1]-y))
    p = at(best)
    return best, hypot(p[0]-x, p[1]-y)


STOPS = [along(s['stop'][0]*TILE+12, s['stop'][1]*TILE+12)[0] for s in STATIONS]
