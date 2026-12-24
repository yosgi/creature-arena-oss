"""The windmill meadow without its story: every corner of the map, and the small things to do."""

# One screen each, together the whole map. Name and cell of the first trainer.
SPOTS = {
    'gate_west': (8, 24), 'kite_hill': (9, 10), 'oak': (20, 20), 'field': (20, 8),
    'north_road': (31, 9), 'barley': (39, 10), 'mill': (35, 22), 'ruin': (55, 10),
    'nest': (54, 17), 'lane': (52, 24), 'tulips': (9, 31), 'buckwheat': (19, 29), 'south_field': (25, 33),
    'pond': (15, 36), 'brook': (24, 41), 'pumpkins': (7, 41), 'south_road': (32, 34), 'flax': (40, 32),
    'jetty': (45, 33), 'mown': (55, 32), 'stooks': (55, 41), 'south_east': (50, 42), 'village': (28, 26),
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


def inside_mill(x, y):
    def play(s):
        s.new(s.solo)
        s.station(0)
        s.at('room.windmill', x, y)
        s.quiet()
    return play


SCENES['meadow_mill_room'] = inside_mill(5, 5)
SCENES.update(meadow_evening=spot(35, 22, 18.4), meadow_night=spot(35, 22, 22))
