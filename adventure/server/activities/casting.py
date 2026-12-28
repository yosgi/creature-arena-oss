"""Where the float lands when somebody fishes from the shore: on water that can be seen, and not on
anybody or on a boat. The button is only there while such a place exists, so a press always casts.
"""
from functools import lru_cache
from math import atan2, cos, dist, pi

from world import map_detail, seas
from world.regions import MAPS, OUTDOORS, REGION_IDS, TILE, ZONES, cell, center

SHORE = 40  # pixels from the feet to the nearest water: one stands right at the edge
NEAR, FAR = 26, 92  # pixels to the float
BEST = 56  # the length of an ordinary cast
SIDE, HEAD, FEET = 24, 54, 16  # what somebody covers: to each side, above their feet and below them
ASHORE = 72  # pixels to a creature that was just pulled out: first that, then the next cast
APART = 30  # pixels between two floats, and to whatever swims there
OVER = '~.,=+'  # what a line passes over


def water(z, x, y):
    rows = MAPS[z]['rows']
    return 0 <= y < len(rows) and 0 <= x < len(rows[y]) and rows[y][x] == '~'


def seen(z, x, y):
    """Whether this water is not hidden behind a tree or a rock in front of it."""
    rows = MAPS[z]['rows']
    return water(z, x, y) and all(
        y+n >= len(rows) or rows[y+n][x] not in hides for n, hides in ((1, 'TR'), (2, 'T')))


def drawn(pos, x, y):
    """The point where the float in this cell is drawn for somebody at pos (floatAt in web/rod.js)."""
    u, v = center(x, y)
    a, b = u-pos[0], v-pos[1]
    return (u+(-6 if a < 0 else 6), v) if abs(a) >= abs(b) else (u, v+(-14 if b < 0 else 4))


@lru_cache(None)
def screens(z):
    """What hides water on this map, as it is drawn: boats and tall things at the shore, in pixels."""
    out = list(seas.HULLS.get(REGION_IDS[z], ()))
    for kind, x, y, *_ in map_detail.PROPS.get(REGION_IDS[z], ()):
        if kind in map_detail.COVERS:
            u, v = x*TILE+12, y*TILE+21  # where a prop stands in its cell
            a, b, c, d = map_detail.COVERS[kind]
            out.append((u+a, v+b, u+c, v+d))
    return out


def hidden(z, pos, x, y):
    """Whether the float would lie on a boat or behind something."""
    u, v = drawn(pos, x, y)
    return any(a < u+5 and u-5 < c and b < v+4 and v-8 < d for a, b, c, d in screens(z))


def covers(body, at):
    """Whether a float at this point lies on somebody who stands at `body`."""
    return abs(at[0]-body[0]) < SIDE and -HEAD < at[1]-body[1] < FEET


def dry(f, z):
    """Whether a story keeps everybody from fishing in this zone now."""
    from stories import registry  # the stories import this module
    return any(hook(f, z) for hook in registry.hooks('dry'))


def kept_clear(f, z):
    """Pixel boxes (x0, y0, x1, y1) in which a story shows something in the water: no float lands on it."""
    from stories import registry
    return [box for hook in registry.hooks('no_float') for box in hook(f, z) or ()]


def landing(f, i, toward=None):
    """The cell where the float of trainer i lands from where they stand, or None when nobody can fish
    from here. toward: a cell somebody pointed at; otherwise where they look."""
    p = f.players[i]
    z, pos = p['region'], p['pos']
    if z >= OUTDOORS or ZONES[z].get('lava') or p.get('ride') or dry(f, z):
        return None
    x, y = cell(pos)
    if not any(water(z, u, v) and dist(center(u, v), pos) <= SHORE
               for u in range(x-1, x+2) for v in range(y-1, y+2)):
        return None
    bodies = [q['pos'] for q in f.players if q['region'] == z]
    bodies += [r.pos for r in f.life.residents if r.z == z]
    bodies += [center(s['x'], s['y']) for s in f.spots_for(i, z) if s.get('form') or s.get('trainer') is not None]
    floats = [center(q['x'], q['y']) for n, q in enumerate(f.life.lines) if q and n != i and q['z'] == z]
    beasts = [m['pos'] for m in f.local[z].values()]
    if any(m.get('hooked') and dist(m['pos'], pos) < ASHORE for m in f.local[z].values()):
        return None
    way = p.get('face', 0)*pi/4
    if toward:
        u, v = center(*toward)
        way = atan2(pos[0]-u, v-pos[1])
    boxes = kept_clear(f, z)
    rows, best, cost = MAPS[z]['rows'], None, 1e9
    for v in range(y-4, y+5):
        for u in range(x-4, x+5):
            at = center(u, v)
            d = dist(at, pos)
            if not NEAR <= d <= FAR or not seen(z, u, v) or hidden(z, pos, u, v):
                continue
            turn = 1-cos(atan2(pos[0]-at[0], at[1]-pos[1])-way)
            # The bank is drawn over the edge of the water: rather a cell with water all round.
            edge = sum(not water(z, u+a, v+b) for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            rank = abs(d-BEST)+60*turn+14*edge
            if (rank >= cost or any(covers(b, at) for b in bodies)
                or any(a < at[0] < c and b < at[1] < d for a, b, c, d in boxes)
                or any(dist(at, q) < APART for q in (*floats, *beasts))):
                continue
            line = [cell([a+(b-a)*n/12 for a, b in zip(pos, at)]) for n in range(1, 12)]
            if all(rows[b][a] in OVER for a, b in line):
                best, cost = (u, v), rank
    return best
