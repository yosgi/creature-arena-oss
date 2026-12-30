"""Helper for every map with a story: the story goes on while a page is open, and "go now" leads to its end.

    Course(states, over, hands)      states: {step: make(solo)}, in order; over(f): whether its story is told
    keep_open(self, course)          every page stays open while the story moves on to every other step
    go_now(self, course, solo)       a trainer who only presses "go now" and answers pages gets to the end; then every
                                     road, door and thing of the maps of the story can be walked to
    comes(self, make, z, at, key)    whoever just stands there, and presses nothing, is told something

Both look at the real message of rooms/sending.py, for a page that cannot be sent leaves a dead screen and only a line in
the log. docs/map_polish.md: a new map adds its row to COURSES in test_story_goes_on.py.
"""
import json
import logging
import random
from dataclasses import dataclass
from math import dist
from types import SimpleNamespace
from typing import Callable, Optional

from battle.trials import Trial
from field.somebody import SOMEBODY
from presses import FULL, Log, stand_near
from rooms import rewind
from rooms.room import Room
from rooms.sending import Sending
from rooms.session import Adventure
from world.places import SPOTS
from world.regions import GATES, REGION_IDS, cell, center

BUTTONS = 4  # pressed on a page that has become old
WALKS = 10  # seconds of the game that somebody may stand in the way when the story is told, before they walk on
LIMIT = 1200  # seconds of the game until "go now" has to be at the end


@dataclass(frozen=True)
class Course:
    states: dict
    over: Callable
    # (field, i, seconds played, random) -> True when it did something: what needs hands or luck and no way leads to,
    # such as a game or the button of the thing one stands at.
    hands: Optional[Callable] = None
    maps: tuple = ()  # all of the story: nothing stays closed there when it is told
    opens: tuple = ()  # (map, cells) of the ways the story itself opens, even if there is a longer way round


def game_of(f):
    game = Adventure()
    game.players, game.field, game.kind, game.solo = f.players, f, 'field', f.solo
    return game


def message(f, i, language='zh'):
    """What the page of trainer i would get now, as it is sent."""
    room = Room()
    room.game = game_of(f)
    sending = Sending.__new__(Sending)
    sending.room, sending.i, sending.frame = room, i, None
    sending.client = SimpleNamespace(language=language, closed=False)
    return json.dumps(sending.message())


def send(f):
    for i in (0, 1):
        message(f, i)


def copy(f):
    return rewind.Copy(game_of(f)).game().field


def opened(f, key):
    """Trainer 0 opens the page of this place; False when it has none now."""
    f.panel, f.grace = [None, None], [f.now, f.now]
    stand_near(f, 0, f.players[0]['region'], SPOTS[key]['x'], SPOTS[key]['y'])
    f.act(0, 'site', key)
    for _ in range(12):
        if f.panel[0]:
            return True
        f.tick(.1)
    return bool(f.panel[0])


def moves_on(f, other):
    """The story is suddenly where it is in the other field: the friend, or somebody who works on by themselves, did it."""
    f.flags = dict(other.flags)
    f.seen, f.read = [dict(row) for row in other.seen], [dict(row) for row in other.read]


def keep_open(case, course):
    """Every page of every step, kept open into the others. Without PRESSES=full each page is opened once, in the first
    step that has it, and still goes into every other step."""
    log, wrong, pages, done = Log(), {}, 0, set()
    logging.getLogger().addHandler(log)
    try:
        fields = {name: make(False) for name, make in course.states.items()}
        for name, start in fields.items():
            for key in [s['id'] for s in start.spots_for(0, start.players[0]['region'])]:
                if key in done and not FULL:
                    continue
                page = copy(start)
                if not opened(page, key):
                    continue
                done.add(key)
                for later, other in fields.items():
                    if later == name:
                        continue
                    pages += 1
                    f, doing = copy(page), 'send'
                    try:
                        moves_on(f, other)
                        send(f)
                        for button in [b[0] for b in (f.point_of(0) or {}).get('buttons') or ()][:BUTTONS]:
                            doing = 'press '+str(button)
                            q = copy(f)
                            q.act(0, 'resolve', [q.panel[0][1], button])
                            q.tick(.1)
                            send(q)
                        doing = 'go on'
                        f.tick(.1)
                        send(f)
                    except Exception as error:
                        wrong.setdefault(f'{key}: {doing}: {error!r}', []).append(f'{name} -> {later}')
    finally:
        logging.getLogger().removeHandler(log)
    case.assertGreater(pages, 0, 'no page was opened')
    case.assertEqual({}, wrong)
    case.assertEqual([], [text for text, _ in log.rows])
    return pages


