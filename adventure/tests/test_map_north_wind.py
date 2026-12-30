"""The ground of North Wind Mountain: what the story, the people and the things to do there rely on."""
import json
import re
import subprocess
import unittest
from math import dist
from pathlib import Path

from activities import map_play
from activities.life import HOUR
from activities.map_play import HANDLERS, VIEWS
from activities.skills import OBSTACLES
from battle.encounter import member
from field.placing import length
from stories.north_data import MACHAMP, MUBO, TANG
from stories.north_folk import AFTER, PLACES, SUPPER
from test_north_story import make, put, run
from world import north_map as nm
from world.map_detail import footprint
from world.maps import north_wind as north
from world.regions import GATES, MAPS, PASSABLE, Z, cell, center, clear, route

WIND = Z('north_wind')
ROWS = MAPS[WIND]['rows']
WEB = Path(__file__).resolve().parents[1] / 'web/maps'
HOME_DOOR, WORKSHOP_DOOR = (41, 6), (39, 19)


def hour(f, h):
    f.life.offset += (h-f.life.hour(f.now)) % 24*HOUR


def walk(start, shut=()):
    seen, todo = {start}, [start]
    while todo:
        x, y = todo.pop()
        for q in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
            if q not in seen and q not in shut and ROWS[q[1]][q[0]] in PASSABLE:
                seen.add(q)
                todo.append(q)
    return seen


class Ground(unittest.TestCase):
    def test_the_plan_has_the_size_of_the_map(self):
        self.assertEqual(48, len(north.GROUND_PLAN))
        self.assertEqual({64}, {len(row) for row in north.GROUND_PLAN})

    def test_the_picture_of_the_gorge_lies_where_nobody_can_walk(self):
        """The page has its own table of the upper and lower rim, for it paints a curve."""
        text = (WEB / 'north_wind_gorge.js').read_text(encoding='utf-8')
        top, low = (json.loads(re.search(rf'export const {k} = (\[.*?\])', text)[1]) for k in ('TOP', 'LOW'))
        for n, (a, b) in enumerate(zip(top, low, strict=True)):
            rows = [y for y, row in enumerate(north.GROUND_PLAN) if row[6+n] in 'VB' and 5 < y < 16]
            self.assertEqual((a, b), (rows[0], rows[-1]), f'column {6+n}')

    def test_no_ground_is_cut_off(self):
        loose = {(x, y) for y, row in enumerate(ROWS) for x, k in enumerate(row) if k in PASSABLE}-walk((32, 24))
        self.assertEqual(set(), loose)

    def test_every_gate_and_door_can_be_reached_with_and_without_the_bridge(self):
        for shut in ((), nm.BRIDGE):
            seen = walk((32, 24), shut)
            for g in GATES[WIND]:
                self.assertIn((g['x'], g['y']), seen, (g['name'], bool(shut)))

    def test_the_way_over_the_cliff_is_long_and_the_bridge_is_short(self):
        def way(blocked):
            return len(route(center(*WORKSHOP_DOOR), center(*HOME_DOOR), WIND, True, blocked))
        self.assertGreater(way(nm.BRIDGE), 2.5*way(set()))

    def test_the_road_through_the_pass_opens_with_the_bridge(self):
        f, wood = make(False), Z('maple_wood')
        f.tide_story['active'] = True
        self.assertFalse(f.gate_open(WIND, wood))
        self.assertTrue(f.play_there(map_play.SPOTS['north_pass_shut']))
        f.flags[MACHAMP] = '1'
        self.assertTrue(f.gate_open(WIND, wood))
        self.assertFalse(f.play_there(map_play.SPOTS['north_pass_shut']))

    def test_things_to_do_can_be_reached_and_are_not_built_over(self):
        solid, seen = {c for kind, x, y, *_ in north.PROPS for c in footprint(kind, x, y)}, walk((32, 24))
        for p in north.PLAY:
            at = tuple(p['at'])
            self.assertIn(at, seen, p['id'])
            self.assertNotIn(at, solid, p['id'])

    def test_the_white_flower_can_be_seen_from_beside_it(self):
        self.assertTrue(any(clear(center(30+x, 37+y), WIND) for x, y in ((1, 0), (0, 1), (1, 1))))

    def test_every_page_file_of_the_map_loads_without_a_page(self):
        """terrain_worker.js reads them: no document and no window while they load."""
        out = subprocess.run(['node', '--input-type=module', '-e',
                              f"const m=(await import('file://{WEB}/north_wind.js')).default;"
                              "console.log(JSON.stringify([Object.keys(m.props),Object.keys(m.houses)]))"],
                             capture_output=True, text=True)
        self.assertEqual('', out.stderr)
        props, houses = json.loads(out.stdout)
        drawn = {kind for kind, *_ in north.PROPS}
        self.assertEqual(set(), {k for k in drawn if k.startswith('nw_')}-set(props))
        self.assertEqual({'north_shed', 'north_farm', 'north_forge', 'north_stall', 'north_home'}, set(houses))


