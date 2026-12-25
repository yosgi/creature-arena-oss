"""Helper for every map: really press everything in some zones, at every hour, in every weather, alone
and with a friend. A talk that only breaks at 21:00 in one room is found here, not by a player.

    seen = press_all(self, make, (MEADOW, MILL))

`make(solo)` returns a new Field in the state of the story to look at. Each press starts from the
same copy of it, so no press can hide the next one. On every page that opens, each button is pressed,
page after page; battles are won and lost; what a press begins is watched for some seconds or to its
end. docs/map_polish.md says how a new map uses it, which presses are made and which are not.
"""
import logging
import os
import pickle
import traceback
from collections import Counter
from math import dist

from activities.map_play import HERE
from activities.life import HOUR, GOODS, PASSAGES, PIERS
from activities.mount_rules import NEED
from activities.skills import BY_ZONE
from battle.encounter import member
from battle.trials import Trial
from creatures.field_data import LINES
from stories import eggs
from world.regions import (FURNITURE, GATES, MAPS, OUTDOORS, REGION_IDS, SIGNS, cell, center, clear,
                           counter_cell, neighbours, sign_landing)

SKIES = ('晴', '小雨', '阵雨', '雷雨')
# Who presses: alone, either of two with the friend at hand, and one whose friend is on another map.
WHO = ('solo', 'first', 'second', 'apart')
FULL = os.environ.get('PRESSES') == 'full'
# With these one can cut, smash, push, ride and swim.
CREW = ('heracross', 'rapidash', 'lapras')
DEEP = 8  # pages after one press
AFTER = 6  # seconds to watch after the last answer, or after somebody was spoken to
SHORT = 2  # the same for a thing that opens no page
LONGEST = 90  # of a scene that goes on by itself
STEP = .2


class Log(logging.Handler):
    """Many parts of the server write their own mistakes to the log and go on. Here they count."""

    def __init__(self):
        super().__init__(logging.ERROR)
        self.rows = []

    def emit(self, record):
        kind = record.exc_info[1] if record.exc_info else ''
        text = ''.join(traceback.format_exception(*record.exc_info)) if record.exc_info else ''
        self.rows.append((f'{record.getMessage()} {kind!r}', text))


def set_hour(f, hour):
    f.life.offset += (hour-f.life.hour(f.now)) % 24*HOUR


def standing(f, i, z, x, y):
    """The nearest free cell to a thing: not on the thing itself and not in a doorway."""
    walls = f.walls(i, z) | {(g['x'], g['y']) for g in GATES[z]}
    near = sorted(((x+a, y+b) for a in range(-6, 7) for b in range(-6, 7) if a or b),
                  key=lambda q: dist(q, (x, y)))
    return next((q for q in near if clear(center(*q), z, walls)), None)


def stand_near(f, i, z, x, y):
    f.stop(i)
    f.players[i].update(region=z, pos=center(*(standing(f, i, z, x, y) or (x, y))))


def go_away(f, zones, seats=(0, 1)):
    """Leave for another map, so that everybody here is where the hour wants them."""
    z = next(z for z in range(OUTDOORS) if z not in zones)
    for i in seats:
        stand_near(f, i, z, 30, 20)


def partner(form, level):
    root = next(root for root, line in LINES.items() if form in line)
    return dict(member(root, level, 0), form=form, walked=NEED)


def equip(f):
    """Partners for every skill and ride, food, balls, bait and coins."""
    for i in (0, 1):
        for form in CREW:
            f.books[i].append(partner(form, 30))
        f.party[i][:] = [f.party[i][0], *range(len(f.books[i])-len(CREW), len(f.books[i]))]
        f.life.bags[i].update(bread=2, balls=9, bait=5, autoBait=True)
        f.life.coins[i] = 5000


def lead_with(f, i, form):
    f.books[i].append(partner(form, 12))
    f.party[i].insert(0, len(f.books[i])-1)
    f.sync_lead(i)


# ---- What can be pressed ----
def people(f, i, z):
    """(name, x, y, action, value) of whoever and whatever has words that may change with the hour."""
    return [(s['id'], s['x'], s['y'], 'site', s['id']) for s in f.spots_for(i, z)] + [
        ('talk:%d' % n, *f.life.post(n)[1:], 'interact', dict(talk=n))
        for n, who in enumerate(f.life.residents) if who.z == z]


