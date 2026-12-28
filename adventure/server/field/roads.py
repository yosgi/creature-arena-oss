"""Which zones and roads are open, and what happens when a trainer crosses to another zone."""
from math import dist

from field.movement import INDOOR_COMPANION_GAP, OUTDOOR_COMPANION_GAP
from stories.registry import hooks
from world.regions import (GATES, HEIGHT, OUTDOORS, ROOMS, TILE, TOWN, WIDTH, Z, cell, center,
                           clear, neighbours, route, visible)

LANDING = 6  # cells: how far around a crowded leader the companion is set down
DOORSTEP = 46  # pixels: nearer than this to a door or an exit nobody is set down if there is other ground
STAND_IN = 3  # cells: how far inside the exit people arrive, so that a nudge does not lead back out


def inward(z, at):
    """The step from an exit at the edge of an outdoor map into the map."""
    if z >= OUTDOORS:
        return 0, 0
    x, y = at
    edges = ((x, (1, 0)), (WIDTH-1-x, (-1, 0)), (y, (0, 1)), (HEIGHT-1-y, (0, -1)))
    gap, step = min(edges)
    return step if gap <= 8 else (0, 0)  # roads end 4 to 6 cells from the edge


class Roads:
    """Mixed into Field before activities.skills.FieldSkills, whose walls it extends."""

    def story_regions(self):
        """The outdoor zones on the map. Zones appear as the stories reveal them."""
        if not self.tide_story['active']:
            shown = set(range(OUTDOORS))
        else:
            shown = {TOWN} | self.reached_zones()
            for opens in hooks('opens'):
                shown |= opens(self)
        return shown-self.roadworks

    def reached_zones(self):
        """Zones visited before, which stay accessible in existing saves, and where people are."""
        out = {z for row in self.visited for z in row if 0 <= z < OUTDOORS}
        for p in self.players:
            z = p['region']
            out.add(z if z < OUTDOORS else ROOMS[z-OUTDOORS][0])
        return out

    def gate_open(self, source, dest, revealed=None):
        if source >= OUTDOORS or dest >= OUTDOORS:
            return True
        if revealed is None:
            revealed = self.story_regions()
        return source in revealed and dest in revealed and not self.road_blocked(source, dest)

    def under_works(self, source, dest):
        return dest in self.roadworks and source not in self.roadworks

    def walls(self, i, z):
        """Cells this trainer cannot enter right now, on top of the map itself."""
        walls = set(super().walls(i, z))
        for closed in hooks('walls'):
            walls.update(closed(self, z))
        if z < OUTDOORS and (self.tide_story['active'] or self.roadworks):
            revealed = self.story_regions()
            gates = [g for g in GATES[z] if g['kind'] == 'gate']
            walls.update((g['x'], g['y']) for g in gates
                         if not self.gate_open(z, g['to'], revealed))
            for g in gates:
                if self.under_works(z, g['to']):
                    walls.update(g.get('fence', ()))  # regions.fence
        people, p = self.people_cells(z), self.players[i]
        if people:
            # Whoever is in the cell of somebody who came to them can still leave it.
            walls |= people - {cell(p['pos'])} if p['region'] == z else people
        return walls

    def guide(self, i, dest, z):
        """The way of a walk by itself ("go now", a place chosen in the journal). Unlike walls, what the story warns
        of can be entered by one's own steps, and by this walk as well if nothing else leads there."""
        at, walls = self.players[i]['pos'], self.walls(i, z)
        shunned = {q for shuns in hooks('shuns') for q in shuns(self, z)}-{cell(at), cell(dest)}
        return (shunned and route(at, dest, z, travel=True, blocked=walls | shunned)
                or route(at, dest, z, travel=True, blocked=walls))

    def wild_walls(self, z):
        """Cells wild partners cannot enter: cut trees and rocks count as free ground again."""
        walls = set(super().wild_walls(z))
        for closed in hooks('wild_walls'):
            walls.update(closed(self, z))
        return walls

    def arrival_place(self, z, seat, landing):
        """Where whoever leads arrives on an outdoor map: some steps in from the exit, on the road if it
        goes on, and away from every other exit.
        """
        start = center(*landing)
        blocked, step = self.walls(seat, z), inward(z, landing)
        gates = [center(g['x'], g['y']) for g in GATES[z]]
        middle = WIDTH/2-landing[0], HEIGHT/2-landing[1]
        steps = [step] if any(step) else sorted(((1, 0), (-1, 0), (0, 1), (0, -1)),
                                                key=lambda s: -s[0]*middle[0]-s[1]*middle[1])
        best, least = start, None
        for turn, (dx, dy) in enumerate(steps):
            for ahead in range(1, STAND_IN+1):
                for side in (0, 1, -1, 2, -2):
                    point = [start[0]+(dx*ahead+dy*side)*TILE, start[1]+(dy*ahead+dx*side)*TILE]
                    if (not clear(point, z, blocked) or not visible(start, point, z, blocked)
                            or self.hides(point, z, walking=True)):
                        continue
                    # Not further either, or a friend a little behind is no longer near when one turns back.
                    near = min(dist(point, g) for g in gates)/TILE
                    cost = (STAND_IN-near)*4 if near < STAND_IN else near-STAND_IN
                    cost += abs(side)+turn*.1
                    if least is None or cost < least:
                        best, least = point, cost
        return best

    def companion_landing(self, origin, z, seat, inward=(0, 0), back=None):
        """Find free ground beside the leader for the companion after a door or a warp. inward: the
        way into the map from an exit; beside the exit itself a sidestep would lead back out.
        Nobody is set down on an exit. back: the exit both came by; the friend stays near it, too.
        """
        blocked, exits = self.walls(seat, z), {(g['x'], g['y']) for g in GATES[z]}
        dx, dy = inward

        def free(point, room):
            return (clear(point, z, blocked) and visible(origin, point, z, blocked)
                    and cell(point) not in exits and not self.hides(point, z, walking=True)
                    and all(dist(point, center(*e)) > room for e in exits))
        gap = INDOOR_COMPANION_GAP if z >= OUTDOORS else OUTDOOR_COMPANION_GAP
        x, y = origin
        for room in (DOORSTEP, 0) if z < OUTDOORS else (0,):  # rather not right beside another exit or a door
            for ahead in (1, 0, 2) if dx or dy else ():
                for side in (2, -2, 1, -1, 0) if ahead else (2, -2):
                    point = [x+(dx*ahead+dy*side)*TILE, y+(dy*ahead+dx*side)*TILE]
                    if free(point, room):
                        return point
            ways = ((1, 0), (-1, 0), (0, 1), (0, -1))
            if back:
                ways = sorted(ways, key=lambda way: dist((x+way[0]*TILE, y+way[1]*TILE), back))
            for step in range(gap, 0, -TILE):
                for u, v in ways:
                    point = [x+u*step, y+v*step]
                    if free(point, room):
                        return point
        # Everything beside the leader is taken: the nearest free cell that can be walked to.
        start = cell(origin)
        far, todo = {start: 0}, [start]
        for node in todo:
            point = center(*node)
            if far[node] and node not in exits and not self.hides(point, z, walking=True) \
                    and dist(point, origin) >= TILE*.75:
                return point
            for q in neighbours(*node):
                if q not in far and far[node] < LANDING and clear(center(*q), z, blocked):
                    far[q] = far[node]+1
                    todo.append(q)
        return origin.copy()

    def cross(self, i, obj):
        """Go through a door or exit, together. False when the friend cannot come now."""
        z = obj['to']
        if self.road_blocked(self.players[i]['region'], z):
            self.stop(i)
            return self.notice(i, '卡比兽堵住了麦田小径，先想办法让它挪开吧。')
        if not self.gate_open(self.players[i]['region'], z):
            self.stop(i)
            return
        if any(bars(self, i, obj) for bars in hooks('bars')):
            return
        seats = self.leaving(i, z, ('cross', i, obj))
        if seats is None:
            self.stop(i)
            return False
        origin = self.players[i]['region']
        place = (self.arrival_place(z, i, obj['landing']) if obj.get('kind') == 'gate' and z < OUTDOORS
                 else center(*obj['landing']))
        pillion = self.rider_mate(i)  # on the same mount, which goes on (steed_carry)
        for seat in seats:
            self.stop(seat)
            a = self.players[seat]
            follows = seat != i and pillion != seat
            if follows:
                self.get_off(seat)  # first, for it sets the place beside the mount on the old map
            a.update(region=z, pos=list(place), face=4 if z >= OUTDOORS else 0)
            if follows:
                a['pos'] = self.companion_landing(a['pos'], z, seat, inward(z, obj['landing']),
                                                   center(*obj['landing']))
            self.set_apart(seat)  # the friend or a resident may stand there already
            self.brought_from[seat] = origin  # back there only once the stick was let go (walking.py)
            if obj.get('kind') == 'gate':
                self.held_in[seat], self.held_way[seat] = z, self.stick[seat]
            self.arrived[seat] = self.now if follows else -9
            self.stood_clear[seat] = False
            # A refused exit leads back here (turn_back), not to a place of the last map.
            self.exit_from[seat] = list(place)
            self.events[seat] = self.notices[seat] = None
            self.changes[seat] += 1
            self.reach(seat, z)
        self.set_out(i, seats)
        for seat in seats[:1] if self.solo else seats:
            for crossed in hooks('crossed'):
                crossed(self, seat, origin, z)
