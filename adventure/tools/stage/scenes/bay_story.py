"""Shipwreck Bay: scenes 14 to 16, easter egg 7 and the village on the days after the fire."""
SITES = ('bay_west', 'bay_mast', 'bay_east')


def _bay(s, hour=15, flags=(), at=(43, 31)):
    s.new(s.solo)
    s.quiet()
    s.clock(hour)
    s.f.flags.update(dict.fromkeys(flags, 'x'))
    s.at('shipwreck_bay', *at, 0)
    s.at('shipwreck_bay', at[0]-1, at[1], 1)


def _after(s, days, hour, at=(47, 30)):
    _bay(s, hour, (*SITES, 'bay', 'bay_met', 'bay_talk', 'bay_rain', 'bay_bye', 'bay_sent'), at)
    s.f.flags['bay_day'] = str(s.f.life.day(s.f.now)-days)
    s.f.bay_houses = None
    for who in s.f.bay_folk:
        s.f.bay_folk_settle(who)


def bay_arrive(s):
    _bay(s, at=(39, 30))


def bay_refuge(s):
    _bay(s, flags=('bay_met', 'bay_talk'), at=(40, 29))


def bay_brigade(s):
    _bay(s, flags=('bay_met', 'bay_talk'), at=(45, 32))
    s.lead('squirtle')
    s.quiet()


def bay_ready(s):
    _bay(s, flags=('bay_met', 'bay_talk', *SITES), at=(47, 35))


def bay_down(s):
    _bay(s, flags=('bay_met', 'bay_talk', *SITES, 'bay'), at=(47, 34))
    s.f.flags['bay_day'] = str(s.f.life.day(s.f.now))


def bay_day0(s):
    _after(s, 0, 16)


def bay_day2(s):
    _after(s, 2, 10)


def bay_supper(s):
    _after(s, 5, 18, (57, 35))


def bay_night(s):
    _after(s, 1, 22, (40, 28))


def bay_hold(s):
    _after(s, 1, 14)
    from world.places import SPOTS
    p = SPOTS['hold_box']
    s.at('room.wreck_hold', p['x']+1, p['y'], 0)
    s.at('room.wreck_hold', p['x']+2, p['y'], 1)


def _held(s):
    """All three rescues at once: both men beaten and gone, the knots, the cage and the stone still to do."""
    _bay(s, flags=('bay_met', 'bay_talk', *(k+'_won' for k in SITES)))


def bay_split(s):
    """Two trainers at two different rescues."""
    from world.places import SPOTS
    _held(s)
    for seat, key in enumerate(('bay_west', 'bay_mast')):
        s.at('shipwreck_bay', SPOTS[key]['x'], SPOTS[key]['y'], seat)


def bay_wet(s):
    """An ordinary rainy afternoon in the mended village."""
    _after(s, 5, 14, (46, 30))
    s.f.sky = '小雨'  # the weather of a day is fixed, so hold it
    s.f.start_weather = lambda: None


def bay_evening(s):
    _after(s, 2, 18, (47, 30))



def _sky(hour, sky, at):
    def play(s):
        _after(s, 6, hour, at)
        s.f.sky = sky
        s.f.start_weather = lambda: None
    return play


def _bucket(form):
    """A partner with the bucket, for every shape of head."""
    def play(s):
        _after(s, 6, 11, (45, 30))
        s.lead(form)
        s.quiet()
        s.f.flags['bay_pail'] = '0'
        s.at('shipwreck_bay', 54, 24, 1)
    return play


SCENES = {**{'bay-sky-%s-%d' % (n, h): _sky(h, sky, (48, 30)) for h in (12, 21) for n, sky in (('clear', '晴'), ('mist', '薄雾'), ('rain', '小雨'))},
          **{'bay-pail-'+f: _bucket(f) for f in ('squirtle', 'blastoise', 'golduck', 'poliwrath', 'feraligatr', 'azumarill',
                                                 'quagsire', 'slowpoke', 'lapras', 'staryu', 'tentacruel', 'goldeen', 'swampert')},
          'bay-arrive': bay_arrive, 'bay-refuge': bay_refuge, 'bay-brigade': bay_brigade, 'bay-ready': bay_ready,
          'bay-down': bay_down, 'bay-day0': bay_day0, 'bay-day2': bay_day2, 'bay-supper': bay_supper,
          'bay-night': bay_night, 'bay-hold': bay_hold, 'bay-split': bay_split,
          'bay-wet': bay_wet, 'bay-evening': bay_evening}
