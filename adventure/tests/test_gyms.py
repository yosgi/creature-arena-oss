"""The rebuilt gyms: rooms can be walked, puzzles can be solved alone and together, hints,
students letting you pass, the leader's entrance, and saves.
"""
import gzip
import json
import subprocess
import tempfile
import unittest
from collections import deque
from pathlib import Path

from activities import gym_puzzles
from field.wild import Field
from rooms import saves
from world.gym_plans import PLANS, cells
from creatures.field_data import FORMS
from world.places import GYM_STAFF, SPOTS
from world.regions import (
    FURNITURE, GATES, MAPS, OUTDOORS, TOWN, Z, cell, center, clear, neighbours, route,
)

ROOMS = {'tide':'room.tide_gym','wind':'room.wind_gym','maple':'room.maple_gym'}
DT = .05


def field(leader, solo=True):
    f = Field([dict(partner=0,name='甲'),dict(partner=1,name='乙')],solo,seed=5)
    f.grace = [1e9,1e9]
    plan = PLANS[ROOMS[leader]]
    for i,p in enumerate(f.players):
        p.update(region=Z(ROOMS[leader]),pos=center(plan['door']+(0 if solo else i),plan['entry']))
    f.tick(DT)
    return f, f.gym_room(0)


def run(f, seconds, until=None):
    for _ in range(int(seconds/DT)):
        f.tick(DT)
        if until and until():
            return True
    return not until


def use(test, f, i, n):
    """Walk there and use it."""
    f.act(i,'gym',dict(use=n))
    run(f,20,lambda: not f.walk_to[i] and not f.paths[i])


def go(f, i, x, y, seconds=20):
    f.act(i,'move',center(x,y))
    return run(f,seconds,lambda: cell(f.players[i]['pos']) == (x,y))


class Rooms(unittest.TestCase):
    def test_every_part_of_the_room_connects_once_open(self):
        for leader,rid in ROOMS.items():
            with self.subTest(gym=leader):
                z, plan = Z(rid), PLANS[rid]
                start = (plan['door'],plan['entry'])
                seen, todo = {start}, deque([start])
                while todo:
                    for p in neighbours(*todo.popleft()):
                        if p not in seen and clear(center(*p),z):
                            seen.add(p); todo.append(p)
                floor = {(x,y) for y,row in enumerate(MAPS[z]['rows']) for x,k in enumerate(row)
                         if k in '.=+,'}-{(GATES[z][0]['x'],GATES[z][0]['y'])}
                self.assertEqual(set(),floor-seen)
                for name,x,y,w,h,_ in FURNITURE[z-OUTDOORS]:
                    self.assertTrue(any(p in seen for a in range(x,x+w) for b in range(y,y+h) for p in neighbours(a,b)),name)
                x,y = MAPS[z]['inspect']
                self.assertIn((x,y+1),seen)
                for key,s in GYM_STAFF.items():
                    if s['leader'] == leader: self.assertIn((s['x'],s['y']),seen,key)

    def test_locked_room_keeps_the_leader_out_of_reach(self):
        for leader in ROOMS:
            with self.subTest(gym=leader):
                f, room = field(leader)
                s = SPOTS[leader]
                self.assertFalse(route(f.players[0]['pos'],center(s['x'],s['y']+1),room.z,travel=True,blocked=f.walls(0,room.z)))
                f.seen[0][leader] = '胜利'
                self.assertTrue(route(f.players[0]['pos'],center(s['x'],s['y']+1),room.z,travel=True,blocked=f.walls(0,room.z)))

    def test_tide_gym_has_its_own_building(self):
        door = next(g for g in GATES[TOWN] if g['to'] == Z('room.tide_gym'))
        self.assertTrue(route(center(32,24),center(door['x'],door['y']),TOWN,travel=True))
        for key in ('tide','tide_rematch'):
            self.assertEqual((Z('room.tide_gym'),11,4),tuple(SPOTS[key][k] for k in 'zxy'))

    def test_views_are_plain_json(self):
        for leader in ROOMS:
            f, _ = field(leader)
            view = json.loads(json.dumps(f.view(0),ensure_ascii=False))
            self.assertEqual(leader,view['gym']['id'])
        f.players[0]['region'] = TOWN
        self.assertIsNone(f.gym_scene(0))