class Yard(unittest.TestCase):
    def setUp(self):
        self.f = make(False, at=(38, 6))
        self.f.flags.update({'bridge': '1', 'north_choice': 'stay'})
        self.f.north_step = lambda: 'soup'

    def test_nine_at_the_table_and_nobody_on_top_of_another(self):
        seats = [cell_ for cell_, _ in SUPPER.values()]+[tuple(map(int, self.f.north_machamp()))]
        self.assertEqual(len(seats), len(set(seats)))
        for n, a in enumerate(seats):
            for b in seats[n+1:]:
                self.assertGreaterEqual(dist(center(*a), center(*b)), 24, (a, b))
        self.assertFalse(set(seats) & set(nm.TABLE))

    def test_the_way_to_the_door_the_bridge_and_the_wind_stays_open(self):
        shut = self.f.walls(0, WIND) | self.f.people_cells(WIND)
        for goal in (HOME_DOOR, (46, 6), (32, 14), (52, 5)):
            self.assertTrue(route(center(38, 6), center(*goal), WIND, True, shut), goal)

    def test_after_supper_they_do_not_stand_in_the_door(self):
        for (x, y), _ in [(q, 0) for q in AFTER.values()]:
            self.assertGreater(dist((x, y), HOME_DOOR), 1.5)


class Play(unittest.TestCase):
    def test_a_ride_ends_at_the_bunting_and_leaves_the_rider_free(self):
        for solo in (True, False):
            f = make(solo, at=(36, 27))
            s = map_play.SPOTS['north_sled']
            put(f, 0, *s['at'])
            put(f, 1, s['at'][0]-1, s['at'][1])
            HANDLERS['sled'](f, 0, s)
            row = {}
            VIEWS['sled'](f, row, s)
            self.assertEqual([0, 1], sorted(i for i, _ in row['riders']))
            run(f, 10)
            self.assertFalse(f.toys['north_sled'])
            self.assertGreater(f.players[0]['pos'][1], 38*24)
            self.assertTrue(clear(f.players[0]['pos'], WIND))

    def test_nobody_practises_until_late_in_the_morning(self):
        for at, late in ((10, False), (15, False), (19, True), (23, True), (3, True)):
            f = make(True, at=(14, 40))
            hour(f, at)
            put(f, 0, *map_play.SPOTS['north_logs']['at'])
            f.play_use(0, 'north_logs')
            self.assertIn('另一头还赖在雪里', str(f.notices[0]), at)
            self.assertEqual(late, '练到这么晚' in str(f.notices[0]), at)

    def test_a_push_on_the_stick_ends_a_ride(self):
        f = make(True, at=(36, 27))
        put(f, 0, *map_play.SPOTS['north_sled']['at'])
        HANDLERS['sled'](f, 0, map_play.SPOTS['north_sled'])
        run(f, .5)
        f.stop(0)
        run(f, .2)
        self.assertNotIn(0, f.toys['north_sled'])

    def test_the_cart_cannot_be_pushed_while_it_comes_back(self):
        f = make(True, at=(58, 19))
        s = map_play.SPOTS['north_cart']
        HANDLERS['cart'](f, 0, s)
        at = f.toys['north_cart']['at']
        run(f, 1)
        HANDLERS['cart'](f, 0, s)
        self.assertEqual(at, f.toys['north_cart']['at'])
        run(f, 7)
        HANDLERS['cart'](f, 0, s)
        self.assertGreater(f.toys['north_cart']['at'], at)

    def test_a_voice_is_heard_on_the_other_side_only(self):
        for y, hears in ((7, True), (16, False)):
            f = make(False, at=(25, 15))
            put(f, 1, 25, y)
            f.notices = [None, None]
            HANDLERS['echo'](f, 0, map_play.SPOTS['north_echo_s'])
            self.assertEqual(hears, '对岸' in str(f.notices[1]), y)


