"""Scenes 12 and 13 and easter egg 6 of the script, in the misty woods."""


def woods(x, y, flags=None, hour=10, x2=None, y2=None, sky=None, lead=None, seen=True, keep=False):
    """The woods with the story this far. keep: talks that open by themselves stay open."""
    def play(s):
        from stories import fog_data as d
        s.new(s.solo)
        f = s.f
        s.station(0)
        f.tide_story['active'] = True
        for key in list(f.flags):
            if key.startswith('fog_'):
                del f.flags[key]
        f.flags.update({'lake_first': 'met', 'lake_net': 'free', 'spring': 'clear', 'lake_lapras': 'joined'})
        f.flags.update(flags or {})
        for row in f.seen:
            for key in list(row):
                if key.startswith('fog_') or key.startswith('told:fog'):
                    del row[key]
            if seen:
                row[d.ENTER] = row[d.TAG] = row['fog_parted'] = 1
        s.at('fog_woods', x, y)
        if x2 is not None:
            from world.regions import center
            f.players[1].update(pos=center(x2, y2))
        if lead:
            s.lead(lead)
        s.clock(hour)
        if sky:
            f.start_weather()  # the slot of this hour first, or it would replace the weather asked for
            f.sky = sky
        if not keep:
            s.quiet()
    return play


APART = {'fog_started': '1'}
MET = dict(APART, fog_heard_lead='0')
COMB = dict(APART, fog_heard_granny='0')
THIN = dict(APART, fog_heard_lead='0', fog_heard_granny='1', fog_thinned='1')
STRAIGHT, DETOUR = dict(THIN, fog_route='straight'), dict(THIN, fog_route='detour')
FOX = {'fog_fox': '0'}
END1 = dict(STRAIGHT, **FOX, fog_lead_gone='1', fog_combed='3', fog_end='straight')
END2 = dict(DETOUR, **FOX, fog_found0='1', fog_found1='1', fog_combed='3', fog_end='detour')

SCENES = {
    'fog-enter': woods(5, 24, seen=False, keep=True),
    'fog-enter-dusk': woods(5, 24, hour=18, seen=False, keep=True),
    'fog-enter-rain': woods(5, 24, hour=11, sky='小雨', seen=False, keep=True),
    'fog-enter-night': woods(5, 24, hour=22, sky='薄雾', seen=False, keep=True),
    'fog-lead': woods(30, 20, APART, x2=10, y2=14),
    'fog-granny': woods(8, 13, APART, x2=30, y2=22),
    'fog-strays': woods(27, 19, MET, x2=10, y2=14),
    'fog-tufts': woods(12, 14, COMB, x2=30, y2=22),
    'fog-choice': woods(9, 23, THIN),
    'fog-boss': woods(30, 20, STRAIGHT),
    'fog-hollow': woods(31, 28, dict(STRAIGHT, fog_lead_gone='1')),
    'fog-print0': woods(39, 13, DETOUR),
    'fog-print1': woods(48, 36, dict(DETOUR, fog_found0='1')),
    'fog-ditch': woods(44, 42, dict(DETOUR, fog_found0='1', fog_found1='1')),
    'fog-home1': woods(12, 24, dict(STRAIGHT, **FOX, fog_lead_gone='1', fog_combed='3')),
    'fog-home2': woods(12, 24, dict(DETOUR, **FOX, fog_found0='1', fog_found1='1', fog_combed='3')),
    'fog-home1-rain': woods(12, 24, dict(STRAIGHT, **FOX, fog_lead_gone='1', fog_combed='3'), hour=11, sky='小雨'),
    'fog-home2-dusk': woods(12, 24, dict(DETOUR, **FOX, fog_found0='1', fog_found1='1', fog_combed='3'), hour=18),
    'fog-tag': woods(45, 43, END2, seen=False, keep=True),
    'fog-dream': woods(9, 23, END2, lead='celebi'),
    'fog-dream-night': woods(9, 23, END2, hour=22, lead='celebi'),
    'fog-front': woods(31, 20, END1, lead='celebi'),
    'fog-wick': woods(22, 25, THIN),
    'fog-lamp': woods(9, 26, END2, hour=18),
    'fog-halt': woods(18, 7, END1, hour=11, sky='小雨'),
    'fog-dew': woods(26, 12, END1, hour=8),
    'fog-ear': woods(27, 17, THIN, hour=9),
}
