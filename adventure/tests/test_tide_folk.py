"""The people of Tide Town (stories/tide_people.py, tide_folk.py): twelve with work and a home of their
own, and nobody stands where the page hides them behind a house or a tall thing."""
import json
import shutil
import subprocess
import unittest
from math import dist
from pathlib import Path
from types import SimpleNamespace

import world.maps.tide_town as town
from activities import tide_play
from activities.life import HOUR, PEOPLE, STROLLS
from activities.map_play import SPOTS as PLAY
from field.spacing import quiet_cells, rest_spot
from field.together import IDLE
from rooms.session import Adventure
from stories import tide_folk, tide_people
from stories.tide_folk import FOLK, HIDDEN
from stories.tide_grill import COOK
from world.places import SPOTS
from world.regions import GATES, HOME, MAPS, TOWN, Z, cell, center, clear, route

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


class NobodyOverlaps(unittest.TestCase):
    def test_over_a_whole_day_nobody_stands_or_walks_in_somebody(self):
        """Standing never; two who meet on their way pass within two seconds."""
        for sky in (CLEAR, RAIN):
            f = world(sky=sky)
            f.start_weather = lambda: None
            for i, p in enumerate(f.players):
                p.update(region=TOWN, pos=center(27, 20+i))
            since = {}
            for n in range(int(HOUR*24/.25)):
                f.tick(.25)
                here = [r for r in f.life.residents if r.z == TOWN]
                touching = {(a.n, b.n) for i, a in enumerate(here) for b in here[i+1:]
                            if abs(a.pos[0]-b.pos[0]) < 14 and abs(a.pos[1]-b.pos[1]) < 22}
                since = {k: since.get(k, f.now) for k in touching}
                for k, at in since.items():
                    self.assertLess(f.now-at, 2, (k, f.life.hour(f.now), sky))


# Half width and height of what is tall, in pixels.
HOUSE = {'tide_light': (22, 190), 'gym_tide': (74, 140)}   # any other house: 66, 128
TALL = {
    'tide_home': (54, 102), 'tt_nets': (44, 46), 'tt_market': (44, 62), 'tt_grill': (32, 58),
    'tt_crane': (40, 108), 'tt_apple': (34, 72), 'tt_table': (34, 66), 'tt_well': (30, 56),
    'tt_cart': (30, 48), 'tt_shelter': (30, 58), 'tt_mast': (16, 74), 'tt_board': (30, 60),
    'tt_bell': (20, 66),
}


