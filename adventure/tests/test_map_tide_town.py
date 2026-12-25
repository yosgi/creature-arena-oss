"""Tide Town: the drawing and the ground agree, the things to do there work for one and for two,
and what they paint or throw is told to the client.
"""
import json
import shutil
import subprocess
import unittest
from math import dist
from pathlib import Path
from unittest.mock import patch

from activities import elbow_room, map_play, tide_play
from activities.life import HOUR, PATIENCE, PEOPLE, STROLLS, give_way, go
from activities.map_play import SPOTS as PLAY
from field.spacing import rest_spot, stroll_route
from stories import tide_folk
from test_map_detail import Playing as Base
from world import map_detail, seas
from world.maps import tide_town as town
from world.places import SPOTS
from world.regions import GATES, MAPS, PASSABLE, TOWN, cell, center, clear, route

ROWS = MAPS[TOWN]['rows']


class Ground(unittest.TestCase):
    def test_drawing_has_the_size_of_a_map_and_known_letters(self):
        self.assertEqual({64}, {len(r) for r in town.GROUND_PLAN})
        self.assertEqual(48, len(town.GROUND_PLAN))
        self.assertLessEqual(set(''.join(town.GROUND_PLAN)), set(town.LAND) | set('.,~+TR'))

    def test_walls_cliffs_and_the_channel_hold_and_streets_are_open(self):
        taken = {c for kind, x, y, *_ in town.PROPS for c in town.footprint(kind, x, y)}
        taken |= {(x+n, y) for x, y, count in town.FENCES for n in range(count)}
        for y, line in enumerate(town.GROUND_PLAN):
            for x, letter in enumerate(line):
                if letter in 'WKgvV':
                    self.assertEqual('#', ROWS[y][x], (x, y))
                elif letter in 'cdqtpSB' and (x, y) not in taken and ROWS[y][x] != '#':
                    self.assertIn(ROWS[y][x], PASSABLE, (x, y))

    def test_mounts_swim_around_moored_boats(self):
        for u, v, w, h in seas.MOORED['tide_town']:
            self.assertFalse(seas.floats(TOWN, (u, v)))
            self.assertTrue(seas.floats(TOWN, (u, v+h+2)), (u, v))
        # Nobody can get on in the basin behind the ferry, which has no way out.
        self.assertFalse([(x, y) for x in range(860, 1000, 6) for y in range(864, 970, 6)
                          if seas.floats(TOWN, (x, y))])

    def test_every_door_and_exit_can_be_walked_to_from_the_square(self):
        for g in GATES[TOWN]:
            self.assertTrue(route(center(32, 24), center(g['x'], g['y']), TOWN, travel=True), g['name'])

    def test_nothing_stands_between_ampharos_and_the_sea(self):
        s = SPOTS['lamplight']
        below = [ROWS[y][s['x']] for y in range(s['y']+1, 46)]
        self.assertNotIn('T', below)
        self.assertNotIn('F', below)
        self.assertIn('~', below)
        solid = {c for kind, x, y, *_ in town.PROPS for c in map_detail.footprint(kind, x, y)}
        self.assertFalse([c for c in solid if c[1] > s['y'] and abs(c[0]-s['x']) < 4 and c[1] < 41])
        for dx in (-2, -1, 1, 2):  # room for two on either side
            self.assertTrue(clear(center(s['x']+dx, s['y']), TOWN), dx)

    def test_the_lighthouse_stands_close_to_ampharos(self):
        door = next(g for g in GATES[TOWN] if g['name'] == '旧灯塔')
        way = route(center(SPOTS['lamplight']['x']-1, SPOTS['lamplight']['y']), center(door['x'], door['y']), TOWN, travel=True)
        self.assertLessEqual(len(way), 9)


