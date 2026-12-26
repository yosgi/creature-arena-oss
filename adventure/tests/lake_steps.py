"""Play the scenes of Starfall Lake to their end, for the tests of what comes after them."""
from stories.lake_data import FRONT, LAKE, NET_SPOT
from stories.lake_stage import CAME, KNOT, NET, SEEN
from world.regions import center


def wait(f, done, limit=40, step=.075):
    """Let time pass until done() holds, and close what is only to be read on the way."""
    end = f.now+limit
    while not done():
        assert f.now < end, ('never happened', f.lake_scene, f.lake_go, f.lake_ties, f.panel,
                             {k for k in f.flags if k.startswith('lake')})
        f.tick(step)


def put(f, seats, at):
    for i in seats:
        f.players[i].update(region=LAKE, pos=center(*at), moving=False)
        f.unseen[i] = 0


def meet(f, i=0):
    """Walk onto the boardwalk and watch Suicune come: its words are open afterwards."""
    f.tide_story['active'] = True
    put(f, [i], FRONT)
    wait(f, lambda: SEEN in f.flags and f.panel[i])
    return f.actions(i)


def men(f, i=0):
    """Come to the net and watch the two in black step out."""
    f.tide_story['active'] = True
    put(f, [i], NET_SPOT)
    wait(f, lambda: f.flags.get(CAME) == 'out' and f.panel[i])
    return f.actions(i)


def untie(f, i=0):
    """After the battle: hear them give up, untie both knots, and watch until Lapras is back."""
    f.panel = [None, None]
    wait(f, lambda: f.flags.get(CAME) == 'gone' and not f.lake_scene or close(f))
    for key in KNOT:
        if key not in f.flags:
            f.panel[i] = None
            f.act(i, 'site', key)
            wait(f, lambda: key in f.flags)
    wait(f, lambda: NET in f.flags)


def close(f):
    for i in (0, 1):
        if f.panel[i]:
            f.act(i, 'dismiss', None)
    return False

