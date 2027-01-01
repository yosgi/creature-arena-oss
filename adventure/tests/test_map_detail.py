"""Small details of the wild: props fit and do not block places, small things are in reach and can
be left again, both trainers can use them, and loading never leaves anyone stuck in one.
"""
import json
import math
import re
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from activities import map_play as P
from activities.life import HOUR, PEOPLE, PIERS
from activities.skills import BY_ZONE
from field.wild import Field
from rooms import saves
from rooms.room import Room
from world import map_detail as D
from world.places import SPOTS
from world.regions import GATES, MAPS, SIGNS, Z, center, clear, neighbours

WEB = Path(__file__).parents[1] / 'web'
# The shared ones, then those that Tide Town brings (web/maps/tide_town_life.js)
POSES = ('sit', 'recline', 'lie', 'swing', 'stomp', 'high', 'seesaw', 'peek', 'work')


class Tables(unittest.TestCase):
    def test_solid_things_keep_clear_of_what_was_there(self):
        for name, props in D.PROPS.items():
            z = Z(name)
            solid = {c for kind, x, y, *_ in props for c in D.footprint(kind, x, y)}
            self.assertEqual(len(solid), sum(len(D.footprint(k, x, y)) for k, x, y, *_ in props), name)
            points = [(s['x'], s['y']) for s in SPOTS.values() if s['z'] == z] + [SIGNS[z][1:3]] + [(o['x'], o['y']) for o in BY_ZONE[z]]
            points += [(g['x'], g['y']) for g in GATES[z]] + [p[3][1:] for p in PEOPLE if p[3][0] == z] + [q for w, q in PIERS.items() if w == z]
            for a, b in points:
                # Whoever works at a thing stands beside it, the fox lies under its stump and the girl counts at her pine: this one thing may be near, others not.
                own = {('tide_town', 30, 34): D.footprint('tt_grill', 31, 34),
                       ('fog_woods', 32, 27): D.footprint('fw_foxstump', 32, 26),
                       ('mist_pines', 25, 14): D.footprint('mp_count', 25, 13)}.get((name, a, b), ())
                self.assertNotIn((a, b), solid)
                self.assertGreater(min(max(abs(a - x), abs(b - y)) for x, y in solid - set(own)), 1, (name, a, b))

    def test_small_things_can_be_reached_and_do_not_crowd_each_other(self):
        self.assertEqual(len(P.SPOTS), sum(len(v) for v in D.PLAY.values()))
        for key, s in P.SPOTS.items():
            x, y = s['at']
            self.assertTrue(clear(center(x, y), s['z']), key)
            self.assertTrue(any(clear(center(*q), s['z']) for q in neighbours(x, y)), key)
            for o in P.HERE[s['z']]:
                if o is not s:
                    self.assertGreater(max(abs(o['at'][0] - x), abs(o['at'][1] - y)), 2, (key, o['id']))
            if s['do'] == 'seat':
                self.assertIn(key, P.SEAT_LINES)
                for dx, dy, pose, face, sort in s['seats']:
                    self.assertIn(pose, POSES)
            elif s['do'] == 'look':
                self.assertIn(key, P.LOOK_LINES)
            elif s['do'] == 'build':
                self.assertEqual(s['top'], len(P.BUILD_LINES[key]))

    def test_every_thing_on_the_map_has_a_picture(self):
        kinds = sorted({p[0] for v in D.PROPS.values() for p in v})
        grounds = sorted({d[0] for v in D.DECALS.values() for d in v})
        js = f'''import {{KINDS,propSprite}} from {json.dumps((WEB / 'map_props.js').as_uri())}
          import {{GROUND}} from {json.dumps((WEB / 'map_detail.js').as_uri())}
          import {{all}} from {json.dumps((WEB / 'maps/index.js').as_uri())}
          const PIXELS=all('pixels')
          const bare={json.dumps(kinds)}.filter(k=>{{const p=propSprite(k,0);return !p||!p.data.some((v,n)=>n%4===3&&v===255)}})
          const flat={json.dumps(grounds)}.filter(k=>!GROUND[k]&&!PIXELS[k])
          console.log(JSON.stringify([bare,flat]))'''
        # Through standard input: Linux allows only 128 KB for one argument.
        out = subprocess.run(['node', '--input-type=module', '-'], input=js, capture_output=True, text=True, timeout=60)
        self.assertEqual('', out.stderr)
        self.assertEqual([[], []], json.loads(out.stdout))


    def test_the_terrain_worker_answers_its_first_request(self):
        """A module that awaits while loading delays the worker's handler, and requests sent before are lost."""
        seen, todo = set(), [WEB / 'terrain_worker.js']
        while todo:
            path = todo.pop().resolve()
            if path in seen:
                continue
            seen.add(path)
            text = path.read_text()
            self.assertNotRegex(text, r'(?m)^(const \w+ = )?await ', path.name + ' waits while the worker loads')
            todo += [path.parent / name for name in re.findall(r"from '(\.\.?/[\w./]+)'", text)]
        self.assertIn('pix.js', {p.name for p in seen})

    def test_every_map_draws_by_day_and_night_with_people_walking_about(self):
        """Draw every map from end to end on a fake canvas: no errors, two cameras at the same
        time draw the same, and every coordinate is a number.
        """
        maps = [[n, D.look(n), MAPS[Z(n)]['rows'], MAPS[Z(n)]['buildings']] for n in D.PROPS]
        plays = {n: [dict(id=k, x=s['at'][0], y=s['at'][1], n=1, ago=1) for k, s in P.SPOTS.items() if s['z'] == Z(n)] for n in D.PROPS}
        js = f'''import * as M from {json.dumps((WEB / 'map_detail.js').as_uri())}
          const maps={json.dumps(maps)}, plays={json.dumps(plays)}
          let log=[]
          const note=name=>(...a)=>{{for(const v of a) if(typeof v==='number'&&!Number.isFinite(v)) throw Error(name+' '+a);log.push(name+a.map(v=>typeof v==='number'?v.toFixed(2):typeof v==='string'?v:'').join())}}
          const context=()=>new Proxy({{}},{{get:(o,k)=>k in o?o[k]:note(String(k)),set:(o,k,v)=>(o[k]=v,true)}})
          globalThis.ImageData=class{{}}
          globalThis.document={{createElement:()=>({{getContext:()=>context()}})}}
          const c=context(), art={{rect:note('rect'),oval:note('oval'),line:note('line'),glow:note('glow')}}
          for(const [id,look,rows,buildings] of maps) {{
            for(let y=0;y<48;y++) for(let x=0;x<64;x++) M.ground(art,look,rows,x,y,x*24,y*24,n=>Math.abs(Math.sin(n*12.9+x*78.2+y*3.7)*43758.5)%1)
            M.lights(look,buildings); M.forms(id)
            for(const [i,j,kind] of buildings) if(M.house(kind)) for(const dark of [0,1]) M.drawHouse({{art,c,t:9,region:id,dark,people:[[i*24,j*24]]}},kind,i*24+12,j*24+21)
            for(const dark of [0,1]) for(let n=0;n<120;n++) {{
              const t=1000*dark+100+n*.05, people=[[n/120*1536,(n*7%48)*24],[(look.things[n%look.things.length][1]+.5)*24,(look.things[n%look.things.length][2]+.8)*24]]
              const once=()=>{{log=[];const objects=[];M.things({{art,c,objects,view:{{x:0,y:0,w:1536,h:1152}},t,look,region:id,id,rows,rest:[null,null],ball:id==='white_sand'?[600,780,1]:null,people,row:k=>plays[id].find(p=>p.id===k),dark,wild:note('wild')}});objects.sort((a,b)=>a[0]-b[0]).forEach(([k,f])=>{{if(!Number.isFinite(k))throw Error('sort '+id);f()}});return log.join('|')}}
              const a=once(), b=once()
              if(n>60&&a!==b) throw Error('两个镜头不一样 '+id+' '+n)
            }}
          }}
          for(const pose of {json.dumps(POSES)}) for(let n=0;n<20;n++) {{const p=M.sit([[100,100,pose,0,90,'x'],null],0,110,120,5000+n*.05);if(p)M.seated(art,c,p,note('who'),n*.05)}}
          console.log('ok')'''
        out = subprocess.run(['node', '--input-type=module', '-'], input=js, capture_output=True, text=True, timeout=120)
        self.assertEqual(('ok', ''), (out.stdout.strip(), out.stderr[-1500:]))


