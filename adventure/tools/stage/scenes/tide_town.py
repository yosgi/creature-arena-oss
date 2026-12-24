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
            tide_float=1, tide_paint=4, tide_pot=6, tide_scale=1, tide_skip=1, tide_kite=1, tide_home_stairs=1,
            tide_home_attic=2, tide_home_farm=1, tide_ferry=1)


def weather(s, hour, wanted):
    """The next time near this hour with one of these skies; the weather runs on its own clock."""
    from activities.life import HOUR
    s.clock(hour-.8)
    for _ in range(4000):
        s.f.start_weather()
        if s.f.sky in wanted and abs(s.f.life.hour(s.f.now)-hour) < 1:
            return
        s.f.life.offset += HOUR/5


def view(x, y, hour, wanted=('晴',)):
    def play(s):
        if not getattr(s, 'tide_ready', False):
            s.new(s.solo)
            s.station(1)
            s.tide_ready = True
        s.at('tide_town', x, y)
        weather(s, hour, wanted)
        s.quiet()
    return play


def toy(key, presses):
    """Both trainers at one of the things to do, right after they used it. Alone, the companion joins in."""
    def play(s):
        from activities.map_play import SPOTS
        x, y = SPOTS[key]['at']
        view(x, y, 11)(s)
        for n in range(presses):
            s.f.play_at.pop(key, None)
            s.f.interact(0, {'play': key})
        if not s.solo:
            s.f.interact(1, {'play': key})
    return play


def launched(s):
    """The boat both have painted lies in the harbour, a new one waits on the beach."""
    view(12, 35, 11)(s)
    s.f.flags.update(tide_fleet='01100101', tide_paint='')


def room(name, hour=11):
    def play(s):
        from world.regions import GATES, Z
        view(32, 24, hour)(s)
        door = GATES[Z('room.'+name)][0]
        s.at('room.'+name, door['x'], door['y']-1)
        s.quiet()
    return play


SCENES = {'tide_%s_%s' % (name, when): view(x, y, hour)
          for name, (x, y) in VIEWS.items() for when, hour in HOURS.items()}
SCENES.update({'tide_%s_rain' % name: view(x, y, 14, RAIN) for name, (x, y) in VIEWS.items()})
SCENES.update({key: toy(key, n) for key, n in TOYS.items()})
SCENES['tide_launched'] = launched
for name in ('lab', 'photo_studio', 'tackle_shop', 'bakery', 'lighthouse', 'boat_home'):
    SCENES['tide_room_'+name], SCENES['tide_room_'+name+'_night'] = room(name), room(name, 23)
# Roads the story has not opened yet, from both ends of the town.
SCENES.update(tide_shut_west=view(8, 24, 11), tide_shut_east=view(55, 24, 11), tide_tower=view(21, 30, 11))
