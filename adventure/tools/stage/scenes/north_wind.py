"""North Wind Mountain: its places, its hours, and the story of the bridge step by step (scenes 20 and 21)."""
from battle.encounter import member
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
    f.order_told = f.order_stage()  # no news about roads in between
    s.quiet()
    return f


def rope(mode, age, good=True, apart=(32, 8), at=(32, 14)):
    """The throw, stopped at this moment."""
    def play(s):
        f = ready(s, *at, step='rope', apart=apart)
        f.players[0]['face'], f.players[1]['face'] = 4, 0
        f.n_rope.update(mode=mode, good=good)
        f.tick_north_build = lambda dt: f.n_rope.update(t=f.now-age, thrown=f.now-age)
    return play


def held(f, walk):
    """The walk over the bridge, stopped at this second."""
    f.tick_north_walk = lambda dt: None
    f.n_walk = walk
    f.north_rest()


def look(age, **more):
    """Machamp tries once more, stopped at this second."""
    def play(s):
        f = ready(s, 31, 17, apart=(33, 18), **more)
        f.n_show, f.n_cry = ('look', f.now-age), ('north_tang', f.now-age)
        f.north_next = lambda crew: None
    return play


def nest(age, **more):
    def play(s):
        f = ready(s, 31, 17, step='beam', apart=(33, 8), **more)
        f.n_show = 'nest', f.now-age
        f.north_next = lambda crew: None
    return play


def step(name, *at, apart=None, then=None, flags=(), **more):
    def play(s):
        f = ready(s, *at, step=name, apart=apart, flags=dict(flags, **({'north_nest': 1} if name not in ('rope', 'bird') else {})), **more)
        if then:
            then(s, f)
    return play


def both_choose(s, f, choice):
    f.tick(.05)
    f.n_votes[1] = choice
    f.north_vote(0, choice)


def aron_eats(f):
    f.n_pot = list(center(49, 28))
    f.n_aron.update(mode='eat', pos=[f.n_pot[0]+15, f.n_pot[1]], face=2, t=f.now+1e6)


def strong(f):
    for i in (0, 1):
        f.add_mon(i, member('machop', 8, WIND))


DONE = {'bridge': '1', 'north_choice': 'stay', 'north_told': 1, 'north_day': 0}


def egg(form, *at, **more):
    def play(s):
        f = ready(s, *at, **more)
        s.lead(form)
        s.quiet()
    return play


def play_at(*at, act=None, **more):
    def play(s):
        f = ready(s, *at, step='done', flags=DONE, **more)
        if act:
            act(f)
    return play


def room(name, x, y, hour=21):
    def play(s):
        f = ready(s, 32, 16, step='done', flags=DONE, hour=hour)
        s.at('room.north_'+name, x, y)
        s.quiet()
        return f
    return play


