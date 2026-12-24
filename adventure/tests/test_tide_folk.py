"""The people of Tide Town (stories/tide_people.py, tide_folk.py): twelve with work and a home of their
own, and nobody stands where the page hides them behind a house or a tall thing."""
import json
import shutil
import subprocess
import unittest
from math import dist
from pathlib import Path

import world.maps.tide_town as town
from activities import tide_play
from activities.life import HOUR, PEOPLE, STROLLS
from field.spacing import rest_spot
from rooms.session import Adventure
from stories import tide_folk, tide_people
from stories.tide_folk import FOLK, HIDDEN
from stories.tide_grill import COOK
from world.places import SPOTS
from world.regions import GATES, HOME, MAPS, TOWN, cell, center, clear, route

WEB = Path(__file__).parents[1]/'web'
FIRST = len(PEOPLE)
RAIN, CLEAR = '小雨', '晴'


def places():
    """Every place where one of them stops: {(name, when): (column, row)}."""
    out = {}
    for n in range(5):
        out[PEOPLE[n][0], 'post'] = rest_spot(*PEOPLE[n][3])
        out[PEOPLE[n][0], 'stroll'] = rest_spot(TOWN, *STROLLS[n])
        if len(late := tide_people.LATE.get(n, ())) == 2:
            out[PEOPLE[n][0], 'late'] = late
    for person in FOLK:
        for part, row in person.rounds.items():
            for k, spot in enumerate(row):
                if spot:
                    out[person.name, part, k] = spot[:2]
    out['摊主', 'stall'] = (SPOTS[COOK]['x'], SPOTS[COOK]['y'])
    return out


def pictures():
    """[kind, centre, foot, half width, height] of what is tall, in pixels, as the page draws it."""
    code = '''import map from '%s/maps/tide_town.js'
console.log(JSON.stringify({
  houses: Object.fromEntries(Object.entries(map.houses).map(([k, h]) => [k, h.tall.slice(0, 2)])),
  tall: Object.fromEntries(Object.entries(map.tall).map(([k, t]) => [k, [...t, map.props[k] ? map.props[k][0] / 2 - map.props[k][2] : 0]]))}))'''
    done = subprocess.run(['node', '--input-type=module', '-e', code % WEB.as_uri()], capture_output=True, text=True, timeout=30)
    if done.returncode:
        raise AssertionError(done.stderr)
    got = json.loads(done.stdout)
    out = [(kind, x*24+12, y*24+12, *got['houses'][kind]) for x, y, kind in MAPS[TOWN]['buildings']]
    for kind, x, y, *_ in town.PROPS:
        if kind in got['tall']:
            half, high, mid = got['tall'][kind]
            out.append((kind, x*24+12+mid, y*24+12, half, high))
    # The signs at the roads out of town.
    out += [('sign', g['x']*24+12, g['y']*24+12, 28, 46) for g in GATES[TOWN] if g['kind'] == 'gate']
    return out


def world(hour=9, sky=CLEAR, solo=True):
    game = Adventure()
    game.solo = solo
    game.open_picker()
    game.choose(0, [0])
    if not solo:
        game.choose(1, [1])
    f = game.field
    for i in range(2):  # without the letters of the first day
        f.panel[i] = None
    f.tide_story['active'] = False
    f.life.offset = hour*HOUR-f.now
    f.sky = sky
    f.life.gather(f.now, f.life.night(f.now), sky)
    for p in f.players:
        p.update(region=TOWN, pos=center(30, 24))
    return f


def folk(f):
    return f.life.residents[FIRST:]


def run(f, seconds, sky=None, dt=.1):
    """Only the residents, on a clock of their own."""
    for _ in range(round(seconds/dt)):
        f.now += dt
        if sky:
            f.sky = sky
        for person in folk(f):
            person.step(f, dt, False)


