"""The ranch without its story: every corner of the map at four times, and the small things to do."""

# One screen each, together the whole map. Name and cell of the first trainer.
SPOTS = {
    'meadow': (9, 9), 'gym': (23, 13), 'terrace': (40, 9), 'orchard': (55, 9),
    'crossing': (12, 24), 'fold': (17, 19), 'yard': (28, 24), 'dairy_road': (43, 21), 'dog_house': (54, 22),
    'pasture': (11, 34), 'stable': (23, 33), 'drove_road': (32, 33), 'lambs': (43, 37), 'pond': (52, 26),
    'marsh': (55, 40), 'ride': (25, 40),
}
# Where to stand for each small thing, see PLAY in server/world/maps/ranch.py.
PLAY = {'wall': (12, 28), 'view': (7, 28), 'wool': (17, 18), 'line': (19, 28), 'bucket': (17, 32), 'harp': (27, 14),
        'churn': (46, 13), 'cheese': (43, 16), 'herbs': (41, 28), 'bottle': (45, 36), 'stones': (47, 31), 'reeds': (54, 40)}


def spot(x, y, hour=10, rain=False):
    def play(s):
        s.new(s.solo)
        s.station(0)
        s.f.flags['ranch_fraud'] = '1'
        s.at('ranch', x, y)
        s.clock(hour)
        s.quiet()
        if rain:  # the weather of a day is fixed, so hold it
            s.f.sky = '小雨'
            s.f.start_weather = lambda: None
    return play


SCENES = {}
for name, cell in SPOTS.items():
    SCENES.update({'ranch_'+name: spot(*cell), 'ranch_'+name+'_evening': spot(*cell, 17.6),
                   'ranch_'+name+'_night': spot(*cell, 22), 'ranch_'+name+'_rain': spot(*cell, 14, True)})
SCENES.update({'ranch_play_'+name: spot(*cell) for name, cell in PLAY.items()})