class TideGym(unittest.TestCase):
    def test_solo_crosses_with_the_partner_on_the_wheel(self):
        f, room = field('tide')
        use(self,f,0,0)
        self.assertEqual('mate',room.wheels[0][0])
        self.assertTrue(run(f,3,lambda: room.low))
        self.assertTrue(go(f,0,8,12))
        self.assertTrue(run(f,30,lambda: not room.low))
        self.assertFalse(room.open)
        self.assertTrue(go(f,0,13,6))
        run(f,.2)
        self.assertTrue(room.open)
        # First show that the way is open, then the leader appears.
        self.assertEqual('away',room.stage['state'])
        run(f,2)
        self.assertEqual('enter',room.stage['state'])
        self.assertEqual(0,room.fails)
        # The companion follows by herself.
        self.assertTrue(run(f,20,lambda: f.players[1]['pos'][1] < center(0,8)[1]))

    def test_she_comes_as_soon_as_they_are_across_and_never_lands_on_them(self):
        f, room = field('tide')
        room.unlock('x')
        f.players[0]['pos'] = center(13, 8)  # the end of the raft's way, not yet before the stage
        run(f, 2)
        self.assertEqual('enter', room.stage['state'])
        for leader in ('tide', 'wind'):
            f, room = field(leader)
            room.unlock('x')
            taken = [(room.plan['stage'][0]+dx, room.plan['stage'][1]+dy) for dx, dy in room.crowd]
            for spot in taken:
                room.act_out('away', '')
                f.players[0]['pos'] = center(*spot)
                run(f, 3)
                self.assertEqual(taken, room.leader_cells())
                self.assertNotIn(cell(f.players[0]['pos']), taken, (leader, spot))

    def test_nobody_waits_on_the_island_for_the_water(self):
        """Once everyone is on the island the water wheel on the shore is released at once; it is
        held while someone is still missing.
        """
        f, room = field('tide')
        use(self,f,0,0)
        self.assertTrue(run(f,3,lambda: room.low))
        f.players[0]['pos'], f.players[1]['pos'] = center(9,12), center(8,16)
        run(f,.3)
        self.assertEqual('mate',room.wheels[0][0])
        f.players[1]['pos'] = center(8,12)
        run(f,.3)
        self.assertIsNone(room.wheels[0])
        self.assertTrue(run(f,2,lambda: not room.low))
        self.assertEqual(0,room.fails)

    def test_a_closed_way_says_why(self):
        f, room = field('tide')
        f.players[0]['pos'] = center(8,18)
        run(f,.6)
        self.assertNotIn('石头路还在水下',str(f.notices[0]))
        run(f,1)
        self.assertIn('石头路还在水下',str(f.notices[0]))
        use(self,f,0,0)
        self.assertTrue(run(f,3,lambda: room.low))
        room.wheels[1] = ('mate',f.now,0)
        # the raft is at columns 13 and 14; the cell beside it does not count
        f.players[0]['pos'] = center(12,11)
        run(f,1.6)
        self.assertNotIn('木筏还搁在沙地上',str(f.notices[0]))
        f.players[0]['pos'] = center(14,11)
        run(f,1.6)
        self.assertIn('木筏还搁在沙地上',str(f.notices[0]))

    def test_two_players_take_turns(self):
        f, room = field('tide',solo=False)
        use(self,f,0,0)
        self.assertEqual(('seat',0),room.wheels[0])
        run(f,2)
        self.assertTrue(go(f,1,8,12))
        use(self,f,1,1)
        self.assertEqual(('seat',1),room.wheels[1])
        # one lets go and leaves, the other holds the wheel on the island
        self.assertTrue(go(f,0,8,12))
        self.assertEqual(0,room.fails)
        self.assertTrue(go(f,1,13,11))
        self.assertTrue(run(f,5,lambda: not room.low))
        self.assertTrue(go(f,1,13,6))
        run(f,.2)
        self.assertTrue(room.open)

    def test_second_press_hands_the_wheel_to_the_partner(self):
        f, room = field('tide',solo=False)
        use(self,f,0,0)
        use(self,f,0,0)
        self.assertEqual('mate',room.wheels[0][0])

    def test_rising_water_washes_you_back_and_the_third_time_brings_a_hint(self):
        f, room = field('tide')
        for n in range(3):
            room.low, room.wheels, room.turning = True, [None,None], None
            f.players[0]['pos'] = center(8,15)
            f.players[1]['pos'] = center(11,20)
            run(f,2)
            self.assertIn(cell(f.players[0]['pos']),((8,18),(8,13)))
        self.assertEqual(3,room.fails)
        self.assertEqual('gym_staff:tide:0',room.said['key'])

    def test_a_disconnected_friend_lets_go(self):
        f, room = field('tide',solo=False)
        use(self,f,0,0)
        f.offline[0] = True
        run(f,.2)
        self.assertEqual([None,None],room.wheels)


