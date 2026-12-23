"""The loop train of Maple town and the train that passes through the maple wood. Their positions
depend only on the time.
The server uses Field.now and the client computes the same timetable from the same clock (trainAt
in web/town.js mirrors this file), so both players and both halves of a shared screen see the same
train, also after reconnecting or loading.
Only pure functions; no saves and no players.
"""
from math import cos, hypot, sin

from world import town_map
from world.town_map import DWELL, LENGTH, SPEED, STATIONS, STOPS, TILE, WOOD_RAIL, at

EASE = 1.5  # seconds to speed up and to brake
# The centre of the engine marks the stop; each carriage follows CAR pixels behind.
CAR = 46
CARS = 4  # the engine and three carriages; a fourth joins once all eight stamps are collected
HALF = (22, 13)  # half length and half width of a carriage
WHISTLE_BEFORE = 1.6  # seconds before departure when it whistles


def legs():
    """[(departure, arrival at the next stop, start distance, length)] for one lap, from the
    moment it stands at Central.
    """
    out, t = [], 0
    for n, here in enumerate(STOPS):
        gap = (STOPS[(n+1) % len(STOPS)]-here) % LENGTH
        go = t+DWELL
        t = go+gap/SPEED+EASE
        out.append((go, t, here, gap))
    return out


LEGS = legs()
LAP = LEGS[-1][1]


def travelled(t, gap):
    """Distance covered t seconds after departure: speed up, cruise, brake."""
    total = gap/SPEED+EASE
    if t <= 0:
        return 0
    if t >= total:
        return gap
    if t < EASE:
        return SPEED/EASE/2*t*t
    if t > total-EASE:
        return gap-SPEED/EASE/2*(total-t)**2
    return SPEED*(t-EASE/2)


def state(now):
    """(position of the engine on the loop, stop it stands at or None, next stop, seconds until
    departure or arrival).
    """
    t = now % LAP
    for n, (go, arrive, start, gap) in enumerate(LEGS):
        if t < go:
            return start, n, n, go-t
        if t < arrive:
            return start+travelled(t-go, gap), None, (n+1) % len(LEGS), arrive-t
    return STOPS[0], 0, 0, 0


def eta(now, station):
    """Seconds until the next arrival at this stop; 0 while the train stands there."""
    if state(now)[1] == station:
        return 0
    stop = LEGS[station-1][1] % LAP
    return (stop-now) % LAP


def car(now, n):
    """Position and heading of the centre of car n (0 is the engine)."""
    return at(state(now)[0]-n*CAR)


# The train passing through the maple wood.
WOOD_EVERY, WOOD_SPEED, WOOD_CARS = 44, 150, 5
WOOD_LENGTH = 64*TILE


def wood_cars(now):
    """(x, y, heading) of each car of the passing train, or empty while it is off the map. Even
    trips go east, odd ones west.
    """
    n, t = divmod(now, WOOD_EVERY)
    head = t*WOOD_SPEED-60
    if head-WOOD_CARS*CAR > WOOD_LENGTH+60:
        return []
    y = WOOD_RAIL*TILE+12
    if n % 2:
        return [(WOOD_LENGTH-head+k*CAR, y, 3.141592653589793) for k in range(WOOD_CARS)]
    return [(head-k*CAR, y, 0) for k in range(WOOD_CARS)]


def nudge(pos, cars, clear, step):
    """Push someone in front of a car aside: the new position, or None when nothing touches. Only
    pushes to free ground, otherwise stays put.
    """
    x, y = pos
    for cx, cy, a in cars:
        dx, dy = x-cx, y-cy
        if hypot(dx, dy) > 60:
            continue
        along, across = dx*cos(a)+dy*sin(a), -dx*sin(a)+dy*cos(a)
        if abs(along) > HALF[0]+6 or abs(across) >= HALF[1]+5:
            continue
        side = 1 if across >= 0 else -1
        for s in (side, -side):
            # First check that the landing place is free, then move there step by step.
            goal = HALF[1]+7
            gx, gy = cx+cos(a)*along-sin(a)*s*goal, cy+sin(a)*along+cos(a)*s*goal
            if not clear([gx, gy]):
                continue
            far = hypot(gx-x, gy-y)
            k = min(1, step/max(.01, far))
            return [x+(gx-x)*k, y+(gy-y)*k]
    return None


def public():
    """Timetable for the client (WORLD['town']['train'])."""
    return dict(track=[[k, round(size, 3), list(p), round(a, 6)]
                       for k, size, p, a in town_map.TRACK], length=LENGTH, speed=SPEED, ease=EASE,
                lap=LAP, car=CAR, cars=CARS, radius=town_map.RADIUS*TILE,
                legs=[list(v) for v in LEGS],
                stops=[dict(name=s['name'], x=s['wait'][0], y=s['wait'][1]) for s in STATIONS],
                wood=[WOOD_EVERY, WOOD_SPEED, WOOD_CARS, WOOD_RAIL*TILE+12, WOOD_LENGTH])
