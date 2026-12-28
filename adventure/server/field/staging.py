"""Everybody who matters is in the picture of a story scene, wherever the friend was when it began.

A story names the cast of a scene: the people, the creature and the thing it is about, as boxes in pixels
(world/boxes.py). Then one rule holds for every scene that does so:

- It begins when both are ready (both.py): a result, an open menu or a battle of the friend is waited for.
- Whoever reads or watches it from too far away for one picture comes over at once, to a free place beside the
  others, never in front of the cast. On the way there, nobody walks for half a minute while the words go on.
- The page shows the cast and both trainers in one picture above the dialogue (web/world/staged.js), and no line
  between two halves runs through it. A large partner is put away for so long.

Two ways to use it:

- a talk: `once={KEY: Once(cast=lambda f, i: [person(12, 8), creature(14, 9, 60, 50)])}`. That is all. Nothing or None
  means that nobody of the scene is there any more: then the talk is shown where its reader stands.
- a scene that runs by itself: ask `seats = f.gather_scene('name', REGION, boxes)` in every step before it starts and start it
  once that names seats; while it runs, `Episode.stage` (field, i) -> boxes keeps the picture on it.
"""
from math import dist

from field.both import WAIT
from field.dialogue import asked, once_talks
from i18n import say
from stories.registry import hooks
from world.regions import GATES, TILE, cell, center, clear, neighbours

WIDE, HIGH = 400, 150  # pixels: what one picture holds above a dialogue
OPEN = 240  # how high it may be while nobody reads anything: a scene that runs by itself
HERO = (14, 44, 14, 8)  # left, up, right, down of the feet, with the name (web/world/free_room.js: BODY)
BESIDE = 26  # pixels between two trainers who are set down
NEAR = 3  # steps: whoever comes from further away does not stop at the edge of the picture
FACE = 34  # pixels from its top that hold the head of a large creature


def union(boxes):
    return [f(b[n] for b in boxes) for n, f in enumerate((min, min, max, max))]


def fits(boxes, high=HIGH):
    a, b, c, d = union(boxes)
    return c-a <= WIDE and d-b <= high


def meets(p, q):
    return p[0] < q[2] and p[2] > q[0] and p[1] < q[3] and p[3] > q[1]


def main_part(box, high=HIGH):
    """Of something larger than the picture its head has to be seen."""
    a, b, c, d = box
    return (a, b, c, min(d, b+FACE)) if d-b > high-60 else box


ROUND = 8  # steps: a way of more than twice the straight one and these leads round to another side


def walkable(todo, z, walls=()):
    """The cells that one can walk to from these, each with its steps."""
    far = dict.fromkeys(todo, 0)
    for node in todo:
        for q in neighbours(*node):
            if q not in far and clear(center(*q), z, walls):
                far[q] = far[node]+1
                todo.append(q)
    return far


def from_exits(z, walls=()):
    """The ground from which an exit of the map can be reached on foot: not an island."""
    return walkable([q for g in GATES[z] for q in neighbours(g['x'], g['y']) if clear(center(*q), z, walls)], z, walls)