class MapFiles(unittest.TestCase):
    """world/maps/ and web/maps/ hold one file per map."""

    def test_both_sides_have_the_same_maps(self):
        from world import maps
        from world.zones import ZONES
        web = {p.stem for p in (WEB / 'maps').glob('*.js') if '//' in p.read_text() and f"from './{p.name}'" in (WEB / 'maps/index.js').read_text()} - {'pix'}
        self.assertEqual(set(maps.MAPS), web)
        self.assertLessEqual(web, {z['id'] for z in ZONES})

    def test_every_new_building_has_a_picture_and_the_other_way_round(self):
        """A kind that only one side knows would show the red house instead."""
        js = f'''import {{HOUSES}} from {json.dumps((WEB / 'maps/index.js').as_uri())}
          console.log(JSON.stringify(Object.entries(HOUSES).map(([k,h])=>[k,'plate' in h,h.paint.length])))'''
        out = subprocess.run(['node', '--input-type=module', '-'], input=js, capture_output=True, text=True, timeout=60)
        self.assertEqual('', out.stderr)
        used = {b[2] for m in MAPS for b in m['buildings']}
        for kind, plate, parts in json.loads(out.stdout):
            self.assertIn(kind, used)
            self.assertTrue(plate, kind)
            self.assertEqual(5, parts, kind)


