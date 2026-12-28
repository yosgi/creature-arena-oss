"""Schools of fish in the lake. web/swimmers.js draws them from this table, and a cast beside a
school is more likely to catch what is visible there.
Each school circles on an ellipse that lies fully in the water (test_swimmers.py checks every
point). form is the species, tier the rarity (fishing.TIERS), x / y the centre and rx / ry the
radii in cells, n the number of fish, speed in radians per second, when 'day' or 'night' only.
"""
import math

from world.regions import Z

SCHOOLS = [
    dict(form='magikarp', tier='common', x=20, y=17, rx=5, ry=2.6, n=7, speed=.22),
    dict(form='goldeen', tier='common', x=40, y=16.5, rx=3.6, ry=2.6, n=6, speed=-.26, when='day'),
    dict(form='poliwag', tier='common', x=15, y=28, rx=2.4, ry=1, n=4, speed=.5),
    dict(form='horsea', tier='rare', x=24.5, y=30, rx=2, ry=.5, n=3, speed=-.4),
    dict(form='staryu', tier='rare', x=39, y=18, rx=3.5, ry=1.6, n=5, speed=.16, when='night'),
    dict(form='horsea', tier='rare', x=48, y=28.5, rx=1.2, ry=1, n=2, speed=.45),
    dict(form='dratini', tier='very-rare', x=25, y=19, rx=3, ry=1.4, n=1, speed=.3),
]
for row in SCHOOLS:
    row['zone'] = Z('starfall_lake')
# A float this close to a school's circle (in cells) counts as beside it.
REACH = 5


def active(zone, night):
    """Indexes of the schools visible in this water now."""
    return [n for n, s in enumerate(SCHOOLS) if s['zone'] == zone
            and s.get('when') in (None, 'night' if night else 'day')]


def near(zone, x, y, night):
    """Fish beside the float: [(rarity, species key)]."""
    out = []
    for n in active(zone, night):
        s = SCHOOLS[n]
        gap = math.hypot(max(0, abs(x-s['x'])-s['rx']), max(0, abs(y-s['y'])-s['ry']))
        if gap <= REACH:
            out.append((s['tier'], s['form']))
    return out