SCENES = {
    **{'nw-rope-'+name: rope(*row) for name, row in {
        'ready': ('ready', .4), 'fly1': ('fly', .25), 'fly2': ('fly', .6), 'fly3': ('fly', .95), 'catch': ('catch', .3),
        'tie1': ('tie', .3), 'tie2': ('tie', .9), 'tie3': ('tie', 1.5), 'short': ('fly', .8, False), 'back': ('back', .4, False)}.items()},
    # Both a few steps back, so that the picture is split and the rope crosses the seam
    **{'nw-rope-split-'+m: rope(m, age, apart=(35, 7), at=(29, 17)) for m, age in (('fly', .6), ('catch', .3), ('tie', .9))},
    **{'nw-rope-near-'+m: rope(m, age, apart=(34, 8), at=(30, 15)) for m, age in (('fly', .6), ('tie', .9))},
    'nw-rope-live': step('rope', 32, 14, apart=(32, 8), then=lambda s, f: f.n_rope.update(miss=2)), 'nw-rope-live-apart': step('rope', 31, 15, apart=(34, 7), then=lambda s, f: f.n_rope.update(miss=2)),
    'nw-start': lambda s: ready(s, 32, 23),
    'nw-start-night': lambda s: ready(s, 32, 22, hour=23),
    'nw-start-snow': lambda s: ready(s, 32, 22, sky='阵雨'),
    'nw-look1': look(1.2), 'nw-look2': look(3), 'nw-look-night': look(1.5, hour=22),
    'nw-farm': lambda s: ready(s, 21, 19, flags={'north_met': 1}),
    'nw-forge': lambda s: ready(s, 53, 19, flags={'north_met': 1}),
    'nw-tea': lambda s: ready(s, 27, 33, flags={'north_met': 1}),
    'nw-tea-back': lambda s: ready(s, 24, 34, flags={'north_met': 1, 'timber': '1', 'north_hop': '012'}),
    'nw-slope': lambda s: ready(s, 14, 33, flags={'north_met': 1}),
    'nw-den': lambda s: ready(s, 49, 31, flags={'north_met': 1, 'north_trail': 5}),
    'nw-aron-eat': lambda s: aron_eats(ready(s, 47, 28, apart=(51, 27), flags={'north_met': 1, 'north_trail': 5})),
    'nw-aron-follow': lambda s: ready(s, 50, 26, apart=(52, 25), flags={'north_met': 1, 'north_trail': 6}),
    'nw-aron-pass': lambda s: ready(s, 4, 8, apart=(4, 6), flags={'north_met': 1, 'north_trail': 6}),
    'nw-aron-door': lambda s: ready(s, 39, 22, apart=(41, 22), flags={'north_met': 1, 'north_trail': 6}),
    'nw-aron-home': lambda s: ready(s, 54, 20, apart=(55, 21), flags={'north_met': 1, 'stone': '1', 'north_trail': 6}),
    'nw-bird': step('bird', 30, 17, apart=(34, 17)),
    **{f'nw-nest{n}': nest(n) for n in (1, 3, 5, 7, 8)},
    'nw-beam': step('beam', 32, 14, apart=(32, 8)),
    'nw-nail': step('nail', 32, 14, apart=(32, 8), then=lambda s, f: f.n_nail.update(done=4)),
    **{f'nw-walk{n}': step('walk', 29, 16, apart=(35, 8), then=lambda s, f, n=n: held(f, n)) for n in (3.5, 8.3, 10, 13, 16, 19.8, 20.6, 24, 25.6)},
    **{f'nw-rest-{a}{b}': step('walk', *p, apart=q, then=lambda s, f: held(f, 25.6)) for a, b, p, q in (
        ('1p', '', (32, 8), (36, 17)), ('2p', '', (29, 16), (32, 8)), ('2p', '-post', (29, 16), (30, 7)), ('both', '', (31, 8), (34, 7)))},
    'nw-cross': step('walk', 32, 14, apart=(33, 14)), 'nw-cross-north': step('walk', 32, 14, apart=(32, 8)),
    'nw-walk-live': step('walk', 29, 16, apart=(35, 8), then=lambda s, f: setattr(f, 'n_walk', 15.5)),
    'nw-soup': step('soup', 45, 6, apart=(47, 6), hour=19, flags={'bridge': '1', 'north_choice': 'stay'}),
    'nw-soup-day': step('soup', 45, 6, apart=(47, 6), flags={'bridge': '1', 'north_choice': 'stay'}),
    'nw-soup-night': step('soup', 38, 6, apart=(47, 6), hour=22, flags={'bridge': '1', 'north_choice': 'stay'}),
    'nw-soup-snow': step('soup', 45, 6, apart=(47, 6), hour=19, sky='阵雨', flags={'bridge': '1', 'north_choice': 'stay'}),
    **{f'nw-end-{choice}': step('soup', 45, 6, apart=(47, 6), hour=11, flags={'bridge': '1'}, then=lambda s, f, choice=choice: both_choose(s, f, choice)) for choice in ('go', 'stay')},
    'nw-qiu': lambda s: ready(s, 20, 22, apart=(24, 24), flags={'north_met': 1}),
    'nw-told': step('done', 31, 8, apart=(32, 7), flags={**DONE, 'north_told': 0}, hour=20),
    **{f'nw-day{h}': step('done', 36, 6, apart=(39, 6), flags=DONE, hour=h) for h in (7, 9, 15, 17, 18, 22)},
    'nw-south15': step('done', 30, 19, apart=(28, 19), flags=DONE, hour=15),
    'nw-yard-snow': step('done', 36, 6, apart=(39, 6), flags=DONE, sky='阵雨'),
    'nw-sled': play_at(36, 27, apart=(35, 27)), 'nw-echo': play_at(25, 15, apart=(25, 7)), 'nw-cart': play_at(58, 19),
    'nw-door': play_at(7, 20, apart=(9, 21)), 'nw-door-night': play_at(7, 20, apart=(9, 21), hour=22), 'nw-bench-snow': play_at(50, 5, sky='阵雨'),
    **{'nw-boulder-'+side: play_at(*at, apart=friend, act=strong) for side, at, friend in (
        ('north', (57, 34), (55, 33)), ('south', (57, 36), (55, 37)), ('both', (57, 36), (57, 34)))},
    'nw-harp': play_at(55, 4), 'nw-bench': play_at(50, 5), 'nw-saw': play_at(43, 19), 'nw-bellows': play_at(49, 17), 'nw-logs': play_at(14, 41),
    'nw-ice': play_at(50, 37), 'nw-man': play_at(41, 15), 'nw-hut': play_at(22, 5), 'nw-fall': play_at(13, 5), 'nw-cellar': play_at(22, 38), 'nw-flower': play_at(31, 38),
    'nw-lamp': play_at(10, 33), 'nw-lamp-night': play_at(10, 33, hour=22), 'nw-geode': play_at(56, 28), 'nw-geode-night': play_at(56, 28, hour=22),
    'nw-pass': lambda s: ready(s, 32, 7, flags={'north_met': 1}),
    'nw-cliff': lambda s: ready(s, 4, 12),
    'nw-egg-fire': egg('charmander', 46, 6, apart=(49, 6), flags={'north_met': 1}), 'nw-egg-ice': egg('sneasel', 46, 6, apart=(49, 6), flags={'north_met': 1}),
    **{'nw-egg-'+form: egg(form, 27, 19, step='done', flags=DONE, hour=15) for form in ('machop', 'machoke', 'machamp')},
    'nw-room-shed': room('shed', 5, 7), 'nw-room-home': room('home', 6, 7),
}