class Folk(unittest.TestCase):
    def test_nobody_stands_on_another_at_any_hour(self):
        for done in (False, True):
            f = make(False, at=(20, 24))
            if done:
                f.flags.update({'bridge': '1', 'north_choice': 'stay', 'north_told': 1})
                f.north_step = lambda: 'done'
            for h in range(24):
                hour(f, h)
                f.n_folk.clear()
                for key in PLACES:
                    f.north_folk_of(key)
                spots = [(k, x, y) for k, x, y, *_ in f.north_folk_view()]
                for n, a in enumerate(spots):
                    self.assertTrue(clear((a[1], a[2]), WIND), (h, a))
                    for b in spots[n+1:]:
                        self.assertGreater(dist(a[1:], b[1:]), 20, (done, h, a[0], b[0]))

    def test_the_two_wait_on_two_sides_until_there_is_a_bridge(self):
        f = make(False)
        f.n_folk.clear()
        self.assertGreater(f.north_folk_of(MUBO)['pos'][1], 14*24)
        self.assertLess(f.north_folk_of(TANG)['pos'][1], 9*24)
        self.assertNotIn(cell(center(*f.north_machamp())), nm.BRIDGE, MACHAMP)


class ComingOver(unittest.TestCase):
    def test_nobody_is_pulled_across_the_open_gorge(self):
        """Friends on the two sides are near each other as the crow flies and far on foot."""
        f = make(False, at=(32, 16))
        put(f, 1, 34, 8)
        before = list(f.players[1]['pos'])
        f.come_over(1) if hasattr(f, 'come_over') else None
        run(f, 2)
        self.assertLess(f.players[1]['pos'][1], 9*24)
        self.assertLess(dist(before, f.players[1]['pos']), 24*6)


class Door(unittest.TestCase):
    """Nobody answers from inside the barn while she and the sheep can be seen outside."""
    def test_who_answers(self):
        from activities import north_play
        for hour, inside in ((9, False), (15, False), (19, False), (23, True), (3, True)):
            f = make()
            f.flags.update({'north_step': 'done', 'north_choice': 'stay', 'north_told': 1, 'north_day': 0, 'bridge': '1'})
            f.life.offset += (hour-f.life.hour(f.now))*HOUR % (24*HOUR)
            f.n_folk.clear()
            said = []
            f.share = lambda i, text: said.append(text)
            for _ in range(3):
                north_play.knock(f, 0, dict(id='north_door'))
            self.assertEqual([north_play.INSIDE]*3 if inside else sorted(north_play.YARD), said if inside else sorted(said), hour)