class Seen(unittest.TestCase):
    @unittest.skipUnless(shutil.which('node'), 'needs node')
    def test_nobody_stands_behind_a_house_or_a_tall_thing(self):
        things = pictures()
        self.assertGreater(len(things), 20)
        bad = []
        for who, (x, y) in places().items():
            u, v = x*24+12, y*24+12
            for kind, mid, foot, half, high in things:
                if foot <= v or abs(u-mid) >= half:
                    continue
                hidden = min(v, foot)-max(v-30, foot-high)
                if hidden >= 8:
                    bad.append((who, (x, y), kind, hidden))
        self.assertEqual([], bad)

    def test_everybody_can_reach_every_place(self):
        for who, spot in places().items():
            with self.subTest(who=who):
                self.assertTrue(clear(center(*spot), TOWN))
                self.assertTrue(spot == (29, 26) or route(center(29, 26), center(*spot), TOWN, travel=True))

    def test_the_first_wild_partners_have_room_to_run(self):
        starts = [m['home'] for m in world().local[TOWN].values() if dist(m['home'], HOME) < 80]
        self.assertEqual(3, len(starts))
        for home in starts:
            south = home[1] > HOME[1]  # this one flees across the square
            for who, spot in places().items():
                self.assertGreater(dist(home, center(*spot)), 62 if south else 48, (home, who))

    def test_two_people_never_share_a_place(self):
        for part in ('day', 'evening', 'night', 'rain'):
            taken = {}
            for (name, when, *_), spot in places().items():
                if when in (part, 'post', 'stall') or when == 'late' and part == 'evening':
                    self.assertIn(taken.setdefault(tuple(spot), name), (name,), (part, spot))


class Days(unittest.TestCase):
    def test_every_hour_and_weather_finds_them_at_work_or_at_home(self):
        f = world()
        for hour in range(24):
            for sky in (CLEAR, RAIN, '雷雨'):
                f.sky, f.life.offset = sky, hour*HOUR-f.now
                f.life.gather(f.now, f.life.night(f.now), sky)
                out = [p for p in folk(f) if p.z == TOWN]
                for p in folk(f):
                    with self.subTest(hour=hour, sky=sky, who=p.folk.name):
                        self.assertIn(p.z, (TOWN, HIDDEN))
                        self.assertTrue(p.z == HIDDEN or p.act())
                        self.assertTrue(p.words(f, 0))
                if 9 <= hour < 20:
                    self.assertEqual(len(FOLK), len(out), hour)
                elif not 7 <= hour < 22:
                    self.assertLessEqual(len(out), 2, hour)
                if hour < 7:
                    self.assertEqual(['老帆'], [p.folk.name for p in out])

    def test_they_walk_and_never_jump_while_somebody_watches(self):
        f = world(16)
        last = {p.n: (p.z, tuple(p.pos)) for p in folk(f)}
        homes = {p.n: center(*p.folk.home) for p in folk(f)}
        for k in range(1600):  # until midnight, with a shower
            f.now += .1
            f.sky = RAIN if 300 < k < 500 else CLEAR
            for p in folk(f):
                p.step(f, .1, False)
                z, pos = last[p.n]
                self.assertTrue(clear(p.pos, TOWN), (p.folk.name, cell(p.pos)))
                if p.z == z:
                    self.assertLessEqual(((p.pos[0]-pos[0])**2+(p.pos[1]-pos[1])**2)**.5, 8, p.folk.name)
                else:  # through their own door
                    self.assertLessEqual(((p.pos[0]-homes[p.n][0])**2+(p.pos[1]-homes[p.n][1])**2)**.5, 8, p.folk.name)
                last[p.n] = p.z, tuple(p.pos)
        self.assertEqual(['老帆'], [p.folk.name for p in folk(f) if p.z == TOWN])

    def test_somebody_asked_waits(self):
        f = world(9)
        run(f, 4)
        moving = next(p for p in folk(f) if p.moving)
        pos = tuple(moving.pos)
        for _ in range(20):
            f.now += .1
            moving.step(f, .1, True)
        self.assertEqual(pos, tuple(moving.pos))

    def test_an_empty_town_costs_no_walking(self):
        f = world(9)
        for p in f.players:
            p['region'] = MAPS and next(z for z in range(len(MAPS)) if z != TOWN)
        run(f, 30)
        self.assertFalse(any(p.waypoints for p in folk(f)))
        f.life.offset += 12*HOUR
        run(f, 6)
        self.assertLessEqual(sum(p.z == TOWN for p in folk(f)), 2)


