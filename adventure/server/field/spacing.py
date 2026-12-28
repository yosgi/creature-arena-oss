"""Where wild partners and residents may stand.
Spawning samples the walkable grass by farthest point, so each partner lands as far as possible
from the others. Nothing spawns within CLEAR cells of residents, story places, footprints, doors,
signposts, piers, shortcuts or obstacles, so an action button never picks a partner over a talk. A
replacement appears on the free cell furthest from the others in its zone.
A walking partner does not approach another within GAP, enter KEEP_OUT cells around a place, crowd
a resident, stray beyond ROAM from home or step onto a quiet cell of the map.
Residents stop only REST cells or more from battle places and doors, and walk around battle places
when they can.
"""
from collections import deque
from functools import lru_cache
import math

from activities.life import PASSAGES, PEOPLE, PIERS, STROLLS
from activities.skills import BY_ZONE
from field.give_way import past_corners
from field.trails import TRAILS
from stories.homeland import STORM_SPOT
from stories.meadow import ROAD_AWAKE
from world import maps, north_map
from world.places import SPOTS
from world.regions import (SITES, GATES, MAPS, SIGNS, OUTDOORS, STORM_ZONES, TILE, TOWN, ZONES, cell,
                           center, clear, neighbours, route, route_by_cells)
from world.terrain import in_square

# Cells (Chebyshev, as in regions.near_gate) kept free of spawns around these places.
CLEAR = 3
# Cells: a walking partner does not enter this range from outside.
KEEP_OUT = 2
# Pixels between two walking wild partners; closer than this they may only move apart.
GAP = 2*TILE
# Pixels from home. Friendly and curious ones follow a player up to 130
# (temperament.LEASH_SOCIAL); a charge is not limited.
ROAM = 150
# Cells (Chebyshev): residents do not stop this close to battle places and doors. test_layout.py
# uses the same value.
REST = 2
# A resident accepts a detour around battle places of up to this factor plus 4 cells; beyond that
# it walks straight.
DETOUR = 1.5
# Places where a battle can start: bosses, gyms, elites (at their den), legends and rival duels.
BATTLE_KINDS = ('boss', 'gym', 'elite', 'legend')
DUEL_SPOTS = ('rival2', 'rival3')
APART, STARTS = 3*TILE, 6  # pixels between two wild partners at the start of a game, and how often it is tried


@lru_cache(None)
def anchors(z):
    """Cells in zone z that a player walks up to and uses."""
    out = set()
    for n, person in enumerate(PEOPLE):
        outside = person[3]
        if outside[0] == z:
            out.add(tuple(outside[1:]))
            if n < len(STROLLS):
                out.add(tuple(STROLLS[n]))
    for k, s in SPOTS.items():
        if s['z'] == z:
            out.add((s['x'], s['y']))
            out.update(tuple(q) for q in TRAILS.get(k, ()))
    out.update((g['x'], g['y']) for g in GATES[z])
    out.update((x, y) for r, x, y, _ in SIGNS if r == z)
    if z in PIERS:
        out.add(tuple(PIERS[z]))
    for _, a, b, _ in PASSAGES:
        out.update(tuple(e[1:]) for e in (a, b) if e[0] == z)
    if z < OUTDOORS:
        out.update((o['x'], o['y']) for o in BY_ZONE[z])
    # Also the cells a battle place can move to: Snorlax awake, Raikou in a storm, elite dens.
    out |= battle_cells(z)
    return frozenset(out)


@lru_cache(None)
def guard(z):
    """Cell -> Chebyshev distance to the nearest place, for cells within CLEAR only."""
    near = {}
    for x, y in anchors(z):
        for dy in range(-CLEAR, CLEAR+1):
            for dx in range(-CLEAR, CLEAR+1):
                d = max(abs(dx), abs(dy))
                if d < near.get((x+dx, y+dy), CLEAR+1):
                    near[(x+dx, y+dy)] = d
    return near


@lru_cache(None)
def open_sites(z):
    """Cells where wild partners may spawn: grass more than CLEAR cells from any place."""
    near = guard(z)
    return tuple(tuple(q) for q in SITES[z] if cell(q) not in near)


@lru_cache(None)
def quiet_cells(z):
    """Cells where nothing wild appears or walks: what the map asks for, and the town square."""
    own = maps.quiet(ZONES[z]['id']) or ZONES[z].get('layout') == 'gorge' and north_map.quiet
    return frozenset((x, y) for y, row in enumerate(MAPS[z]['rows']) for x in range(len(row))
                     if own and own(x, y) or z == TOWN and in_square(x, y))


