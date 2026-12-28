"""A place of their own for each trainer at whatever both use.

Whoever talks to somebody or puts their hands on something walks to the nearest place beside it. When
the friend is there already, or on the way, that would be the same point and one would hide the other:
then it is the nearest free place at their side. Nobody is set anywhere, they walk, and the stick
always wins. Things with places of their own (`work` in map_detail.PLAY) only choose the nearer side,
which this keeps apart as well.
"""
import math
from math import dist

from field.movement import direction, step_player
from field.somebody import HALLS, RING
from stories.registry import hooks
from world.regions import (GATES, OUTDOORS, TILE, cell, center, clear, keeper_cell, neighbours, route,
                           route_by_cells, visible)

APART = 20  # pixels sideways between two at the same thing: then both faces are free
COVERS = 30  # pixels further south, somebody in front of another hides their face
REACH = 42  # pixels from the thing; places accept 46
BODY = 18  # pixels around somebody who stands there
EXIT = 46  # pixels around a road that leads away
PATIENCE = .8  # seconds two stand still in one place before one steps to the side
DETOUR = TILE*5  # pixels somebody walks further for a place beside the friend
BEHIND = 32  # pixels along a lane of one cell in which one can only stand behind the other
THROW = 102  # pixels a ball can be thrown (capture.py)
SHOWS = 4  # seconds in which somebody looks at what they have just done


def clash(a, b, same):
    """Whether two standing at a and b hide each other. same: both use the same thing."""
    return abs(a[0]-b[0]) < APART-.5 and (same or abs(a[1]-b[1]) < COVERS)


def walks(a, b, z, walls):
    """Whether steps of every usual length get from a to b. A step goes along x and then along y, so a
    slanted one can hang at the corner of a wall that the line itself passes."""
    for stride in (3, 8, 14):
        x, y = a
        while dist((x, y), b) > .5:
            k = min(1, stride/dist((x, y), b))
            u, v = step_player(x, y, (b[0]-x)*k, (b[1]-y)*k, z, walls)
            if dist((u, v), b) > dist((x, y), b)-stride*k*.2:
                return False
            x, y = u, v
    return True


def way_to(pos, spot, z, walls):
    """The route there, with a bend where a slanted leg would hang at a wall; [] when none can be walked."""
    way, a = [], list(pos)
    for b in reversed(route(pos, spot, z, True, walls)):
        bends = [[], [[b[0], a[1]]], [[a[0], b[1]]]]
        bend = next((c for c in bends if all(walks(u, v, z, walls) for u, v in zip([a, *c], [*c, b]))), None)
        if bend is None:
            return route_by_cells(pos, spot, z, walls)  # not as smooth, but it hangs nowhere
        way += [*bend, b]
        a = b
    return way[::-1]


def length(pos, way):
    """Pixels along a way, whose last point comes first."""
    return sum(dist(a, b) for a, b in zip([pos, *way[::-1]], way[::-1]))