class WindGym(unittest.TestCase):
    def test_field_is_fair(self):
        f, room = field('wind')
        seen, todo, muds = {room.start}, deque([room.start]), set()
        while todo:
            p = todo.popleft()
            self.assertTrue(p == room.goal or room.path(p),p)
            for way in room.DIRS:
                q,end = room.slide(p,way)
                if end == 'mud': muds.add(q)
                elif q not in seen:
                    seen.add(q)
                    if end != 'goal': todo.append(q)
        self.assertEqual(5,len(room.path(room.start)))
        self.assertEqual(set(cells(room.rows,'m')),muds)

    def ride(self, f, room, seat):
        for way in room.path(room.at):
            f.act(seat,'axis',list(room.DIRS[way]))
            self.assertTrue(run(f,1,lambda: room.run is not None),way)
            run(f,4,lambda: room.run is None)
        self.assertTrue(room.open)

    def test_solo_rides_while_the_partner_turns_the_vane(self):
        f, room = field('wind')
        use(self,f,0,0)
        self.assertEqual('sled',room.held(0))
        self.ride(f,room,0)
        self.assertEqual((14,7),cell(f.players[0]['pos']))
        self.assertTrue(go(f,0,12,6))
        self.assertTrue(run(f,30,lambda: f.players[1]['pos'][1] < center(0,8)[1]))

    def test_friend_turns_the_vane(self):
        f, room = field('wind',solo=False)
        use(self,f,0,0)
        use(self,f,1,1)
        self.assertEqual(['sled','vane'],[room.held(0),room.held(1)])
        f.act(0,'axis',[1,0])
        run(f,1)
        self.assertEqual('right',room.wish[0])
        self.assertIsNone(room.run)
        self.ride(f,room,1)
        self.assertEqual('',room.held(1))

    def test_partner_steps_in_when_nobody_turns(self):
        f, room = field('wind',solo=False)
        use(self,f,0,0)
        f.act(0,'axis',[0,-1])
        self.assertTrue(run(f,6,lambda: room.run is not None))

    def test_mud_pulls_the_sled_back(self):
        f, room = field('wind')
        use(self,f,0,0)
        room.at = next(p for p in ((x,y) for y in range(8,16) for x in range(4,19)) if room.rows[p[1]][p[0]] == 'h'
                       and any(room.slide(p,w)[1] == 'mud' for w in room.DIRS))
        way = next(w for w in room.DIRS if room.slide(room.at,w)[1] == 'mud')
        f.act(0,'axis',list(room.DIRS[way]))
        run(f,5,lambda: room.fails)
        self.assertEqual((1,room.start,0),(room.fails,room.at,room.rider))

    def test_leaving_or_disconnecting_resets_the_sled(self):
        f, room = field('wind',solo=False)
        use(self,f,0,0)
        f.act(0,'gym','leave')
        self.assertEqual((6,16),cell(f.players[0]['pos']))
        use(self,f,0,0)
        f.offline[0] = True
        run(f,.2)
        self.assertIsNone(room.rider)
        self.assertEqual(room.start,room.at)


