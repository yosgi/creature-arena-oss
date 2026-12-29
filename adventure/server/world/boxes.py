"""Boxes in pixels (x0, y0, x1, y1) of what stands in a cell, for the cast of a scene (field/staging.py), and what has
to stay free in it (field/beside.py)."""
from dataclasses import dataclass
from typing import Optional

from world.regions import center


def person(x, y):
    """The box of somebody who stands in this cell; parts of a cell are allowed."""
    u, v = center(x, y)
    return u-14, v-34, u+14, v+8


def creature(x, y, wide, high):
    """The box of a creature or a thing with its feet in this cell, as large as it is drawn."""
    u, v = center(x, y)
    return u-wide/2, v+8-high, u+wide/2, v+8


def union(boxes):
    """The box around all of these."""
    return tuple(f(b[n] for b in boxes) for n, f in enumerate((min, min, max, max)))


@dataclass(frozen=True)
class Aside:
    beside: Optional[tuple] = None
    clear: tuple = ()
    ways: tuple = ()

    @property
    def boxes(self):
        return [*([self.beside] if self.beside else []), *self.clear]


def way(*cells):
    """The way along these cells, in pixels."""
    return [center(*c) for c in cells]
