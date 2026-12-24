"""Every part of Tide Town as a screen, at any hour, and its things to do."""
from world.sky import RAIN

# name: where the players stand (cell of the first one; the second stands to the right)
VIEWS = dict(farm=(9, 14), lab=(26, 14), meadow=(43, 11), lookout=(57, 11),
             west=(10, 24), street=(20, 24), square=(32, 24), studio=(45, 24), garden=(57, 23),
             boardwalk=(9, 29), lane=(24, 30), bakery=(41, 30), tables=(49, 30), east=(57, 30),
             beach=(9, 35), rock=(20, 37), quay=(34, 34), gym=(46, 38), shore=(56, 36), pier=(34, 38))
HOURS = dict(day=11, evening=17.6, night=21)
# Things to do, with the number of presses that shows them best.
TOYS = dict(town_bench=1, tide_seat=1, tide_table=1, tide_saw=1, tide_board=1, tide_bell=1,
            tide_float=1, tide_paint=4, tide_pot=6, tide_scale=1, tide_skip=1)


def view(x, y, hour):
    def play(s):
        if not getattr(s, 'tide_ready', False):
            s.new(s.solo)
            s.station(1)
            s.tide_ready = True
        s.at('tide_town', x, y)
        s.clock(hour)
        s.quiet()
    return play


def rain(x, y):
    def play(s):
        from activities.life import HOUR
        view(x, y, 15)(s)
        for _ in range(200):
            s.f.start_weather()
            if s.f.sky in RAIN and 9 < s.f.life.hour(s.f.now) < 16:
                break
            s.f.life.offset += HOUR/4
    return play


def toy(key, presses):
    """Both trainers at one of the things to do, right after they used it."""
    def play(s):
        from activities.map_play import SPOTS
        x, y = SPOTS[key]['at']
        view(x, y, 11)(s)
        for n in range(presses):
            for i in (0, 1):
                s.f.play_at.pop(key, None)
                if n < 1 or i == 0:
                    s.f.interact(i, {'play': key})
    return play


def launched(s):
    """The boat both have painted lies in the harbour, a new one waits on the beach."""
    view(50, 38, 11)(s)
    s.f.flags.update(tide_fleet='01100101', tide_paint='')


SCENES = {'tide_%s_%s' % (name, when): view(x, y, hour)
          for name, (x, y) in VIEWS.items() for when, hour in HOURS.items()}
SCENES.update({'tide_%s_rain' % name: rain(x, y) for name, (x, y) in VIEWS.items()})
SCENES.update({key: toy(key, n) for key, n in TOYS.items()})
SCENES['tide_launched'] = launched
