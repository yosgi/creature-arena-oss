"""How many sheep of the ranch are out on the pasture at a time of the day, for the words of the feed
bucket (maps/ranch.py). The same timetable as web/maps/ranch_flock.js, which draws them;
tests/test_ranch_flock.py compares the two minute by minute.
"""
from math import dist

COUNT = 11
LEAVE, GAP, OUT, PACE = 1020, 7, 390, 13.5  # minutes of the day; pixels per minute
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
ARRIVES = [OUT+(COUNT-1-i)*4+LENGTHS[i]/PACE for i in range(COUNT)]


def grazing(minutes):
    """Sheep that hear the bucket and come: whoever is on the way out or home does not turn back."""
    return sum(a <= minutes <= b for a, b in zip(ARRIVES, LEAVES))


def on_the_way(minutes):
    """Whether some of them are walking between the fold and the pasture."""
    return any(OUT+(COUNT-1-i)*4 < minutes < ARRIVES[i]
               or LEAVES[i] < minutes < LEAVES[i]+LENGTHS[i]/PACE for i in range(COUNT))
