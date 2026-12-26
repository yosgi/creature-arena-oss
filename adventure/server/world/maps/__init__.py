"""One file per outdoor map: what stands there, what lies on the ground and what you can do.

The file is named after the zone and owns everything that only concerns this map, so several maps
can be worked on at the same time. Its drawing is in web/maps/<zone>.js. Every name is optional:

- GROUND changes the ground: (character, row, first column, last column). It only replaces open
  ground and grass, never roads, water, trees or rocks.
- PROPS are standing things: (kind, column, row[, variant]) with the cell they stand on.
- SOLID lists the cells a new kind of prop blocks, relative to its own cell. A kind without an
  entry does not block. Kinds used by several maps are in map_detail.SOLID.
- COVERS says how much a tall kind of prop at the water hides, as it is drawn: kind -> (left, top, right, bottom)
  in pixels from the ground in the middle of its cell. No float lands behind it (activities/casting.py).
- DECALS are drawn on the ground: (kind, left, top, right, bottom[, variant]) and never affect
  walking.
- PLAY lists small things to do; see map_detail.PLAY. An entry may bring its own words:
  `lines` (day, night, rain) for do='seat' and 'look', `steps` and `full` for do='build', `turns`
  (one after the other) and `pair` (both people at once) for do='try'.
  `wide` (first, last column beside `at`) lets two people stand side by side.
  `full_rain` is said instead of `full` in the rain.
  `hours` lists (from, to, words) for parts of the day, `words` is a function (minute of the day) ->
  words or None for what changes by the minute, `face` is where people look (4 is up, 0 towards
  the thing),
  `eye` is a cell the camera turns to for a `look`, `work` lists (dx, dy, face) from the middle of
  `at` for whoever has their hands on it for `hold` seconds (drawn by `hands` in web/maps/), and `until` names the
  zone behind a road: the thing is only there while that road is closed. With `first` the first one
  has the main job. `water` marks what is done at the water, which comes before fishing there.
- SIZE is how many cells a new kind of building reaches to each side of its door. Give the
  building its kind in zones.ROOM_TABLE.
- shape(rows, pave) lays out the whole ground, after the roads to the exits have been drawn and
  before the buildings are set down. rows holds 48 lists of 64 characters; pave(x, y) puts a road,
  or a bridge on water.
- FENCES goes with shape: low fences as (column, row, number of cells), put into the ground as 'F'.
- quiet(x, y) says that no wild creature may appear on this cell.
"""
from importlib import import_module
from pkgutil import iter_modules

MAPS = {m.name: import_module(f'{__name__}.{m.name}') for m in iter_modules(__path__)
        if m.name != 'common'}


def rows_of(table):
    """{zone: its rows} for one of the lists above."""
    return {name: rows for name, m in MAPS.items() if (rows := getattr(m, table, None))}


def merged(table, start=()):
    """The dictionaries of all maps in one. Two maps giving one kind different values is a
    mistake."""
    out = dict(start)
    for name, part in rows_of(table).items():
        for kind, value in part.items():
            if out.setdefault(kind, value) != value:
                raise ValueError((name, table, kind))
    return out


def shape(name):
    return getattr(MAPS.get(name), 'shape', None)


def quiet(name):
    return getattr(MAPS.get(name), 'quiet', None)


def fences(name):
    return getattr(MAPS.get(name), 'FENCES', [])
