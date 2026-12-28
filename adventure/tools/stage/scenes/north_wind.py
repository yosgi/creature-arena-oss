"""North Wind Mountain: its places, its hours, and the story of the bridge step by step (scenes 20 and 21)."""
from stories.north_data import MATERIALS, WIND
from world.regions import center

HAVE = {'north_met': 1, **dict.fromkeys(MATERIALS, '1'), 'north_hop': '012'}


def ready(s, *at, hour=10, sky='晴', step=None, flags=(), apart=None):
    """The story as far as the mountain. at: the cell of both; apart: the cell of the second player."""
    s.new(s.solo)
    s.station(5)
    f = s.f
    f.flags.update(dict(flags))
    if step:
        f.flags.update(HAVE, north_step=step)
    f.north_reset()
    f.grace = [f.now+1e6]*2
    for seen in f.title_seen:
        seen.add('north_wind')
    s.at('north_wind', *at)
    if apart:
        f.players[1].update(region=WIND, pos=center(*apart))
    s.clock(hour)
    f.start_weather()
    f.sky = sky
    s.quiet()
    return f


def rope(mode, age, good=True, apart=(32, 8)):
    """The throw, stopped at this moment."""
    def play(s):
        f = ready(s, 32, 14, step='rope', apart=apart)
        f.players[0]['face'], f.players[1]['face'] = 4, 0
        f.n_rope.update(mode=mode, good=good)
        f.tick_north_build = lambda dt: f.n_rope.update(t=f.now-age)
    return play


SCENES = {
    **{'nw-rope-'+name: rope(*row) for name, row in {
        'ready': ('ready', .4), 'fly1': ('fly', .25), 'fly2': ('fly', .6), 'fly3': ('fly', .95), 'catch': ('catch', .3),
        'tie1': ('tie', .3), 'tie2': ('tie', .9), 'tie3': ('tie', 1.5), 'short': ('fly', .8, False), 'back': ('back', .4, False)}.items()},
}
