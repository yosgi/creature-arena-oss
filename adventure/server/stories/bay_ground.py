"""What stands on the ground of Shipwreck Bay only for a while: the burning straw, the barred pier, the timber
beside a hut that is mended, the long table.

One rule for all of them. THINGS says when something should be there. Before it appears, whoever is on its
cells is moved to the nearest free cell with a way out: trainers and wild creatures at once, villagers walk.
While somebody is still there (in a battle, in a talk, on a mount, or their mount alone) it does not appear.
From then on its cells are walls for everybody, the browser draws it (bay.things) and every way leads around
it.
"""
from collections import deque

from stories.bay_data import BAY, DAY, FIRE, PIER_HEAD, TABLE, TABLE_DAY
from world.regions import VILLAGE_PIER, cell, center, clear, neighbours, route, sign_landing

FIRE_AT = (46, 32)
# Never on the walkway to the pier. By hut: timber lies ready beside the tent and the frame, trestles stand while the walls are made.
TIMBER = tuple({(x+k, y) for k in range(3)} for x, y in ((47, 29), (53, 29), (59, 29), (43, 37), (58, 36)))
TRESTLE = tuple({(x+k, y) for k in range(2)} for x, y in ((47, 29), (53, 29), (54, 29), (43, 37), (58, 36)))
# Name: (cells, when it should be there). web/maps/shipwreck_bay_life.js draws them by these names.
THINGS = {
    'fire': ({FIRE_AT}, lambda f: f.bay_visible(FIRE)),
    'pier': ({(x, y) for x, y in VILLAGE_PIER if y > PIER_HEAD[1]}, lambda f: not f.bay_calm() and not f.bay_cleared()),
    'table': (set(TABLE), lambda f: f.bay_calm() and f.bay_days() >= TABLE_DAY),
    **{'timber%d' % n: (at, lambda f, n=n: f.bay_worked_on(n, 'tent', 'frame')) for n, at in enumerate(TIMBER)},
    **{'trestle%d' % n: (at, lambda f, n=n: f.bay_worked_on(n, 'mend')) for n, at in enumerate(TRESTLE)},
}


def cells_of(names):
    return frozenset().union(*(THINGS[k][0] for k in names))


class BayGround:
    """Mixed into BayStory."""

    def init_bay_ground(self):
        self.bay_things = None  # names of what stands there now; None = not looked yet

    def bay_worked_on(self, n, *states):
        return self.bay_calm() and DAY in self.flags and self.bay_state(n) in states

    def bay_due(self):
        return {k for k, (_, when) in THINGS.items() if when(self)}

    def bay_walls(self, z):
        if z != BAY:
            return frozenset()
        return cells_of(self.bay_due() if self.bay_things is None else self.bay_things)

    def tick_bay_ground(self):
        due, old = self.bay_due(), self.bay_things or set()
        up = old & due
        if up != due:
            walls = cells_of(due)
            up |= {k for k in due-up if not self.bay_in_the_way(THINGS[k][0], walls)}
        self.bay_things = up
        if up-old:
            for i, p in enumerate(self.players):  # whoever is on the way somewhere goes around it
                if self.paths[i] and p['region'] == BAY:
                    self.paths[i] = route(p['pos'], self.paths[i][0], BAY, travel=True, blocked=self.walls(i, BAY))
                    if not self.paths[i]:
                        self.stop(i)

    def bay_in_the_way(self, cells, walls):
        """Moves everybody off these cells. Whether somebody is still there."""
        busy = False
        for i, p in enumerate(self.players):
            moor = p.get('moor')
            if moor and moor['z'] == BAY and moor['until'] > self.now and cell(moor['at']) in cells:
                busy = True  # their mount waits here
            if p['region'] != BAY or cells.isdisjoint(self.stands_on(i)):
                continue
            busy = True
            if p.get('ride'):
                continue  # nobody lays a table under a horse: it waits until they have ridden on
            there = None if self.fights[i] or self.bay_push[i] else self.bay_beside(p['pos'], walls)
            if there:
                self.stop(i)
                self.bay_push[i] = (self.now, list(p['pos']), there)
                self.changes[i] += 1
        for m in self.wild.values():
            if m['region'] == BAY and cell(m['pos']) in cells:
                m['pos'] = self.bay_beside(m['pos'], walls) or m['pos']
        return busy or any(cell(who.pos) in cells for who in (*self.bay_folk, *self.bay_pair.values()))

    def bay_beside(self, pos, walls):
        """The middle of the nearest free cell from which the signpost can be reached."""
        todo, seen, out = deque([cell(pos)]), {cell(pos)}, center(*sign_landing(BAY))
        while todo:
            q = todo.popleft()
            at = center(*q)
            if clear(at, BAY, walls) and route(at, out, BAY, travel=True, blocked=walls):
                return list(at)
            for c in neighbours(*q):
                if c not in seen and clear(center(*c), BAY):
                    seen.add(c)
                    todo.append(c)
        return None