def fixtures(f, i, z):
    """The same for what is there all day: things, doors, ways, water, wild partners, the menu."""
    x, y = cell(f.players[i]['pos'])
    out = [('door:%d' % n, g['x'], g['y'], 'interact', n) for n, g in enumerate(GATES[z])]
    out += [('rest:%d' % hour, x, y, 'rest', hour) for hour in (8, 20)]
    out += [('bread', x, y, 'use', 'bread'), ('duel', x, y, 'duel', None),
            ('search', x, y, 'search', None), ('mark', x, y, 'mark', None)]
    if z >= OUTDOORS:
        out += [('prop:%d' % n, u, v, 'interact', dict(prop=n))
                for n, (_, u, v, *_) in enumerate(FURNITURE[z-OUTDOORS])]
        if MAPS[z].get('inspect'):
            out.append(('inspect', *MAPS[z]['inspect'], 'interact', 'inspect'))
        if z-OUTDOORS in GOODS:
            out.append(('counter', *counter_cell(z), 'interact', 'counter'))
        return out
    out += [('play:'+s['id'], *s['at'], 'interact', dict(play=s['id'])) for s in HERE.get(z, ())]
    out += [('skill:%s:%d' % (o['kind'], o['id']), *f.boulder(o), 'interact', dict(skill=o['id']))
            for o in BY_ZONE[z] if not f.is_open(o)]
    out.append(('signpost', *SIGNS[z][1:3], 'sign', z))
    if z in PIERS:
        out.append(('pier', *PIERS[z], 'interact', 'pier'))
    for n, (_, a, b, _) in enumerate(PASSAGES):
        out += [('passage:%d' % n, u, v, 'interact', dict(route=n)) for r, u, v in (a, b) if r == z]
    rows, walls = MAPS[z]['rows'], f.walls(i, z)
    for kind, name in (('T', 'tree'), ('R', 'rock'), ('~', 'water')):
        spots = [(u, v) for v, row in enumerate(rows) for u, c in enumerate(row) if c == kind
                 and any(clear(center(*q), z, walls) for q in neighbours(u, v))]
        out += [(name, *at, 'interact', list(at)) for at in spots[len(spots)//2:][:1]]
    out.append(('ride:land', x, y, 'interact', dict(ride='on', id='land')))
    shore = next((q for q in spots if f.water_spot(z, center(*q), False)), None)
    if shore:
        out.append(('ride:water', *shore, 'interact', dict(ride='on')))
    wild = min(f.local[z].values(), key=lambda m: (bool(m.get('water')), m['id']), default=None)
    if wild:
        out += [('wild:'+do, *cell(wild['pos']), do, wild['id']) for do in ('challenge', 'throw')]
    return out


# ---- Pages, battles and the like: what can be pressed next ----
def choices(f, i):
    """All one can answer now, as (seat, what, value), and what tells this page from others."""
    for j in (i, 1-i):
        if f.fights[j]:
            return [(j, 'fight', won) for won in (True, False)], ('fight', j)
    for j in (i, 1-i):
        if f.results[j] and not (f.solo and j):
            return [(j, 'act', ('ok', None))], ('result', j)
        if f.panel[j]:
            point = f.point_of(j) or {}
            pair = f.joint(j) or ()
            rows = [(j, 'hold' if b[0] in pair else 'press', b[0]) for b in point.get('buttons') or ()]
            return rows+[(j, 'act', ('dismiss', None))], (
                'page', j, f.panel[j][0], str(point.get('text')), str(rows))
        if talk := f.life.talk[j]:
            offers = [(j, 'buy', n) for n in range(len(talk.get('offers') or ()))]
            return offers+[(j, 'act', ('bye', None))], ('talk', j, talk['n'], str(talk['text']))
        if (f.life.lines[j] or {}).get('phase') == 'wait':
            return [(j, 'fish', way) for way in ('early', 'land', 'cut')], ('line', j)
    if f.invite:
        host = f.invite['host']
        return [(1-host, 'reply', yes) for yes in (True, False)], ('invite', host)
    ride = f.players[i].get('ride')
    if ride and ride['ph'] == 'ride':
        return [(i, 'ride', what) for what in ('off', 'pet', 'wave', 'swap', 'fish')], ('ride', i)
    return [], None


def answer(game, choice):
    """Do one of them, with the time it takes."""
    f = game.f
    j, what, value = choice
    if what == 'fight':
        fight = f.fights[j]
        f.finish(j, ('AB' if isinstance(fight, Trial) else ('victory', 'loss'))[not value])
    elif what == 'press':
        f.act(j, 'resolve', [f.panel[j][1], value])
    elif what == 'hold':  # both hold the same choice for a moment
        for k in (0, 1):
            if f.panel[k]:
                f.act(k, 'pledge', [f.panel[k][1], None])
        for _ in range(8):
            for k in (0, 1):
                if f.panel[k] and value in (f.joint(k) or ()):
                    f.act(k, 'pledge', [f.panel[k][1], value])
            game.run(STEP)
    elif what == 'buy':
        f.act(j, 'buy', [f.life.talk[j]['id'], value])
    elif what == 'reply':
        f.act(j, 'reply', [f.invite['ticket'], value])
    elif what == 'ride':
        f.act(j, 'axis', [1, 0])
        game.run(STEP)
        f.act(j, 'axis', [0, 0])
        game.run(2)
        f.act(j, 'interact', dict(ride=value))
    elif what == 'fish':
        line = f.life.lines[j]
        if value != 'early':
            while f.life.lines[j] is line and f.now < line['bite']+.05:
                game.run(.05)
        f.act(j, 'reel', None)
        if value == 'cut':
            f.act(j, 'reel', 'cut')
        for _ in range(400):
            if f.life.lines[j] is not line or line['phase'] != 'fight':
                break
            f.act(j, 'fish', [line['id'], line['sim'].turn, line['sim'].key])
            game.run(.1)
    else:
        f.act(j, *value)


class Game:
    """One copy of the field in which the sky stands still, and which is looked at all the time."""

    def __init__(self, blob, sky):
        self.f, self.sky, self.looked = pickle.loads(blob), sky, 0
        self.f.sky = sky

    def look(self):
        self.looked = self.f.now
        for j in (0, 1):
            self.f.view(j)

    def run(self, seconds, until=None):
        f, end = self.f, self.f.now+seconds
        while f.now < end-1e-6:
            f.sky = self.sky
            f.tick(min(STEP, end-f.now))
            if f.now-self.looked >= 1.2:
                self.look()
            if until and until():
                return True
        return False

    def going(self):
        f = self.f
        return bool(f.egg_scene or any(f.held(j) for j in (0, 1)))


class Presses:
    def __init__(self, wait):
        self.wait = wait
        self.opened, self.answers = Counter(), Counter()
        self.broken, self.first = Counter(), {}
        self.log = Log()

    def guard(self, name, where, do):
        """Run do(); a mistake, raised or only written to the log, is noted. False after one."""
        self.log.rows.clear()
        out, errors = None, []
        try:
            out = do()
        except Exception as error:  # in the real room every one of them ends the room for both
            errors.append((repr(error), traceback.format_exc()))
        for error, text in errors+self.log.rows:
            self.broken[name, error] += 1
            self.first.setdefault((name, error), (where, text[-900:]))
        return False if errors else True if out is None else out

    def press(self, blob, sky, i, thing, where, known, lead=None, near=True, watch=AFTER):
        name, x, y, action, value = thing

        def begin(game):
            f = game.f
            z = f.players[i]['region']
            if lead:
                lead_with(f, i, lead)
            stand_near(f, i, z, x, y)
            if near:
                f.players[1-i].update(region=z, pos=list(f.players[i]['pos']))
            f.act(i, action, value)
            game.run(self.wait, lambda: choices(f, i)[0] or f.egg_scene
                     or not (f.walk_to[i] or f.egg_walk[i]))
            game.run(STEP, lambda: choices(f, i)[0])
            game.look()

        game = Game(blob, sky)
        if self.guard(name, where, lambda: begin(game)):
            self.opened[name] += bool(choices(game.f, i)[0] or game.f.egg_scene)
            self.explore(game, i, name, where, (blob, [begin]), known, watch)

    def explore(self, game, i, name, where, back, known, watch=AFTER):
        """Press everything on this page, then on the pages behind it. `back` is the last copy of
        the game and what was done since, for the pages that cannot be copied themselves. `known`
        holds the pages that were answered before."""
        f = game.f
        while not (now := choices(f, i))[0]:
            if not self.guard(name, where, lambda: self.after(game, i, watch)):
                return
            if not choices(f, i)[0]:
                return
            back = (back[0], [*back[1], lambda g: self.after(g, i, watch)])
        todo, page = now
        if (page := (name, *page)) in known or len(where) >= DEEP:
            return
        known.add(page)
        if len(todo) > 1:
            try:
                back = (pickle.dumps(f, -1), [])
            except (pickle.PicklingError, AttributeError, TypeError):
                pass  # a small game that keeps a function, for example

        def once(choice):
            def step(g):
                answer(g, choice)
                g.run(STEP, lambda: choices(g.f, i)[0])
                g.look()
            return step

        for n, choice in enumerate(todo):
            here, step = game, once(choice)
            if len(todo) > 1:
                here = Game(back[0], game.sky)
                for done in back[1]:
                    done(here)
            self.answers[name, str(choice[2])] += 1
            if self.guard(name, (*where, choice[1:]), lambda: step(here)):
                self.explore(here, i, name, (*where, choice[1:]), (back[0], [*back[1], step]), known)

    def after(self, game, i, watch):
        """What the last press began: watched for some seconds, or until the scene is over."""
        f, start = game.f, game.f.now
        while f.now-start < LONGEST and (f.now-start < watch or game.going()):
            if game.run(STEP, lambda: choices(f, i)[0]):
                return
        game.look()


def rounds(hours, skies, full):
    """(hour, sky, who): all of them, or one sky and one way to play for every hour, so that each sky
    meets each way in the course of 16 rounds."""
    if full:
        return [(h, s, w) for h in hours for s in skies for w in WHO]
    return [(h, skies[n % len(skies)], WHO[(n+n//len(WHO)) % len(WHO)]) for n, h in enumerate(hours)]


def press_all(case, make, zones, hours=None, skies=SKIES, tour=range(24), watching=False, wait=1.5):
    """Press all and fail with every press that breaks the room or writes a mistake to the log.
    Returns how often each thing answered, so that the test can say who has to talk.

    By default this is a quick tour: one weather and one way to play for each hour of `tour`. With
    `hours`, or with PRESSES=full in the environment (then for the hours of `tour`), it is every
    combination. The two come in anew for each round; with `watching` they stay while the hours pass
    and meet people on their ways."""
    full = FULL or hours is not None
    job = Presses(wait)
    logging.getLogger().addHandler(job.log)
    quiet, logging.lastResort = logging.lastResort, None
    try:
        games, known = {}, {}
        for n, (hour, sky, who) in enumerate(rounds(hours or tour, skies, full)):
            solo, i = who == 'solo', int(who == 'second')
            if solo not in games:
                f = make(solo)
                f.start_weather()
                equip(f)
                games[solo] = pickle.dumps(f, -1)
            game = Game(games[solo], sky)
            f = game.f
            for z in zones:
                where = (f'{REGION_IDS[z]} {hour}:00 {sky} {who}',)
                blob = job.guard('arrive', where, lambda: arrive(game, i, zones, z, hour, who, watching))
                if blob:
                    # An answer to the same words is given once for each way to play; in full, in each sky.
                    pages = known.setdefault((who, sky if full else ''), set())
                    round_(job, blob, sky, i, z, where, pages, n, who != 'apart', full)
    finally:
        logging.lastResort = quiet
        logging.getLogger().removeHandler(job.log)
    case.presses = job
    case.assertFalse(job.broken, '\n'.join(
        f'{name}, {n} times: {error}\n  first {job.first[name, error][0]}\n{job.first[name, error][1]}'
        for (name, error), n in job.broken.items()))
    return job.opened


def arrive(game, i, zones, z, hour, who, watching):
    f = game.f
    set_hour(f, hour+.3)
    f.panel = [None, None]
    if not watching:
        go_away(f, zones)
        game.run(.1)
    for j in (0, 1):
        stand_near(f, j, z, *(sign_landing(z) if z < OUTDOORS else (6, 6)))
    if who == 'apart':
        go_away(f, zones, (1-i,))
    game.run(.05)
    f.panel, f.words = [None, None], [[], []]
    game.look()
    return pickle.dumps(f, -1)


def round_(job, blob, sky, i, z, where, pages, n, near, full):
    f = pickle.loads(blob)
    talks = people(f, i, z)
    for thing in talks:
        job.press(blob, sky, i, thing, where, pages, near=near)
    for k, thing in enumerate(fixtures(f, i, z)):
        # The same all day, so they take turns: every sixth round in the tour, every third in full,
        # which is each of them with each sky and each way to play.
        if (n+k) % (3 if full else 6) == 0:
            job.press(blob, sky, i, thing, where, pages, near=near, watch=SHORT)
    # What only shows, or only happens, with a certain partner in front.
    here = [egg for egg in eggs.TABLE.values() if egg.z == z]
    known = {row[0] for row in talks}
    for egg in here:
        forms = list({take: form for form, take in egg.who.items()}.values())  # one for each take
        for form in forms if full else [forms[n % len(forms)]]:
            thing = (egg.key, *egg.at, 'site', egg.key)
            job.press(blob, sky, i, thing, (*where, form), pages, form, near)
            g = pickle.loads(blob)
            lead_with(g, i, form)
            for thing in people(g, i, z):
                if thing[0] not in known:
                    job.press(blob, sky, i, thing, (*where, form), pages, form, near)
