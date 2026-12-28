"""Residents do not walk through trainers, nor through the partner at their heels.

They go round whoever is in their way. Where there is no room, or somebody runs towards them, they stop
until the way is free; then their cell is closed like that of anybody who stands (somebody.py), and the
trainer walks round them.
"""
from math import dist

from world.places import SPOTS
from world.regions import MAPS, TILE, cell, center, clear, route, route_by_cells, visible

ROOM = 19      # pixels from the middle of one person to the middle of the other
MOUNTED = 26   # the same for a rider
HEELS = 28     # how far a partner follows behind its trainer
AHEAD = 58     # pixels they look ahead
STOP = 12      # pixels before that at which they stop, if there is no way round
MEET = 34      # so close, somebody who comes towards them makes them stop
PATIENCE = 2.5  # seconds they wait where there is no way round
NEARLY = 2.5*TILE  # so close to where they want to be, they also can stop here
SLACK = 1.5    # pixels they may come closer on the way to the middle of their own cell
AGAIN = .5     # seconds until they look for another way


def in_the_way(f, z):
    """[position, room it needs, whether it walks, the step it just made] of trainers, partners and
    whoever stands there for a story."""
    out = []
    for i, p in enumerate(f.players):
        if p['region'] != z or f.offline[i] and not f.solo:
            continue
        pos, trail = list(p['pos']), f.heels[i]
        step = [a-b for a, b in zip(pos, f.stepped[i] or pos)]
        moves = bool(p.get('moving'))
        out.append((pos, MOUNTED if p.get('ride') else ROOM, moves, step))
        if trail and not p.get('ride') and dist(trail[0], pos) > ROOM:
            out.append((trail[0], ROOM, moves, step))
    return out+[(pos, ROOM, False, (0, 0)) for pos in f.story_people(z)]


def follow(f):
    """Keeps the way each trainer came, as long as the partner behind them needs it."""
    for i, p in enumerate(f.players):
        pos, trail = list(p['pos']), f.heels[i]
        if trail and (dist(trail[-1], pos) > 3*TILE or f.heels_in[i] != p['region']):
            trail.clear()  # came through a door
        f.heels_in[i] = p['region']
        if not trail or dist(trail[-1], pos) > 2:
            trail.append(pos)
        while len(trail) > 1 and dist(trail[1], pos) >= HEELS:
            trail.pop(0)


def meets(person, way, others):
    """How far along the way somebody is in it, or None. Whoever is close already may walk away from them."""
    at, gone = person.pos, 0
    for q in reversed(way):
        far = dist(at, q)
        n = max(1, round(far/6))
        for k in range(1, n+1):
            here = [a+(b-a)*k/n for a, b in zip(at, q)]
            if gone+far*k/n > AHEAD:
                return None
            for pos, room, *_ in others:
                if dist(here, pos) < min(room, dist(person.pos, pos)-SLACK):
                    return gone+far*k/n
        at, gone = q, gone+far
    return None


def past_corners(at, z, way):
    """Whether nobody's feet touch the corner of a wall or the water on this way from `at`."""
    for q in reversed(way):
        n = max(1, round(dist(at, q)/2))
        if not all(clear([a+(b-a)*k/n for a, b in zip(at, q)], z) for k in range(1, n+1)):
            return False
        at = q
    return True


def around(f, person, others, kept):
    """Another way to the same place, past everybody."""
    from field.spacing import battle_cells
    z, (x, y) = person.z, cell(person.pos)
    stay = {(s['x'], s['y']) for s in SPOTS.values() if s['z'] == z and s.get('stays')}
    taken = stay | set(kept) | set(battle_cells(z))
    for pos, room, *_ in others:
        a, b = cell(pos)
        taken |= {(a+dx, b+dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)
                  if dist(center(a+dx, b+dy), pos) < room}
    taken -= {(x, y)}
    goal = person.waypoints[0]
    if cell(goal) in taken:
        return None
    # Straight past the corner of a cell can still be too close; then from cell to cell.
    for way in (route(person.pos, goal, z, True, taken), route_by_cells(person.pos, goal, z, taken)):
        # Straight on to the goal as soon as they are past.
        for k in range(len(way)-1, 0, -1):
            short = [way[0], *way[k:]]
            if (visible(way[k], way[0], z, taken) and meets(person, short, others) is None
                    and past_corners(person.pos, z, short)):
                return short
        if way and meets(person, way, others) is None and past_corners(person.pos, z, way):
            return way
    return None


def give_way(f, person, kept=frozenset()):
    """Whether this resident stands still for now. May give them another way. kept: more cells to stay
    out of."""
    person.met = False  # whether somebody is so close that they count as standing (somebody.py)
    if not person.waypoints or not 0 <= person.z < len(MAPS):
        return False
    others = in_the_way(f, person.z)
    person.met = any(dist(pos, person.pos) < MEET for pos, *_ in others)
    for pos, _, moves, step in others:
        gap = dist(pos, person.pos)
        nearer = dist([a+b for a, b in zip(pos, step)], person.pos) < gap-.1
        if moves and gap < MEET and nearer and waits(f, person):
            return True
    far = meets(person, person.waypoints, others)
    if far is None:
        person.waits = None
        return False
    if f.now >= getattr(person, 'looks', 0):
        person.looks = f.now+AGAIN
        way = around(f, person, others, kept)
        if way:
            person.waypoints, person.waits = way, None
            return False
    if far > STOP:
        return False
    if not waits(f, person):
        goal = person.waypoints[0]
        if dist(goal, person.pos) > NEARLY or all(dist(goal, pos) >= room for pos, room, *_ in others):
            return False  # through a narrow way, and on
        # Somebody stands where they want to be: they stay here until it is free (elbow_room.py).
        person.aside = dict(back=list(goal), face=person.direction, to=list(person.pos))
        person.waypoints = []
    return True


def waits(f, person):
    if getattr(person, 'waits', None) is None:
        person.waits = f.now
    return f.now-person.waits < PATIENCE
