"""Residents keep out of the picture of a trainer who is busy: sitting, working at something, fishing,
in a scene, on the starting line of a race.

The map is seen from the south, so whoever stands just south of a trainer covers them. Nobody walks
there or stops there meanwhile, and whoever already stands there steps aside and comes back later.
"""
from math import dist

from field.movement import direction
from stories import registry
from world.regions import OUTDOORS, TILE, cell, center, clear, route

LINGER = 3  # seconds the place stays free after the last thing they did, so that nobody goes to and fro
ACROSS, SOUTH, NORTH = 20, 36, 8  # pixels around the drawn feet in which somebody covers them
FAR = 5  # cells somebody steps aside at most
AHEAD = {0: (0, 1), 1: (-1, 1), 2: (-1, 0), 3: (-1, -1), 4: (0, -1), 5: (1, -1), 6: (1, 0), 7: (1, 1)}


def place_of(f, i):
    """(region, x, y, face) where a busy trainer is drawn, or None."""
    p = f.players[i]
    z = p['region']
    if z >= OUTDOORS or p.get('ride') or f.offline[i] and not (f.solo and i):
        return None
    drawn = f.rest_view(i, z)
    if drawn:
        return z, drawn[0], drawn[1], drawn[3]
    if not p['moving'] and (f.held(i) or f.life.lines[i] or any(at_it(f, i) for at_it in registry.hooks('engaged'))):
        return z, *p['pos'], p.get('face', 0)
    return None


def covering(x, y, face):
    """The cells on which somebody would stand in front of a trainer drawn at x, y."""
    u, v = cell([x, y])
    near = [(u+dx, v+dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1, 2)]
    out = {c for c in near if abs(center(*c)[0]-x) <= ACROSS and -NORTH <= center(*c)[1]-y <= SOUTH}
    dx, dy = AHEAD[face]
    return out | {(u, v), (u+dx, v+dy)}


def kept(f):
    """{region: cells to keep clear} now."""
    rows = f.life.__dict__.setdefault('engaged', [None, None])
    out = {}
    for i, p in enumerate(f.players):
        here = place_of(f, i)
        if here:
            rows[i] = here, f.now
        elif rows[i] and (p['moving'] or p['region'] != rows[i][0][0] or not 0 <= f.now-rows[i][1] < LINGER):
            rows[i] = None
        if rows[i]:
            z, *drawn = rows[i][0]
            out.setdefault(z, set()).update(covering(*drawn))
    scene = getattr(f, 'egg_scene', None)
    if scene and scene.get('aside'):  # where they stepped aside to watch, or are walking to
        out.setdefault(scene['egg'].z, set()).update(cell(spot) for spot in scene['aside'].values())
    race = getattr(f, 'race', None)
    if race and f.now < race['go']:  # nobody walks into the count, nor to the line while the two do
        for x, y in race['starts']:
            face = direction(race['goal'][0]-x, race['goal'][1]-y)
            out.setdefault(race['z'], set()).update(covering(x, y, face))
    return out


def aside(f, person, cells):
    """The way to the nearest free cell beside them, or None."""
    from field.spacing import beasts  # which imports life
    z, at = person.z, cell(person.pos)
    taken = cells | beasts(z) | {cell(p['pos']) for p in f.players if p['region'] == z}
    taken |= {cell(r.pos) for r in f.life.residents if r.z == z and r is not person}
    taken |= {tuple(c) for hook in registry.hooks('walls') for c in hook(f, z) or ()}
    spots = [(at[0]+dx, at[1]+dy) for dx in range(-FAR, FAR+1) for dy in range(-FAR, FAR+1)]
    spots = [c for c in spots if c not in taken and clear(center(*c), z)]
    for c in sorted(spots, key=lambda c: (abs(c[0]-at[0])+1.5*abs(c[1]-at[1]), c))[:8]:
        way = route(person.pos, center(*c), z, travel=True, blocked=taken-{at})
        steps = [person.pos, *way[::-1]]
        if way and sum(dist(a, b) for a, b in zip(steps, steps[1:])) < 2*FAR*TILE:
            return way
    return None


def make_room(f, person, cells):
    """Sends somebody aside who stands in these cells, and back when they are free again."""
    gone = getattr(person, 'aside', None)
    if person.waypoints and gone and person.waypoints[0] not in (gone['to'], gone['back']):
        gone = person.aside = None  # off to somewhere else: their hour has come
    if person.z >= OUTDOORS:
        person.aside = None
        return
    ends = person.waypoints[0] if person.waypoints else person.pos
    if cell(person.pos) in cells and cell(ends) in cells:
        way = aside(f, person, cells)
        if way:
            person.aside = dict(back=gone['back'] if gone else list(ends),
                                face=gone['face'] if gone else person.direction, to=way[0])
            person.waypoints = way
    elif gone and not person.waypoints:
        if dist(person.pos, gone['back']) < 1:
            person.direction, person.aside = gone['face'], None
        elif cell(gone['back']) not in cells | {cell(p['pos']) for p in f.players if p['region'] == person.z}:
            person.waypoints = route(person.pos, gone['back'], person.z, travel=True)