class MapleGym(unittest.TestCase):
    def test_solo_cuts_and_the_partner_packs(self):
        f, room = field('maple')
        for _ in range(8):
            if room.open: break
            run(f,2.2)
            if room.wanted(): use(self,f,0,room.FOODS.index(room.wanted()[0]))
            before = len(room.box),room.round
            run(f,14,lambda: (len(room.box),room.round) != before)
        self.assertTrue(room.open)
        self.assertEqual(0,room.fails)
        self.assertTrue(go(f,0,12,7,30))

    def test_solo_can_pack_while_the_partner_cuts(self):
        f, room = field('maple')
        go(f,0,19,14)
        for _ in range(3000):
            f.tick(DT)
            if room.open: break
            if any(m['kind'] in room.wanted() and abs(room.x(m)-19) < .6 for m in room.belt):
                f.act(0,'gym',dict(use=4))
        self.assertTrue(room.open)

    def test_two_players_and_a_wrong_item(self):
        f, room = field('maple',solo=False)
        go(f,1,19,14)
        room.menu = ['rice','egg']
        room.box = ['rice']
        room.put('leaf',19)
        f.act(1,'gym',dict(use=4))
        self.assertEqual(([],1,'spill'),(room.box,room.fails,room.last[1]))
        self.assertEqual('',room.helper())
        room.missed = 2
        go(f,1,16,16)
        self.assertEqual('pack',room.helper())

    def test_each_badge_has_its_picture(self):
        web = Path(__file__).resolve().parents[1]/'web'
        got = subprocess.run(['node', '--input-type=module', '-e', """
          const {badgePicture}=await import(%s), look=(id,x,y)=>{const {data,width}=badgePicture(id).image; return [...data.slice((y*width+x)*4,(y*width+x)*4+4)]}
          console.log(JSON.stringify([...['枫叶徽章','浪花徽章','风铃徽章'].flatMap(id=>[look(id,0,0),look(id,10,14)]),badgePicture('沙岩徽章')]))""" % json.dumps((web/'town_props.js').as_uri())],
                             capture_output=True, text=True, timeout=60)
        *seen, none = json.loads(got.stdout or got.stderr)
        self.assertIsNone(none)
        for corner, middle in zip(seen[::2], seen[1::2]):
            self.assertEqual([0, 255], [corner[3], middle[3]])
        leaf, wave, bell = seen[1::2]
        self.assertGreater(leaf[0], 2*leaf[2])  # red
        self.assertGreater(wave[2], wave[0])  # blue
        self.assertGreater(bell[0], bell[2])  # gold
        # The same picture wherever a badge is shown: the result, the journal, and when the leader hands it over.
        for name, gym in (('gyms.js', 'maple'), ('rooms/gym_tide.js', 'tide'), ('rooms/gym_wind.js', 'wind')):
            self.assertIn("badgePicture('%s', 18)" % SPOTS[gym]['badge'], (web/name).read_text(encoding='utf-8'))
        for name, use in (('game/result_screen.js', 'badgePicture(id)'), ('field/guide.js', 'badgePicture(BADGES[n][0],20)')):
            source = (web/name).read_text(encoding='utf-8')
            self.assertIn(use, source)
            for gym in ('maple', 'tide', 'wind'):
                self.assertIn(SPOTS[gym]['badge'], source)

    def test_everybody_hears_how_many_boxes_there_are(self):
        f, room = field('maple', solo=False)
        self.assertIn('一共要装 2 份', str(room.hint()))
        room.taste()
        self.assertIn('一共要装 4 份', str(room.hint()))
        for n in range(1, 4):
            room.pause, room.box = 0, room.menu[:-1]
            room.put(room.menu[-1], 19)
            room.pack(room.belt[-1], [0])
            for i in (0, 1):
                self.assertIn('装好 %d 份了，一共要 4 份' % n, str(f.notices[i][1]))
        room.pause, room.box = 0, room.menu[:-1]
        room.put(room.menu[-1], 19)
        room.pack(room.belt[-1], [0])
        self.assertTrue(room.open)

    def test_the_partner_that_comes_to_help_is_the_one_that_is_named(self):
        f, room = field('maple', solo=False)
        f.players[0]['lead'], f.players[1]['lead'] = 'snorlax', 'gengar'
        room.missed = 1
        room.put(room.wanted()[0], room.END+1)
        run(f, .1)
        self.assertEqual(0, room.mates()[0][0])
        for i in (0, 1):
            self.assertIn(str(FORMS['snorlax']), str(f.notices[i][1]))

    def test_nobody_is_taught_while_the_partner_tastes(self):
        f, room = field('maple')
        room.tasting = lambda: True
        room.progress = f.now-gym_puzzles.IDLE_HINT-5
        run(f, .5)
        self.assertEqual(0, room.hints)

    def test_who_sees_the_bubble_reads_the_hint_only_there(self):
        f, room = field('maple', solo=False)
        guide = f.gym_guide('maple')
        f.players[0]['pos'], f.players[1]['pos'] = center(guide['x']+1, guide['y']+1), center(19, 14)
        f.notices[:] = [None, None]
        room.tip()
        self.assertIsNone(f.notices[0])
        self.assertIn('一共要装', str(f.notices[1][1]))

    def test_idle_players_get_a_hint(self):
        f, room = field('maple')
        room.progress = f.now-gym_puzzles.IDLE_HINT
        run(f,.2)
        self.assertEqual(1,room.hints)


