"""Before a key moment begins, trainers and partners walk aside: nobody hides the one who speaks, and nobody stands
where somebody is about to walk.

They walk, like everybody who steps aside (placing.py), and the stick always wins. Whoever stands well already stays.
A talk that says what it needs gets it by itself:

    Once(..., aside=lambda f, i: Aside(beside=person(30, 34)))

- beside: the box of the one who speaks, or of two who stand together (`union`), as in world/boxes.py. Trainers go to its left and right.
- clear: more boxes that nobody may cover, such as somebody who only listens.
- ways: where somebody is about to walk, each a `way(cells)` or a list of pixels. Whoever stands on one goes to the side.

A scene that runs by itself asks in every step before it starts, and goes on asking while somebody walks:

    if not self.make_way('bridge_done', WIND, Aside(ways=[way((32, 18), (32, 9))])):
        return

It is True when the way is free, after PATIENCE seconds at the latest: nothing ever waits for ever. While the page of a
talk is open that is no Once (the wristband), its key is the name: then its readers walk as well, and it stays open.

Left alone are friends on another map, whoever walks by themselves, fights, fishes, sits or reads something else, and
somebody who finds no free place within FAR_OFF steps. The place somebody was sent to is good as long as it is not in
the way, even if it is not quite beside the speaker, and nobody is sent more than MOVES times: they never walk to and
fro. Who rides gets off when they are in the way on land. The page
keeps the partners at their heels off the same boxes and ways (web/world/aside.js).
"""
from math import dist

from field.dialogue import asked, once_talks
from field.staging import walkable
from stories.registry import hooks
from world.regions import GATES, TILE, cell, center, clear

HEAD = 50  # pixels from the feet of a trainer to the top of the hair or the hat
SLIM = 11  # half of their width without the arms: two in neighbouring cells do not hide each other
CHEST = 12  # pixels of a box above its lower edge that may be covered: legs
ROOM = 22  # pixels from the middle of a way at which somebody walks past
NEARBY = 200  # pixels from the speaker within which a trainer belongs to the talk
WELL = 2.5*TILE  # so far to the side of the speaker, and
LEVEL = 1.5*TILE  # so far up or down, somebody stands beside them already
FAR_OFF = 12  # steps
AGAIN = 1  # seconds until somebody who was pushed away, or found no place, tries again
PATIENCE = 4  # seconds a scene waits for them
MOVES = 3  # times one person is sent aside for the same talk or scene; then they stay, wherever they are


def covers(at, box):
    """Whether a trainer with the feet at `at` hides this box, or is hidden by it."""
    a, b, c, d = box
    return a+3-SLIM < at[0] < c-3+SLIM and b < at[1] < d-CHEST+HEAD


def off_line(at, a, b):
    """Pixels from `at` to the line from a to b."""
    u, v = b[0]-a[0], b[1]-a[1]
    k = max(0, min(1, ((at[0]-a[0])*u+(at[1]-a[1])*v)/(u*u+v*v or 1)))
    return dist(at, (a[0]+u*k, a[1]+v*k))


def in_way(at, aside):
    return (any(covers(at, box) for box in aside.boxes)
            or any(off_line(at, a, b) < ROOM for line in aside.ways for a, b in zip(line, line[1:] or line)))


