"""Elite partners that are found by following footprints.

An elite never stands on its first footprint: two more tracks lead to its den, and it must appear
there before it can be challenged. The elites themselves are in stories/elites.py.
"""
from math import atan2, dist, pi
from random import Random

from creatures.field_data import FORMS
from i18n import listing, say
from stories import registry  # noqa: F401  (fills SPOTS before the trails are planned)
from stories.elites import TRAIL_COVER, TRAIL_TEXT
from world.places import SPOTS, heading
from world.regions import MAPS, center, route

# Seconds to hold one's breath at the den: walking, sneaking.
TRAIL_STAY = (7, 3.5)
WAIT_NEAR = 120  # a friend this close waits along (pixels)


def plan_trail(key):
    """A second mark and then the den, each 8-13 tiles on, off the road and beside cover."""
    s = SPOTS[key]
    z = s['z']
    rows = MAPS[z]['rows']
    rng = Random(key)
    avoid = [(t['x'], t['y']) for t in SPOTS.values() if t['z'] == z and t['id'] != key]
    avoid += [(g['x'], g['y'])
              for g in MAPS[z]['gates']]+[(x, y) for x, y, _ in MAPS[z]['buildings']]
    near = TRAIL_COVER.get(key, 'TR')
    def cover(x, y):
        return sum((rows[y+dy][x+dx] in 'TR~')+2*(rows[y+dy][x+dx] in near) for dx in (-1, 0, 1)
                   for dy in (-1, 0, 1))
    points = [(s['x'], s['y'])]
    bearing = rng.uniform(-pi, pi)
    for _ in range(2):
        px, py = points[-1]
        best = None
        for y in range(3, len(rows)-3):
            for x in range(3, len(rows[0])-3):
                d = dist((x, y), (px, py))
                if rows[y][x] not in '.,' or not 8 <= d <= 13 or cover(x, y) < 3:
                    continue
                if min(dist((x, y), q) for q in avoid+points) < 5:
                    continue
                walk = route(center(px, py), center(x, y), z, True)
                if not walk or len(walk) > 2.2*d+4:
                    continue
                turn = abs((atan2(y-py, x-px)-bearing+pi)%(2*pi)-pi)
                score = cover(x, y)-2.2*turn+rng.random()
                if not best or score > best[0]:
                    best = (score, (x, y))
        points.append(best[1])
        bearing = atan2(best[1][1]-py, best[1][0]-px)
    return points


TRAILS = {key: plan_trail(key) for key, place in SPOTS.items() if place['kind'] == 'elite'}


class Trails:
    """Mixed into Expedition."""

    def elite_week(self):
        return self.life.day(self.now) // 7

    def elite_captured_this_week(self, key):
        return self.flags.get('elite-week:'+key) == self.elite_week()

    def trail_stage(self, i, key):
        """0 first footprint, 1-2 following, 3 den found, 4 revealed. Older saves reveal what was
        seen.
        Footprints belong to the map, so both trainers share the furthest progress; otherwise the
        two halves of a merged couch screen would disagree. Older saves whose progress had split
        line up here as well. Catching the creature clears both sides (see finish_trial).
        """
        def stage(seen):
            if 'trail:'+key in seen:
                return seen['trail:'+key]
            return 4 if key in seen else 0
        return max(stage(seen) for seen in self.seen)

    def trail_place(self, i, s):
        """The mark this trainer has to find next, or None while the elite is away."""
        k = s['id']
        if self.elite_captured_this_week(k):
            return None
        n = self.trail_stage(i, k)
        x, y = TRAILS[k][min(n, 2)]
        s = dict(s, x=x, y=y, stage=n)
        if n < 4:
            s.update(form='', level=0)
            for f in ('power', 'ally', 'terrain', 'bench', 'bench_level'):
                s.pop(f, None)
        # Footprints stay off the journal list. The trainer finds them on the ground.
        s['hidden'] = n < 4
        return s

    def trail_panel(self, i, key, ticket, stage):
        s, lines, pts = SPOTS[key], TRAIL_TEXT[key], TRAILS[key]
        buttons = []
        if stage < 3:
            # The panel opens after inspect() has already advanced the trail.
            text = ([s['hint'], listing(lines[:2], '')][stage-1]
                    + say('　痕迹往{direction}去了。', direction=heading(pts[stage-1], pts[stage])))
        elif self.lurk[i] and self.lurk[i][0] == key:
            text = lines[2]+'　你屏住呼吸，一动不动。'
        else:
            text = lines[2]+'　它就在附近。别出声，等它出来。'
            buttons = [['wait', '屏息等待']]
        return dict(ticket=ticket, id=key, title='追踪足迹' if stage < 3 else '藏身处', text=text,
                    buttons=buttons, form='', level=0, stage=stage)

    def trail_wait(self, i, key):
        """Hold one's breath at the den until the elite comes out. A friend beside waits along, and
        the longer wait of the two counts.
        """
        seats = [i]
        j = self.company(i)
        if (j is not None and not self.players[j].get('ride')
            and dist(self.players[i]['pos'], self.players[j]['pos']) <= WAIT_NEAR
            and (self.lurk[j] or not self.busy(j))):
            seats.append(j)
        until = self.now+max(TRAIL_STAY[bool(self.players[n]['sneak'])] for n in seats)
        for n in seats:
            self.stop(n)
            self.lurk[n] = (key, until, list(self.players[n]['pos']))
            self.notice(n, '你屏住呼吸，等它出来……' if not self.players[n]['sneak']
                        else '你压低身子，悄悄等着……')

    def tick_lurk(self):
        for i, wait in enumerate(self.lurk):
            if not wait:
                continue
            key, until, spot = wait
            p = self.players[i]
            if self.fights[i] or p['region'] != SPOTS[key]['z'] or dist(p['pos'], spot) > 30:
                self.lurk[i] = None
                self.notice(i, '脚步声惊动了它。再回去等一等吧。')
            elif self.now >= until:
                here = [n for n in self.team(i) if self.lurk[n] and self.lurk[n][0] == key]
                for seat in self.team(i):
                    self.seen[seat]['trail:'+key] = 4
                for n in here:
                    self.lurk[n] = None
                    self.record(n, TRAIL_TEXT[key][3])
                    self.notice(n, TRAIL_TEXT[key][3])
                # One of them opens the talk and the other hears it.
                near = [n for n in here
                        if dist(self.players[n]['pos'], center(*TRAILS[key][2])) <= 46]
                if near:
                    self.inspect(near[0], key)

    def decorate_trail(self, s):
        """Name, button and direction of a mark. Nothing here tells which elite left it."""
        n, trail = s['stage'], TRAILS[s['id']]
        s['name'] = [s['hint'], '新的足迹', '新的足迹', '可疑的动静',
                     FORMS[s['form']] if s['form'] else ''][n]
        s['label'] = ['查看足迹', '查看足迹', '查看足迹', '查看动静', say('查看{name}', name=s['name'])][n]
        if n in (1, 2):
            s['trace'] = say('痕迹往{direction}去了', direction=heading(trail[n-1], trail[n]))
        if n < 3:
            # Prints point toward the next mark, so a careful look already hints the way.
            (x0, y0), (x1, y1) = trail[min(n, 1)], trail[min(n, 1)+1]
            s['angle'] = round(atan2(y1-y0, x1-x0), 2)
        s.pop('hint', None)
