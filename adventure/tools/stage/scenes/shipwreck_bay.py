"""Every part of Shipwreck Bay as a screen, at any hour, once the village is whole again, and its things to do."""
from world.sky import RAIN

# name: where the players stand (cell of the first one; the second stands to the right)
VIEWS = dict(lookout=(9, 8), salt=(21, 13), road=(31, 9), spillway=(34, 20), dunes=(43, 11), ribs=(51, 11), rope=(51, 19),
             walk=(12, 24), beach=(21, 32), wreck=(30, 29), strand=(36, 38), street=(48, 30), garden=(51, 24),
             inlet=(48, 34), east=(58, 36), deck=(35, 32), plank=(38, 32), sea=(23, 38), pier=(6, 24))
HOURS = dict(day=11, evening=17.6, night=21)
PLAYS = dict(bay_salt=3, bay_rope=5, bay_swing=1, bay_names=1, bay_view=1, bay_soak=1, bay_clam=3, bay_knock=2, bay_shelter=1, bay_helm=2, bay_bottles=3, bay_sail=4)


def weather(s, hour, wanted):
    """The next time near this hour with one of these skies; the weather runs on its own clock."""
    from activities.life import HOUR
    s.clock(hour-.8)
    for _ in range(4000):
        s.f.start_weather()
        if s.f.sky in wanted and abs(s.f.life.hour(s.f.now)-hour) < 1:
            return
        s.f.life.offset += HOUR/5


def peace(s):
    """The bay long after the fire: every hut mended, supper table out."""
    if getattr(s, 'wreck_ready', None) is s.f:  # another scene may have begun a new game
        return
    s.new(s.solo)
    s.quiet()
    for flag in ('bay_west', 'bay_mast', 'bay_east', 'bay', 'bay_met', 'bay_talk', 'bay_rain', 'bay_bye', 'bay_sent'):
        s.f.flags[flag] = 'x'
    s.f.flags['bay_day'] = str(s.f.life.day(s.f.now)-9)
    s.f.bay_houses = None
    s.wreck_ready = s.f


def view(x, y, hour, wanted=('晴',)):
    def play(s):
        peace(s)
        s.at('shipwreck_bay', x, y)
        weather(s, hour, wanted)
        s.quiet()
    return play


def toy(key, presses):
    """Both trainers at one of the things to do, right after they used it."""
    def play(s):
        from activities import map_play
        peace(s)
        row = map_play.SPOTS[key]
        s.at('shipwreck_bay', *row['at'])
        weather(s, 11, ('晴',))
        s.quiet()
        for n in range(presses):
            s.f.interact(n % 2, {'play': key})
    return play


SCENES = {f'wreck_{name}_{hour}': view(x, y, at) for name, (x, y) in VIEWS.items() for hour, at in HOURS.items()}
SCENES.update({f'wreck_{name}_rain': view(x, y, 14, RAIN) for name, (x, y) in VIEWS.items()})
SCENES.update({f'wreck_{key}': toy(key, n) for key, n in PLAYS.items()})