class Beside:
    """Mixed into Field."""

    def init_beside(self):
        self.asides = {}  # name of a talk or a scene -> [region, Aside, since when, when it was last asked for]
        self.sides = {}  # seat -> [name, the place they were sent to, when]
        self.sent = {}  # (seat, name) -> [how often, the last place]
        self.led = [None, None]  # by seat (name, region, place), for as long as they stand there

    def make_way(self, name, region, aside):
        """Whether the scene can go on: nobody who could step aside is still in the way."""
        row = self.asides.get(name)
        since = row[2] if row and self.now-row[3] < AGAIN else self.now
        self.asides[name] = [region, aside, since, self.now]
        self.send_aside(name, region, aside)
        walks = any(self.sides.get(i, [None])[0] == name and self.turn[i] for i in (0, 1))
        return not walks or self.now-since >= PATIENCE

    def tick_beside(self):
        for i in range(1 if self.solo else 2):
            panel = self.panel[i]
            once = once_talks().get(panel[0]) if panel and not self.offline[i] else None
            aside = asked(once.aside, self, i if self.listen[i] is None else self.listen[i]) if once and once.aside else None
            if aside:
                self.make_way(panel[0], self.players[i]['region'], aside)
        self.asides = {name: row for name, row in self.asides.items() if self.now-row[3] < AGAIN}
        self.sides = {i: row for i, row in self.sides.items() if row[0] in self.asides}
        self.sent = {key: row for key, row in self.sent.items() if key[1] in self.asides}

    def send_aside(self, name, region, aside):
        here = [i for i in (0, 1) if self.players[i]['region'] == region]
        wants = [i for i in here if self.may_go_aside(i, name) and self.stands_badly(i, aside, name)]
        # The one further to the left goes to the left, so that nobody walks through the other.
        for i in sorted(wants, key=lambda i: self.players[i]['pos'][0]):
            row = self.sides.get(i)
            if row and row[0] == name and self.now-row[2] < AGAIN:
                continue
            self.sides[i] = [name, list(self.players[i]['pos']), self.now]
            found = self.place_aside(i, aside, here, wants)
            if not found:
                continue
            spot, steps = found
            if self.players[i].get('ride'):
                self.get_off(i)
            self.sides[i][1], self.led[i] = spot, (name, region, spot)
            self.sent[i, name] = [self.sent.get((i, name), [0])[0]+1, spot]
            box = aside.beside or (aside.boxes or [None])[0]
            self.turn_aside(i, steps, [(box[0]+box[2])/2, box[3]-8] if box else None)

    def may_go_aside(self, i, name):
        p, panel = self.players[i], self.panel[i]
        if p.get('ride') and not clear(p['pos'], p['region']):
            return False  # on the water nobody gets off
        steers = self.axis[i] and self.axis[i][2] > self.now
        walks = self.paths[i] and not (self.follows(i) and not self.turn[i])
        return not (steers or walks or self.walk_to[i] or panel and panel[0] != name or self.fights[i] or self.results[i]
                    or self.closed[i] is not None or p.get('battling') or self.held(i) or self.town_busy(i) or self.rest[i]
                    or self.life.talk[i] or self.life.lines[i] or self.lurk[i]
                    or any(sits(self, i) for sits in hooks('seated')))

    def stands_badly(self, i, aside, name=None):
        """Whether this trainer should go aside. name: of the talk or the scene, which may have sent them here itself."""
        p, sent = self.players[i], self.sent.get((i, name))
        at, box = p['pos'], aside.beside
        if sent and sent[0] >= MOVES:
            return False
        if in_way(at, aside):
            return True
        if not box or p.get('ride') or sent and dist(at, sent[1]) < TILE/2:
            return False
        far = dist(at, ((box[0]+box[2])/2, box[3]-8))
        side = max(box[0]-at[0], at[0]-box[2])
        return far <= NEARBY and not (side <= WELL and abs(at[1]-box[3]+8) <= LEVEL)

    def place_aside(self, i, aside, here, wants):
        """(the place for this trainer, the way there), or None."""
        from field.placing import way_to  # which imports the stories
        p = self.players[i]
        z, pos, box = p['region'], p['pos'], aside.beside
        walls, exits = self.walls(i, z), {(g['x'], g['y']) for g in GATES[z]}
        # Where the friend is going to stand, whatever sent them there.
        others = [self.turn[j][0] if self.turn[j] else self.players[j]['pos']
                  for j in here if j != i and (j not in wants or j in self.sides)]
        steps = walkable([cell(pos)], z, walls)

        def cost(q):
            at = center(*q)
            if not box:
                return steps[q]*TILE
            sides = [[box[0]-SLIM, box[3]-8], [box[2]+SLIM, box[3]-8]]
            if len(wants) == 2:
                j = 1-i
                sides = [sides[(pos[0], i) > (self.players[j]['pos'][0], j)]]
            # Rather on the other side than behind the friend.
            middle = (box[0]+box[2])/2
            return (min(dist(at, side) for side in sides)*2+steps[q]*TILE/2
                    + 2*TILE*any((o[0] < middle) == (at[0] < middle) for o in others))
        fine = [q for q, n in steps.items() if 0 < n <= FAR_OFF and q not in exits and not in_way(center(*q), aside)
                and all(dist(center(*q), o) >= TILE-2 for o in others) and not self.hides(center(*q), z, walking=True)]
        # A page and a scene may ask at the same time: a place good for both, so that neither sends them back again.
        also = [row[1] for row in self.asides.values() if row[0] == z and row[1] != aside]
        fine = [q for q in fine if not any(in_way(center(*q), other) for other in also)] or fine
        for q in sorted(fine, key=cost)[:6]:
            found = way_to(pos, center(*q), z, walls)
            if found:
                return center(*q), found
        return None

    def led_by(self, i, name):
        """Whether this trainer still stands where this talk sent them, though that is further from its place."""
        led, p = self.led[i], self.players[i]
        return bool(led and led[:2] == (name, p['region']) and dist(p['pos'], led[2]) < TILE)

    def stays_beside(self, i):
        """Whether a companion or an absent friend stays where they were sent, until the other one walks away."""
        row, friend = self.sides.get(i), self.players[1-i]
        return bool(row and friend['region'] == self.players[i]['region'] and dist(friend['pos'], row[1]) < NEARBY)

    def clear_view(self, z):
        """What the partners keep off on this map: [boxes, ways], or None."""
        rows = [aside for region, aside, *_ in self.asides.values() if region == z]
        if not rows:
            return None
        return [[[round(v) for v in box] for a in rows for box in a.boxes],
                [[[round(v) for v in q] for q in line] for a in rows for line in a.ways]]
