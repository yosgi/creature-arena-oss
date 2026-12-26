"""How many sheep of the ranch are out on the pasture at a time of the day, for the words of the feed
bucket (maps/ranch.py). The same timetable as web/maps/ranch_flock.js, which draws them;
tests/test_ranch_flock.py compares the two minute by minute.
"""
from math import dist

from world.day import HOUR

COUNT = 11
LEAVE, OUT = 1020, 390  # minutes of the day
# How it looks is a matter of real seconds, however long an hour is: 40 pixels a second, one sheep
# after the other every 4 seconds in the evening and quicker in the morning.
MINUTES = 60/HOUR  # of the game in a real second
PACE, GAP, HURRY = 40.5/MINUTES, 4*MINUTES, 4/3*MINUTES  # pixels per minute; minutes
DOG_ROW = 25*24+21
GRASS = [(9, 38.4), (10.4, 32.2), (13, 36), (16.6, 36.4), (8.9, 33.4), (11.6, 38.6), (13.4, 40.2),
         (17.6, 38), (10.8, 40.4), (12.8, 33.2), (16.8, 33.8)]
GATE = [(14.6, 32), (15.1, 29), (15.4, 25), (15.5, 22), (15.6, 20)]
BED = [(14, 19), (16, 20), (18, 20), (14.4, 20.6), (15.4, 19.2), (18.4, 19.2), (16.4, 18.4),
       (17.4, 19.6), (15.2, 17.8), (19, 20.1), (14, 18)]
WAYS = [[(x*24+12, y*24+21) for x, y in (grass, *GATE, bed)] for grass, bed in zip(GRASS, BED)]
LENGTHS = [sum(map(dist, way, way[1:])) for way in WAYS]


def _to_dog(way):
    """Pixels until a sheep passes the old dog."""
    walked = 0
    for (a, b), (x, y) in zip(way, way[1:]):
        d = dist((a, b), (x, y))
        if y <= DOG_ROW:
            return walked+d*(b-DOG_ROW)/(b-y)
        walked += d
    return walked


def _leaves():
    """The minute each sets off for home: those next to the gate first, one after the other."""
    far = [_to_dog(way) for way in WAYS]
    order = sorted(range(COUNT), key=lambda i: far[i])
    out = [0]*COUNT
    for n, i in enumerate(order):
        out[i] = LEAVE+far[order[0]]/PACE+n*GAP-far[i]/PACE
    return out


LEAVES = _leaves()
ARRIVES = [OUT+(COUNT-1-i)*HURRY+LENGTHS[i]/PACE for i in range(COUNT)]
PASSED = max(a+_to_dog(way)/PACE for a, way in zip(LEAVES, WAYS))  # the last one goes by the old dog
HOME = max(a+far/PACE for a, far in zip(LEAVES, LENGTHS))  # all are in the fold


LAST = max(range(COUNT), key=lambda i: LEAVES[i]+LENGTHS[i]/PACE)  # who comes in last


def tail(minutes):
    """Where the last sheep walks on the way home, in pixels, or None while it does not."""
    left = (minutes-LEAVES[LAST])*PACE
    if not 0 < left < LENGTHS[LAST]:
        return None
    for a, b in zip(WAYS[LAST], WAYS[LAST][1:]):
        d = dist(a, b)
        if left <= d:
            return a[0]+(b[0]-a[0])*left/d, a[1]+(b[1]-a[1])*left/d
        left -= d


def grazing(minutes):
    """Sheep that hear the bucket and come: whoever is on the way out or home does not turn back."""
    return sum(a <= minutes <= b for a, b in zip(ARRIVES, LEAVES))


def on_the_way(minutes):
    """Whether some of them are walking between the fold and the pasture."""
    return any(OUT+(COUNT-1-i)*HURRY < minutes < ARRIVES[i]
               or LEAVES[i] < minutes < LEAVES[i]+LENGTHS[i]/PACE for i in range(COUNT))