class Staff(unittest.TestCase):
    def test_apprentice_waits_to_be_spoken_to(self):
        for leader in ROOMS:
            with self.subTest(gym=leader):
                f, room = field(leader)
                key = f'gym_staff:{leader}:0'
                run(f,2)
                f.players[0]['pos'] = center(GYM_STAFF[key]['x'],GYM_STAFF[key]['y']+1)
                run(f,2)
                self.assertIsNone(f.staff_approach[0])
                f.act(0,'gym',dict(talk=key))
                point = f.view(0)['trip']['point']
                self.assertEqual(['hint','fight','coop'],[b[0] for b in point['buttons']])
                # Everything is said by the apprentice, nothing by the narrator.
                for line in point['text'].split('\n'):
                    self.assertRegex(line,'^「.+」$')
                f.act(0,'resolve',[point['ticket'],'hint'])
                self.assertEqual(room.hint(),room.said['text'])
                self.assertEqual([],f.gym_staff_remaining(0,leader))

    def test_beating_the_apprentice_opens_the_way(self):
        f, room = field('wind')
        f.begin_trial(0,'gym_staff:wind:0',False)
        f.finish(0,'A')
        f.close_result(0)
        self.assertTrue(room.open)

    def test_leader_reacts_after_the_result_is_closed(self):
        for outcome,state in (('A','lost'),('B','won')):
            f, room = field('tide')
            f.gym_after[0] = ('tide','lost' if outcome == 'A' else 'won','tide_rematch',[0])
            f.results[0] = dict(kind='wildResult')
            f.act(0,'ok',None)
            self.assertEqual(state,room.stage['state'])
            self.assertTrue(room.stage['line'])