class Aron(unittest.TestCase):
    def drawn(self, *rows):
        """The scale at which the page draws somebody who walks along (web/world.js)."""
        world = (WEB.parent/'world.js').read_text(encoding='utf-8')
        line = next(row for row in world.splitlines() if 'sprite(ids[escort[0]]' in row).strip().removeprefix('else ')
        code = """
const ids = {aron: 'aron', pup: 'pup'}, ex = 0, ey = 0, companion = {face: 0, moving: false, idlePhase: 0}, out = []
const sprite = (id, x, y, face, anim, scale) => out.push(scale)
for (const escort of %s) { %s }
console.log(JSON.stringify(out))""" % (json.dumps(rows), line)
        out = subprocess.run(['node', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-800:])
        return json.loads(out.stdout)

    def test_only_who_brings_a_size_is_drawn_in_it(self):
        self.assertEqual([.62, .62, 1.33], self.drawn(['pup', 0], ['pup', 1, None], ['aron', 1, 1.33]))

    def test_only_who_asks_for_it_walks_further_behind(self):
        """On the narrow paths the partner covered the lower half of the one behind it."""
        code = """
(await import('%s')).setCatalog({field: {tile: 24, forms: {}}, partners: []}, {})
const {trailCompanion, companions} = await import('%s'), rows = Array.from({length: 60}, () => '.'.repeat(12)), out = []
for (const escort of [['pup', 0], ['aron', 0, 1.33, 88]]) {
  for (let y = 200, k = 0; k < 200; k++, y += 4) {
    trailCompanion({map: {rows}, z: 0}, 'f0', 120, y, 0, -18, .033, {})
    trailCompanion({map: {rows}, z: 0}, 'escort0', 120, y, 0, 25, .033, {}, escort[3])
  }
  const [a, b] = ['f0', 'escort0'].map(k => companions.get(k).pos)
  out.push(Math.round(a[1] - b[1]))
  companions.clear()
}
console.log(JSON.stringify(out))""" % ((WEB.parent/'world/catalog.js').as_uri(), (WEB.parent/'world/motion.js').as_uri())
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-1500:])
        self.assertEqual([18, 44], json.loads(out.stdout))
        world = (WEB.parent/'world.js').read_text(encoding='utf-8')
        self.assertEqual(1, world.count("trailCompanion(R,'escort'+i,a,b,p.face,i?-25:25,dt,scene,escort[3])"))

    def test_the_arrow_of_the_nails_is_beside_who_has_the_turn(self):
        code = """
const {turnMark} = await import('%s'), at = [[700, 380], [740, 200]]
console.log(JSON.stringify([turnMark({turn: 0, studs: 0}, at), turnMark({turn: 1, studs: 1}, at), turnMark({turn: -1, studs: 1}, at), turnMark({turn: 1, studs: 1}, [at[0], null])]))""" % (WEB.parent/'maps/north_wind_air.js').as_uri()
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-800:])
        one, two, nobody, elsewhere = json.loads(out.stdout)
        # at their side, for above the head it was on the gauge or outside the picture
        for (x, y), (u, v, _, aside) in zip(((700, 380), (740, 200)), (one, two)):
            self.assertTrue(aside and x-60 < u < x-25 and y-40 < v < y, (u, v))
        self.assertEqual(3, len(nobody))
        self.assertEqual(3, len({one[2], two[2], nobody[2]}))
        self.assertEqual(nobody, elsewhere)

    def test_the_words_about_the_nest_lie_over_nobody(self):
        code = """
const {captionAt} = await import('%s'), view = {x: 600, y: 300, w: 640, h: 180}, out = []
for (const people of [[], [[920, 450]], [[920, 450], [925, 420]], [[920, 470], [980, 400]], [[640, 450]]]) out.push([people, captionAt(view, 90, people)])
console.log(JSON.stringify(out))""" % (WEB.parent/'maps/north_wind_air.js').as_uri()
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-800:])
        rows = json.loads(out.stdout)
        self.assertEqual([446, 446], [rows[0][1], rows[-1][1]])  # its usual height, also beside somebody
        for people, v in rows:
            self.assertGreater(v, 330)
            for x, y in people:
                self.assertFalse(abs(x-920) < 104 and y-48 < v+6 and y+6 > v-14, (people, v))

    def test_it_is_as_large_behind_a_trainer_as_at_the_pot(self):
        from PIL import Image
        import xml.etree.ElementTree as xml
        home = WEB.parents[2]/'assets/pokemon/aron'
        if not (home/'AnimData.xml').exists():
            self.skipTest('the pictures are not installed')
        idle = next(a for a in xml.parse(home/'AnimData.xml').getroot().iter('Anim') if a.findtext('Name') == 'Idle')
        a, b, c, d = Image.open(home/'Idle-Anim.png').convert('RGBA').crop((0, 0, int(idle.findtext('FrameWidth')), int(idle.findtext('FrameHeight')))).getbbox()
        homes = (WEB/'north_wind_homes.js').read_text(encoding='utf-8')
        self.assertEqual({'24'}, set(re.findall(r"mon\(art, ids, 'aron', [^)]*?, (\d+), t", homes)))
        self.assertAlmostEqual(24/max(c-a, d-b), 1.33, delta=.01)

    def test_every_page_and_every_language_takes_it_and_no_save_holds_it(self):
        f = make()
        f.solo = False
        f.flags['north_trail'] = 6
        for i in (0, 1):
            self.assertEqual([['aron', 0, 1.33, 88]], json.loads(json.dumps(f.trip_view(i)['escorts'])))
        self.assertNotIn('escorts', f.flags)


