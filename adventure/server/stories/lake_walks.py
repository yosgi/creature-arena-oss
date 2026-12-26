"""The creatures of Starfall Lake on their ways: Suicune over the water, Ampharos along the boardwalk,
Lapras in the cove.

A walk is a row of points, the time it begins and a speed. Where somebody is follows from the clock
alone, here and in web/maps/starfall_lake_story.js, so both halves of a shared picture and every page
show the same. Whoever has no walk stands where the flags say, also after a restart. Nobody comes or
goes before the eyes of a trainer: `lake_unseen` decides about that.
"""
from math import dist

from field.movement import direction
from stories.lake_data import (DRAGON_FROM, DRAGON_HOME, DRAGON_SPOT, DRAGON_SPOTS, HER_BANK, ISLE, LAKE, NET_CELL, TRAIL, WATER)
from world.regions import TILE, cell, center, clear, route

SUICUNE, DRAGON, LAPRAS = 'suicune', 'ampharos', 'lapras'  # also the names of their pictures
# Cells to the side and up or down at which a creature is outside every picture, also the widest one
# (fieldZoom in web/art.js shows 780 x 540 pixels at most, and a scene moves the view a little).
WIDE, HIGH = 18, 14
APART = 21  # pixels Ampharos keeps from whoever stands in its way
PATIENCE = .5  # seconds before it looks for another way again


def way(*cells):
    return [center(*c) for c in cells]


def long(path):
    return sum(dist(a, b) for a, b in zip(path, path[1:]))


def along(path, seconds, speed):
    """(point, face or None before the first step, still walking) after so many seconds."""
    left, face = max(0, seconds)*speed, None
    for a, b in zip(path, path[1:]):
        far = dist(a, b)
        face = direction(b[0]-a[0], b[1]-a[1])
        if left < far:
            return [a[0]+(b[0]-a[0])*left/far, a[1]+(b[1]-a[1])*left/far], face, seconds > 0
        left -= far
    return list(path[-1]), face, False