def near_grass(z, spot, n, others, gap=3*TILE):
    """The n open cells of grass closest to `spot`, at least `gap` from each other and from others.
    '.' may also be sand or a yard, but tufts (',') only grow in grass."""
    rows, found = MAPS[z]['rows'], []
    def grass(q):
        x, y = cell(q)
        return any(',' in row[max(0, x-1):x+2] for row in rows[max(0, y-1):y+2])
    for q in sorted(filter(grass, open_sites(z)), key=lambda q: math.dist(q, spot)):
        if len(found) < n and all(math.dist(q, o) >= gap for o in [*others, *found]):
            found.append(list(q))
    return found


@lru_cache(None)
def lattice(z, ox, oy):
    """Spawn candidates: every second open cell; ox and oy shift the grid."""
    sites = open_sites(z) or tuple(map(tuple, SITES[z]))
    grid = [q for q in sites if (cell(q)[0]+ox) % 2 == 0 and (cell(q)[1]+oy) % 2 == 0]
    taken = {cell(q) for q in grid}
    # Add one-cell paths and corners that fall between the grid lines, or they would stay empty
    # forever.
    for q in sites:
        x, y = cell(q)
        if not any((x+dx, y+dy) in taken for dx in (-1, 0, 1) for dy in (-1, 0, 1)):
            grid.append(q)
            taken.add((x, y))
    return grid


def spread(z, n, rng):
    """Choose n spawn cells in zone z by farthest-point sampling on the lattice.
    Each one lands as far as possible from the earlier ones. This keeps both the largest gap and
    the closest pair good without luck; picking from 24 random candidates crowded two partners in
    about 40% of seeds. In a small town one start in a hundred still leaves two too close: then
    another start is tried, and the best one counts.
    """
    best, most = None, -1
    for _ in range(STARTS):
        chosen = _spread(z, n, rng)
        apart = min((math.dist(a, b) for k, a in enumerate(chosen) for b in chosen[:k]), default=APART)
        if apart > most:
            best, most = chosen, apart
        if apart >= APART:
            break
    return best


def _spread(z, n, rng):
    grid = lattice(z, rng.randrange(2), rng.randrange(2))
    first = rng.choice(grid)
    # Squared distances. A little noise (under half a cell) breaks ties so that games differ.
    jitter = [rng.random()*TILE/2 for _ in grid]
    chosen, far = [first], [(x-first[0])**2+(y-first[1])**2 for x, y in grid]
    while len(chosen) < min(n, len(grid)):
        score = [f**.5+j for f, j in zip(far, jitter)]
        u, v = q = grid[score.index(max(score))]
        chosen.append(q)
        far = [f if f < (d := (x-u)**2+(y-v)**2) else d for f, (x, y) in zip(far, grid)]
    chosen = [list(q) for q in chosen]
    while len(chosen) < n:
        chosen.append(open_spot(z, chosen, rng))
    return chosen


def open_spot(z, others, rng, people=(), sites=None, tries=160):
    """Pick the open cell of zone z furthest from `others` (pixels), avoiding CLEAR cells around
    people.
    sites limits the choice (around a perch, or where an aggressive species may live); those far
    enough from places come first.
    """
    if sites is None:
        sites = open_sites(z) or tuple(map(tuple, SITES[z]))
    else:
        near = guard(z)
        sites = [q for q in sites if cell(q) not in near] or list(sites)
    pool = rng.sample(sites, min(tries, len(sites)))
    reach = (CLEAR+.5)*TILE
    free = [q for q in pool if all(math.dist(q, p) > reach for p in people)] or pool
    return list(max(free, key=lambda q: min((math.dist(q, o) for o in others),
                                            default=0)+rng.random()*TILE/2))


def peaceful(z, spot):
    """Whether this spot is on a quiet cell, where no trainer is chased or attacked."""
    return z < OUTDOORS and cell(spot) in quiet_cells(z)


@lru_cache(8)
def ways_to(z, goal, walls):
    """Cell -> next cell on the shortest way to the cell `goal` that keeps out of all places,
    except those around the goal itself."""
    near, out, todo = guard(z), {goal: goal}, deque([goal])
    while todo:
        q = todo.popleft()
        beside = near.get(q, CLEAR+1) <= KEEP_OUT
        for n in neighbours(*q):
            if n not in out and (beside or near.get(n, CLEAR+1) > KEEP_OUT) and clear(center(*n), z, walls):
                out[n] = q
                todo.append(n)
    return out


