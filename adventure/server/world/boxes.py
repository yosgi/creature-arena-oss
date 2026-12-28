"""Boxes in pixels (x0, y0, x1, y1) of what stands in a cell, for the cast of a scene (field/staging.py)."""
from world.regions import center


def person(x, y):
    """The box of somebody who stands in this cell; parts of a cell are allowed."""
    u, v = center(x, y)
    return u-14, v-34, u+14, v+8


def creature(x, y, wide, high):
    """The box of a creature or a thing with its feet in this cell, as large as it is drawn."""
    u, v = center(x, y)
    return u-wide/2, v+8-high, u+wide/2, v+8
