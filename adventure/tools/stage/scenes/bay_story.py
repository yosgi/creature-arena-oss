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


SCENES = {'bay-arrive': bay_arrive, 'bay-refuge': bay_refuge, 'bay-brigade': bay_brigade, 'bay-ready': bay_ready,
          'bay-down': bay_down, 'bay-day0': bay_day0, 'bay-day2': bay_day2, 'bay-supper': bay_supper,
          'bay-night': bay_night, 'bay-hold': bay_hold}
