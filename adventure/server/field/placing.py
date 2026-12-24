"""A place of their own for each trainer at whatever both use.

Whoever talks to somebody or puts their hands on something walks to the nearest place beside it. When
the friend is there already, or on the way, that would be the same point and one would hide the other:
then it is the nearest free place at their side. Nobody is set anywhere, they walk, and the stick
always wins. Things with places of their own (`work` in map_detail.PLAY) only choose the nearer side,
which this keeps apart as well.
"""
from math import dist

from field.movement import direction
from stories.registry import hooks
from world.regions import (GATES, OUTDOORS, TILE, center, clear, keeper_cell, neighbours, route,
                           visible)

APART = 20  # pixels sideways between two at the same thing: then both faces are free
COVERS = 30  # pixels further south, somebody in front of another hides their face
REACH = 42  # pixels from the thing; places accept 46
BODY = 18  # pixels around somebody who stands there
EXIT = 46  # pixels around a road that leads away
SHOWS = 4  # seconds in which somebody looks at what they have just done
RING = [(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy]


def clash(a, b, same):
    """Whether two standing at a and b hide each other. same: both use the same thing."""
    return abs(a[0]-b[0]) < APART-.5 and (same or abs(a[1]-b[1]) < COVERS)


class Placing:
    """Mixed into Field."""

    def init_placing(self):
        self.turn = [None, None]  # (where, what to look at) of a trainer who steps aside

    def taken(self, i):
        """Where the friend of trainer i stands or is about to stand, or None."""
        j, z = 1-i, self.players[i]['region']
        if self.players[j]['region'] != z or self.fog_apart() or self.players[j].get('ride'):
            return None
        seat = self.rest_view(j, z) if z < OUTDOORS else None
        if seat:
            return [seat[0], seat[4]]
        follows = (self.solo and j or self.offline[j]) and not self.turn[j]
        return self.paths[j][0] if self.paths[j] and not follows else self.players[j]['pos']

    def bodies(self, i, things):
        """Where people and creatures of this map stand, without the ones trainer i goes to."""
        z = self.players[i]['region']
        rows = [r.pos for r in self.life.residents if r.z == z]
        rows += [center(s['x'], s['y']) for s in self.spots_for(i, z) ]
        return [q for q in rows if all(dist(q, t) > 6 for t in things)]

    def own_place(self, i, things, choices, key=None, reach=REACH, never=()):
        """The place from which trainer i uses something. things: its points; choices: the places
        beside it; key: which of them is preferred, the nearest without one; never: closed cells.
        """
        p = self.players[i]
        key = key or (lambda q: dist(q, p['pos']))
        best, friend = min(choices, key=key), self.taken(i)
        if not friend:
            return best
        same = min(dist(friend, t) for t in things) <= reach+4
        if not clash(best, friend, same):
            return best
        z = p['region']
        walls = {*self.walls(i, z), *never}
        exits = [center(g['x'], g['y']) for g in GATES[z] if g['kind'] == 'gate']
        doors = [center(g['x'], g['y']) for g in GATES[z] if g['kind'] != 'gate']
        exits = [q for q in exits if dist(q, best) > EXIT]
        folk = self.bodies(i, things)

        def stands(q, room=True):
            return (clear(q, z, walls) and min(dist(q, t) for t in things) > 12
                    and (min(dist(q, t) for t in things) <= reach or min(dist(q, c) for c in choices) <= TILE+2)
                    and all(dist(q, e) > EXIT for e in exits) and all(dist(q, d) > 14 for d in doors)
                    and any(q == c or visible(q, c, z, walls) for c in choices)
                    and (not room or all(dist(q, b) >= BODY for b in folk)))

        # Rather beside the friend than on the other side, and rather before the thing than behind it.
        def rank(q):
            return key(q)+14*(abs(q[1]-friend[1]) > 14)+10*(q[1] < min(t[1] for t in things)-6)
        spots = [[t[0]+dx*TILE, t[1]+dy*TILE] for t in things for dx, dy in RING]
        spots += [[q[0]+dx, q[1]] for q in (*choices, friend) for dx in (-TILE, TILE)]
        for room in (True, False):
            free = [q for q in [*choices, *spots] if stands(q, room) and not clash(q, friend, same)]
            for q in sorted(free, key=rank):
                if q == p['pos'] or route(p['pos'], q, z, True, walls):
                    return list(q)
        # No place at the side, as on a jetty: as far apart as it goes.
        rest = [[c[0]+u, c[1]+v] for c in choices for u in range(-24, 25, 6) for v in range(-24, 25, 6)]
        rest = [q for q in rest if stands(q, False)]
        far = max(rest, key=lambda q: (min(APART, abs(q[0]-friend[0])), dist(q, friend)), default=best)
        return far if dist(far, friend) > dist(best, friend) else best

    def crowded(self, i):
        """Whether this trainer and the friend hide each other where they stand."""
        friend = self.taken(i)
        return bool(friend and clash(self.players[i]['pos'], friend, False))

    def make_room(self, i, at=None):
        """Somebody who uses something (at, or what they attend to) in the very place of the friend
        steps to their side. A friend nobody plays keeps their distance already (walking.py)."""
        p, z = self.players[i], self.players[i]['region']
        if (self.paths[i] or not self.crowded(i) or p.get('ride')
            or self.solo or self.offline[1-i] or self.rest[i] or self.fights[i] or self.results[i] or p.get('battling') or self.held(i) or self.town_busy(i)):
            return
        at = at or self.attention(i)
        if not at or dist(at, p['pos']) > REACH+4:
            return
        walls = self.walls(i, z)
        x, y = (int(v//TILE) for v in at)
        around = [center(*q) for q in neighbours(x, y) if clear(center(*q), z, walls)]
        spot = self.own_place(i, [at], around or [p['pos']])
        way = route(p['pos'], spot, z, True, walls) if dist(spot, p['pos']) > 2 else []
        if way:
            self.paths[i], self.turn[i] = way, (spot, at)

    def halt(self, i):
        """Stop to listen. Returns the way this trainer was on to use something, for finish_step."""
        way = self.paths[i].copy() if self.walk_to[i] else []
        self.stop(i)
        return way

    def finish_step(self, i, way):
        """Whoever came to the same person walks the last steps to their own place while listening, and
        nobody stays standing in the friend."""
        at = self.attention(i)
        if at and way and dist(way[0], at) <= REACH+4:
            self.paths[i], self.turn[i] = way, (way[0], at)
        else:
            self.make_room(i)

    def tick_placing(self):
        for i, turn in enumerate(self.turn):
            if not turn:
                continue
            spot, at = turn
            p = self.players[i]
            if self.paths[i] and self.paths[i][0] == spot:
                continue
            self.turn[i] = None
            if not self.paths[i] and dist(p['pos'], spot) < 2:
                p['face'] = direction(at[0]-spot[0], at[1]-spot[1])

    # ---- What somebody is busy with ----
    def attention(self, i):
        """The point a trainer talks to, handles or watches from near, or None. Their partner keeps
        out of the way of it (web/world/aside.js).
        """
        p, z = self.players[i], self.players[i]['region']
        if p.get('ride') or self.fights[i] or self.results[i]:
            return None
        for attends in hooks('attends'):
            at = attends(self, i)
            if at:
                return list(at)
        talk = self.life.talk[i]
        if talk:
            n = talk['n']
            if talk['counter'] or self.life.serving(n):
                return center(*keeper_cell(n+OUTDOORS))
            return self.life.residents[n].pos.copy()
        panel = self.panel[i]
        if panel:
            staff = next((s for s in self.gym_staff(i) if s['id'] == panel[0]), None)
            spot = None if staff else self.location(panel[0], z)
            at = list(staff['pos']) if staff else center(spot['x'], spot['y']) if spot else None
            if at and dist(at, p['pos']) < 4*TILE:
                return at
            speaker = self.listen[i]
            if speaker is not None and speaker != i and self.panel[speaker] and not self.fog_apart():
                return self.attention(speaker)
            # A talk without a place of its own: with whoever stands beside, or the face at least.
            teller = self.life.teller(self, i)
            if teller is not None and self.life.residents[teller].z == z:
                return self.life.residents[teller].pos.copy()
            beside = min((r.pos for r in self.life.residents if r.z == z), key=lambda q: dist(q, p['pos']), default=None)
            return beside.copy() if beside and dist(beside, p['pos']) <= REACH+8 else self.ahead(p)
        s = self.egg_scene
        if s and s['home'] is None and s['egg'].z == z and dist(center(*s['egg'].at), p['pos']) < 6*TILE:
            return center(*s['egg'].at)
        line = self.life.lines[i]
        if line and line['z'] == z:
            return center(line['x'], line['y'])
        for key, at in self.play_at.items():
            thing = self.now-at < SHOWS and self.play_near(i, key)
            if thing:
                x, y = center(*thing['at'])
                return [x, y-TILE]
        return None

    def attend_view(self, z):
        here = [p['region'] == z and self.attention(n) for n, p in enumerate(self.players)]
        return [[round(v) for v in at] if at else None for at in here]

    @staticmethod
    def ahead(p):
        x, y = p['pos']
        return [x, y+TILE]
