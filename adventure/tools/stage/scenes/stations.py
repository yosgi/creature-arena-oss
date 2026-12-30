"""Each map at the moment its story begins, and what comes before the first station."""


def station(n, zone, x, y, hour=10):
    def play(s):
        s.new(s.solo)
        s.station(n)
        s.at(zone, x, y)
        s.clock(hour)
        s.quiet()
    return play


def lamp(s):
    """Below the lighthouse in the evening, with the old photo and everything read for Ampharos."""
    from stories.lamplight import LAMP_ROOMS
    station(3, 'tide_town', 21, 38, 18.5)(s)
    for finds in s.f.finds:
        finds.update(LAMP_ROOMS)


SCENES = {
    'lamp': lamp,
    'start': lambda s: s.new(s.solo),
    'lake': station(0, 'starfall_lake', 32, 35),
    'fog': station(1, 'fog_woods', 10, 24),
    'bay': station(2, 'shipwreck_bay', 30, 30),
    'valley': station(3, 'red_rock_valley', 32, 40),
    'school': station(4, 'mist_pines', 32, 30),
    'north': station(5, 'north_wind', 32, 40),
    'maple': station(6, 'maple_bridge', 32, 24),
}