class LakeWalks:
    """Mixed into LakeStage."""

    def init_lake_walks(self):
        self.lake_walks = {}  # who -> dict(path, at, speed, face)
        self.lake_dragon = None  # where Ampharos stands, or was when the room was saved

    def lake_send(self, who, path, speed, wait=0, face=None):
        """Send somebody along these points. face: how they stand afterwards, else towards the trainers."""
        self.lake_walks[who] = dict(path=[list(p) for p in path], at=self.now+wait, speed=speed, face=face)
        self.refresh = 0
        return wait+long(path)/speed

    def lake_place_of(self, who):
        """The point where this creature is now, or None."""
        walk = self.lake_walks.get(who)
        if walk:
            return along(walk['path'], self.now-walk['at'], walk['speed'])[0]
        return self.lake_stands(who)

    def lake_walking(self, who):
        walk = self.lake_walks.get(who)
        return bool(walk and self.now < walk['at']+long(walk['path'])/walk['speed'])

    def lake_stands(self, who):
        """Where the story has them, without a walk."""
        from stories.lake_stage import FIRST, HEARD, HOME, LEFT, NET, SEEN, SWUM
        flags = self.flags
        if who == SUICUNE:
            if SEEN in flags and LEFT not in flags and HEARD not in flags:
                return center(*WATER)
            # Back on its island one sees it from afar. With Lapras along it is a place of the map (LEGEND).
            return center(*ISLE) if LEFT in flags and 'lake_lapras' not in flags else None
        if who == DRAGON:
            return list(self.lake_dragon or center(*DRAGON_SPOT)) if LEFT in flags and HOME not in flags else None
        if FIRST not in flags or NET in flags and (self.lake_sails() and not self.lake_greets() or SWUM in flags and not self.lake_cove):
            return None
        return center(*(HER_BANK if SWUM in flags else NET_CELL))

    def lake_unseen(self, pos):
        """Whether this point is in nobody's picture."""
        return all(abs(p['pos'][0]-pos[0]) >= WIDE*TILE or abs(p['pos'][1]-pos[1]) >= HIGH*TILE
                   for i, p in enumerate(self.players)
                   if p['region'] == LAKE and (not self.offline[i] or self.solo))

    # ---- Suicune ----
    def lake_suicune_comes(self, wait, speed):
        return self.lake_send(SUICUNE, way(*TRAIL), speed, wait)

    def lake_suicune_goes(self, wait, speed):
        return self.lake_send(SUICUNE, way(*reversed(TRAIL)), speed, wait)

    # ---- Ampharos ----
    def lake_others(self):
        """Points of everybody Ampharos must not walk through."""
        return [p['pos'] for p in self.players if p['region'] == LAKE]+self.lake_folk_stand(LAKE)

    def lake_dragon_way(self, start, goal, others):
        """Its way on foot around everybody, in walking order, or []."""
        shut = (self.walls(0, LAKE) | {cell(q) for q in others})-{cell(start)}
        path = route(start, center(*goal), LAKE, travel=True, blocked=shut)
        points = list(reversed(path))
        # By cells the first one is the middle of the cell it stands in: not a step back.
        return [list(start), *(points[1:] if len(points) > 1 else points)] if points else []

    def lake_dragon_comes(self, wait, fast, most):
        """Out of nobody's sight to a free place beside them. Returns the seconds until it stands there."""
        others = self.lake_others()
        free = [c for c in DRAGON_SPOTS if all(dist(center(*c), q) >= APART for q in others)
                and clear(center(*c), LAKE, self.walls(0, LAKE))]
        goal = (free or [DRAGON_SPOT])[0]
        hidden = [c for c in DRAGON_FROM if self.lake_unseen(center(*c))]
        path = self.lake_dragon_way(center(*(hidden or DRAGON_FROM)[0]), goal, others) or way(goal)
        self.lake_dragon = center(*goal)
        return self.lake_send(DRAGON, path, max(fast, long(path)/most), wait, face=4)

    def lake_dragon_nears(self, speed):
        """One step closer, if the cell is free."""
        at = cell(self.lake_dragon or center(*DRAGON_SPOT))
        goal = DRAGON_SPOTS.get(at, at)
        if any(dist(center(*goal), q) < TILE*.8 for q in self.lake_others()):
            goal = at
        path = way(at, goal) if goal != at else way(at)
        self.lake_dragon = center(*goal)
        return self.lake_send(DRAGON, path, speed)

    def lake_dragon_leaves(self, speed, wait=0):
        """Slowly home. Whoever is in its way is walked round; where that cannot be, it waits."""
        start = self.lake_place_of(DRAGON)
        self.lake_send(DRAGON, self.lake_dragon_way(start, DRAGON_HOME, self.lake_others()) or [start], speed, wait)
        self.lake_walks[DRAGON]['look'] = self.now+wait+PATIENCE

    def tick_lake_dragon(self, speed):
        """On its way home it stops before nobody's feet."""
        walk = self.lake_walks.get(DRAGON)
        if not walk:
            return self.lake_dragon_leaves(speed)  # the room has started again
        self.lake_dragon = self.lake_place_of(DRAGON)
        if self.now < walk.get('look', 0):
            return
        soon = along(walk['path'], self.now+.4-walk['at'], walk['speed'])[0]
        waits = len(walk['path']) == 1 and dist(walk['path'][0], center(*DRAGON_HOME)) > 1
        if waits or self.lake_walking(DRAGON) and any(
                dist(soon, q) < APART and dist(soon, q) < dist(self.lake_dragon, q) for q in self.lake_others()):
            self.lake_dragon_leaves(speed)

    # ---- For the browser ----
    def lake_figures(self):
        """Every creature of the story that is at the lake: {who: way, start, speed, how it stands}."""
        out = {}
        for who in (SUICUNE, DRAGON, LAPRAS):
            walk, at = self.lake_walks.get(who), self.lake_stands(who)
            if walk:
                out[who] = dict(path=[[round(v, 1) for v in p] for p in walk['path']], at=round(walk['at'], 2),
                                speed=round(walk['speed'], 1), face=walk['face'])
            elif at:
                out[who] = dict(path=[at], at=0, speed=1, face=None)
        return out
