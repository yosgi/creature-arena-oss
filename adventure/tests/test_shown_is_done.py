"""What the action key shows is what a press does: the code of the page and the host together, on every
map, at random places and times, for one player and for two (action_page.mjs is the page).
"""
import json
import math
import shutil
import subprocess
import unittest
from pathlib import Path
from random import Random

from activities.life import HOUR
from activities.map_play import SPOTS as PLAY
from field.catalog import WORLD
from field.movement import direction
from field.wild import Field
from world.regions import FURNITURE, GATES, MAPS, OUTDOORS, SIGNS, center, clear

HERE = Path(__file__).resolve().parent
STEP = .075


def static():
    maps = []
    for z, m in enumerate(MAPS):
        row = dict(rows=m['rows'], inspect=m.get('inspect'), gates=GATES[z], furniture=[], room=m.get('room'))
        if z >= OUTDOORS:
            row.update(item='x', furniture=FURNITURE[z-OUTDOORS])
        maps.append(row)
    return json.dumps(dict(world=WORLD, maps=maps), default=plain)


def plain(value):
    return sorted(value) if isinstance(value, (set, frozenset)) else str(value)


class Page:
    def __init__(self):
        self.run = subprocess.Popen(['node', HERE/'action_page.mjs', HERE.parent/'web'], text=True,
                                    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.run.stdin.write(static()+'\n')

    def look(self, f, i):
        """What the key shows trainer i now."""
        now = dict(players=f.players, scene=f.view(i), seat=i, solo=f.solo, now=f.now+100)
        self.run.stdin.write(json.dumps(now, default=plain)+'\n')
        self.run.stdin.flush()
        line = self.run.stdout.readline()
        if not line:
            raise AssertionError(self.run.stderr.read()[-2000:])
        return json.loads(line)

    def close(self):
        self.run.kill()
        self.run.communicate()


def aim(sent):
    """The one thing a message is about."""
    action, value = sent
    if action != 'interact':
        return action, value
    if type(value) is int:
        return 'gate', value
    if isinstance(value, dict):
        return next(iter(value.items()))
    return ('cell', tuple(value)) if isinstance(value, list) else (value, None)


def listen(f, i):
    """Collects what the host really does for trainer i."""
    done = []

    def note(owner, name, what):
        real = getattr(owner, name)

        def heard(*args, **more):
            found = what(*args)
            if found:
                done.append(found)
            return real(*args, **more)
        setattr(owner, name, heard)
    note(f, 'inspect', lambda n, key: n == i and ('site', key))
    note(f, 'read_sign', lambda n, z: n == i and ('sign', z))
    note(f, 'play_use', lambda n, key: n == i and ('play', key))
    note(f, 'use_skill', lambda n, key: n == i and ('skill', key))
    note(f, 'cross', lambda n, gate, *a: n == i and gate in GATES[f.players[i]['region']]
         and ('gate', GATES[f.players[i]['region']].index(gate)))
    note(f.life, 'speak', lambda _, n, who, counter=False, *a: n == i
         and (('counter', None) if counter else ('talk', who)))
    note(f.life, 'cast', lambda _, n, *a: n == i and ('cast', None))
    note(f, 'bond_ask', lambda n, *a: n == i and ('mate', None))
    return done


@unittest.skipUnless(shutil.which('node'), 'runs the code of the page, which needs node')
class ShownIsDone(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.page = Page()
        cls.addClassCleanup(cls.page.close)

    def places(self, f, z, rng, n):
        """Random places to stand, most of them close to something one can use."""
        rows, points = MAPS[z]['rows'], [r.pos for r in f.life.residents if r.z == z]
        points += [center(s['x'], s['y']) for s in f.spots_for(0, z)]
        points += [center(g['x'], g['y']) for g in GATES[z]]
        points += [center(*s['at']) for s in PLAY.values() if s['z'] == z]
        points += [center(*s[1:3]) for s in SIGNS[z:z+1] if z < OUTDOORS]
        out = []
        for _ in range(n*40):
            if len(out) == n:
                break
            x, y = rng.choice(points) if points and rng.random() < .85 else center(
                rng.randrange(len(rows[0])), rng.randrange(len(rows)))
            at = [x+rng.uniform(-44, 44), y+rng.uniform(-30, 44)]
            if clear(at, z, f.walls(0, z)):
                out.append(at)
        return out

    def stand(self, f, i, z, at, rng):
        for n in (0, 1):
            f.stop(n)
            f.fights[n] = f.results[n] = f.panel[n] = f.life.lines[n] = None
            f.words[n], f.title_until[n], f.grace[n] = [], 0, f.now+1e6
            f.title_seen[n].add(z)
        beside = [at[0]+rng.uniform(-50, 50), at[1]+rng.uniform(-40, 40)]
        f.players[i].update(region=z, pos=list(at), face=rng.randrange(8))
        f.players[1-i].update(region=z, pos=beside if clear(beside, z, f.walls(0, z)) else list(at), face=0)

    def gone(self, f, i, what, was):
        """Whether what the key was for has walked on or ended meanwhile."""
        kind, value = what
        z = f.players[i]['region']
        if kind == 'talk':
            r = f.life.residents[value]
            return r.z != z or math.dist(r.pos, was) > 4
        if kind == 'site':
            return not any(s['id'] == value and math.dist(center(s['x'], s['y']), was) < 4
                           for s in f.spots_for(i, z))
        return kind in ('ride', 'mate', 'challenge', 'cell', 'cast', 'counter')

    def where(self, f, i, what):
        kind, value = what
        if kind == 'talk':
            return list(f.life.residents[value].pos)
        if kind == 'site':
            s = next((s for s in f.spots_for(i, f.players[i]['region']) if s['id'] == value), None)
            return center(s['x'], s['y']) if s else [0, 0]
        return [0, 0]

    def test_a_step_aside_is_no_turn_of_the_head(self):
        """Whoever stops right at somebody is moved beside them, and still looks at them; two friends in one
        place keep looking where they looked."""
        for step in (1/30, STEP):
            f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], False, seed=1)
            who = f.life.residents[4]
            z = who.z
            for dx, dy in ((8, 12), (-10, 6), (0, 16)):
                at = [who.pos[0]+dx, who.pos[1]+dy]
                if not clear(at, z, f.walls(0, z)):
                    continue
                self.stand(f, 0, z, at, Random(1))
                f.players[1].update(region=z, pos=list(center(3, 3)))
                before = self.page.look(f, 0)
                for _ in range(int(2.4/step)):
                    f.tick(step)
                p = f.players[0]
                self.assertGreater(math.dist(p['pos'], at), 4)
                self.assertEqual(direction(who.pos[0]-p['pos'][0], who.pos[1]-p['pos'][1]), p['face'])
                self.assertEqual(before['sent'], self.page.look(f, 0)['sent'])

    def test_everywhere(self):
        rng, swaps, wrong, pressed, answered = Random(7), [], [], 0, 0
        for solo in (True, False):
            for z in range(len(MAPS)):
                f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], solo, seed=z)
                i = 0 if solo else z % 2
                done = listen(f, i)
                for at in self.places(f, z, rng, 4 if z < OUTDOORS else 2):
                    f.life.offset = rng.uniform(0, 24)*HOUR
                    self.stand(f, i, z, at, rng)
                    press, shown, was = rng.randrange(14, 36), None, None
                    for n in range(press+1):
                        f.tick(STEP)
                        if f.players[i]['region'] != z or f.panel[i]:
                            shown = None
                            break
                        if n % 2 and n != press:
                            continue
                        key = self.page.look(f, i)
                        now = aim(key['sent']) if key['sent'] else None
                        if shown and now and now != shown and not self.gone(f, i, shown, was):
                            swaps.append((z, solo, [round(v) for v in at], shown, now, round(n*STEP, 1)))
                        if now:
                            shown, was = now, self.where(f, i, now)
                    if not shown or not key['sent'] or key['held'] or key['primary'] != 'interact':
                        continue
                    f.tick(STEP)  # the way to the host takes a moment
                    done.clear()
                    pressed += 1
                    before = dict(f.harvest)
                    f.act(i, *key['sent'])
                    for _ in range(90):
                        if done or f.harvest != before or not f.walk_to[i]:
                            break
                        f.tick(STEP)
                    did = done[:1] or [('cell', k[1:]) for k in f.harvest if f.harvest[k] != before.get(k)]
                    answered += bool(did)
                    if did and did[0] != now:
                        wrong.append((z, solo, [round(v) for v in at], now, did))
        self.assertEqual([], wrong)
        self.assertEqual([], swaps)
        self.assertGreater(pressed, 100)
        self.assertGreater(answered, pressed*.6)


if __name__ == '__main__':
    unittest.main()