class Boulder(unittest.TestCase):
    """The gap at the end of the ice is one cell wide: the boulder goes into a niche beside it, where nobody stands
    before. It used to roll one cell south, into the gap itself, and over whoever came from there."""
    ROCK = next(o for o in OBSTACLES if o['id'] == 3)
    NORTH, SOUTH = (57, 34), (57, 36)

    def field(self, solo, *at):
        f = make(solo)
        for i, q in enumerate(at):
            put(f, i, *q)
        f.add_mon(0, dict(member('machop', 4, WIND)))
        f.add_mon(1, dict(member('machop', 4, WIND)))
        return f

    def far(self, a, b, walls):
        way = route(center(*a), center(*b), WIND, True, walls)
        self.assertTrue(way)
        return length(center(*a), way)

    def open_way(self, f):
        walls = f.walls(0, WIND)
        self.assertNotIn((57, 35), walls)
        for a, b in ((self.NORTH, self.SOUTH), (self.SOUTH, self.NORTH)):
            self.assertLess(self.far(a, b, walls), 60)
            put(f, 0, *a)
            for _ in range(60):
                f.act(0, 'axis', [0, 1 if b[1] > a[1] else -1])
                f.tick(.05)
            f.act(0, 'axis', [0, 0])
            self.assertGreaterEqual((cell(f.players[0]['pos'])[1]-b[1])*(b[1]-a[1]), 0, (a, b))

    def test_it_is_a_short_way(self):
        walls = make().walls(0, WIND)
        self.assertIn((57, 35), walls)
        self.assertGreater(self.far(self.NORTH, self.SOUTH, walls), 14*24)

    def test_from_both_sides_alone_and_for_two(self):
        for solo in (True, False):
            for me, friend in ((self.NORTH, (55, 33)), (self.SOUTH, (55, 37)), (self.NORTH, self.SOUTH), (self.SOUTH, self.NORTH)):
                with self.subTest(solo=solo, me=me, friend=friend):
                    f = self.field(solo, me, friend)
                    f.act(0, 'interact', {'skill': 3})
                    for _ in range(100):
                        f.tick(.05)
                    self.assertEqual((58, 35), f.pushed.get(3), f.notices[0])
                    for i, p in enumerate(f.players):
                        self.assertTrue(clear(p['pos'], WIND, f.walls(i, WIND)))
                        self.assertTrue(route(p['pos'], center(32, 20), WIND, True, f.walls(i, WIND)))
                    self.open_way(f)

    def test_a_save_in_which_it_lies_in_the_gap(self):
        f = self.field(False, self.SOUTH, self.NORTH)
        state = f.skill_state()
        state['pushed'] = [[3, [57, 36]]]
        f.load_skills(state)
        self.assertNotIn((57, 36), f.walls(0, WIND))
        self.open_way(f)


class Lit(unittest.TestCase):
    def test_the_snow_lamp_shines_until_the_next_day(self):
        f = make()
        f.flags['north_lamp'] = f'{f.life.day(f.now)}:4'
        self.assertNotIn('lit', f.trip_view(0)['north'])
        f.flags['north_lamp'] = f'{f.life.day(f.now)}:5'
        self.assertEqual(['north_lamp'], f.trip_view(0)['north']['lit'])
        f.life.offset += 24*HOUR
        self.assertNotIn('lit', f.trip_view(0)['north'])


if __name__ == '__main__':
    unittest.main()