class Saving(unittest.TestCase):
    def test_old_saves_and_half_done_puzzles_start_at_the_door(self):
        from test_saves import room as open_room, restored
        for leader,rid in ROOMS.items():
            plan = PLANS[rid]
            door = center(plan['door'],plan['entry'])
            for old in (True,False):
                with self.subTest(gym=leader,old=old), tempfile.TemporaryDirectory() as folder:
                    r = open_room(folder)
                    r.game.field.players[0].update(region=Z(rid),pos=center(12,5))
                    v = saves.snapshot(r)
                    if old:
                        v['gymLayout'] = 1
                    r.path.write_bytes(gzip.compress(json.dumps(v,ensure_ascii=False).encode()))
                    g = restored(r.path).game.field
                    self.assertEqual(door,list(g.players[0]['pos']))
                    # A solved gym is remembered, and a save made in front of the stage loads in
                    # front of the stage.
                    g.flags[gym_puzzles.OPEN+leader] = '开着'
                    g.players[0]['pos'] = center(12,4)
                    r.game.field = g
                    r.path.write_bytes(gzip.compress(json.dumps(saves.snapshot(r),ensure_ascii=False).encode()))
                    again = restored(r.path).game.field
                    self.assertTrue(again.gym_opened(leader))
                    self.assertEqual(center(12,4),list(again.players[0]['pos']))


