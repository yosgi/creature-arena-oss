"""Starfall Lake without its story: every corner of the map at its hours."""

# One screen each, together the whole map. Name and cell of the first trainer.
SPOTS = {
    'gate_west': (8, 24), 'east_water': (57, 21), 'star_hill': (9, 9), 'reed_yard': (7, 29), 'north_shore': (24, 7), 'warm_pool': (36, 6),
    'brook': (50, 8), 'landing': (32, 19), 'platform': (32, 25), 'anglers': (40, 22), 'east_shore': (55, 18),
    'fog_bridge': (57, 24), 'spring': (22, 36), 'ferry': (15, 37), 'weir': (40, 34), 'frogs': (47, 43), 'halves': (52, 41),
    'south_road': (32, 40), 'meadow': (10, 40),
}


def spot(x, y, hour=10, sky='晴'):
    def play(s):
        from stories.lake_stage import NET
        s.new(s.solo)
        s.station(0)
        s.f.flags[NET] = '1'
        for seen in s.f.title_seen:
            seen.add('starfall_lake')  # its card would lie over the picture
        s.at('starfall_lake', x, y)
        s.clock(hour)
        s.f.start_weather()
        s.f.sky = sky
        s.quiet()
    return play


SCENES = {'lakemap_'+name: spot(*cell) for name, cell in SPOTS.items()}
for name in ('platform', 'gate_west', 'halves', 'warm_pool'):
    SCENES.update({f'lakemap_{name}_evening': spot(*SPOTS[name], 18.4), f'lakemap_{name}_night': spot(*SPOTS[name], 22),
                   f'lakemap_{name}_rain': spot(*SPOTS[name], 14, '小雨')})


def hut(hour, sky='晴'):
    """In the reed hut, below the loom."""
    outside = spot(6, 21, hour, sky)

    def play(s):
        from world.regions import Z, center
        outside(s)
        for n, x in enumerate((6, 7)):
            s.f.players[n].update(region=Z('room.reed_hut'), pos=center(x, 5))
    return play


SCENES.update(lakemap_hut=hut(10), lakemap_hut_night=hut(22), lakemap_hut_rain=hut(14, '小雨'),
              lakemap_island=spot(31, 14), lakemap_island_night=spot(31, 14, 22), lakemap_bottles=spot(52, 5),
              lakemap_bottles_night=spot(52, 5, 22), lakemap_frogs_night=spot(47, 43, 22), lakemap_weir_night=spot(40, 34, 22))
SCENES.update(lakemap_mat=spot(7, 33), lakemap_mat_night=spot(7, 33, 22), lakemap_mat_rain=spot(7, 33, 14, '小雨'),
              lakemap_jetty=spot(16, 34), lakemap_jetty_night=spot(16, 34, 22),
              lakemap_knock_empty=spot(50, 40), lakemap_knock_home=spot(50, 40, 23.5), lakemap_knock_garden=spot(54, 40, 19.5))
