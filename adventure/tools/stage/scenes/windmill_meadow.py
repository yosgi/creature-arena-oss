"""The windmill meadow without its story: every corner of the map, and the small things to do."""

# One screen each, together the whole map. Name and cell of the first trainer.
SPOTS = {
    'gate_west': (8, 24), 'kite_hill': (9, 10), 'oak': (20, 20), 'field': (22, 8),
    'north_road': (32, 9), 'barley': (39, 9), 'mill': (35, 22), 'ruin': (55, 9),
    'nest': (55, 16), 'lane': (52, 24), 'tulips': (9, 32), 'south_field': (22, 33),
    'pond': (16, 37), 'brook': (24, 41), 'south_road': (33, 34), 'flax': (41, 31),
    'jetty': (45, 33), 'mown': (55, 32), 'stooks': (55, 41), 'south_east': (50, 44),
}


def spot(x, y, hour=10):
    def play(s):
        s.new(s.solo)
        s.station(0)
        s.at('windmill_meadow', x, y)
        s.clock(hour)
        s.quiet()
    return play


SCENES = {'meadow_'+name: spot(*cell) for name, cell in SPOTS.items()}
SCENES.update(meadow_evening=spot(35, 22, 18.4), meadow_night=spot(35, 22, 22))
