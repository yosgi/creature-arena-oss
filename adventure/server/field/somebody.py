"""Where people stand, and that nobody walks through them or stops inside them.

The cell of whoever stands, sits or sleeps is closed to trainers like a wall. It stays open where it
would close a way (a narrow road, a door, a jetty), for a trainer who is in it already because that
person came to them, and for the students in gyms, where the floor is part of the puzzle.
"""
import math

from stories.registry import hooks, place_hook
from world.map_detail import PLAY
from world.places import SPOTS
from world.regions import (GATES, GYM_ROOMS, MAPS, OUTDOORS, SIGNS, TILE, Z, cell, center, clear,
                           counter_cell, neighbours, sign_landing)

# People of the stories among the places. Whoever has the look of a person (`trainer`), in the list of
# places or in what the page is told now, is known without this list, and a map names the ones it draws
# itself with the hook `people`.
PEOPLE_AT = {'bay_aunt', 'bay_man', 'bay_elder', 'hall_keeper', 'ashore', 'fog_granny', 'school_keeper',
             'north_mubo', 'north_tang', 'north_rope', 'stone', 'timber', 'valley_granny', 'valley_alu',
             'valley_gu', 'valley_guest', 'ahe_mother', 'farm_weaver', 'farm_shepherd', 'farm_dairy',
             'farm_kid', 'farm_reins'}
HALLS = {Z(room) for room in GYM_ROOMS}
LARGE = 14  # pixels by which a large creature is wider than a person, to each side
WIDE, DEEP = 19, 21  # pixels from somebody within which one of the two hides the other's face
SETTLED = .4  # seconds without a step until somebody of a story counts as standing
RING = [(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy]


def kept_free(z):
    """Cells that something else needs: ways out and the places from which things are used."""
    out = {c for g in GATES[z] for c in ((g['x'], g['y']), (g['x'], g['y']+1), (g['x'], g['y']-1))}
    out |= {g['landing'] for row in GATES for g in row if g['to'] == z}
    if z < OUTDOORS:
        out.add(sign_landing(z))
        out |= {(p['at'][0]+n, p['at'][1]) for name, rows in PLAY.items() if Z(name) == z for p in rows
                for n in {0, *range(*(lambda w: (min(w), max(w)+1))(p.get('wide', (0, 0))))}}
    else:
        x, y = MAPS[z].get('inspect', (0, 0))
        out |= {(x, y+1), counter_cell(z)}
    return out


KEPT, SOMEBODY = {}, {}  # by region, worked out once
for _s in SPOTS.values():  # `stays`: a large creature of a story that never leaves its place
    if 'trainer' in _s or _s.get('stays') or _s['id'] in PEOPLE_AT or place_hook(_s['id'], 'point'):
        SOMEBODY.setdefault(_s['z'], []).append(_s)


def closes_a_way(c, z, walls):
    """Whether the ground around this cell falls apart without it."""
    free = {q for q in ((c[0]+dx, c[1]+dy) for dx, dy in RING) if clear(center(*q), z, walls)}
    beside = [q for q in neighbours(*c) if q in free]
    if len(beside) < 2:
        return False
    seen, todo = {beside[0]}, [beside[0]]
    while todo:
        for q in neighbours(*todo.pop()):
            if q in free and q not in seen:
                seen.add(q)
                todo.append(q)
    return not seen.issuperset(beside)


class Somebody:
    """Mixed into Field."""

    def init_somebody(self):
        self.standing = {}  # region -> (what it was worked out from, cells)
        self.went = {}  # person of a story -> (where they are, since when)

    def people(self, z, walking=False):
        """Pixels of everybody who stands, sits or sleeps on this map, trainers not included. walking:
        with those who are on their way."""
        return [r.pos for r in self.life.residents
                if r.z == z and (walking or r.met or not r.moving)]+self.story_people(z, walking)

    def story_people(self, z, walking=False):
        out = []
        for s in SOMEBODY.get(z, ()):
            here = self.place_now(s, z)
            if here and ('trainer' in here or s.get('stays') or s['id'] in PEOPLE_AT):
                if not walking and self.on_their_way(s['id'], center(here['x'], here['y'])):
                    continue
                out.append(center(here['x'], here['y']))
                if s.get('stays'):  # so large that it hides whoever stands behind it
                    out.append(center(here['x'], here['y']-1))
        out += [center(*c) for c in self.leader_cells(z)]
        for people in hooks('people'):
            out += people(self, z) or ()
        return out

    def on_their_way(self, key, pos):
        at, since = self.went.get(key, (pos, self.now-SETTLED))
        if math.dist(at, pos) > .1:
            since = self.now
        self.went[key] = pos, since
        return self.now-since < SETTLED

    def leader_cells(self, z):
        room = self.gym_rooms.get(z) if z in HALLS else None
        return room.leader_cells() if room else []

    def people_cells(self, z):
        """The closed cells. Nobody comes or goes more often than a few times in a second."""
        if z in HALLS:
            return frozenset(self.leader_cells(z))
        key = (int(self.now*4), len(self.flags),
               *(cell(r.pos) for r in self.life.residents if r.z == z and (r.met or not r.moving)))
        old = self.standing.get(z)
        if old and old[0] == key:
            return old[1]
        self.standing[z] = (key, frozenset())  # whoever asks for walls below does without people
        if z not in KEPT:
            KEPT[z] = kept_free(z)
        walls, out = set(self.walls(0, z)), set()
        for c in sorted({cell(p) for p in self.people(z)}):
            if c not in KEPT[z] and not closes_a_way(c, z, walls | out):
                out.add(c)
        self.standing[z] = (key, frozenset(out))
        return self.standing[z][1]

    def inside(self, i, walking=False):
        """Whether this trainer stands in somebody, or hides them."""
        p = self.players[i]
        return self.hides(p['pos'], p['region'], walking)

    def flanks(self, z):
        """The large creatures here, which cover a trainer right beside them as well."""
        places = [self.place_now(s, z) for s in SOMEBODY.get(z, ()) if s.get('stays')]
        return [center(s['x'], s['y']) for s in places if s]

    def hides(self, pos, z, walking=False):
        return (any(abs(pos[0]-q[0]) < WIDE and abs(pos[1]-q[1]) < DEEP for q in self.people(z, walking))
                # Those who pet it stand a little further back (PET_BACK in stories/dragon_photo.py).
                or any(abs(pos[0]-q[0]) < WIDE+LARGE and -14 < pos[1]-q[1] < DEEP for q in self.flanks(z)))

    def beside_somebody(self, i, pos):
        """Where a tap on the map leads: beside the person when it hit one, else the point itself."""
        p, z = self.players[i], self.players[i]['region']
        c, walls = cell(pos), self.walls(i, z)
        if c not in self.people_cells(z) or c not in walls:
            return pos
        free = [q for q in (center(*n) for n in neighbours(*c)) if clear(q, z, walls)]
        return min(free, key=lambda q: math.dist(q, p['pos']), default=pos)