class Placing:
    """Mixed into Field."""

    def init_placing(self):
        self.turn = [None, None]  # (where, what to look at or None) of a trainer who steps aside
        # For give_way.py: the way each came, on which map, and where they were a moment ago.
        self.heels, self.heels_in, self.stepped = [[], []], [None, None], [None, None]
        self.moved = [False, False]  # whether a trainer has not walked themselves since stepping aside
        self.stood = [([0, 0], 0), ([0, 0], 0)]  # where each trainer is, and since when
        self.yielded = [None, None]  # where the other one stood when a follower had to step aside
        self.errand = [None, None]  # what a trainer walks to: how to ask for it again
        self.skirts = [frozenset(), frozenset()]  # the people whom the way of a trainer avoids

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

    def own_place(self, i, things, choices, key=None, reach=REACH, never=(),
                  walking=False):
        """The place from which trainer i uses something. things: its points; choices: the places
        beside it; key: which of them is preferred, the nearest without one; never: closed cells;
        walking: keep off people who only pass by, too.
        """
        p = self.players[i]
        key = key or (lambda q: dist(q, p['pos']))
        best, friend, z = min(choices, key=key), self.taken(i), p['region']
        same = bool(friend) and min(dist(friend, t) for t in things) <= reach+4
        if not (friend and clash(best, friend, same)) and not self.hides(best, z, walking):
            return best
        walls = {*self.walls(i, z), *never}
        exits = [center(g['x'], g['y']) for g in GATES[z] if g['kind'] == 'gate']
        doors = [center(g['x'], g['y']) for g in GATES[z] if g['kind'] != 'gate']
        # Something right beside a road is used from there, but nobody is sent nearer to the exit for it.
        exits = [(q, min(EXIT, dist(q, best)-.5)) for q in exits]
        folk = self.bodies(i, things)
        # Beside a choice is near enough, but not too far away to use the thing after all.
        most = reach+4 if min(dist(best, t) for t in things) <= reach else math.inf

        def stands(q, room=True):
            return (clear(q, z, walls) and min(dist(q, t) for t in things) > 12
                    and (min(dist(q, t) for t in things) <= reach or min(dist(q, t) for t in things) <= most
                         and min(dist(q, c) for c in choices) <= TILE+2)
                    and all(dist(q, e) > far for e, far in exits) and all(dist(q, d) > 14 for d in doors)
                    and any(q == c or visible(q, c, z, walls) for c in choices)
                    and not self.hides(q, z, walking) and (not room or all(dist(q, b) >= BODY for b in folk)))

        here = list(p['pos'])

        def walk(q):
            """Pixels to q, endless when it cannot be reached."""
            way = [here] if q == here else way_to(here, q, z, walls)
            return length(here, way) if way else math.inf

        # Nobody goes a long way round for a better place: they use it from where they stand, or from
        # the nearest place.
        at_hand = stands(here, False)
        plain = here if at_hand else best
        limit = walk(plain)+DETOUR

        # Rather beside the friend than on the other side, and rather before the thing than behind it.
        def rank(q):
            return key(q)+14*bool(friend and abs(q[1]-friend[1]) > 14)+10*(q[1] < min(t[1] for t in things)-6)
        spots = [[t[0]+dx*TILE, t[1]+dy*TILE] for t in things for dx, dy in RING]
        spots += [[q[0]+dx, q[1]] for q in (*choices, friend or best) for dx in (-TILE, TILE)]
        spots += [[friend[0]+dx, friend[1]] for dx in (-APART, APART) if friend]
        around = None  # the best of those that are a long way round
        for room in (True, False):
            free = [q for q in [*choices, *spots]
                    if stands(q, room) and not (friend and clash(q, friend, same))]
            # A place near in the air can be a long walk round a fence: what counts is the way.
            found, cost = None, math.inf
            for q in sorted(free, key=rank):
                if rank(q) >= cost:
                    break
                far = walk(q)
                if limit < far < math.inf:
                    around = around or q
                elif rank(q)+far-dist(here, q) < cost:
                    found, cost = q, rank(q)+far-dist(here, q)
            if found:
                return list(found)
        if not friend:
            return list(plain if at_hand else around or best)
        # No place at the side, as on a jetty: as far apart as it goes.
        rest = [[c[0]+u, c[1]+v] for c in choices for u in range(-24, 25, 6) for v in range(-24, 25, 6)]
        rest = [q for q in rest if stands(q, False) and dist(q, friend) > dist(plain, friend)]
        rest.sort(key=lambda q: (min(APART, abs(q[0]-friend[0])), dist(q, friend)), reverse=True)
        near = {}  # whether a cell can be reached: its points lie together
        for q in rest:
            if cell(q) not in near:
                far = walk(q)
                near[cell(q)] = far < math.inf and far <= limit
            if near[cell(q)]:
                plain = q
                break
        # Rather a long way than in the very place of the friend.
        return list(around if around and not at_hand and dist(plain, friend) < BODY else plain)

    def crowded(self, i):
        """Whether this trainer and the friend hide each other where they stand."""
        friend = self.taken(i)
        return bool(friend and clash(self.players[i]['pos'], friend, False))

    def make_room(self, i, at=None):
        """Somebody who uses something (at, or what they attend to) in the very place of the friend
        steps to their side, and nobody stays standing in the one they talk to. A friend nobody plays
        keeps their distance already (walking.py)."""
        p, z = self.players[i], self.players[i]['region']
        near = not self.solo and not self.offline[1-i] and self.crowded(i)
        if (self.paths[i] or not (near or self.inside(i)) or p.get('ride') or self.rest[i]
            or self.fights[i] or self.results[i] or p.get('battling') or self.held(i) or self.town_busy(i)):
            return
        at = at or self.attention(i)
        if not at:
            return
        if dist(at, p['pos']) > REACH+4:  # something that is used from afar
            return self.step_out(i, at)
        walls = self.walls(i, z)
        x, y = (int(v//TILE) for v in at)
        around = [center(*q) for q in neighbours(x, y) if clear(center(*q), z, walls)]
        spot = self.own_place(i, [at], around or [p['pos']])
        way = way_to(p['pos'], spot, z, walls) if dist(spot, p['pos']) > 2 else []
        if way:
            self.turn_aside(i, way, at)

    def turn_aside(self, i, way, at):
        self.paths[i], self.turn[i], self.moved[i] = way, (way[0], at), True
        self.stood[i] = (list(self.players[i]['pos']), self.now)  # a step that gets nowhere ends (tick_placing)

        if self.follows(i):
            self.yielded[i] = list(self.players[1-i]['pos'])

    def mate_joins(self, at, look=None):
        """The solo companion has something to say in a talk that begins: she walks to a place of her own
        beside at, and looks there (or at look). Following, she would stop some cells behind, often
        outside the picture. She stays until the player walks on."""
        i, p, z = 1, self.players[1], self.players[0]['region']
        if (not self.solo or p['region'] != z or p.get('ride') or p.get('battling') or self.fights[i]
            or self.held(i) or self.bond_goal() or self.mate_seat):
            return
        walls, (x, y) = self.walls(i, z), cell(at)
        around = [center(*q) for q in neighbours(x, y) if clear(center(*q), z, walls)]
        if not around:
            return
        self.paths[i] = []
        # Not behind them, where a head covers her.
        spot = self.own_place(i, [at], around, lambda q: dist(q, p['pos'])+TILE*3*(q[1] < at[1]-6))
        way = way_to(p['pos'], spot, z, walls)
        if way:
            self.turn_aside(i, way, look or at)

    # ---- Followers and ways ----
    def follows(self, i):
        return bool(self.solo and i or self.offline[i])

    def waiting(self, i):
        """Whether a follower who had to step aside stays there: until the other one walks on. Else
        following would lead back into the same place, for ever."""
        friend = self.players[1-i]
        if self.yielded[i] and (friend['region'] != self.players[i]['region']
                              or dist(friend['pos'], self.yielded[i]) > BODY):
            self.yielded[i] = None
        return bool(self.yielded[i])

    def keep_way(self, i, walls, blocked=False):
        """Somebody stopped on the way of a trainer who walks by themselves, or a slanted line hangs at
        a corner: find another way to the same aim. Where there is none they stop. blocked: the last
        step did not get anywhere."""
        p, path = self.players[i], self.paths[i]
        z = p['region']
        people = self.people_cells(z) & walls
        if not path or not blocked and (not people or people == self.skirts[i]):
            return
        self.skirts[i] = people
        legs = list(zip([p['pos'], *path[::-1]], path[::-1]))
        if not blocked and all(visible(a, b, z, walls) for a, b in legs):
            return
        goal, target = path[0], self.walk_to[i]
        if not clear(goal, z, walls) and target and self.errand[i] and not self.turn[i]:
            ask, what = self.errand[i]
            self.errand[i] = None  # once: whoever stands there now is taken into account
            ask(i, what)
            if self.paths[i] or not self.walk_to[i]:
                return
        goals = [goal] if clear(goal, z, walls) or cell(goal) not in people else sorted(
            ([goal[0]+dx*TILE, goal[1]+dy*TILE] for dx, dy in RING), key=lambda q: dist(q, p['pos']))
        for q in goals:
            way = way_to(p['pos'], q, z, walls) if clear(q, z, walls) else []
            if way:
                self.paths[i] = way
                if target:
                    self.walk_to[i] = (way[0], target[1])
                if self.turn[i]:
                    self.turn[i] = (way[0], self.turn[i][1])
                return
        if self.turn[i]:
            path.clear()
        else:
            self.stop(i)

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
            self.turn_aside(i, way, at)
        else:
            self.make_room(i)

    # ---- Two who only stand there ----
    def side_step(self, i, walking=False):
        """A free place beside the friend or the person for a trainer who does nothing, or None. Never
        closer to a road that leads away than now."""
        p, z = self.players[i], self.players[i]['region']
        if not (self.crowded(i) or self.inside(i, walking)):
            return None
        # Nor right before a large creature, which they would hide from everybody.
        before = {(x, y+n) for x, y in map(cell, self.flanks(z)) for n in (1, 2)}
        spot = self.own_place(i, [p['pos']], [p['pos']], never=before, walking=walking)
        roads = [center(g['x'], g['y']) for g in GATES[z] if g['kind'] == 'gate']
        friend, walls = self.taken(i), self.walls(i, z)

        def fits(q):
            return (clear(q, z, walls) and cell(q) not in before and not (friend and clash(q, friend, False))
                    and not self.hides(q, z, walking)
                    and all(dist(q, r) >= min(EXIT, dist(p['pos'], r)) for r in roads))
        # In a lane of one cell, or among many people, a little further along it.
        x, y = p['pos']
        along = [[x+dx*n, y+dy*n] for n in (BEHIND, TILE*2, TILE*3)
                 for dx, dy in sorted(RING, key=lambda d: abs(d[1]))]
        for q in (spot, *along):
            if fits(q):
                way = way_to([x, y], q, z, walls)
                if way and length([x, y], way) < TILE*5:
                    return q
        return None

    def set_apart(self, i):
        """The same at once, for the moment before the picture: arrivals and opened saves. Also away
        from residents who pass by, for they may stop right there. Nobody on the water: whoever is beside
        them stands on the shore, and the places here are all on land."""
        if self.swims(i):
            return
        spot = self.side_step(i, walking=True)
        if spot:
            self.set_place(i, spot)

    def idle(self, i):
        """Whether this trainer only stands there: no key, no page, nothing that needs their place."""
        p = self.players[i]
        return not (self.paths[i] or self.walk_to[i] or self.panel[i] or self.life.talk[i] or self.life.lines[i]
                    or self.axis[i] and self.axis[i][2] > self.now or self.rest[i] or self.lurk[i] or self.invite
                    or p.get('ride') or p.get('battling') or self.fights[i] or self.results[i]
                    or self.held(i) or self.town_busy(i) or self.egg_scene or self.attention(i)
                    or any(sits(self, i) for sits in hooks('seated')))

    def tick_idle(self):
        """Whoever stops in one place with the friend, or in somebody, and presses nothing, steps
        gently to the side; of two friends the one who came last."""
        for i, p in enumerate(self.players):
            if p['pos'] != self.stood[i][0]:
                self.stood[i] = (list(p['pos']), self.now)
        still = [self.now-since >= PATIENCE for _, since in self.stood]
        for i in (0, 1):
            if still[i] and self.inside(i) and self.may_step(i):
                self.step_out(i)
        if not all(still) or not self.crowded(0) or not (self.may_step(0) and self.may_step(1)):
            return
        later = self.stood[1][1] >= self.stood[0][1] and not self.offline[0]
        self.step_out(1 if self.solo or self.offline[1] or later else 0)

    def may_step(self, i):
        """In a gym it matters where each one stands, unless the leader came to that very place, and in
        a scene the story says it. In a race a step aside could be one towards the goal."""
        z = self.players[i]['region']
        return (not self.race and self.idle(i)
                and (z not in HALLS or cell(self.players[i]['pos']) in self.leader_cells(z))
                and not any(z in (playing(self) or ()) for playing in hooks('playing')))

    def eyes(self, i, pos):
        """Where a trainer who steps aside looks meanwhile: at what they are busy with, else where they
        looked before. Nobody walks off, so the action key stays with the same thing."""
        at, face = self.turn[i][1], self.players[i].get('face', 0)
        return direction(at[0]-pos[0], at[1]-pos[1]) if at and dist(at, pos) > 2 else face

    def step_out(self, i, at=None):
        p, z, spot = self.players[i], self.players[i]['region'], self.side_step(i)
        if self.inside(i):  # out of somebody: that is who they came to
            at = at or min(self.people(z), key=lambda q: dist(q, p['pos']))
        way = way_to(p['pos'], spot, z, self.walls(i, z)) if spot else []
        if way:
            self.turn_aside(i, way, at)
        else:
            self.stood[i] = (list(p['pos']), self.now+5)  # no room here: do not ask in every step

    def tick_placing(self):
        self.tick_idle()
        for i, turn in enumerate(self.turn):
            if not turn:
                continue
            spot, at = turn
            p = self.players[i]
            if self.paths[i] and self.paths[i][0] == spot:
                if self.now-self.stood[i][1] > PATIENCE+.5:
                    self.paths[i].clear()  # something came in between
                continue
            self.turn[i] = None
            if at and not self.paths[i] and dist(p['pos'], spot) < 2:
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
            # Two who read the same page listen to each other: then neither can say where to look.
            if (speaker is not None and speaker != i and self.listen[speaker] != i and self.panel[speaker]
                    and not self.fog_apart()):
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
                (x, y), (dx, dy) = center(*thing['at']), thing.get('aim', (0, -1))
                return [x+dx*TILE, y+dy*TILE]
        return None

    def beaten(self, i):
        """Where a partner lies that this trainer can throw a ball at, or None."""
        p = self.players[i]
        lying = (m['pos'] for m in self.local[p['region']].values() if m['down'] > self.now)
        return min((q for q in lying if dist(q, p['pos']) <= THROW), key=lambda q: dist(q, p['pos']), default=None)

    def attend_view(self, z):
        here = [p['region'] == z and (self.attention(n) or self.beaten(n)) for n, p in enumerate(self.players)]
        return [[round(v) for v in at] if at else None for at in here]

    @staticmethod
    def ahead(p):
        x, y = p['pos']
        return [x, y+TILE]
