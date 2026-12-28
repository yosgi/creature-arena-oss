"""Rooms with a floor plan of their own, one file per outdoor map.

The file is named after the zone whose houses it holds and has one table, ROOMS: {room id: room}.
How a room looks is in web/rooms/<zone>.js. A room is a dict:

- plan: rows of text, # wall and . floor. The three rows above any floor are the wall that is seen,
  so nothing may be free there. The cell of the exit is the free one in the last row but one.
- furniture: [(name, column, row, columns, rows, text)]: cells that block, and what is said about
  them. The number of a piece in this list is its id for the browser and for the saves of a story:
  append, never reorder. A piece whose picture is taller than its cells covers who walks behind it.
  Without a name a piece only blocks: something of the story lies there and speaks for it.
- other: {number of a piece: {'rain' | 'mist' | 'night': text}}, said instead of its text in that weather
  (first) or by night, for whatever shows the sky.
- inspect: the cell of the thing named in zones.ROOM_TABLE. It blocks; one stands below it.
- counter: in a shop, the cell where one stands to buy. keeper: the cell of whoever serves.
- aside, wait: at a change of shift, where the assistant of a shop stands aside and where its owner
  waits, each at least a cell away from the other's way.
- post: the cell where the resident stands in the evening, when life.PEOPLE has another.
"""
import logging
from importlib import import_module
from pkgutil import iter_modules

from world.sky import RAIN

log = logging.getLogger(__name__)
MODULES = {m.name: import_module(f'{__name__}.{m.name}') for m in iter_modules(__path__)}


def exit_of(plan):
    """Column and row of the way out."""
    row = len(plan)-2
    return plan[row].index('.'), row


def words(rid, n, text, sky, night):
    """What is said about piece n of a room now; text is what holds at any other time."""
    other = ROOMS.get(rid, {}).get('other', {}).get(n, {})
    now = 'rain' if sky in RAIN else 'mist' if sky == '薄雾' else 'night' if night else ''
    return other.get(now, text)


def problems(room):
    """What is wrong with a room, as a list of sentences. Empty when it can be used."""
    plan, wrong = room.get('plan') or [], []
    if len(plan) < 6 or len({len(row) for row in plan}) != 1 or set(''.join(plan)) - {'#', '.'}:
        return ['the plan needs rows of # and . of one length']
    if plan[-2].count('.') != 1 or '.' in plan[-1]:
        return ['the last row but one needs one free cell, the exit, and the last one none']
    if '.' in ''.join(plan[:3]):
        wrong.append('the three rows at the top are the wall')
    taken = set()
    for name, x, y, w, h, *_ in room.get('furniture', ()):
        cells = {(x+i, y+j) for i in range(w) for j in range(h)}
        if not all(0 <= b < len(plan) and 0 <= a < len(plan[0]) and plan[b][a] == '.' for a, b in cells):
            wrong.append(f'{name} stands in a wall')
        taken |= cells

    def free(key):
        x, y = room[key]
        return (0 <= y < len(plan) and 0 <= x < len(plan[0]) and plan[y][x] == '.'
                and (x, y) not in taken)
    if any(not 0 <= n < len(room.get('furniture', ())) or set(texts) - {'rain', 'mist', 'night'}
           for n, texts in room.get('other', {}).items()):
        wrong.append('other speaks of a piece or a time that does not exist')
    if 'inspect' not in room:
        wrong.append('there is nothing to inspect')
    for key in ('counter', 'keeper', 'post', 'aside', 'wait'):
        if key in room and not free(key):
            wrong.append(f'nobody can stand at the {key}')
    if ('counter' in room) != ('keeper' in room):
        wrong.append('a shop needs both counter and keeper')
    elif 'counter' in room:
        (a, b), (x, y) = room['counter'], room['keeper']
        if a != x or b-y != 2 or (a, b-1) not in taken:
            wrong.append('keeper and customer face each other over one row of furniture')
        if 'aside' not in room or 'wait' not in room:
            wrong.append('a shop needs cells to stand aside and to wait in')
        if 'post' not in room:
            wrong.append('a shop needs the post of its owner')
    return wrong


def table():
    """{room id: room}, with door and entry (column and row of the first cell inside) added. A room
    with a mistake is left out, and its house keeps the room it had before."""
    out = {}
    for name, module in MODULES.items():
        for rid, room in module.ROOMS.items():
            if rid in out:
                raise ValueError((name, rid))
            wrong = problems(room)
            if wrong:
                log.error('Room %s is not used: %s', rid, '; '.join(wrong))
                continue
            door, row = exit_of(room['plan'])
            out[rid] = dict(room, door=door, entry=row-1)
    return out


ROOMS = table()
# What a shop without a plan of its own uses: every counter stood below the desk on the back wall.
COUNTER, KEEPER = (5, 3), (4, 3)