def pictures():
    """[kind, centre, foot, half width, height] of what is tall, in pixels, as the page draws it."""
    code = '''import map from '%s/maps/tide_town.js'
console.log(JSON.stringify([Object.keys(map.houses), Object.fromEntries(Object.entries(map.props).map(([k, p]) => [k, p.slice(0, 4)]))]))'''
    done = subprocess.run(['node', '--input-type=module', '-e', code % WEB.as_uri()], capture_output=True, text=True, timeout=30)
    if done.returncode:
        raise AssertionError(done.stderr)
    houses, props = json.loads(done.stdout)
    out = [(kind, x*24+12, y*24+12, *HOUSE.get(kind, (66, 128)))
           for x, y, kind in MAPS[TOWN]['buildings'] if kind in houses]
    for kind, x, y, *_ in town.PROPS:
        if kind in TALL:
            wide, _, left, above = props[kind]
            half, high = TALL[kind]
            assert high <= above, kind   # the table still fits the picture
            out.append((kind, x*24+12+wide/2-left, y*24+12, half, high))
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

    @unittest.skipUnless(shutil.which('node'), 'needs node')
    def test_the_painter_knows_what_they_wear(self):
        code = '''const { OUTFIT_LOOKS } = await import('%s/trainer_art.js'), { FOLK_LOOKS } = await import('%s/tide_folk_looks.js')
          const own = Object.keys(FOLK_LOOKS)
          console.log(JSON.stringify([own.length, own.filter(k => OUTFIT_LOOKS[k] !== FOLK_LOOKS[k])]))''' % (WEB.as_uri(), WEB.as_uri())
        done = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=30)
        count, lost = json.loads(done.stdout or done.stderr)
        self.assertGreaterEqual(count, len(FOLK))
        self.assertEqual([], lost)

    def test_everybody_can_reach_every_place(self):
        for who, spot in places().items():
            with self.subTest(who=who):
                self.assertTrue(clear(center(*spot), TOWN))
                self.assertTrue(spot == (29, 26) or route(center(29, 26), center(*spot), TOWN, travel=True))

    def test_the_first_wild_partners_have_room_to_run(self):
        # They stand on the grass closest to the square (population.py), and nobody lives there.
        starts = sorted((m['home'] for m in world().local[TOWN].values()), key=lambda home: dist(home, HOME))[:3]
        for home in starts:
            self.assertNotIn(cell(home), quiet_cells(TOWN))
            for who, spot in places().items():
                self.assertGreater(dist(home, center(*spot)), 48, (home, who))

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
                        self.assertIn(p.z, (TOWN, p.folk.room))
                        self.assertTrue(p.z != TOWN or p.act(f))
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
        for k in range(80*HOUR):  # until midnight, with a shower
            f.now += .1
            f.sky = RAIN if 900 < k < 1500 else CLEAR
            for p in folk(f):
                p.step(f, .1, False)
                z, pos = last[p.n]
                self.assertTrue(clear(p.pos, TOWN if p.z == HIDDEN else p.z), (p.folk.name, cell(p.pos)))
                if p.z == z:
                    self.assertLessEqual(((p.pos[0]-pos[0])**2+(p.pos[1]-pos[1])**2)**.5, 8, p.folk.name)
                elif p.z not in (TOWN, HIDDEN):  # in at the door of the room
                    self.assertLessEqual(dist(p.pos, center(*(GATES[p.z][0][k] for k in 'xy'))), 8, p.folk.name)
                else:  # through their own door
                    self.assertLessEqual(((p.pos[0]-homes[p.n][0])**2+(p.pos[1]-homes[p.n][1])**2)**.5, 8, p.folk.name)
                last[p.n] = p.z, tuple(p.pos)
        self.assertEqual(['老帆'], [p.folk.name for p in folk(f) if p.z == TOWN])

    def test_the_boat_builder_comes_home_and_leaves_through_his_door(self):
        f, room = world(20), Z('room.boat_home')
        self.assertEqual({'刨子叔': room}, {p.folk.name: p.folk.room for p in folk(f) if p.folk.room != HIDDEN})
        dowell = next(p for p in folk(f) if p.folk.name == '刨子叔')
        self.assertEqual(TOWN, dowell.z)
        f.players[0].update(region=room, pos=center(7, 8))  # somebody waits for him inside
        run(f, 3.5*HOUR)
        self.assertEqual((room, tuple(center(5, 6))), (dowell.z, tuple(dowell.pos)))
        self.assertIn('刨子叔', [row[1] for row in f.life.view(f, 0)['people']])
        self.assertTrue(dowell.words(f, 0))
        f.life.offset = 6.9*HOUR-f.now
        seen = set()
        for _ in range(270):
            run(f, .5)
            seen.add((dowell.z, cell(dowell.pos)))
        self.assertEqual(TOWN, dowell.z)
        self.assertGreater(len({at for z, at in seen if z == room}), 2)  # he is seen on his way out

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
        run(f, 1.5*HOUR)
        self.assertFalse(any(p.waypoints for p in folk(f)))
        f.life.offset += 12*HOUR
        run(f, .3*HOUR)
        self.assertLessEqual(sum(p.z == TOWN for p in folk(f)), 2)


def does(f, name):
    return (tide_folk.acts(f, TOWN).get(name) or [None])[0]


