"""Starfall Lake: its people at different hours, and the rescue in the cove step by step."""
from battle.encounter import member
from stories.lake import CROSSED, LAPRAS, LEGEND
from stories.lake_data import LAKE, NET_SPOT
from stories.lake_stage import AFTER as WALKS, ASKED, CAME, FIRST, HEARD, HOME, KNOT, NET, SEEN, SWUM
from world.regions import center

STEPS = (SEEN, FIRST, *WALKS, HEARD, CAME, *KNOT, NET, 'spring', 'lake_freed', SWUM, ASKED)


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


BEFORE = {SEEN: '1', FIRST: '1', **dict.fromkeys(WALKS, '1'), HEARD: '1'}
AFTER = {**BEFORE, CAME: 'gone', KNOT[0]: '1', KNOT[1]: '1', NET: '1', 'spring': '1', 'lake_freed': '1', SWUM: '1', ASKED: '1'}


def people(x, y, hour, sky='晴', done=AFTER):
    return lambda s: ready(s, x, y, hour, sky, done)


def cove(**more):
    def play(s):
        f = ready(s, *NET_SPOT, done={**BEFORE, **more})
        for i, x in enumerate((26, 28)):
            f.players[i].update(region=LAKE, pos=center(x, 36), face=4)
    return play


def comes(s):
    """Scene 10 from the first step onto the boardwalk."""
    f = ready(s, 14, 23)
    f.players[1].update(pos=center(16, 23))
    f.unseen = [0, 0]


def parts(photo=True, hour=10, sky='晴'):
    """The battle is over: Ampharos comes running, Suicune goes."""
    def play(s):
        f = ready(s, 15, 23, hour, sky, done={SEEN: '1', FIRST: '1'})
        f.flags.pop('tide_photo', None)
        if photo:
            f.flags['tide_photo'] = '1'
        f.sky = sky
    return play


def carp(n, form='magikarp', hour=10):
    """The nth jump, with that partner in front: press at the boardwalk."""
    def play(s):
        f = ready(s, 38, 22, hour, done={**AFTER, 'lake_leaps': str(n-1)})
        f.lake_visit = None
        s.lead(form)
        f.gains = [None, None]
    return play


def isle(joined, sky='小雨'):
    """On the island, with Suicune there or along."""
    def play(s):
        f = ready(s, 32, 14, sky=sky, done={**AFTER, LAPRAS: '1', CROSSED: '1'})
        f.join_team(0, LAPRAS)
        if joined:
            f.add_mon(0, dict(member(LEGEND, 10, LAKE), bond=LEGEND), source='befriend')
        s.quiet()
        f.sky = sky
    return play


def little(front=True):
    """The smallest Magikarp has gained a level and asks."""
    def play(s):
        f = ready(s, 20, 38, done=AFTER)
        for i in (0, 1):
            f.join_team(i, 'bay_carp')
            n = next(n for n, m in enumerate(f.books[i]) if m.get('bond') == 'bay_carp')
            f.books[i][n]['stays'] = [f.books[i][n]['level']-1, f.egg_morning()]
            if front:
                f.manage(i, ['lead', n])
        s.quiet()
    return play


SCENES = {
    'lake_isle': isle(False),
    'lake_isle_joined': isle(True),
    'lake_isle_dry': isle(True, '晴'),
    'lake_little': little(),
    'lake_little_ball': little(False),
    'lake_come': comes,
    'lake_part': parts(),
    'lake_part_light': parts(photo=False),
    'lake_part_night': parts(hour=22),
    'lake_part_rain': parts(sky='小雨'),
    'lake_carp1': carp(1),
    'lake_carp2': carp(2),
    'lake_carp3': carp(3),
    'lake_gyarados': carp(1, 'gyarados'),
    'lake_come_rain': lambda s: (comes(s), setattr(s.f, 'sky', '小雨')),
    'lake_men_night': lambda s: (cove(**{CAME: 'out'})(s), s.clock(22)),
    'lake_men_rain': lambda s: (cove(**{CAME: 'out'})(s), setattr(s.f, 'sky', '小雨')),
    'lake_sedge_night': people(5, 22, 23),
    'lake_brothers': people(41, 22, 10),
    'lake_brothers_black': people(41, 22, 10, done=()),
    'lake_dipper_black': people(27, 23, 22, done=()),
    'lake_brothers_rain': people(33, 23, 14, '小雨'),
    'lake_brothers_evening': people(52, 43, 19),
    'lake_brothers_door': people(52, 43, 22),
    'lake_brothers_home': people(52, 43, 23.2),
    'lake_sedge_morning': people(8, 27, 7),
    'lake_sedge_mends': people(16, 24, 18),
    'lake_dipper_day': people(7, 10, 13),
    'lake_dipper_night': people(27, 23, 22),
    'lake_men': cove(**{CAME: 'out'}),
    'lake_knots': cove(**{CAME: 'gone'}),
    'lake_one_knot': cove(**{CAME: 'gone', KNOT[0]: '1'}),
    'lake_free': cove(**{k: v for k, v in AFTER.items() if k not in BEFORE}),
}