class Staging:
    """Mixed into Field."""

    def init_staging(self):
        self.placed_for = {}  # ticket of a page -> seats who were already brought to it
        self.scene_waits = {}  # name of a scene that is about to start -> since when it waits

    def hero_box(self, i, at=None):
        x, y = at or self.players[i]['pos']
        return x-HERO[0], y-HERO[1], x+HERO[2], y+HERO[3]

    def cast_of(self, i):
        """(which one: the talk or a name, the boxes) of the scene trainer i reads or watches, or None."""
        panel = self.panel[i]
        once = once_talks().get(panel[0]) if panel else None
        if once and once.cast:
            boxes = asked(once.cast, self, i if self.listen[i] is None else self.listen[i])
            if boxes:
                return panel[0], [tuple(b) for b in boxes]  # each may have a page of their own of it
        for stage in hooks('stage'):
            boxes = asked(stage, self, i)
            if boxes:
                return stage, [tuple(b) for b in boxes]
        return None

    def tick_staging(self):
        """A talk with a cast has opened: whoever reads it stands beside it."""
        fresh, readers = {}, {}  # talk -> who has just opened a page of it; who reads it
        for i in range(1 if self.solo else 2):
            panel = self.panel[i]
            once = once_talks().get(panel[0]) if panel and not self.offline[i] else None
            if once and once.cast:
                new = i not in self.placed_for.get(panel[1], ())
                (fresh if new else readers).setdefault(panel[0], []).append(i)
        for key, seats in fresh.items():
            found = self.cast_of(seats[0])
            if found:
                z = self.players[seats[0]]['region']
                self.bring_all(seats, found[1], [j for j in readers.get(key, ()) if self.players[j]['region'] == z])
            for i in seats:
                self.placed_for.setdefault(self.panel[i][1], set()).add(i)
            for old in sorted(self.placed_for)[:-7]:
                del self.placed_for[old]

    def bring_all(self, seats, boxes, there=(), high=HIGH):
        """The nearest one first: the others come to them, over ground on which one can walk on."""
        a, b, c, d = union(boxes)
        done, near = list(there), list(there)  # near: who had been there before, and called
        for i in sorted(seats, key=lambda i: dist(self.players[i]['pos'], ((a+c)/2, (b+d)/2))):
            found = dist(self.players[i]['pos'], ((a+c)/2, (b+d)/2)) <= WIDE
            self.bring(i, boxes, done, any(j in near for j in done), len(seats) > 1, high)
            if found:
                near.append(i)
            done.append(i)
        if self.solo and 0 in seats:
            self.bring_companion(boxes, high)

    def bring_companion(self, boxes, high=HIGH):
        """She reads nothing by herself, but she speaks in these scenes: she stands in the picture as well."""
        p, q = self.players
        if (q['region'] == p['region'] and not (self.fights[1] or q.get('battling') or self.held(1)
                                                or self.ch3_rival_away())):
            self.bring(1, boxes, [0], high=high)

    def gather_scene(self, name, region, boxes, high=HIGH):
        """For a scene that runs by itself: the seats it may start with now, or () while it waits for the friend's
        free hands. Whoever is on another map is neither waited for nor fetched. All who watch it stand beside it from
        then on. Call it in every step until it answers. high=OPEN: no dialogue opens in it, so that the picture has
        room for two banks of a gorge."""
        here = [i for i in (0, 1) if not (self.solo and i) and not self.offline[i]
                and self.players[i]['region'] == region]
        free = [i for i in here if self.is_ready(i)]
        since = self.scene_waits.setdefault(name, self.now)
        if since > self.now or self.now-since > 2*WAIT:
            since = self.scene_waits[name] = self.now  # an older one of that name never started
        if not free:
            return ()
        if any(self.waits_long(i, since) for i in here if i not in free):
            return ()
        self.scene_waits.pop(name, None)
        self.bring_all(free, boxes, high=high)
        return tuple(free)

    def is_ready(self, i):
        return bool(self.hands_free(i) and not (self.panel[i] or self.fights[i] or self.results[i]
                                                or self.closed[i] is not None or self.players[i].get('battling')
                                                or self.owes(i) or self.held(i)))

    def waits_long(self, i, since):
        """Whether a scene still waits for this trainer (stories/awake: nobody waits for one who has gone)."""
        from field.awake import waits_for
        return waits_for(self, i) and self.now-since < WAIT

    def bring(self, i, boxes, others=(), called=True, both=False, high=HIGH):
        """Trainer i stands where one picture holds the cast, the others who watch, and them. called: whether one of the
        others was there already. both: whether the friend comes along with them."""
        p, cast = self.players[i], [main_part(b, high) for b in boxes]
        rest = cast+[self.hero_box(j) for j in others]
        if fits([*rest, self.hero_box(i)], high) or not fits(cast, high):
            return False
        spot = self.place_beside(i, boxes, rest, others, high)
        if not spot:
            return False
        far = dist(p['pos'], spot) > 6*TILE
        panel = self.panel[i]
        self.get_off(i)
        self.stop(i)  # which closes a page as well
        self.panel[i] = panel
        self.set_place(i, spot)
        u, v = (sum(b[n]+b[n+2] for b in cast)/len(cast)/2 for n in (0, 1))
        self.look_to(i, u, v)
        self.changes[i] += 1
        if far and called and others and not self.solo and not self.offline[1-i]:
            self.notice(i, say('{name}喊你，你跑了过来。', name=self.partner_name(i)), 'step')
        elif far and not (self.solo and i):
            self.notice(i, '你们一起赶了过来。' if both else '你赶了过来。', 'step')
        return True

    def look_to(self, i, x, y):
        from field.movement import direction
        a, b = self.players[i]['pos']
        self.players[i]['face'] = direction(x-a, y-b)

    def place_beside(self, i, boxes, rest, others, high=HIGH):
        """The nearest free place, beside whoever is there already, else the fewest steps from where they stand."""
        z = self.players[i]['region']
        walls, exits = self.walls(i, z), {(g['x'], g['y']) for g in GATES[z]}
        starts = [cell(self.players[j]['pos']) for j in others if fits([self.hero_box(j), *rest], high)]
        # Only ground from which one can walk on: to the friend who is there, or back to where they stand now.
        here = cell(self.players[i]['pos'])
        own = starts[0] if starts else here
        # The friend may have got off on an island: whoever comes there without a mount could not leave.
        home = from_exits(z)
        back = home.keys() | (walkable([here], z, walls).keys() if not self.players[i].get('ride') else set()) or None
        people = {*others, *(j for j in (1-i,) if not (self.solo and j) and not self.offline[j]
                             and self.players[j]['region'] == z)}  # who stays where they are counts as well

        def free(q):
            at = center(*q)
            box = self.hero_box(i, at)
            return (q not in exits and fits([*rest, box], high) and not any(meets(box, b) for b in boxes)
                    and all(dist(at, self.players[j]['pos']) >= BESIDE for j in people)
                    and not self.hides(at, z, walking=True))
        # What is in the picture at all, however far that is. From the back of a swimmer, or an island, one cannot walk
        # there: then ground from which the exits of the map can be reached on foot.
        far = walkable([own], z, walls)
        spots, walked = [q for q in far if (back is None or q in back) and free(q)], True
        if not spots:
            spots, walked = [q for q in from_exits(z, walls) if free(q)], False
        if not spots:
            return None
        a, b, c, d = union(boxes)
        if starts:  # beside the friend who is there
            key = lambda q: dist(q, starts[0])
        elif walked and min(map(far.get, spots)) <= NEAR:  # as few steps as possible, not across the water
            key = far.get
        else:  # from out of sight: beside the cast, not at the edge of the picture, where another camera misses them
            key = lambda q: dist(center(*q), ((a+c)/2, d))
        return center(*min(spots, key=key))

    def with_a_way_back(self, i, spot, z):
        """Where trainer i is set down beside a friend at `spot`: there, or on the nearest ground from which one can
        walk out of the map, when the friend got off a mount on an island. Across a gorge nobody is fetched at all:
        whoever stands on the other side of it (ROUND), with a way out as well, stays there."""
        home, walls, p = from_exits(z), self.walls(i, z), self.players[i]
        if not home or cell(spot) in home:
            here = p['region'] == z and cell(p['pos'])
            if here not in home:
                return spot
            straight = abs(here[0]-cell(spot)[0])+abs(here[1]-cell(spot)[1])
            return p['pos'] if walkable([here], z, walls).get(cell(spot), 9e9) > 2*straight+ROUND else spot
        exits = {(g['x'], g['y']) for g in GATES[z]}
        fine = [center(*q) for q in home if q not in exits and clear(center(*q), z, walls)
                and not self.hides(center(*q), z, walking=True)]
        return min(fine, key=lambda at: dist(at, spot), default=spot)

    def stage_view(self, i):
        """What the page of trainer i keeps in its picture just now, or None."""
        found = self.cast_of(i)
        if not found:
            return None
        key, boxes = found
        other = None if self.solo or self.offline[1-i] or self.players[1-i]['region'] != self.players[i]['region'] \
            else self.cast_of(1-i)
        return dict(boxes=[[round(v) for v in b] for b in boxes], both=bool(other and other[0] == key))
