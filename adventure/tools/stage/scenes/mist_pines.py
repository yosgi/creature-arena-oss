"""The Mist Pines and the old school after their story: the corridor by day and night, and the game of hide and seek."""
from stories.school import DONE, END, GHOST, NORTH, NOTE, TOGETHER
from world.regions import center


def after(s, zone, *at, hour=22, shade=False, apart=None):
    s.new(s.solo)
    s.station(5)
    f = s.f
    f.flags.update({END: TOGETHER, DONE: NOTE, 'school_started': '1', NORTH: '1'})
    for i in (0, 1):
        f.seen[i]['school_counting'] = 1
        f.title_seen[i].update(('mist_pines', zone))
    s.at(zone, *at)
    if apart:
        f.players[1].update(region=f.players[0]['region'], pos=center(*apart))
    s.clock(hour)
    f.start_weather()
    f.sky = '晴'
    f.grace = [f.now+1e6]*2
    f.order_told = f.order_stage()
    slot = s.lead('gengar' if shade else 'haunter')
    if shade:
        f.books[0][slot]['bond'] = GHOST
    s.quiet()
    return f


SCENES = {
    'pines-seek': lambda s: after(s, 'mist_pines', 26, 14),
    'pines-seek-apart': lambda s: after(s, 'mist_pines', 26, 14, apart=(50, 30)),
    'pines-seek-shade': lambda s: after(s, 'mist_pines', 26, 14, shade=True),
    'school-night': lambda s: after(s, 'room.old_school', 15, 5, hour=0),
    'school-day': lambda s: after(s, 'room.old_school', 15, 5, hour=11),
}