class Pressing(unittest.TestCase):
    def test_the_title_card_does_not_eat_the_first_press(self):
        web = Path(__file__).parents[1]/'web'
        self.assertIn("titles.skip() && actionNow.primary!=='interact'", (web/'field.js').read_text())
        self.assertEqual(2, sum((web/'game'/f).read_text().count('|| field.titleSkip()') for f in ('keyboard.js', 'controller.js')))


class Playing(unittest.TestCase):
    solo = False

    def setUp(self):
        folder = self.enterContext(tempfile.TemporaryDirectory())
        self.room = Room()
        self.room.path = Path(folder) / 'ABCDEFGH.gz'
        self.room.tokens = ['a', 'b']
        game = self.room.game
        game.solo = self.solo
        game.players[0]['name'], game.players[1]['name'] = '甲', '乙'
        game.open_picker()
        game.choose(0, [0])
        if not self.solo:
            game.choose(1, [1])
        self.f = game.field
        for seat in (0, 1):
            self.f.panel[seat] = None
            self.f.stop(seat)
            self.f.seen[seat]['school_counting'] = 1  # what they hear on their first way into the Mist Pines
        self.hour(12)

    def hour(self, h):
        self.f.life.offset += (h - self.f.life.hour(self.f.now)) % 24 * HOUR

    def go(self, key, i=0, dx=0):
        s = P.SPOTS[key]
        x, y = center(*s['at'])
        self.f.players[i].update(region=s['z'], pos=[x + dx, y])
        self.f.grace[i] = self.f.now + 999

    def use(self, key, i=0, dx=0):
        self.go(key, i, dx)
        self.press(key, i)

    def press(self, key, i=0):
        """Press at a thing, and walk to the place before it."""
        self.f.interact(i, {'play': key})
        for _ in range(60):
            if not self.f.walk_to[i]:
                break
            self.f.tick(.05)

    def test_both_seats_offer_the_prompt(self):
        """The swing has two boards, and there is a button below either of them."""
        self.f.players[0].update(region=Z('windmill_meadow'))
        row = next(r for r in self.f.play_view(0)['play'] if r['id'] == 'mead_swing')
        self.assertEqual([-3, 2], row['wide'])
        for dx, seat in ((-48, 0), (48, 1)):
            self.use('mead_swing', dx=dx)
            self.assertEqual(seat, self.f.rest[0]['seat'])
            self.f.play_stand(0)

    def test_sitting_then_walking_away_from_every_seat(self):
        f = self.f
        for key, s in P.SPOTS.items():
            if s['do'] != 'seat':
                continue
            with self.subTest(key):
                self.use(key)
                self.assertEqual(key, f.rest[0]['id'])
                view = f.view(0)
                self.assertEqual(5 + 1, len(view['rest'][0]))
                self.assertEqual(s.get('leave', '起身'), next(p for p in view['play'] if p['id'] == key)['verb'])
                before = list(f.players[0]['pos'])
                f.tick(.05)
                self.assertEqual(before, f.players[0]['pos'])
                self.assertIsNotNone(f.rest[0])
                f.axis[0] = (0, 1, f.now + 1)
                f.tick(.05)
                self.assertIsNone(f.rest[0])
                f.axis[0] = None

    def test_two_players_take_two_seats_and_a_full_seat_says_so(self):
        f = self.f
        self.use('mead_swing', 0, -8)
        self.use('mead_swing', 1, -8)
        self.assertEqual({0, 1}, {r['seat'] for r in f.rest})
        # A third one would find no seat.
        one = P.SPOTS['mead_swing']['seats'][:1]
        f.rest[1]['seat'] = 0
        with patch.dict(P.SPOTS['mead_swing'], seats=one):
            f.play_stand(0)
            self.use('mead_swing', 0, -8)
        self.assertIsNone(f.rest[0])
        self.assertIn('坐满', f.notices[0][1])

    def test_the_hammock_and_the_lookout_hold_both(self):
        f = self.f
        for key in ('sand_lookout', 'sand_hammock'):
            self.use(key, 0)
            alone = f.view(0)['rest'][0]
            self.use(key, 1)
            a, b = f.view(0)['rest']
            self.assertGreaterEqual(abs(a[0]-b[0]), 24)
            self.assertEqual(['sit', 'sit'], [a[2], b[2]])
            self.use(key, 1)
            self.assertIsNone(f.rest[1])
            self.assertEqual(alone, f.view(0)['rest'][0])

    def test_from_a_few_steps_away_you_walk_there_first(self):
        f = self.f
        self.go('orch_bench')
        f.players[0]['pos'][1] += 72
        f.interact(0, {'play': 'orch_bench'})
        self.assertIsNone(f.rest[0])
        for _ in range(80):
            f.tick(.05)
        self.assertEqual('orch_bench', f.rest[0]['id'])
        f.interact(0, {'play': 'no_such'})
        f.interact(0, {'play': 7})
        f.interact(0, {'play': 'cave_pool'})
        self.assertEqual('orch_bench', f.rest[0]['id'])

    def test_castle_grows_together_and_the_tide_takes_it_overnight(self):
        f = self.f
        for n in range(7):
            self.use('sand_castle', n % 2)
        self.assertEqual(5, f.play_built('sand_castle'))
        self.assertIn('明早', f.notices[0][1])
        f.life.offset += 24 * HOUR
        self.assertEqual(0, f.play_built('sand_castle'))

    def test_nothing_is_earned(self):
        f = self.f
        bags, coins, log = [dict(b) for b in f.life.bags], list(f.life.coins), json.dumps(f.log, default=str)
        for h in (12, 23):
            self.hour(h)
            for key in P.SPOTS:
                self.use(key)
                self.assertTrue(f.notices[0][1], key)
                f.play_stand(0)
        self.assertEqual((bags, coins, log), ([dict(b) for b in f.life.bags], list(f.life.coins), json.dumps(f.log, default=str)))

    def test_ball_is_kicked_stays_on_the_beach_and_comes_home(self):
        f, (z, home) = self.f, P.BALL_HOME
        f.players[0].update(region=z, pos=[home[0] - 30, home[1]])
        f.axis[0] = (1, 0, f.now + 60)
        far = 0
        for n in range(600):
            f.axis[0] = ((1, 0), (0, 1), (-1, 0), (0, -1))[n // 60 % 4] + (f.now + 1,)
            f.tick(.05)
            self.assertTrue(clear(f.ball['pos'], z))
            far = max(far, abs(f.ball['pos'][0] - home[0]))
        self.assertGreater(far, 20)
        f.axis[0] = None
        f.players[0].update(region=Z('tide_town'), pos=center(43, 11))
        f.tick(.05)
        self.assertEqual(list(home), f.ball['pos'])

    def test_a_save_inside_a_new_thing_is_moved_out(self):
        f = self.f
        for name, props in D.PROPS.items():
            kind, x, y, *_ = next(p for p in props if D.SOLID.get(p[0]))
            f.players[0].update(region=Z(name), pos=center(*D.footprint(kind, x, y)[0]))
            self.room.save(force=True) if 'force' in self.room.save.__code__.co_varnames else self.room.save()
            back = Room()
            back.path = self.room.path
            self.assertTrue(saves.restore(back, 'a'), name)
            g = back.game.field
            self.assertTrue(clear(g.players[0]['pos'], g.players[0]['region']), name)


class Mounting(Playing):
    def test_getting_on_a_mount_leaves_the_seat(self):
        self.use('sand_drift')
        self.assertTrue(self.f.rest[0])
        self.f.players[0]['ride'] = dict(ph='on')
        self.f.tick_play(.05)
        self.assertIsNone(self.f.rest[0])


class PlayingAlone(Playing):
    solo = True

    def test_two_players_take_two_seats_and_a_full_seat_says_so(self):
        """Solo: the companion sits down beside you and gets up when you do."""
        f = self.f
        self.go('mead_picnic', 1, 30)
        self.use('mead_picnic', 0)
        self.assertIsNone(f.rest[1])  # she walks up first
        for _ in range(40):
            f.tick(.05)
        self.assertEqual({0, 1}, {r['seat'] for r in f.rest})
        f.axis[0] = (0, 1, f.now + 1)
        f.tick(.05)
        self.assertEqual([None, None], f.rest)

    def test_the_friend_never_pushes_one_behind_the_seat(self):
        """With the friend close by, the place to sit down from is still one from which it works."""
        for key, dx, dy in (('ever_stump', -18, -28), ('maple_tea', -28, 15)):
            for side, solo in ((-20, False), (0, False), (20, False), (20, True)):
                f = Field([dict(partner=0), dict(partner=1)], solo, seed=1)
                s = P.SPOTS[key]
                x, y = center(*s['at'])
                walls = f.walls(0, s['z'])
                for n, at in enumerate(([x+dx, y+dy], [x+dx+side, y+dy+8])):
                    f.players[n].update(region=s['z'], pos=at if clear(at, s['z'], walls) else [x, y])
                f.act(0, 'interact', {'play': key})
                for _ in range(60):
                    f.tick(.075)
                    f.fights[0] = None
                self.assertEqual(key, (f.rest[0] or {}).get('id'), (key, side))

    def test_nobody_jumps_onto_a_seat(self):
        """From anywhere around: both walk step by step, and each sits down right before their own seat."""
        f = self.f
        for key, s in P.SPOTS.items():
            if s['do'] != 'seat':
                continue
            x, y = center(*s['at'])
            for step in (1/30, .075):
                for dx, dy in ((44, 10), (-44, 10), (0, 60), (90, 40), (-90, 40)):
                    if not clear([x+dx, y+dy], s['z'], f.walls(0, s['z'])):
                        continue
                    with self.subTest(key, step=step, at=(dx, dy)):
                        f.play_stand(0)
                        for i in (0, 1):
                            f.stop(i)
                            f.players[i].update(region=s['z'], pos=[x+dx, y+dy+i], ride=None)
                            f.grace[i], f.title_until[i], f.panel[i] = f.now+999, 0, None
                        f.interact(0, {'play': key})
                        was = [None, None]
                        for _ in range(int(14/step)):  # some lie behind a wall
                            if all(f.rest):
                                break
                            old = [list(p['pos']) for p in f.players]
                            f.tick(step)
                            for i in (0, 1):
                                self.assertLess(math.dist(old[i], f.players[i]['pos']), 260*step+2)
                                r = f.rest[i]
                                if r and not was[i]:
                                    front = f.seat_front(i, s, r['seat'])
                                    self.assertLessEqual(math.dist(front, f.players[i]['pos']), 26)
                                was[i] = r
                        self.assertTrue(all(f.rest), f.rest)


if __name__ == '__main__':
    unittest.main()
