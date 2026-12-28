"""The story of the windmill meadow at every step: Snorlax in the lane, the ways to wake it, the
flour cart, and the people of the meadow at different hours."""
from stories.meadow_data import MEADOW, NAPS
from stories.meadow_flour import DUE, FLOUR
from stories.meadow_lullaby import HAIR
from world.regions import center


def ready(s, x=51, y=23, hour=9, sky=None):
    """Before Snorlax was seen for the first time."""
    f = s.f
    if getattr(f, 'mead_stage', None) != s.solo:
        s.new(s.solo)
        s.station(0)
        f = s.f
        f.mead_stage = s.solo
    else:
        # The same room again, so that the page keeps its pictures of the map.
        f.init_road()
        f.init_eggs()
    for flag in [k for k in f.flags if k.startswith('mead') or k in ('road', 'road_method', 'flute')]:
        del f.flags[flag]
    f.flags.pop('ranch_fraud', None)
    f.life.residents[5].z, f.life.residents[5].pos = MEADOW, center(49, 24)
    f.grace = [f.now+1e6]*2
    s.at('windmill_meadow', x, y)
    s.clock(hour)
    f.start_weather()  # the slot of this hour first, or it would replace the weather asked for
    f.sky = sky or '晴'
    s.quiet()
    return f


def met(s, **where):
    f = ready(s, **where)
    f.flags.update(meadow_met='1', meadow_mill='1')
    return f


def stands(f, x=53):
    for i in (0, 1):
        f.players[i].update(pos=center(x, 23+i), face=6)


def push(kind, both=True):
    def play(s):
        f = met(s)
        stands(f)
        f.mead_pushes = [('pat', 'boing', 'giggle').index(kind) if not both else 0,
                         ('roll', 'boing', 'pat', 'giggle').index(kind) if both else 0]
        for i in (0, 1) if both else (0,):
            f.road_push(i)
    return play


def way(method, phase='hands', after=0.):
    """Snorlax being woken: from the first press, or `after` seconds into what follows."""
    def play(s):
        f = met(s)
        stands(f, 52)
        if method == 'fight':
            f.begin_trial(0, 'road', not s.solo)
            s.win('A')
            if phase == 'result':
                return
            s.quiet()
            f.start_road_move('fight', (0, 1), 'wait')
        else:
            f.flags['flute'] = '1'
            f.life.bags[0]['bread'] = 3
            f.road_solve(0, 'road', 'snack' if method == 'bread' else 'help')
        if phase == 'show':
            f.road_show()
            f.road_move['at'] -= after
    return play


def later(method, hour=10, sky=None, dx=1):
    def play(s):
        f = met(s, hour=hour, sky=sky)
        x, y = NAPS[method]
        f.flags.update({'road': '卡比兽醒了，让开了路。', 'road_method': method, FLOUR: '-1'})
        s.at('windmill_meadow', x+dx, y+2)
        s.quiet()
    return play


def folk(x, y, hour, sky=None, asleep=False):
    def play(s):
        f = met(s, x=x, y=y, hour=hour, sky=sky)
        if not asleep:
            f.flags.update({'road': '卡比兽醒了，让开了路。', 'road_method': 'fight', FLOUR: '-1'})
        s.quiet()
    return play


def ranch(s):
    f = met(s)
    f.flags.update({'road': '卡比兽醒了，让开了路。', 'road_method': 'bread', FLOUR: str(f.life.day(f.now))})
    s.at('ranch', 7, 24)
    s.quiet()


def cart_waits(hour):
    """The lane was opened in the evening: the flour leaves in the morning."""
    def play(s):
        f = met(s, x=49, y=25, hour=hour)
        f.flags.update({'road': '卡比兽醒了，让开了路。', 'road_method': 'flute', DUE: '1'})
        f.life.residents[5].z, f.life.residents[5].pos = MEADOW, center(46, 24)
        s.quiet()
    return play


def found_flute(s):
    f = met(s)
    s.at('windmill_meadow', 33, 20)
    f.road_solve(0, 'flute', 'help')


def lost(s):
    f = met(s)
    stands(f)
    f.begin_trial(0, 'road', False)
    s.win('B')