class Hands(unittest.TestCase):
    """What they hold goes with the fire, the paint, the sky and the others."""

    def test_skewers_only_from_a_burning_grill(self):
        f = world(18.5)
        eaters = [next(p for p in folk(f) if p.folk.name == name) for name in ('阿夯', '刨子叔')]
        def eating():
            for p in eaters:
                line = p.words(f, 0)
                held = does(f, p.folk.name)
                self.assertIn(held, ('skewer', 'hungry'))
                self.assertNotIn('没着' if held == 'skewer' else '来一串', line)
            return [does(f, p.folk.name) == 'skewer' for p in eaters]
        self.assertEqual([False]*2, eating())
        scene = f.egg_scene = dict(egg=SimpleNamespace(id='skewers'), props={})
        for state in ('cold', 'raw', 'first', 'ash', 'blaze'):
            scene['props'] = dict(grill=state)
            self.assertEqual([False]*2, eating(), state)
        f.egg_props['skewers.grill'] = ['lit', None]  # from the mark on, while the ash still smokes
        scene['props'] = dict(grill='ash')
        self.assertEqual([False]*2, eating())
        f.egg_scene = None
        self.assertEqual([True]*2, eating())

    def test_no_tool_on_wet_paint(self):
        f = world(10)
        today = f.life.day(f.now)
        def seen():
            out = set()
            f.life.offset = 10*HOUR-f.now
            for _ in range(60):
                run(f, 1)
                out.add(does(f, '刨子叔'))
            return out-{None}
        self.assertEqual({'hammer', 'plane'}, seen())
        f.flags['tide_paint'] = f'{today}:01'
        self.assertEqual({'hammer'}, seen())
        f.flags['tide_paint'] = f'{today}:{"01"*4}'
        self.assertEqual({'look'}, seen())
        f.life.offset = 10*HOUR-f.now
        run(f, 1)
        boat = folk(f)[-1]
        said = [boat.words(f, 0) for _ in range(6)]
        self.assertIn('漆还没干', said[0])
        self.assertNotIn('还差层漆', str(said))

    def test_the_captain_hears_the_tune_only_while_it_is_played(self):
        f = world(16)
        run(f, 3)
        captain = next(p for p in folk(f) if p.folk.name == '绒爷爷')
        heard = 0
        for _ in range(200):
            run(f, HOUR/50)
            if any('阿笺吹的这首' in captain.words(f, 0) for _ in captain.folk.lines):
                heard += 1
                self.assertEqual('harmonica', does(f, '阿笺'))
        self.assertGreater(heard, 10)

    def test_no_music_outside_on_a_rainy_night(self):
        self.assertEqual('harmonica', does(world(22.2), '阿笺'))
        self.assertIsNone(does(world(22.2, RAIN), '阿笺'))
        self.assertEqual('lantern', does(world(22.2, RAIN), '老帆'))

    def test_every_gesture_can_be_drawn(self):
        source = (WEB/'tide_folk.js').read_text(encoding='utf-8')
        kinds = {spot[2] for p in FOLK for row in p.rounds.values() for spot in row if spot} | {'carry', 'hungry'}
        for kind in kinds-{'look'}:
            self.assertIn(f"case '{kind}'", source)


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

    def test_the_ferry_sails_in_every_weather_and_at_every_hour(self):
        for key, said in self.at_the_landing(is_open=True):
            for stop in ('不开船', '最后一班', '靠岸了', '等雨停', '等浪', '停航', '明早', '在修', '修好', '没开成'):
                self.assertNotIn(stop, str(said), key)
            self.assertNotIn('boat', said)

    def test_until_its_road_opens_everything_at_the_landing_says_why_the_ferry_waits(self):
        for key, said in self.at_the_landing(is_open=False):
            for go in ('照开。', '船照样开', '人齐就开', '上来吧'):
                self.assertNotIn(go, str(said), key)
            for who in ('skipper', 'shelter', 'boat'):
                self.assertIn('对岸的码头', said[who][0], (key, who))  # already in the first line

    def at_the_landing(self, is_open):
        """What the skipper, the shelter and the ferry say at every hour and in every weather."""
        for solo in (True, False):
            for hour in (0, 3, 6, 8, 12, 17, 18.5, 20, 21, 23):
                for sky in (CLEAR, '薄雾', RAIN, '雷雨'):
                    f = world(hour, sky, solo)
                    f.tide_story['active'] = True
                    if is_open:  # as in every save that has been there
                        f.visited[0] = [*f.visited[0], Z('shipwreck_bay')]
                    self.assertEqual(is_open, f.gate_open(TOWN, Z('shipwreck_bay')))
                    skipper, said = next(p for p in folk(f) if p.folk.name == '老帆'), {}
                    said['skipper'] = [skipper.words(f, 0) for _ in skipper.folk.lines]
                    for name, key in (('shelter', 'tide_ferry'), ('boat', 'tide_ferry_shut')):
                        f.players[0]['pos'] = center(*PLAY[key]['at'])
                        f.notices[0], f.rest = None, [None, None]
                        self.assertEqual(name == 'shelter' or not is_open,
                                         key in {r['id'] for r in f.view(0)['play']})
                        f.play_use(0, key)
                        if f.notices[0]:
                            said[name] = [f.notices[0][1]]
                    yield (solo, hour, sky), said

    def test_news_moves_behind_the_everyday_lines_after_two_days(self):
        news = {line for p in FOLK for key, line in p.lines if key in tide_people.NEWS}
        self.assertGreater(len(news), 5)
        for days, first in ((0, True), (1, True), (2, False), (30, False)):
            f = world(10)
            f.life.offset += 40*24*HOUR
            f.tide_story.update(active=True, accepted=True, heard=True, choice=['give', 'give'],
                                since=f.life.day(f.now)-days, letters=dict(day=1, shown=True, told=True))
            f.flags['tide_photo'] = 'x'
            f.seen[0]['tide'] = '胜利'
            told = 0
            for p in folk(f):
                said = [p.words(f, 0) for _ in p.folk.lines]
                if news & set(said):
                    told += 1
                    self.assertEqual(first, said[0] in news, (p.folk.name, days, said))
            self.assertGreaterEqual(told, 4 if days == 0 else 5)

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
            f.now += IDLE  # the friend stands there with nothing to do (together.beside_chat)
            f.life.speak(f, 0, n, False)
            self.assertTrue(f.life.talk[1] or f.notices[1], n)
            first = f.life.talk[0]['text']
            f.life.talk = [None, None]
            f.life.speak(f, 1, n, False)
            self.assertNotEqual(first, f.life.talk[1]['text'], n)
            f.life.talk = [None, None]

    def test_maizi_gives_a_bun_from_noon_until_she_closes(self):
        for hour, gives in ((9, False), (12.5, True), (15, True), (17.5, True)):
            f = world(hour)
            f.life.bags[0]['bread'] = 0
            f.players[0]['pos'] = list(f.life.residents[3].pos)
            f.life.speak(f, 0, 3, False)
            self.assertEqual(int(gives), f.life.bags[0]['bread'], hour)
            f.life.talk = [None, None]
            f.life.speak(f, 0, 3, False)
            self.assertEqual(int(gives), f.life.bags[0]['bread'], 'once a day')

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
