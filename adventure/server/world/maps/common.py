"""Helpers shared by the map files."""


def rail(x, y, n=3):
    """A low vertical rail of n cells going south from (x, y). Each cell is its own prop so that
    the draw order is right.
    """
    return [('siderail', x, y+k, int(not k)) for k in range(n)]
