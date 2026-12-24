"""Rooms with a floor plan of their own, one file per outdoor map.

The file is named after the zone whose houses it holds and has one table, ROOMS: {room id: room}.
How a room looks is in web/rooms/<zone>.js. A room is a dict:

- plan: rows of text, # wall and . floor. The three rows above any floor are the wall that is seen,
  so nothing may be free there. The cell of the exit is the free one in the last row but one.
- furniture: [(name, column, row, columns, rows, text)]: cells that block, and what is said about
  them. The number of a piece in this list is its id for the browser and for the saves of a story:
  append, never reorder. A piece whose picture is taller than its cells covers who walks behind it.
- inspect: the cell of the thing named in zones.ROOM_TABLE. It blocks; one stands below it.
- counter: in a shop, the cell where one stands to buy. keeper: the cell of whoever serves.
- post: the cell where the resident stands in the evening, when life.PEOPLE has another.
"""
from importlib import import_module
from pkgutil import iter_modules

MODULES = {m.name: import_module(f'{__name__}.{m.name}') for m in iter_modules(__path__)}


def exit_of(plan):
    """Column and row of the way out."""
    row = len(plan)-2
    return plan[row].index('.'), row


def table():
    """{room id: room}, with door and entry (column and row of the first cell inside) added."""
    out = {}
    for name, module in MODULES.items():
        for rid, room in module.ROOMS.items():
            if rid in out:
                raise ValueError((name, rid))
            door, row = exit_of(room['plan'])
            out[rid] = dict(room, door=door, entry=row-1)
    return out


ROOMS = table()
# What a shop without a plan of its own uses: every counter stood below the desk on the back wall.
COUNTER, KEEPER = (5, 3), (4, 3)