class Drawing(unittest.TestCase):
    """Draw every state of outside, room, puzzle and leader of each gym with web/gyms.js on a fake
    canvas: no errors and no NaN.
    """

    def test_every_state_draws(self):
        scenes = []
        for leader,rid in ROOMS.items():
            for opened in (False,True):
                f, room = field(leader)
                f.act(0,'gym',dict(use=0))
                run(f,4)
                if opened: room.unlock('开了')
                room.tip()
                for state in ('away','enter','idle','won','lost'):
                    room.act_out(state,'你好呀，今天也要一起加油哦！')
                    for _ in range(3):
                        f.tick(DT)
                        scenes.append(dict(room=rid,s=dict(players=f.players,scene=f.view(0))))
        maps = {rid:MAPS[Z(rid)] for rid in ROOMS.values()}
        code = """
import * as g from '%s'
import * as rooms from '%s'
import fs from 'fs'
const {maps, scenes} = JSON.parse(fs.readFileSync(0, 'utf8'))
let calls = 0
const check = a => { calls++; for (const n of a) if (typeof n === 'number' && !Number.isFinite(n)) throw Error('NaN') }
const c = new Proxy({measureText: () => ({width: 9})}, {get: (o, k) => o[k] ?? ((...a) => check(a)), set: (o, k, v) => { if (typeof v === 'number') check([v]); return true }})
const art = {rnd: n => Math.abs(Math.sin(n)) %% 1, imgs: new Proxy({}, {get: () => ({bounds: {width: 20, height: 24}})}), bake: (w, h, f) => { f(c); return {} }}
for (const k of ['rect', 'oval', 'line', 'glow', 'hero', 'sprite']) art[k] = (...a) => check(a)
const ids = new Proxy({}, {get: (o, k) => k}), view = {x: 0, y: 0, w: 700, h: 700}, beeps = []
for (const k of ['gym_maple']) { if (!g.facade(art, c, k)) throw Error(k); g.breathe(art, c, k, 100, 100, 1.5) }
if (g.facade(art, c, 'gym_fog')) throw Error('not ours')
let t = 1, words = 0
globalThis.ImageData = class { constructor(data, w, h) { Object.assign(this, {data, width: w, height: h}) } }
globalThis.document = {createElement: () => ({width: 0, height: 0, getContext: () => c})}
const R = {}
for (const [id, map] of Object.entries(maps)) { R[id] = {map, z: id}; R[id].roomImage = rooms.prepare(id, map) || g.interior(art, id, map); g.enter(id, R[id]); if (!R[id].gym) throw Error(id); g.lights(map).forEach(l => check([l.x, l.y, l.r])) }
for (const {room, s} of scenes) {
  const objects = [], pos = s.players.map(p => p.pos); t += .2
  g.ground(art, c, R[room], s.scene, view, t)
  const talk = g.draw(art, art, c, objects, R[room], s, view, pos, 0, t, ids)
  objects.forEach(([y, draw]) => { check([y]); draw() })
  if (talk) { words++; talk() }
  g.offers(s.scene, pos[0]).forEach(o => check(o)); g.tapped(s.scene, 100, 100); g.update(s.scene, (...a) => beeps.push(a[0]))
}
if (!words) throw Error('nobody speaks')
console.log(JSON.stringify([calls, beeps.every(b => typeof b === 'string'), new Set(beeps).size]))
""" % tuple((Path(__file__).parents[1]/'web'/n).as_uri() for n in ('gyms.js','rooms/rooms.js'))
        out = subprocess.run(['node','--input-type=module','-e',code],input=json.dumps(dict(maps=maps,scenes=scenes),default=str),
                             capture_output=True,text=True)
        self.assertEqual(0,out.returncode,out.stderr[-1500:])
        calls, named, kinds = json.loads(out.stdout)
        self.assertGreater(calls,5000)
        self.assertTrue(named)
        self.assertGreater(kinds,3)

    def test_what_moves_is_painted_after_the_room_and_first_what_is_in_view(self):
        maps = {rid:dict(rows=MAPS[Z(rid)]['rows']) for rid in ROOMS.values()}
        code = """
globalThis.ImageData = class { constructor(data, w, h) { Object.assign(this, {data, width: w, height: h}) } }
let made = 0
const c = new Proxy({}, {get: () => () => {}, set: () => true})
globalThis.document = {createElement: () => { made++; return {width: 0, height: 0, getContext: () => c} }}
const rooms = await import('%s'), tide = await import('%s'), wind = await import('%s')
import fs from 'fs'
const maps = JSON.parse(fs.readFileSync(0, 'utf8')), out = []
for (const id of ['room.tide_gym', 'room.wind_gym']) {
  let n = 0
  while (!rooms.painted(id, maps[id]) && n++ < 9000) rooms.ahead(id, maps[id], {}, 0)
  // Not painted yet: left out, but next in line.
  const seen = {size: [4, 4, 0, 0], at: [[id, 0]], paint() {}}, late = rooms.part(seen, 0) === null
  for (let k = 0; k < 40; k++) rooms.ahead(id, maps[id], {}, 0)
  const soon = rooms.part(seen, 0) !== null
  for (let k = 0; k < 4000; k++) rooms.ahead(id, maps[id], {}, 0)
  const before = made
  let missing = 0
  for (const key of {'room.tide_gym': ['gym:net', 'gym:wheel7', 'gym:tidebell-6', 'gym:wreck3:5', 'gym:barred'], 'room.wind_gym': ['gym:rooster31', 'gym:great23', 'gym:pin3:11', 'gym:chime3:5', 'gym:shut']}[id])
    rooms.image(key, () => { missing++; return {w: 1, h: 1, data: new Uint8ClampedArray(4)} })
  out.push([n > 100 && n < 9000, late, soon, missing, made - before])
}
console.log(JSON.stringify(out))
""" % tuple((Path(__file__).parents[1]/'web/rooms'/n).as_uri() for n in ('rooms.js','gym_tide.js','gym_wind.js'))
        out = subprocess.run(['node','--input-type=module','-e',code],input=json.dumps(maps),capture_output=True,text=True)
        self.assertEqual(0,out.returncode,out.stderr[-1500:])
        self.assertEqual([[True,True,True,0,0]]*2,json.loads(out.stdout))

    def test_a_leader_is_not_challenged_before_the_landing(self):
        code = """
const {enters} = await import('%s')
const at = (state, age, id = 'wind_rematch') => enters({gym: {id: 'wind', stage: {state, age}}}, id)
console.log(JSON.stringify([at('enter', .2), at('enter', 1), at('enter', 1.2), at('idle', .1), at('enter', .2, 'tide'), enters({}, 'wind')]))
""" % (Path(__file__).parents[1]/'web/gyms.js').as_uri()
        out = subprocess.run(['node','--input-type=module','-e',code],capture_output=True,text=True)
        self.assertEqual(0,out.returncode,out.stderr[-1500:])
        self.assertEqual([True,True,False,False,False,False],json.loads(out.stdout))

    def test_a_follower_does_not_stay_behind_in_the_high_water(self):
        code = """
const {trailCompanion, companions} = await import('%s'), {setCatalog} = await import('%s')
import fs from 'fs'
setCatalog({field: {tile: 24, forms: {}}, partners: []}, null)
const R = {map: {rows: JSON.parse(fs.readFileSync(0, 'utf8'))}, indoor: true}, mid = n => n * 24 + 12
const wet = ([x, y]) => '~=+'.includes(R.map.rows[Math.floor(y / 24)][Math.floor(x / 24)])
const gym = {id: 'tide', low: true, open: false}, scene = {gym, trip: null, obstacles: []}
let y = mid(18), t = 0
for (; y > mid(13); y -= 2) trailCompanion(R, 'f0', mid(8), y, 0, 18, .03, scene)
const on = wet(companions.get('f0').pos)
gym.low = false
const after = []
for (let k = 0; k < 40; k++) after.push(wet(trailCompanion(R, 'f0', mid(8), mid(13), 0, 18, .03, scene).pos))
console.log(JSON.stringify([on, after.some(Boolean)]))
""" % tuple((Path(__file__).parents[1]/'web/world'/n).as_uri() for n in ('motion.js','catalog.js'))
        out = subprocess.run(['node','--input-type=module','-e',code],input=json.dumps(MAPS[Z(ROOMS['tide'])]['rows']),capture_output=True,text=True)
        self.assertEqual(0,out.returncode,out.stderr[-1500:])
        self.assertEqual([True,False],json.loads(out.stdout))

    def test_painted_rooms_show_what_blocks(self):
        """Each piece of furniture is drawn where it stands, and every solid thing on the floor
        stands on a solid cell, so that what looks closed is closed.
        """
        ids = ['room.tide_gym','room.wind_gym']
        code = """
import {ROOMS} from '%s'
import {piece} from '%s'
import fs from 'fs'
const maps = JSON.parse(fs.readFileSync(0, 'utf8')), out = {}
for (const [id, rows] of Object.entries(maps)) out[id] = ROOMS[id].things(rows).map(q => { const p = piece(q.kind, q.kind === 'hanging' ? {} : q.o); let n = 3; while (p.data[n] < 200) n += 4; return [String(q.kind.name || q.kind), q.of ?? null, q.x, q.y, p.ay - Math.floor(n / 4 / p.w)] })
console.log(JSON.stringify(out))
""" % tuple((Path(__file__).parents[1]/'web/rooms'/n).as_uri() for n in ('rooms.js','pieces.js'))
        done = subprocess.run(['node','--input-type=module','-e',code],input=json.dumps({i:MAPS[Z(i)]['rows'] for i in ids}),capture_output=True,text=True)
        self.assertEqual(0,done.returncode,done.stderr[-1500:])
        # Along edges of cells or over people's heads.
        thin = {'rail','sideFence','ropes','post','rack','belfry','ladder','wallLamp','haystack','pillar'}
        for rid,things in json.loads(done.stdout).items():
            z = Z(rid); rows = MAPS[z]['rows']
            furniture = FURNITURE[z-OUTDOORS]
            self.assertEqual(list(range(len(furniture))),sorted(of for _,of,*_ in things if of is not None))
            for kind,of,x,y,_ in things:
                if of is not None:
                    name,a,b,w,h,_ = furniture[of]
                    self.assertTrue(a*24 <= x <= (a+w)*24 and (b+h)*24-14 <= y <= (b+h)*24+1,name)
                elif kind not in thin:
                    self.assertNotIn(rows[int(y-4)//24][int(x)//24],'.=+',(rid,kind,x,y))


if __name__ == '__main__':
    unittest.main()
