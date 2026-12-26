"""Numbers of riding and the shore cells where a mount can wait (activities/mounts.py)."""
import math

from world import seas
from world.regions import LAKE_ISLAND, MAPS, PASSABLE, Z, sign_landing

NEED = 150  # cells to walk together before a partner without a story bond can be ridden
CHUNK = 30  # count in steps of this many cells, so that the book does not change every frame
MOUNT_TIME, LEAVE_TIME = 1.15, .6
REACH = 72  # distance to the water at which a mount comes
MOOR_NEAR = 112  # a waiting mount can be petted from this close
LAND_REACH = 50  # distance to the shore at which one can get off
MOOR_TIME = 7
SWAP_REST = 1.2  # pause before the two riders can change seats again
LIFE_COUNT = 9  # wild partners in one sea at a time
TURN_BACK = 2.2  # for a sharper turn than this it stops first
AHEAD = 14  # as far as this must be open before a mount beside a shore goes ahead again
# Handling: speed is the maximum in pixels per second (walking is 90), accel and brake change it,
# turn is radians per second, glide is how fast it slows down without input.
RIDES = {
    'lapras': dict(kind='water', speed=122, accel=88, brake=150, turn=2.9, glide=1.25, seats=2,
                   wild=False,
                   text='背着两个人慢慢游，停下来还能在它背上钓鱼。'),
    'gyarados': dict(kind='water', speed=208, accel=135, brake=230, turn=2.35, glide=.95, seats=2,
                     wild=True,
                     text='游得很快，急流和漩涡也拦不住它。背上坐得下两位训练家。'),
    'rapidash': dict(kind='land', speed=208, accel=150, brake=310, turn=5, glide=3.4, seats=2,
                     wild=False,
                     text='路上跑得最快，矮栅栏和倒木一跃就过。背上坐得下两位训练家。'),
}
BAY = Z('shipwreck_bay')
LAKE = Z('starfall_lake')
# Actions ignored while riding, because they need someone on the ground.
GROUNDED = {'sneak', 'site', 'skill', 'sign', 'warp', 'fly', 'shortcut', 'meet', 'rest', 'rescue'}
ELBOW = 50  # least distance between a wild partner in the water and a mount


def roomy(z, at):
    """Whether a wild partner fits here: water below and behind it, so that it does not seem to
    sit on an islet or on a pier.
    """
    return (seas.clear_water(z, at) and seas.clear_water(z, (at[0], at[1]-14))
            and not seas.rough(z, at))


def wrap(a):
    return (a+math.pi) % (2*math.pi)-math.pi


def no_further(step, off):
    """A step towards off (either sign), but not past it."""
    return math.copysign(min(step, abs(off)), off)


def facing(a):
    """Radians (0 east, clockwise) to one of eight facings (0 south, 2 west, 4 north, 6 east)."""
    return round(math.atan2(-math.cos(a), math.sin(a))*4/math.pi) % 8


def ready(mon):
    """Whether this partner lets people ride: at once with a story bond, otherwise after walking
    together.
    """
    return bool(mon.get('bond') or mon.get('walked', 0) >= NEED)


def public():
    from creatures.field_data import ROOT, LINES
    from stories import reins as reins_story
    # Earlier forms: the partner page says that they can be ridden after evolving.
    later = {step: form for form in RIDES for step in LINES[ROOT[form]]
             if LINES[ROOT[form]].index(step) < LINES[ROOT[form]].index(form)}
    return dict(later=later,
                rides={k: dict(kind=v['kind'], text=v['text'], seats=v['seats'])
                       for k, v in RIDES.items()}, need=NEED, lesson=reins_story.public(),
                finds={f['id']: [Z(f['zone']), f['x'], f['y'], f['look']] for f in seas.FINDS},
                **seas.world())


def flood(z, start, walls=()):
    """Every cell that can be walked to from a start cell."""
    rows = MAPS[z]['rows']
    seen, todo = {start}, [start]
    while todo:
        x, y = todo.pop()
        for p in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
            if (p not in seen and p not in walls and 0 <= p[1] < len(rows)
                and 0 <= p[0] < len(rows[0]) and rows[p[1]][p[0]] in PASSABLE):
                seen.add(p)
                todo.append(p)
    return seen


def _shore():
    """Land of each sea: mainland (walkable from the signpost) and islets that are only reached by
    water.
    """
    out = {}
    for rid in seas.SEAS:
        z = Z(rid)
        isles = set()
        for x, y, w, h in seas.ISLETS.get(rid, ()):
            isles |= {(x+i, y+j) for i in range(w) for j in range(h)}
        out[z] = dict(main=flood(z, sign_landing(z)), isle=isles,
                      story=flood(z, LAKE_ISLAND) if rid == 'starfall_lake' else set())
    return out


SHORE = _shore()
_spots = {}