def mill(s, hour=10, x=5):
    met(s, hour=hour)
    s.at('room.windmill', x, 5)
    s.quiet()


def sings(s, form):
    """An Igglybuff leads, grown up to this form."""
    f = s.f
    slot = s.lead('igglybuff', 14)
    f.books[0][slot]['form'] = f.players[0]['lead'] = form


def lullaby(form='jigglypuff'):
    def play(s):
        f = met(s)
        stands(f)
        sings(s, form)
        f.gains = [None, None]
        s.quiet()
        # The title of the chapter and its news are over.
        f.title_until, f.order_told = [0, 0], f.order_stage()
        f.act(0, 'site', 'road')
    return play


def drawn(kind, faces=(0, 6)):
    """Both trainers and Xiaosui with what Jigglypuff has drawn, looking these ways."""
    def play(s):
        later('lullaby', 9)(s)
        f = s.f
        f.flags[HAIR] = f'{f.hair_day()}:{kind}:01x'
        s.at('windmill_meadow', 50, 25)
        for i, face in enumerate(faces):
            f.players[i].update(pos=center(50+2*i, 25), face=face)
    return play


def sing_button(s):
    """A singer in front of a trainer beside sleeping Snorlax: what does the button say?"""
    f = met(s)
    stands(f)
    sings(s, 'jigglypuff')
    f.gains = [None, None]
    s.quiet()
    f.title_until, f.order_told = [0, 0], f.order_stage()  # a song waits for the title of the chapter


def sing_again(s):
    later('lullaby')(s)
    x, y = NAPS['lullaby']
    s.at('windmill_meadow', x-2, y+1)
    sings(s, 'jigglypuff')
    s.f.gains = [None, None]
    s.quiet()
    s.f.act(0, 'site', 'mead_sing')


SCENES = {
    'snorlax': ready, 'snorlax_met': met,
    'snorlax_night': lambda s: met(s, hour=22), 'snorlax_rain': lambda s: met(s, sky='小雨'),
    'snorlax_dusk': lambda s: met(s, hour=18.4),
    'push_roll': push('roll'), 'push_boing': push('boing', False), 'push_pat': push('pat', False),
    'push_giggle': push('giggle', False),
    'wake_bread': way('bread'), 'wake_flute': way('flute'), 'wake_fight': way('fight', 'show'),
    'wake_result': way('fight', 'result'), 'wake_lost': lost,
    'show_bread': way('bread', 'show'), 'show_flute': way('flute', 'show'),
    'after_fight': later('fight', 11), 'after_bread': later('bread'), 'after_flute': later('flute'),
    'after_lullaby': later('lullaby'), 'up_fight': later('fight', 7), 'up_bread': later('bread', 12),
    'up_flute': later('flute', 17.4), 'after_night': later('bread', 22),
    'egg_lullaby': lullaby(), 'egg_lullaby_small': lullaby('igglybuff'),
    'egg_lullaby_big': lullaby('wigglytuff'), 'sing_again': sing_again,
    'sing_button': sing_button, 'drawn_curls': drawn('curls'), 'drawn_moustache': drawn('moustache'),
    'drawn_whiskers': drawn('whiskers'), 'drawn_back': drawn('curls', (4, 2)),
    'flour_ranch': ranch, 'flour_evening': cart_waits(17.3), 'flour_night': cart_waits(21),
    'flour_morning': cart_waits(7), 'found_flute': found_flute,
    'mill_day': mill, 'mill_night': lambda s: mill(s, 22, 7),
    'pu_day': folk(10, 9, 9), 'pu_noon': folk(18, 19, 13), 'pu_evening': folk(33, 20, 18.6),
    'duo_day': folk(48, 40, 9), 'duo_noon': folk(59, 36, 13), 'duo_evening': folk(30, 22, 18.8), 'maili_day': folk(9, 19, 9),
    'maili_noon': folk(21, 15, 12), 'pu_rain': folk(18, 19, 13, '小雨'), 'duo_rain': folk(48, 40, 9, '小雨'),
    'shu_day': folk(36, 31, 9), 'shu_old': folk(58, 9, 15), 'shu_evening': folk(33, 38, 18.8),
    'maili_rain': folk(9, 19, 9, '小雨'),
}
