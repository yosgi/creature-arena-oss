"""Walking speed and collision of one step, for trainers and wild partners alike."""
import math

from world.regions import TILE, clear

# Speed in pixels per second. Sneaking wins over everything; running is x1.25 and a fresh loaf
# x1.5, and the larger one applies rather than both.
WALK = 90
SNEAK_SPEED = 45
RUN_RATE = 1.25
BREAD_RATE = 1.5
OUTDOOR_COMPANION_GAP = 3 * TILE
INDOOR_COMPANION_GAP = 2 * TILE


def walk_speed(sneak, run=False, bread=False):
    if sneak:
        return SNEAK_SPEED
    return WALK*max(RUN_RATE if run else 1, BREAD_RATE if bread else 1)


# When a straight push hits a corner and the open path is this close (in pixels), slide along the
# edge. Stepped boardwalks have many such corners.
CORNER = TILE


def kept_clear(places):
    """clear() for a position of which only that many decimals are kept: what counts is where it
    ends up, or a step just short of a wall is rounded onto the cell behind the border.
    """
    if places is None:
        return clear
    return lambda pos, z, walls: clear([round(v, places) for v in pos], z, walls)


def round_corner(x, y, dx, dy, z, walls, places=None):
    """How far (signed pixels) this step should shift sideways when the way ahead is blocked, or
    0.
    Only for pushes that point mostly along one axis, including one 22.5 degree notch of a gamepad
    stick. A diagonal push keeps sliding along the wall. places: see kept_clear.
    """
    free = kept_clear(places)
    side = abs(dx) > abs(dy)  # moving left or right: shift up or down
    ahead, drift = (dx, dy) if side else (dy, dx)
    if not ahead or abs(drift) > abs(ahead)*.45:
        return 0
    at = lambda k, go = 0: [x+go, y+k] if side else [x+k, y+go]
    if free(at(0, ahead), z, walls):
        return 0
    def gap(sign):
        for k in range(1, CORNER+1):
            if not free(at(sign*k), z, walls):
                return None
            if free(at(sign*k, ahead), z, walls):
                return k
    left, right = gap(-1), gap(1)
    # Pushing straight at a tree or a rock, with both sides about equally near (within a pixel):
    # stop in front of it, so that the action button works.
    if left is None and right is None or None not in (left, right) and abs(left-right) <= 2:
        return 0
    sign = -1 if right is None or left is not None and left < right else 1
    near = left if sign < 0 else right
    return sign*min(near, math.hypot(dx, dy))


def step_player(x, y, dx, dy, z, walls, slip=0, steering=False, places=None):
    """Take one step and return the new position. While sliding round a corner the slight tilt of
    the stick is ignored, otherwise the two cancel out beside the gap. places: the caller rounds
    the result to that many decimals, and it is checked as such (kept_clear).
    """
    free = kept_clear(places)
    side = abs(dx) > abs(dy)
    if slip:
        to = (x, y+slip) if side else (x+slip, y)
        return to if places is None or free(to, z, walls) else (x, y)
    # With a stick, move along the main axis first; the slight tilt would push someone who just
    # reached the gap back behind the wall.
    for across in ((side, not side) if steering else (True, False)):
        if across and free([x+dx, y], z, walls):
            x += dx
        elif not across and free([x, y+dy], z, walls):
            y += dy
    return x, y


def direction(dx, dy):
    return round(math.atan2(-dx, dy)*4/math.pi) % 8
