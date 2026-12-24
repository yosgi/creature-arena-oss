"""Staging on the ranch: which gesture goes with which line, and short acts with a start time.

The server only says what is done and since when; web/ranch_people.js moves the hands and faces.
Nothing here is progress, so nothing here is saved.
"""
from math import dist

from world.regions import TILE, Z, cell, center, route

RANCH = Z('ranch')
LAKE_NET = 'lake_net'
ROOMS = {RANCH, Z('room.wool_shed'), Z('room.dog_house'), Z('room.cheese_house')}
KEEP = 40  # seconds an act is still told to a page that comes later


def trail(start, end):
    """The way between two cells, from the same path search that players use."""
    path = [list(start)]
    steps = route(center(*start), center(*end), RANCH, travel=True, blocked=set())
    for point in reversed(steps):
        if list(cell(point)) != path[-1]:
            path.append(list(cell(point)))
    return path


def trail_time(path, speed):
    return sum(dist(a, b) for a, b in zip(path, path[1:]))*TILE/speed


def perform(field, name, **data):
    field.ranch_acts[name] = dict(data, at=round(field.now, 2))


# Seconds each act is worth watching (web/ranch_people.js); one along a path takes as long as the way.
SHOWS = {'pay': 2.4, 'refund': 2.9, 'kite': 2.6, 'letter': 5.6}


def playing(field):
    """(RANCH,) while the ranch shows something: nothing wild attacks and no news is told (`playing` in
    episode.py). It goes by the clock and not by progress, so it always ends; and it needs somebody
    on the ranch to see it. An easter egg has a word of its own: it would end if we spoke up."""
    if field.egg_scene or not any(field.players[i]['region'] == RANCH and not field.offline[i]
                                  for i in field.team(0)):
        return ()
    shows = field.ranch_running() or any(
        field.now-a['at'] < (a['wait']+trail_time(a['path'], a['speed'])+1 if 'path' in a else SHOWS.get(k, 0))
        for k, a in field.ranch_acts.items())
    return (RANCH,) if shows else ()


def staged_panel(field, point, rows):
    """A panel whose rows are (speaker, line) or (speaker, line, act). An act names who does what
    while the line is on screen: 'axiang:wave lamb:wake'.
    """
    point = field.story_panel(dict(point, text=field.tide_lines([row[:2] for row in rows])))
    if len(point['dialogue']) == len(rows):
        for said, row in zip(point['dialogue'], rows):
            if len(row) > 2:
                said['act'] = row[2]
    return point


def lake_smells(field):
    """Until the lake is well again two of the flock stop on the road there (scene 8)."""
    return any(row.get('wind') == '胜利' for row in field.seen) and LAKE_NET not in field.flags


def view(field, z):
    """For the client: the clock, the hour, and the acts of the last while."""
    if z not in ROOMS:
        return {}
    field.ranch_acts = {k: a for k, a in field.ranch_acts.items() if field.now-a['at'] < KEEP}
    return dict(ranch=dict(t=round(field.now, 2), hour=round(field.life.hour(field.now), 2),
                           uneasy=lake_smells(field), acts=field.ranch_acts))
