"""Staging on the ranch: which gesture goes with which line, and short acts with a start time.

The server only says what is done and since when; web/ranch_people.js moves the hands and faces.
Nothing here is progress, so nothing here is saved.
"""
from math import dist, inf

from field.together import WITNESS
from stories.scenes import watches
from world.places import SPOTS
from world.regions import TILE, Z, cell, center, route

RANCH = Z('ranch')
LAKE_NET = 'lake_net'
ROOMS = {RANCH, Z('room.wool_shed'), Z('room.dog_house'), Z('room.cheese_house')}
# The view of whoever stands near Damai runs along with him, until they take a step, and stays a
# moment when he has arrived: the same numbers as in camera() of web/ranch_people.js.
ALONG, STEP, LINGERS = 240, 14, 3.4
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


def walked(path, speed, age):
    """The cell somebody has reached on a trail after this many seconds."""
    left = max(0, age)*speed/TILE
    for a, b in zip(path, path[1:]):
        step = dist(a, b)
        if left < step:
            return a[0]+(b[0]-a[0])*left/step, a[1]+(b[1]-a[1])*left/step
        left -= step
    return path[-1]


def perform(field, name, **data):
    field.ranch_acts[name] = dict(data, at=round(field.now, 2))
    if name == 'strap':
        x, y = (n*TILE for n in data['path'][0])
        field.ranch_along = {i: list(p['pos']) for i, p in enumerate(field.players)
                             if p['region'] == RANCH and dist(p['pos'], (x, y)) < ALONG}


# Seconds each act is worth watching (web/ranch_people.js); one along a path takes as long as the way.
SHOWS = {'pay': 2.4, 'refund': 2.9, 'kite': 2.6, 'letter': 5.6, 'blanket': 6, 'bird': 9.6}
# Where an act is to be seen; the others move along their path.
PLACES = {'pay': 'ranch_fraud', 'refund': 'ranch_fraud', 'kite': 'farm_kite', 'letter': 'farm_kid', 'bird': 'farm_kid'}  # an act with a spot of its own has it as `spot`


def scenes_on(field):
    """What the ranch shows just now, as (name, since when, cell, seats that take part). It goes by the
    clock and not by progress, so it always ends."""
    found = []
    for name, act in field.ranch_acts.items():
        if name == 'suzuno':
            continue  # she only crosses the yard, nothing has to wait for it
        age = field.now-act['at']
        # Coins come from or go to several seats, everything else is done by one.
        seats = [n for n, gave in enumerate(act['seats']) if gave] if 'seats' in act else [act['seat']]
        if 'path' in act:
            if age < act['wait']+trail_time(act['path'], act['speed'])+LINGERS:
                found.append((name, act['at'], walked(act['path'], act['speed'], age-act['wait']), seats))
        elif age < SHOWS.get(name, 0):
            spot = SPOTS.get(PLACES.get(name)) or dict(zip('xy', act.get('spot', ())))
            found.append((name, act['at'], (spot['x'], spot['y']), seats))
    run = field.ranch_running()
    if run:
        found.append(('run', run['at'], walked(run['path'], run['speed'], run['age']-run['wait']),
                      field.ranch_run.get('seats', ())))
    return found


def tick_along(field):
    """Whoever takes a step has their own view back, for good."""
    for i, pos in list(field.ranch_along.items()):
        p = field.players[i]
        if p['region'] != RANCH or dist(p['pos'], pos) > STEP:
            del field.ranch_along[i]


def hush(field, i):
    """Whoever takes part, whose view goes along, and who is near what is shown at that moment (`hush`
    in episode.py)."""
    p = field.players[i]
    here = p['region'] == RANCH and not field.offline[i]
    # Asks about every scene, as each remembers who watches it; whoever has left is forgotten.
    near = [watches(field, 'ranch:'+name, since, i, dist(p['pos'], center(*at)) if here else inf)
            or here and (i in seats or name == 'strap' and i in field.ranch_along)
            for name, since, at, seats in scenes_on(field)]
    return any(near)


def playing(field):
    """(RANCH,) while the ranch shows something: nothing wild attacks and no news is told (`playing` in
    episode.py). It needs somebody on the ranch to see it. An easter egg here has a word of its own:
    it would end if we spoke up. One on another map does not matter."""
    egg = field.egg_scene
    if egg and egg['egg'].z == RANCH or not any(field.players[i]['region'] == RANCH and not field.offline[i]
                                  for i in field.team(0)):
        return ()
    return (RANCH,) if scenes_on(field) else ()


def cast(field, i, rows, ticket=None):
    """The rows for who is there. Both read a talk wherever they are on the ranch, but a friend who is
    far off cannot point at anything: this trainer then says those lines. The same for all pages of a
    talk (ticket), also when the friend walks up meanwhile."""
    from stories.ranch import CALL  # ranch.py imports this module
    if ticket not in field.ranch_pairs:
        j = field.company(i)
        pair = field.solo or j is not None and (
            dist(field.players[i]['pos'], field.players[j]['pos']) <= WITNESS
            # Who calls for help is seen from both sides of him, further apart than two who walk side by side.
            or (field.panel[i] or ('',))[0] == CALL and field.sees_ranch_call(i) and field.sees_ranch_call(j))
        if ticket is None:
            return tuple(rows) if pair else alone(i, rows)
        field.ranch_pairs = dict(list(field.ranch_pairs.items())[-7:])
        field.ranch_pairs[ticket] = pair
    return tuple(rows) if field.ranch_pairs[ticket] else alone(i, rows)


def alone(i, rows):
    return tuple(('AB'[i] if row[0] in ('A', 'B') else row[0], *row[1:]) for row in rows)


def staged_panel(field, i, point, rows):
    """A panel whose rows are (speaker, line) or (speaker, line, act). An act names who does what
    while the line is on screen: 'axiang:wave lamb:wake'.
    """
    rows = cast(field, i, rows, point['ticket'])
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
                           # who is being called right now, and where Amu goes to the lamb
                           called=[i for i, panel in enumerate(field.panel) if panel and panel[0] == 'ranch_call'],
                           beside=field.ranch_beside, uneasy=lake_smells(field), acts=field.ranch_acts,
                           bearer=field.farm_bearer()))
