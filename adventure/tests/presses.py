"""Helper for every map: really press everything in some zones, at every hour, in every weather, for
both seats. A talk that only breaks at 21:00 in one room is found here, not by a player.

    seen = press_all(self, f, (MEADOW, MILL))

`f` is a Field in the state of the story to look at; it is used up. Call it once per state.
"""
import traceback
from collections import Counter
from math import dist

from activities.map_play import HERE
from world.regions import FURNITURE, GATES, MAPS, OUTDOORS, cell, center, clear

SKIES = ('晴', '小雨', '雷雨')


def set_hour(f, hour):
    f.life.offset += (hour-f.life.hour(f.now)) % 24*20


def things(f, i, z):
    """(name, x, y, action, value) of all that seat i can press in this zone now."""
    out = [(s['id'], s['x'], s['y'], 'site', s['id']) for s in f.spots_for(i, z)]
    out += [('talk:%d' % n, *f.life.post(n)[1:], 'interact', dict(talk=n))
            for n, who in enumerate(f.life.residents) if who.z == z]
    if z >= OUTDOORS:
        out += [('prop:%d' % n, x, y, 'interact', dict(prop=n))
                for n, (_, x, y, *_) in enumerate(FURNITURE[z-OUTDOORS])]
        if MAPS[z].get('inspect'):
            out.append(('inspect', *MAPS[z]['inspect'], 'interact', 'inspect'))
    else:
        out += [('play:'+s['id'], *s['at'], 'interact', dict(play=s['id'])) for s in HERE.get(z, ())]
    return out


def stand_near(f, i, z, x, y):
    """Put seat i on the nearest free cell, not on the thing itself and not in a doorway."""
    walls = f.walls(i, z) | {(g['x'], g['y']) for g in GATES[z]}
    near = sorted(((x+a, y+b) for a in range(-6, 7) for b in range(-6, 7) if a or b),
                  key=lambda q: dist(q, (x, y)))
    at = next(q for q in near if clear(center(*q), z, walls))
    f.stop(i)
    f.players[i].update(region=z, pos=center(*at))


def go_away(f, zones):
    """Both leave for another map, so that everybody here is where the hour wants them."""
    z = next(z for z in range(OUTDOORS) if z not in zones)
    for i in (0, 1):
        stand_near(f, i, z, 30, 20)
    f.tick(.05)


def press_all(case, f, zones, hours=range(24), skies=SKIES, watching=False, wait=1.5):
    """Press all and fail with every press that breaks the room. Returns how often each thing opened
    its panel, so that the test can say who has to talk. The two come in anew for each round; with
    `watching` they stay while the hours pass and meet people on their ways."""
    f.start_weather()
    opened, broken, first = Counter(), Counter(), {}
    flags, seen = dict(f.flags), [dict(s) for s in f.seen]
    for hour in hours:
        for sky in skies:
            # Presses change the story a little (first meetings, clues): each round starts afresh.
            f.flags.clear()
            f.flags.update(flags)
            for row, old in zip(f.seen, seen):
                row.clear()
                row.update(old)
            for z in zones:
                set_hour(f, hour+.3)
                if not watching:
                    go_away(f, zones)
                for i in (0, 1):
                    f.players[i].update(region=z)
                    f.stop(i)
                f.sky = sky
                f.tick(.05)
                for i in (0, 1):
                    for name, x, y, action, value in things(f, i, z):
                        try:
                            stand_near(f, i, z, x, y)
                            f.panel = [None, None]
                            f.act(i, action, value)
                            for _ in range(round(wait/.1)):
                                f.sky = sky
                                f.tick(.1)
                                if f.panel[i] or not f.walk_to[i]:  # it answered, or it is done
                                    break
                            f.view(i)
                            f.view(1-i)
                            opened[name] += bool(f.panel[i])
                        except Exception as error:  # every one of them ends the room for both
                            broken[name, repr(error)] += 1
                            first.setdefault((name, repr(error)),
                                             (hour, sky, i, traceback.format_exc()[-600:]))
                            f.panel = [None, None]
    case.assertFalse(broken, '\n'.join(f'{k}: {n} times, first {first[k]}' for k, n in broken.items()))
    return opened
