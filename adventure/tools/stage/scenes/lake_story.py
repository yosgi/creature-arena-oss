"""Starfall Lake: its people at different hours, and the rescue in the cove step by step."""
from stories.lake_data import LAKE, NET_SPOT
from stories.lake_stage import ASKED, CAME, FIRST, HEARD, HOME, KNOT, NET, SEEN, SWUM
from world.regions import center

STEPS = (SEEN, FIRST, HOME, HEARD, CAME, *KNOT, NET, 'spring', 'lake_freed', SWUM, ASKED)


def ready(s, x, y, hour=10, sky='晴', done=()):
    """The room anew with the story as far as these flags."""
    s.new(s.solo)
    s.station(0)
    f = s.f
    for flag in STEPS:
        f.flags.pop(flag, None)
    f.flags.update({'ranch_fraud': 'done', **dict(done)})
    f.grace = [f.now+1e6]*2
    f.init_lake_folk()
    for seen in f.title_seen:
        seen.add('starfall_lake')  # its card would lie over the people
    s.at('starfall_lake', x, y)
    s.clock(hour)
    f.start_weather()
    f.sky = sky
    s.quiet()
    return f


BEFORE = {SEEN: '1', FIRST: '1', HOME: '1', HEARD: '1'}
AFTER = {**BEFORE, CAME: 'gone', KNOT[0]: '1', KNOT[1]: '1', NET: '1', 'spring': '1', 'lake_freed': '1', SWUM: '1', ASKED: '1'}


def people(x, y, hour, sky='晴'):
    return lambda s: ready(s, x, y, hour, sky, AFTER)


def cove(**more):
    def play(s):
        f = ready(s, *NET_SPOT, done={**BEFORE, **more})
        for i, x in enumerate((26, 28)):
            f.players[i].update(region=LAKE, pos=center(x, 36), face=4)
    return play


SCENES = {
    'lake_brothers': people(41, 22, 10),
    'lake_brothers_rain': people(33, 23, 14, '小雨'),
    'lake_brothers_evening': people(52, 43, 19),
    'lake_sedge_morning': people(8, 27, 7),
    'lake_sedge_mends': people(16, 24, 18),
    'lake_dipper_day': people(7, 10, 13),
    'lake_dipper_night': people(27, 23, 22),
    'lake_men': cove(**{CAME: 'out'}),
    'lake_knots': cove(**{CAME: 'gone'}),
    'lake_one_knot': cove(**{CAME: 'gone', KNOT[0]: '1'}),
    'lake_free': cove(**{k: v for k, v in AFTER.items() if k not in BEFORE}),
}