class Aside(unittest.TestCase):
    """Residents go round Ampharos and the two trainers."""
    solo, setUp, hour = False, Base.setUp, Base.hour

    def walk(self, person, seconds=60):
        """How near somebody comes to the two while they walk."""
        f, near = self.f, 999
        for _ in range(int(seconds/.075)):
            f.now += .075
            f.life.tick(f, .075)
            if person.moving:
                near = min(near, *(dist(person.pos, p['pos']) for p in f.players))
        return near

    def test_nobody_walks_through_the_two_or_between_them(self):
        f = self.f
        self.hour(10)
        walked = 0
        for person in f.life.residents[:len(PEOPLE)]:
            if person.z != TOWN:
                continue
            for goal in (STROLLS[person.n], PEOPLE[person.n][3][1:]):
                person.walk(*goal)
                way = [person.pos, *person.waypoints[::-1]]
                if len(way) < 2 or dist(way[0], way[-1]) < 6*24:
                    person.pos, person.waypoints = center(*rest_spot(TOWN, *goal)), []
                    continue
                x, y = cell([(way[0][k]+way[1][k])/2 for k in (0, 1)] if len(way) == 2 else way[len(way)//2])
                pair = next((q for q in (((x, y), (x+1, y)), ((x, y), (x, y+1))) if all(clear(center(*c), TOWN) for c in q)), None)
                if not pair:
                    continue
                if not route(person.pos, center(*goal), TOWN, travel=True, blocked=set(pair)):
                    continue  # the two fill a stair from side to side: he waits, and then has to pass (life.PATIENCE)
                for p, c in zip(f.players, pair):
                    p.update(region=TOWN, pos=center(*c), moving=False)
                near = self.walk(person)
                walked += near < 999
                self.assertGreater(near, 14, (person.shown[0], goal, pair))
        self.assertGreater(walked, 2)

    def covers(self, person, i=0):
        """Whether somebody is drawn over trainer i, who is busy."""
        place = elbow_room.place_of(self.f, i)
        return bool(place and person.z == place[0]
                    and abs(person.pos[0]-place[1]) < 16 and -4 < person.pos[1]-place[2] < 28)

    def watch(self, person, seconds, keep=lambda: None):
        """(seconds in front of somebody busy, how often they set out)."""
        f, bad, starts, was = self.f, 0, 0, person.moving
        for _ in range(int(seconds/.05)):
            keep()
            f.now += .05
            f.life.tick(f, .05)
            bad += .05*any(self.covers(person, i) for i in (0, 1))
            starts += person.moving and not was
            was = person.moving
        return bad, starts

    def sit(self, key='tide_seat', i=0):
        s = PLAY[key]
        self.f.stop(i)
        self.f.players[i].update(region=TOWN, pos=center(*s['at']), moving=False)
        self.f.play_use(i, key)
        return s

    def test_whoever_stands_before_a_seat_steps_aside_once_and_comes_back(self):
        f = self.f
        self.hour(10)
        seats = [key for key, s in PLAY.items() if s['z'] == TOWN and s['do'] == 'seat']
        self.assertGreater(len(seats), 3)
        fisher = tide_folk.of(f)[0]
        for key in seats:
            with self.subTest(key):
                f.rest = [None, None]
                f.players[1].update(region=TOWN, pos=center(3, 14))
                s = PLAY[key]
                spot = center(*s['at'])
                fisher.z, fisher.pos, fisher.waypoints, fisher.next = TOWN, list(spot), [], f.now+999
                fisher.direction, fisher.aside, f.life.engaged = 4, None, [None, None]
                self.sit(key)
                bad, starts = self.watch(fisher, 12)
                self.assertLess(bad, 3)
                self.assertLessEqual(starts, 1, 'no going to and fro')
                self.assertFalse(self.covers(fisher))
                away = fisher.aside
                f.play_stand(0)
                f.players[0].update(pos=center(3, 15))
                self.watch(fisher, 12)
                if away:
                    self.assertEqual((list(spot), 4, None), (list(fisher.pos), fisher.direction, fisher.aside))

    def test_whoever_stands_before_an_angler_steps_aside(self):
        f = self.f
        self.hour(10)
        fisher = tide_folk.of(f)[0]
        fisher.z, fisher.pos, fisher.waypoints, fisher.next = TOWN, list(center(35, 38)), [], f.now+999
        f.players[0].update(region=TOWN, pos=center(35, 37), moving=False)
        f.players[1].update(region=TOWN, pos=center(3, 14))
        self.assertIsNone(elbow_room.place_of(f, 0))
        f.life.cast(f, 0, TOWN, 36, 37)
        self.assertTrue(elbow_room.place_of(f, 0))
        self.watch(fisher, 3)
        self.assertFalse(self.covers(fisher))

    def test_the_fishmonger_makes_room_at_the_scale(self):
        f = self.f
        self.hour(10)
        fisher = tide_folk.of(f)[0]
        home = center(33, 33)
        fisher.z, fisher.pos, fisher.waypoints, fisher.next = TOWN, list(home), [], f.now+999
        self.sit('tide_scale')
        bad, starts = self.watch(fisher, 1.7)
        self.assertLess(bad, 1.5)
        self.assertGreater(dist(fisher.pos, f.players[0]['pos']), 20)
        self.assertIsNone(fisher.act(f), 'no work beside her place')
        for _ in range(3):  # weighing again and again
            self.sit('tide_scale')
            starts += self.watch(fisher, 3)[1]
        self.assertLessEqual(starts, 1)
        f.players[0]['pos'] = center(30, 30)
        self.watch(fisher, 8)
        self.assertEqual(list(home), list(fisher.pos))

    def test_nobody_walks_or_stops_before_somebody_who_sits(self):
        f = self.f
        self.hour(10)
        x, y = self.sit('tide_table')['at']
        qiao = f.life.residents[4]
        for a, b in (((x-3, y), (x+4, y)), ((x+4, y), (x-3, y)), ((x-3, y+1), (x, y)), ((x+4, y), (x-1, y))):
            with self.subTest(goal=b):
                qiao.z, qiao.pos, qiao.waits, qiao.aside = TOWN, center(*a), None, None
                way = route(qiao.pos, center(*b), TOWN, travel=True)
                self.assertTrue(way, (a, b))
                qiao.waypoints = way
                with patch('stories.tide_people.place'):
                    bad, starts = self.watch(qiao, 14, lambda: setattr(qiao, 'next', f.now+99))
                self.assertLess(bad, .3)
                self.assertLessEqual(starts, 2)

    def test_whoever_is_spoken_to_stays(self):
        f = self.f
        self.hour(10)
        self.sit()
        qiao = f.life.residents[4]
        qiao.z, qiao.pos, qiao.waypoints = TOWN, center(*PLAY['tide_seat']['at']), []
        f.life.talk[1] = dict(n=4, counter=False, text='', id=1)
        self.assertEqual(0, self.watch(qiao, 3)[1])

    def test_one_who_cannot_pass_waits_a_little_and_goes_on(self):
        f = self.f
        person = f.life.residents[4]
        person.z, person.pos, person.waypoints = TOWN, center(28, 29), [center(32, 29)]
        with patch('activities.life.route', return_value=[]):
            for p, c in zip(f.players, ((30, 29), (30, 30))):
                p.update(region=TOWN, pos=center(*c), moving=False)
            self.assertTrue(give_way(f, person))
            f.now += PATIENCE+.1
            self.assertFalse(give_way(f, person))
            person.waypoints = [center(30, 29)]
            self.assertTrue(give_way(f, person), 'their own place is taken')
            person.waypoints = [center(32, 29)]
        f.players[0]['moving'] = f.players[1]['moving'] = True
        person.waits = None
        self.assertFalse(give_way(f, person))  # who walks on is no obstacle
        f.players[0]['moving'] = False
        person.waits, person.pos = None, [f.players[0]['pos'][0]+16, f.players[0]['pos'][1]]
        self.assertFalse(give_way(f, person), 'nobody waits right on top of a trainer')

    def test_the_way_round_two_trainers_does_not_lead_through_ampharos(self):
        f = self.f
        self.hour(10)
        dragon, qiao = center(22, 37), f.life.residents[4]
        for a, b, pair in (((19, 37), (28, 29), ((20, 36), (22, 36))), ((18, 35), (28, 29), ((22, 34), (21, 36))),
                           ((18, 35), (28, 29), ((19, 36), (21, 36))), ((18, 35), (28, 29), ((20, 36), (20, 35)))):
            for p, c in zip(f.players, pair):
                p.update(region=TOWN, pos=center(*c), moving=False)
            qiao.z, qiao.pos, qiao.waits = TOWN, center(*a), None
            qiao.waypoints, near = stroll_route(qiao.pos, *b, TOWN), 999
            for _ in range(900):
                f.now += .05
                if not give_way(f, qiao) and qiao.waypoints:
                    go(qiao, 1.5)
                near = min(near, dist(qiao.pos, dragon))
            self.assertEqual([], qiao.waypoints, (a, b, pair))
            self.assertGreater(near, 14, (a, b, pair))

    def test_nobody_walks_through_a_fence(self):
        fences = {tuple(c) for s in town.PLAY if 'shut' in s for c in s['walls']}
        for who in tide_folk.FOLK:
            places = [who.home, *(row[:2] for rows in who.rounds.values() for row in rows if row)]
            for a in places:
                for b in places:
                    path = [center(*a), *stroll_route(center(*a), *b, TOWN)[::-1]]
                    for p, q in zip(path, path[1:]):
                        n = max(1, int(dist(p, q)/4))
                        cells = {tuple(cell([p[i]+(q[i]-p[i])*k/n for i in (0, 1)])) for k in range(n+1)}
                        self.assertFalse(cells & fences, (who.name, a, b))

    def test_the_way_of_uncle_qiao_does_not_lead_through_ampharos(self):
        s = SPOTS['lamplight']
        for a, b in (((19, 37), (28, 29)), ((28, 29), (19, 37)), ((25, 37), (19, 37))):
            path = [center(*a), *stroll_route(center(*a), *b, TOWN)[::-1]]
            for p, q in zip(path, path[1:]):
                n = max(1, int(dist(p, q)/4))
                for k in range(n+1):
                    at = [p[i]+(q[i]-p[i])*k/n for i in (0, 1)]
                    self.assertGreater(dist(at, center(s['x'], s['y'])), 23, (a, b, at))

    def test_the_crab_pot_has_the_key_from_every_side_of_the_winch(self):
        self.f.players[0]['region'] = TOWN
        row = next(r for r in self.f.play_view(0)['play'] if r['id'] == 'tide_pot')
        self.assertEqual([], node_pot(row, MAPS[TOWN]['rows']))


    def test_both_seats_of_the_shelter_are_as_easy_to_take(self):
        self.f.players[0]['region'] = TOWN
        row = next(r for r in self.f.play_view(0)['play'] if r['id'] == 'tide_ferry')
        self.assertEqual([0, 1], row['wide'])
        self.assertEqual([], node_pot(row, MAPS[TOWN]['rows'], [[32, 39], [33, 39]], 7))


def node_pot(row, rows, cells=((40, 35), (41, 35), (40, 34), (41, 34), (39, 34)), least=11):
    """Cells beside a thing (the winch) and directions in which its key would go to the water instead."""
    code = """
const src=%s, rows=%s, p=%s, NL=String.fromCharCode(10)
const cut=name=>{ const i=src.indexOf('export function '+name), j=src.indexOf(NL+'}',i); return src.slice(i+7,j+2) }
const limits=src.match(/export (const INTERACTION_REACH=.*)/)[1], clamp=(v,a,b)=>Math.max(a,Math.min(b,v))
const reach=new Function('clamp',[limits,...['standOff','facingTarget','straight','playReach'].map(cut),'return playReach'].join(NL))(clamp)
const open=(i,j)=>'.=+,'.includes(rows[j]?.[i]??'T'), bad=[]
let seen=0
for(const [i,j] of %s)for(const face of [0,2,4,6]) if(open(i,j)) {
  seen++
  if(!reach(open,i*24+12,j*24+12,face,p)?.front) bad.push([i,j,face])
}
console.log(JSON.stringify(seen>%d ? bad : 'nothing to stand on'))""" % (json.dumps((Path(__file__).parents[1]/'web'/'field'/'nearby.js').read_text()), json.dumps(rows), json.dumps(row),
        json.dumps(cells), least)
    done = subprocess.run([shutil.which('node'), '-e', code], capture_output=True, text=True, timeout=30)
    if done.returncode:
        raise AssertionError(done.stderr[-1500:])
    return json.loads(done.stdout)


class Together(Base):
    """Two players; `Alone` runs the same with the companion."""

    def row(self, key):
        return next(r for r in self.f.view(0)['play'] if r['id'] == key)

    def wait(self, seconds):
        for _ in range(int(seconds/.05)):
            self.f.tick(.05)

    def test_paper_boats_race_and_both_hear_the_result(self):
        f = self.f
        self.go('tide_float', 1)
        self.use('tide_float', 0)
        if not self.solo:
            self.use('tide_float', 1)
        self.assertEqual({0, 1}, {q[0] for q in self.row('tide_float')['boats']})
        self.use('tide_float', 0)
        self.assertIn('还在路上', f.notices[0][1])
        self.wait(tide_play.FLOAT_TIME+tide_play.FLOAT_LUCK+1)
        self.assertEqual([], self.row('tide_float')['boats'])
        self.assertRegex(f.notices[0][1], '先到|慢了|没输')

    def test_every_outcome_of_the_race_is_told(self):
        for mine, theirs, words in ((9, 11, '先到'), (11, 9, '慢了'), (10, 10.1, '没输'), (10.1, 10, '没输')):
            f = self.f
            self.go('tide_float', 1)
            f.notice(0, '')
            f.toys['tide_float'] = [dict(who=0, at=f.now, time=mine), dict(who=1, at=f.now, time=theirs)]
            self.wait(12)
            self.assertIn(words, f.notices[0][1], (mine, theirs))

    def test_a_boat_without_a_rival_simply_arrives(self):
        f = self.f
        f.players[1]['region'] = 0
        self.use('tide_float', 0)
        self.assertEqual(1, len(self.row('tide_float')['boats']))
        self.wait(tide_play.FLOAT_TIME+tide_play.FLOAT_LUCK+1)
        self.assertIn('漂进海里', f.notices[0][1])

    def test_leaving_while_the_boat_floats_says_nothing_elsewhere(self):
        f = self.f
        self.use('tide_float', 0)
        for p in f.players:
            p['region'] = 0
        before = f.notices[0][:]
        self.wait(tide_play.FLOAT_TIME+tide_play.FLOAT_LUCK+1)
        self.assertNotIn('海里', f.notices[0][1])
        self.assertEqual([], f.toys['tide_float'], before)

    def test_the_boat_is_painted_by_both_and_launched_the_next_day(self):
        f = self.f
        bare = tide_play.code('')
        self.assertEqual(3**tide_play.BOARDS-1, bare)
        self.assertEqual(bare, self.row('tide_paint')['n'] if f.players[0]['region'] == TOWN else bare)
        self.go('tide_paint', 1)
        while len(tide_play.coats(f)[0]) < tide_play.BOARDS:
            self.use('tide_paint', 0 if self.solo else len(tide_play.coats(f)[0]) % 2)
        row = self.row('tide_paint')
        self.assertNotIn('fleet', row)
        self.assertLess(row['n'], bare)
        done, _ = tide_play.coats(f)
        self.assertEqual({'0', '1'}, set(done))
        self.use('tide_paint', 0)
        self.assertIn('漆还没干', f.notices[0][1])
        f.life.offset += 24*HOUR
        row = self.row('tide_paint')
        self.assertEqual((bare, tide_play.code(done)), (row['n'], row['fleet']))
        self.use('tide_paint', 0)  # the next one, and the first stays in the water
        self.assertEqual(tide_play.code(done), self.row('tide_paint')['fleet'])

    def test_junk_in_the_save_is_an_unpainted_boat(self):
        for junk in (None, 7, 'x', '3:abc', ':', '99:010101010101'):
            self.f.flags['tide_paint'] = junk
            self.go('tide_paint')
            self.assertGreaterEqual(self.row('tide_paint')['n'], 0)

    def test_the_crab_pot_slips_back_and_two_are_faster(self):
        f = self.f
        f.players[1]['region'] = 0
        self.use('tide_pot', 0)
        self.assertEqual(1, self.row('tide_pot')['n'])
        self.wait(4)
        self.assertEqual(0, self.row('tide_pot')['n'])
        alone = 0
        while 'got' not in self.row('tide_pot'):
            self.use('tide_pot', 0)
            alone += 1
        self.assertEqual(tide_play.PULLS, alone)
        self.wait(tide_play.SHOW+1)
        self.go('tide_pot', 1)
        both = 0
        while 'got' not in self.row('tide_pot'):
            self.use('tide_pot', 0 if self.solo else both % 2)
            both += 1
        self.assertLess(both, alone)
        self.assertEqual(tide_play.CATCH[self.row('tide_pot')['got']], f.notices[0][1])

    def test_stones_are_counted_and_the_best_of_the_day_is_kept(self):
        f = self.f
        best = 0
        for _ in range(12):
            self.use('tide_skip', 0)
            who, ago, hops = self.row('tide_skip')['stones'][-1]
            self.assertEqual(0, who)
            best = max(best, hops if hops > 1 else 0)
            self.assertEqual(best, f.toys['tide_skip']['best'])
            self.use('tide_skip', 0)
            self.assertIn('先数着', f.notices[0][1])
            self.wait(tide_play.SKIP_TIME+.1)
        f.life.offset += 24*HOUR
        self.use('tide_skip', 0)
        self.assertLessEqual(f.toys['tide_skip']['best'], 9)
        self.assertEqual(f.life.day(f.now), f.toys['tide_skip']['day'])

    def test_the_scale_knows_heavy_from_light(self):
        f = self.f
        for form, size in (('snorlax', 2), ('pikachu', 0), ('bulbasaur', 1)):
            f.players[0]['lead'] = form
            self.use('tide_scale', 0)
            self.assertEqual(size, self.row('tide_scale')['n'], form)

    def test_two_sit_on_the_see_saw_and_behind_the_board(self):
        for key in ('tide_saw', 'tide_board', 'tide_seat', 'tide_table'):
            self.assertEqual(2, len(PLAY[key]['seats']), key)
        f = self.f
        self.go('tide_saw', 1)
        self.use('tide_saw', 0)
        if not self.solo:
            self.use('tide_saw', 1)
        self.assertEqual({'tide_saw'}, {r['id'] for r in f.rest})
        self.assertEqual({0, 1}, {r['seat'] for r in f.rest})

    def test_hands_are_shown_at_the_place_of_work_until_one_walks_off(self):
        f = self.f
        self.go('tide_pot', 1)
        self.use('tide_pot', 0)
        x, y = center(*PLAY['tide_pot']['at'])
        dx, dy, face = PLAY['tide_pot']['stand'][0]
        mine, hers = f.view(0)['rest']
        self.assertEqual([x+dx, y+dy, 'work', face, y+dy, 'tide_pot'], mine)
        self.assertEqual(face, f.players[0]['face'])
        self.assertEqual(self.solo, bool(hers))  # alone, the companion takes the other place
        if hers:
            self.assertNotEqual(mine[:2], hers[:2])
        self.wait(map_play.WORK+.2)
        self.assertEqual([None, None], f.view(0)['rest'])
        self.use('tide_pot', 0)
        f.axis[0] = (0, 1, f.now+1)
        self.wait(.1)
        self.assertEqual([None, None], f.view(0)['rest'])

    def test_every_place_of_work_is_free_ground_beside_the_thing(self):
        for key, s in PLAY.items():
            for dx, dy, face in s.get('stand', ()):
                x, y = center(*s['at'])
                with self.subTest(key):
                    self.assertTrue(clear([x+dx, y+dy], s['z']))
                    self.assertLess(abs(dx)+abs(dy), 60)
                    self.assertIn(face, range(8))

    def test_stones_fly_out_to_sea_and_come_before_fishing(self):
        row = self.row('tide_skip')
        self.assertEqual(1, row['first'])
        self.assertEqual('~', ROWS[row['y']][row['x']])
        self.assertEqual({0}, {face for _, _, face in PLAY['tide_skip']['stand']})

    def test_the_partner_stands_on_the_scale_for_a_while(self):
        f = self.f
        f.players[0]['lead'] = 'snorlax'
        self.use('tide_scale', 0)
        self.assertEqual([0, 'snorlax'], self.row('tide_scale')['on'])
        self.wait(tide_play.ON_PLATE+.2)
        self.assertNotIn('on', self.row('tide_scale'))

    def test_the_result_of_the_race_is_seen(self):
        f = self.f
        self.go('tide_float', 1)
        for mine, theirs, places in ((9, 11, {0: 1, 1: 2}), (10, 10.1, {0: 'tie', 1: 'tie'})):
            f.toys['tide_float'] = [dict(who=0, at=f.now, time=mine), dict(who=1, at=f.now, time=theirs)]
            f.toys['tide_home'] = []
            self.wait(11.3)
            self.assertEqual(places, {who: place for who, _, place in self.row('tide_float')['home']})
        self.wait(tide_play.HOME_TIME)
        self.assertEqual([], self.row('tide_float')['home'])

    def test_kites_come_down_with_the_line_after_a_while_or_off_the_meadow(self):
        f = self.f
        self.go('tide_kite', 1)
        self.use('tide_kite', 0)
        self.assertEqual({0, 1} if self.solo else {0}, {k[0] for k in self.row('tide_kite')['kites']})
        self.use('tide_kite', 0)  # wound in
        self.assertNotIn(0, {k[0] for k in self.row('tide_kite')['kites']})
        f.toys.pop('tide_kite')
        self.use('tide_kite', 0)
        f.players[0]['pos'] = center(32, 24)
        self.wait(.1)
        self.assertNotIn(0, {k[0] for k in self.row('tide_kite')['kites']})
        f.toys.pop('tide_kite')
        self.use('tide_kite', 0)
        f.players[1]['region'] = 0
        self.wait(tide_play.KITE_TIME+.2)
        self.assertEqual([], self.row('tide_kite')['kites'])

    def test_every_home_answers_a_knock_in_its_own_words(self):
        f, heard = self.f, set()
        for key in tide_play.DOORS:
            for hour, times in ((12, 3), (22, 1)):
                self.hour(hour)
                for _ in range(times):
                    self.use(key, 0)
                    heard.add(f.notices[0][1])
                    self.assertIn('ago', self.row(key))
                    self.assertTrue(self.row(key)['door'])  # no hint over whoever answers
        self.assertEqual(4*len(tide_play.DOORS), len(heard))
        homes = [(x, y+1) for kind, x, y, *_ in town.PROPS if kind == 'tide_home']
        self.assertEqual(sorted(homes), sorted(PLAY[k]['at'] for k in tide_play.DOORS))

    def test_a_closed_road_ends_at_a_fence_until_it_opens(self):
        f = self.f
        for key in ('tide_west_shut', 'tide_east_shut', 'tide_trail_shut', 'tide_north_shut'):
            s, cells = PLAY[key], PLAY[key]['walls']
            opened = f.gate_open
            f.gate_open = lambda a, b, revealed=None, s=s: b != map_play.Z(s['shut'])
            self.assertLessEqual(set(cells), f.walls(0, TOWN))
            self.assertLessEqual(set(cells), f.wild_walls(TOWN))
            self.assertEqual(cells, self.row(key)['walls'])  # for the partners that follow
            self.use(key, 0)
            self.assertIn('木牌', f.notices[0][1])
            f.gate_open = lambda a, b, revealed=None: True
            self.assertFalse(set(cells) & set(f.walls(0, TOWN)))
            self.assertFalse(set(cells) & set(f.wild_walls(TOWN)))
            self.assertNotIn(key, {r['id'] for r in f.view(0)['play']})
            f.gate_open = opened

    def test_there_is_no_way_round_a_closed_road(self):
        """Nobody gets behind the fence on foot, and an older save that stands there is let out."""
        f = self.f
        f.gate_open = lambda a, b, revealed=None: False
        walls = f.walls(0, TOWN)
        for key, gate, behind in (('tide_west_shut', (4, 24), [*town.block(2, 24, 4, 26)]),
                                  ('tide_east_shut', (59, 24), town.block(59, 22, 61, 24)),
                                  ('tide_north_shut', (32, 4), town.block(31, 3, 33, 4))):
            front, fence = PLAY[key]['at'], set(walls)-set(behind)
            self.assertLessEqual(set(behind), set(walls))
            seen, todo = {gate}, [gate]  # everywhere one gets from the exit without crossing the fence
            while todo:
                x, y = todo.pop()
                for q in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
                    if q not in seen and MAPS[TOWN]['rows'][q[1]][q[0]] in PASSABLE and q not in fence:
                        seen.add(q)
                        todo.append(q)
            self.assertLessEqual(seen, set(behind), key)
            f.players[0].update(region=TOWN, pos=center(*gate))
            map_play.let_out(f)
            self.assertEqual(front, tuple(cell(f.players[0]['pos'])))
        f.players[0]['pos'] = center(32, 5)  # the exit itself, where the fence stands
        map_play.let_out(f)
        self.assertEqual(PLAY['tide_north_shut']['at'], tuple(cell(f.players[0]['pos'])))
        f.gate_open = lambda a, b, revealed=None: True
        f.players[0]['pos'] = center(4, 24)
        map_play.let_out(f)
        self.assertEqual((4, 24), tuple(cell(f.players[0]['pos'])))

    @unittest.skipUnless(shutil.which('node'), 'node not installed')
    def test_a_partner_that_appears_beside_a_fence_is_not_in_it(self):
        # After loading or a warp the follower gets a place of its own beside its trainer.
        fences = [p['walls'] for p in town.PLAY if p.get('walls')]
        web = Path(__file__).resolve().parents[1]/'web'
        out = subprocess.run(['node', '--input-type=module', '-e', """
          const [web, rows, fences] = JSON.parse(process.argv[1])
          const M = await import(web + '/world/motion.js'), C = await import(web + '/world/catalog.js')
          C.setCatalog({ field: { tile: 24, forms: {}, regions: [], regionIds: [] }, partners: [] }, {})
          const inside = (w, x, y) => w.some(q => q[0] === Math.floor(x / 24) && q[1] === Math.floor(y / 24))
          const count = play => { let n = 0
            for (const w of fences) for (const [a, b] of w) for (let x = a - 2; x <= a + 2; x++) for (let y = b - 2; y <= b + 2; y++) {
              if (!'.,=+'.includes(rows[y][x]) || fences.some(f => f.some(q => q[0] === x && q[1] === y))) continue
              for (let face = 0; face < 8; face++) for (const side of [18, -18]) {
                M.companions.clear()
                const f = M.trailCompanion({ map: { rows }, indoor: false }, 'f0', x * 24 + 12, y * 24 + 12, face, side, 1 / 30, { trip: {}, play })
                n += inside(w, ...f.pos) } }
            return n }
          console.log(JSON.stringify([count(fences.map(walls => ({ walls }))), count([])]))
        """, json.dumps([web.as_uri(), MAPS[TOWN]['rows'], fences])], capture_output=True, text=True, timeout=60)
        self.assertEqual('', out.stderr)
        closed, opened = json.loads(out.stdout)
        self.assertEqual(0, closed)
        self.assertGreater(opened, 0)  # an open road is walked on

    def test_every_kind_of_thing_here_has_somebody_who_handles_it(self):
        known = {'seat', 'look', 'build', 'ring', 'feed', 'treat'} | set(map_play.HANDLERS)
        self.assertLessEqual({p['do'] for p in town.PLAY}, known)


class Alone(Together):
    solo = True


# The shared cases of the base class run in test_map_detail.
for _name in [n for n in dir(Base) if n.startswith('test_')]:
    setattr(Together, _name, None)


del Base

if __name__ == '__main__':
    unittest.main()