def roomy(z, pos, dest, home, others, people=(), roam=ROAM, quiet=True):
    """Whether a wild partner may walk from pos to dest without crowding, entering a place or
    straying from home. Moving outwards or into the open is always allowed. quiet=False: it may
    enter quiet cells.
    """
    if math.dist(dest, home) > roam and math.dist(dest, home) > math.dist(pos, home):
        return False
    if quiet and peaceful(z, dest) and not peaceful(z, pos):
        return False
    near = guard(z)
    # Entering KEEP_OUT from outside is refused. Partners that started inside, such as the
    # tutorial ones, walk normally.
    if near.get(cell(dest), CLEAR+1) <= KEEP_OUT < near.get(cell(pos), CLEAR+1):
        return False
    keep = (KEEP_OUT+.5)*TILE
    for p in people:
        d = math.dist(dest, p)
        if d < keep and d < math.dist(pos, p):
            return False
    for o in others:
        d = math.dist(dest, o)
        if d < GAP and d < math.dist(pos, o):
            return False
    return True


@lru_cache(None)
def battle_cells(z):
    """Every cell where a battle can start in zone z: the place itself, Snorlax awake, bosses that
    stepped aside, Raikou's landing in a storm and elite dens. Must agree with
    Points.locations and spots_for.
    """
    out = set()
    for k, s in SPOTS.items():
        if s['kind'] not in BATTLE_KINDS and k not in DUEL_SPOTS:
            continue
        if k == 'raikou' and z in STORM_ZONES and z != s['z']:
            out.add(STORM_SPOT)
        if s['z'] != z:
            continue
        if s['kind'] == 'elite':
            out.add(tuple(TRAILS[k][2]))
            continue
        out.add((s['x'], s['y']))
        if k == 'road':
            out.add(ROAD_AWAKE)
    return frozenset(out)


def _ring(points, r):
    return frozenset((x+dx, y+dy) for x, y in points for dx in range(-r, r+1)
                     for dy in range(-r, r+1))


@lru_cache(None)
def no_rest(z):
    """Cells where residents do not stop: within REST of battle places and exits."""
    return _ring(battle_cells(z) | {(g['x'], g['y']) for g in GATES[z]}, REST)


@lru_cache(None)
def rest_spot(z, x, y):
    """Where a resident should stop instead of (x, y): the nearest reachable cell outside no_rest,
    or the same cell when there is none.
    """
    avoid = no_rest(z)
    if (x, y) not in avoid:
        return x, y
    seen = {(x, y)}
    todo = deque([(x, y)])
    while todo:
        q = todo.popleft()
        if q not in avoid:
            return q
        for n in neighbours(*q):
            if n not in seen and clear(center(*n), z):
                seen.add(n)
                todo.append(n)
    return x, y


def _length(pos, path):
    """Length in pixels of a path from route(), which lists the destination first."""
    return sum(math.dist(a, b) for a, b in zip([pos]+path[::-1], path[::-1]))


def _walls(fights, ends, near):
    """Cells to avoid on a detour: within REST of a battle place. With near=True, only one cell
    around it counts near the start and the end, since a doorway often lies beside a battle
    place. The battle place itself is always blocked; start and end never are.
    """
    out = set()
    for c in _ring(fights, REST):
        if c in ends:
            continue
        gap = min(max(abs(c[0]-f[0]), abs(c[1]-f[1])) for f in fights)
        edge = min(max(abs(c[0]-e[0]), abs(c[1]-e[1])) for e in ends)
        if gap <= (min(REST, max(1, edge-1)) if near else REST):
            out.add(c)
    return out


@lru_cache(None)
def beasts(z):
    """Cells of the large creatures of a story that stay where they are."""
    return frozenset((s['x'], s['y']) for s in SPOTS.values() if s['z'] == z and s.get('stays'))


def stroll_route(pos, x, y, z):
    """Walk a resident around battle places and those who stay, as a soft rule: first avoid the full REST ring, then
    a one-cell ring near the start and end, then only the place itself. If all fail or the
    detour exceeds DETOUR plus 4 cells, take the normal route. Where a straight line would graze the
    corner of a wall, they go from cell to cell instead.
    """
    way, walls = _stroll(pos, x, y, z)
    return way if past_corners(pos, z, way) else route_by_cells(pos, center(x, y), z, walls) or way


def _stroll(pos, x, y, z):
    """The way and the cells it stays out of."""
    dest = center(x, y)
    plain = route(pos, dest, z, travel=True)
    fights = battle_cells(z) | beasts(z)
    if not plain or not fights:
        return plain, set()
    ends = {cell(pos), (x, y)}
    limit = DETOUR*_length(pos, plain)+4*TILE
    for walls in (_walls(fights, ends, False), _walls(fights, ends, True), set(fights)-ends):
        around = route(pos, dest, z, travel=True, blocked=walls)
        if around and _length(pos, around) <= limit:
            return around, walls
    return plain, set()