def go_now(case, course, solo, seed=1):
    """Seconds of the game until the story was told. Battles are won or lost, pages answered by luck."""
    f, luck, log = next(iter(course.states.values()))(solo), random.Random(seed), Log()
    begun, looked, ready, last = f.now, 0, [0, 0], []
    f.panel = [None, None]
    logging.getLogger().addHandler(log)
    try:
        while f.now-begun < LIMIT:
            f.tick(.1)
            if f.now-looked > 2.5:
                looked = f.now
                send(f)
            if log.rows:
                break
            if course.over(f):
                f.tick(.2)
                send(f)
                case.assertEqual([], still_closed(f, course), 'closed after the story')
                return f.now-begun
            for i in (0,) if solo else (0, 1):
                if f.now >= ready[i]:
                    ready[i] = f.now+luck.uniform(.4, 2)
                    last = [*last[-11:], (round(f.now-begun), i, _press(f, i, luck, course, f.now-begun))]
                    if last[-1][2][0] == 'hold':
                        ready[i] = f.now+.2
    finally:
        logging.getLogger().removeHandler(log)
    goals = [(f.goal(i) or {}).get('id') for i in (0, 1)]
    case.fail(f'{log.rows[0] if log.rows else "not at the end"}: goals {goals}, pages {f.panel}, last presses {last}')


def closed(f, course):
    """What nobody can walk to: exits that are open, and things that can be used now."""
    out = [(REGION_IDS[z], q) for z, cells in course.opens for q in sorted(set(cells)-f.way_out(0, z))]
    for z in course.maps:
        for i in (0, 1):
            walk = f.way_out(i, z)
            for g in GATES[z]:
                if (g['kind'] != 'gate' or f.gate_open(z, g['to'])) and (g['x'], g['y']) not in walk:
                    out.append((REGION_IDS[z], i, g['name']))
            for s in f.spots_for(i, z):
                if not any(dist((s['x'], s['y']), at) < 3 for at in walk):
                    out.append((REGION_IDS[z], i, s['id']))
    return out


def standing(f, name, at):
    """Who closes this cell and can walk away again. Nobody for ground, things, and the large creatures that stay for good."""
    z = REGION_IDS.index(name)
    if type(at) is not tuple or at not in f.people_cells(z):
        return []
    here = [(s['id'], s.get('stays')) for s in (f.place_now(s, z) for s in SOMEBODY.get(z, ())) if s and (s['x'], s['y']) == at]
    if any(stays for _, stays in here):
        return []
    rows = [(key, row) for value in vars(f).values() if isinstance(value, dict) for key, row in value.items()]
    return sorted({key for key, _ in here} | {str(key) for key, row in rows if isinstance(row, dict) and row.get('pos')
                                              and row.get('region', z) == z and cell(row['pos']) == at}) or ['somebody']


def still_closed(f, course):
    """closed(), with who is in the way. While it is only people or partners on their way the game goes on, for WALKS seconds."""
    until = f.now+WALKS
    while True:
        out = [(*row, *standing(f, row[0], row[1])) for row in closed(f, course)]
        if not out or f.now >= until or any(len(row) < 3 or type(row[1]) is not tuple for row in out):
            return out
        f.tick(.1)


def comes(case, make, z, at, key, seconds=60):
    """Trainer 0 stands there and presses nothing: this page opens by itself."""
    f = make()
    f.panel = [None, None]
    for i, p in enumerate(f.players):
        f.stop(i)
        p.update(region=z, pos=list(center(at[0]+i, at[1])), moving=False)
    begun = f.now
    while f.now-begun < seconds:
        f.tick(.1)
        if f.panel[0]:
            break
    case.assertEqual(key, f.panel[0] and f.panel[0][0])


def _press(f, i, luck, course, played):
    if f.fights[i]:
        if luck.random() < .3:
            won = luck.random() < .8
            f.finish(i, 'AB'[not won] if isinstance(f.fights[i], Trial) else ('loss', 'victory')[won])
        return ('fight',)
    if f.results[i]:
        f.act(i, 'ok', None)
        return ('result',)
    if f.invite and f.invite['host'] != i:
        f.act(i, 'reply', [f.invite['ticket'], True])
        return ('reply',)
    if f.panel[i]:
        key, ticket = f.panel[i]
        buttons, joint = [b[0] for b in (f.point_of(i) or {}).get('buttons') or ()], f.joint(i) or ()
        if joint and f.panel[1-i] and f.panel[1-i][0] == key:
            f.act(i, 'pledge', [ticket, joint[len(key) % len(joint)]])  # both want the same
            return 'hold', key
        pick = luck.choice([*buttons, 'dismiss'])
        f.act(i, 'dismiss', None) if pick == 'dismiss' else f.act(i, 'resolve', [ticket, pick])
        return key, pick
    asked = f.departing_view(i)
    if asked:
        f.act(i, 'along', [asked['ticket'], True])
        return ('along',)
    if f.players[i]['moving'] or f.paths[i] or f.held(i):
        return ('walks',)
    if course.hands and course.hands(f, i, played, luck):
        return ('hands',)
    f.act(i, 'goal', None)
    return 'go now', (f.goal(i) or {}).get('id')

