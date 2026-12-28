"""Around the sleeping Weezing of the misty woods: wherever one stands and looks at it there is a button, and a
press at any button is answered, whatever the friend is doing. The code of the page and the host together.
One case in seven; PRESSES=full in the environment tries them all."""
import math
import pickle
import shutil
import unittest

from presses import FULL
from stories.fog import BRIDGE, LEAD, WOODS
from test_fog_story import ready
from test_meadow_story import game
from test_shown_is_done import Page
from world.regions import center, clear

STEP = .1
AROUND = 4  # cells to each side
NEAR = 71  # pixels: three cells, from where its large picture is right in front of one
FLAGS = dict(fog_started='1', fog_heard_lead='0', fog_heard_granny='1', fog_thinned='1', fog_route='straight')
FACES = (0, 2, 4, 6)
LEAD_AT = center(30, 18)
FAR = center(10, 22)
AWAY = center(20, 30)  # nothing to press there


def run(f, seconds, until=None):
    for _ in range(round(seconds/STEP)):
        f.tick(STEP)
        if until and until():
            return True
    return False


def talked(f, n):
    """Trainer n has just closed the page of the woman who sleeps by the bridge."""
    f.players[n]['pos'] = list(FAR)
    f.act(n, 'site', BRIDGE)
    assert run(f, 8, lambda: f.panel[n]), 'she has nothing to say'
    f.act(n, 'dismiss', None)


def fought(f, n):
    """Trainer n has just closed the result of a battle with a wild partner."""
    f.players[n]['pos'] = list(FAR)
    wild = next(m for m in f.local[WOODS].values() if not m.get('water'))
    wild['pos'] = [FAR[0]+20, FAR[1]]
    f.cooldown[n] = 0
    f.act(n, 'challenge', wild['id'])
    assert run(f, 3, lambda: f.fights[n]), 'no battle'
    f.finish(n, 'victory')
    assert run(f, 3, lambda: f.results[n]), 'no result'
    f.act(n, 'ok', None)
    assert not f.results[n]


# What was before the press; i presses, j is the friend.
BEFORE = {
    'beside': lambda f, i, j: None,
    'far': lambda f, i, j: None,
    'in the menu': lambda f, i, j: f.act(j, 'here', ['menu', True]),
    'friend closed a result': lambda f, i, j: fought(f, j),
    'closed a result': lambda f, i, j: fought(f, i),
    'friend closed a talk': lambda f, i, j: talked(f, j),
    'closed a talk': lambda f, i, j: talked(f, i),
}


def places(f, i):
    """Every cell around it one can stand in: its middle and its four sides."""
    walls = f.walls(i, WOODS)
    for x in range(30-AROUND, 31+AROUND):
        for y in range(18-AROUND, 19+AROUND):
            for dx, dy in ((0, 0), (-12, 0), (11, 0), (0, -12), (0, 11)):
                at = [center(x, y)[0]+dx, center(x, y)[1]+dy]
                if clear(at, WOODS, walls):
                    yield at


def looks_at(at, face):
    dx, dy = LEAD_AT[0]-at[0], LEAD_AT[1]-at[1]
    a = face*math.pi/4
    return (-math.sin(a)*dx+math.cos(a)*dy)/math.hypot(dx, dy) >= .64


def signs(f, i):
    """All that a player would notice after a press."""
    p = f.players[i]
    return (f.panel[i], bool(f.fights[i]), f.life.talk[i] and f.life.talk[i]['n'], str(f.words[i]), str(f.notices[i]), str(f.harvest),
            p['region'], bool(p.get('ride')), f.rest[i] and str(f.rest[i]), str(f.life.lines[i]), str(f.invite))


@unittest.skipUnless(shutil.which('node'), 'runs the code of the page, which needs node')
class AroundWeezing(unittest.TestCase):
    def test_every_place_and_state(self):
        page = Page()
        self.addCleanup(page.close)
        looked = pressed = n_case = 0
        silent, bare = [], []
        for before, prepare in BEFORE.items():
            for i in (0, 1):
                f = game(False)
                ready(f)
                f.flags.update(FLAGS)
                for n in (0, 1):
                    f.players[n].update(region=WOODS, pos=list(FAR))
                    f.title_seen[n].add(WOODS)
                    f.reach(n, WOODS)
                f.sky = '晴'
                run(f, .5)
                f.panel, f.words, f.title_until = [None, None], [[], []], [0, 0]
                prepare(f, i, 1-i)
                blob = pickle.dumps(f, -1)
                for at in list(places(f, i)):
                    for face in FACES:
                        n_case += 1
                        if not FULL and n_case % 7:
                            continue
                        f = pickle.loads(blob)
                        f.players[i].update(pos=list(at), face=face)
                        if before != 'beside':
                            f.players[1-i]['pos'] = list(FAR)
                        else:
                            f.players[1-i]['pos'] = next(
                                q for q in ([at[0]+dx, at[1]+dy] for dx, dy in ((-20, 0), (0, 20), (0, -20), (20, 0), (0, 0)))
                                if clear(q, WOODS, f.walls(i, WOODS)))
                        # First from elsewhere, so that the key keeps nothing from the place before.
                        here, f.players[i]['pos'] = f.players[i]['pos'], list(AWAY)
                        page.look(f, i)
                        f.players[i]['pos'] = here
                        f.tick(STEP)
                        key = page.look(f, i)
                        looked += 1
                        case = before, i+1, [round(v/24, 2) for v in at], face
                        if (math.dist(at, LEAD_AT) < NEAR and looks_at(at, face)
                                and key['primary'] != 'interact'):  # Ear beside it may have the key
                            bare.append((*case, key['primary'], key['sent']))
                        if key['primary'] not in ('interact', 'challenge') or not key['sent']:
                            continue
                        pressed += 1
                        was = signs(f, i)
                        f.act(i, *key['sent'])
                        if signs(f, i) == was and not run(f, 5, lambda: signs(f, i) != was):
                            silent.append((*case, key['sent'], [round(v/24, 2) for v in f.players[i]['pos']]))
        if FULL:
            print(f'{looked} cases, {pressed} pressed')
        self.assertGreater(looked, 15000 if FULL else 2000)
        self.assertEqual([], silent[:20])
        self.assertEqual([], bare[:20])
        self.assertGreater(pressed, 5000 if FULL else 700)


if __name__ == '__main__':
    unittest.main()
