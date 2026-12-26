"""Auntie Sedge at home: at night she weaves in the reed hut at Starfall Lake (world/rooms/starfall_lake.py).

Her days outside are in lake_folk.py. This only knows whether she is at home, lets her walk in from the
door and out again while somebody is in the hut, and holds what she says there.
"""
from math import atan2, dist, pi

from stories.episode import Episode
from stories.lake_folk import LOOKS, NAMES, SEDGE, SPEED
from world.regions import Z, cell, center
from world.sky import RAIN

HUT = Z('room.reed_hut')
KEY = 'lake_hut_sedge'
LOOM = (4, 4)  # her place, below the loom
WAY = (center(5, 8), center(5, 7), center(4, 6), center(*LOOM))  # from the door to it, round the rug

MEET = (('苇姨', '进来进来，门帘放下，别让灯跑出去。'), ('B', '这么晚了，您还不睡呀？'),
        ('苇姨', '编完这一行就睡。……上一行我也是这么说的。'))
LINES = ('阿勺又跑去捞星星了。门我不锁，灯也不熄。', '外头的苇子沙沙响，屋里的也沙沙响。一边长着，一边编着，它们还认得。',
         '这张给浮伯，那张给沉叔。一样长一样宽，省得他们比。')
WET = '听听这雨。顶上三层苇子，一滴都进不来。'


def register(places):
    look, outfit = LOOKS[SEDGE]
    places.spot(KEY, HUT, *LOOM, NAMES[SEDGE], 'story', verb='对话', trainer=look, outfit=outfit)


class LakeHut:
    """Mixed into Field."""

    def init_lake_hut(self):
        self.lake_hut = None  # how far she is on her way in, in pixels; None: not here
        self.lake_hut_goes = False  # whether she walked in the last step
        self.lake_hut_turn = [0, 0]

    def tick_lake_hut(self, dt):
        """True while somebody sees her walk."""
        home = self.lake_folk_of(SEDGE)['doing'] == 'home'
        way = sum(map(dist, WAY, WAY[1:]))
        seen = any(p['region'] == HUT and not self.offline[i] for i, p in enumerate(self.players))
        was = self.lake_hut
        if not seen:
            self.lake_hut = way if home else None
        elif home:
            self.lake_hut = min(way, (was or 0)+SPEED*dt)
        elif was is not None and not any(p and p[0] == KEY for p in self.panel):
            self.lake_hut = was-SPEED*dt if was > SPEED*dt else None
        self.lake_hut_goes = seen and self.lake_hut != was
        return self.lake_hut_goes

    def lake_hut_at(self):
        """Where she is and which way she looks: at her loom when she stands."""
        left = self.lake_hut or 0
        for a, b in zip(WAY, WAY[1:]):
            far = dist(a, b)
            if left < far:
                break
            left -= far
        else:
            return list(WAY[-1]), 4
        home = self.lake_folk_of(SEDGE)['doing'] == 'home'
        dx, dy = (b[0]-a[0], b[1]-a[1]) if home else (a[0]-b[0], a[1]-b[1])
        return [a[0]+(b[0]-a[0])*left/far, a[1]+(b[1]-a[1])*left/far], round(atan2(dx, -dy)*4/pi) % 8

    def lake_hut_point(self, point):
        (x, y), face = self.lake_hut_at()
        a, b = cell((x, y))
        point.update(x=a, y=b, px=round(x, 1), py=round(y, 1), face=face, moving=self.lake_hut_goes)
        return point

    def lake_hut_rows(self, i, first):
        if first:
            self.flags.setdefault('lake_met:hut', '1')
            self.want_save = True
            return MEET
        n = self.lake_hut_turn[i]
        self.lake_hut_turn[i] += 1
        lines = (*LINES, WET) if self.sky in RAIN else LINES
        return ((NAMES[SEDGE], lines[(n-(self.sky in RAIN)) % len(lines)]),)

    def lake_hut_panel(self, i, ticket):
        first = self.untold(i, ticket, 'lake_meet:hut')
        rows = self.page(ticket, lambda: self.lake_hut_rows(i, first), first)
        return self.story_panel(dict(ticket=ticket, id=KEY, title=NAMES[SEDGE], buttons=[], form='', level=0,
                                     text=self.tide_lines(rows)))


EPISODE = Episode(
    'lake_hut', LakeHut,
    register=register,
    places=frozenset({KEY}),
    talks=frozenset({KEY}),
    told={'lake_meet:hut': lambda f, i: 'lake_met:hut' in f.flags},
    visible=lambda f, key: f.lake_hut is not None,
    point=lambda f, point: f.lake_hut_point(point),
    people=lambda f, z: [f.lake_hut_at()[0]] if z == HUT and f.lake_hut is not None and not f.lake_hut_goes else (),
    panel=lambda f, i, key, ticket: f.lake_hut_panel(i, ticket),
    resolve=lambda f, i, key, cmd: None,
    start=lambda f: f.init_lake_hut(),
    tick=lambda f, dt: f.tick_lake_hut(dt))