class Talk(unittest.TestCase):
    def test_each_has_a_voice_and_knows_somebody(self):
        known = {p.name for p in FOLK} | {row[0] for row in PEOPLE[:5]} | {'电龙', '海音', '老乔', '妈妈', '我姐'}
        texts = [line for p in FOLK for _, line in p.lines]
        self.assertEqual(len(texts), len(set(texts)))
        for p in FOLK:
            others = known-{p.name}
            self.assertTrue(any(name in line for _, line in p.lines for name in others), p.name)
            self.assertGreaterEqual(sum(not key for key, _ in p.lines), 2, p.name)

    def test_never_the_same_line_twice_in_a_row_and_only_what_is_true(self):
        for hour in (9, 17, 22):
            for sky in (CLEAR, RAIN):
                f = world(hour, sky, solo=False)
                for p in folk(f):
                    said = [p.words(f, 0) for _ in range(9)]
                    self.assertTrue(all(a != b for a, b in zip(said, said[1:])), said)
                    old = {line for key, line in p.folk.lines if key in ('give', 'slept', 'heard', 'photo', 'letters', 'badge', 'feast')}
                    self.assertFalse(old & set(said), 'nothing has happened yet')

    def test_talking_opens_no_shop_whatever_the_number(self):
        f = world(9)
        for p in folk(f):
            f.life.speak(f, 0, p.n, False)
            got = f.life.talk[0]
            self.assertEqual((p.folk.name, None, None), (got['name'], got['offers'], got['shop_name']))
            f.life.talk[0] = None
        self.assertTrue(all(not row[5] for row in f.life.view(f, 0)['people'] if row[0] >= FIRST))

    def test_walking_up_and_asking_works_for_all(self):
        for k in range(len(FOLK)):
            f = world(10)
            p = folk(f)[k]
            x, y = cell(p.pos)
            f.players[0]['pos'] = center(*next((x+a, y+b) for a, b in ((0, 1), (1, 0), (-1, 0), (0, -1)) if clear(center(x+a, y+b), TOWN)))
            f.act(0, 'interact', dict(talk=p.n))
            for _ in range(60):
                f.tick(.075)
                if f.life.talk[0]:
                    break
            self.assertEqual(p.folk.name, (f.life.talk[0] or {}).get('name'))

    def test_the_friend_beside_is_not_stopped_twice_by_the_same_person(self):
        f = world(9, solo=False)
        p = folk(f)[0]
        for q in f.players:
            q['pos'] = list(p.pos)
        f.life.speak(f, 0, p.n, False)
        f.life.talk[1] = None
        f.life.speak(f, 0, p.n, False)
        self.assertIsNone(f.life.talk[1])

    def test_the_friend_who_has_just_heard_it_gets_another_line(self):
        f = world(9, solo=False)
        for n in (0, 3, *(p.n for p in folk(f))):
            for q in f.players:
                q['pos'] = list(f.life.residents[n].pos)
            f.life.speak(f, 0, n, False)
            first = f.life.talk[0]['text']
            f.life.talk = [None, None]
            f.life.speak(f, 1, n, False)
            self.assertNotEqual(first, f.life.talk[1]['text'], n)
            f.life.talk = [None, None]

    def test_the_scale_names_the_fishmonger_only_beside_her(self):
        self.assertTrue(tide_folk.stall_open(world(10)))
        self.assertFalse(tide_folk.stall_open(world(23)))
        for hour, lines in ((10, tide_play.WATCHED), (23, tide_play.WEIGHTS)):
            f, said = world(hour), []
            f.share = lambda i, text, *rest: said.append(str(text))
            f.players[0]['lead'] = 'snorlax'
            tide_play.weigh(f, 0, dict(id='tide_scale', z=TOWN, x=34, y=33))
            self.assertIn(lines[2].split('}')[1], said[0])


if __name__ == '__main__':
    unittest.main()
