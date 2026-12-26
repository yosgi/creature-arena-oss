"""The windmill meadow: water runs through it, the lane to the ranch is the only way, grain opens
where somebody walks and rises again, and the small things work for one and for two.
"""
import json
import subprocess
import unittest
from pathlib import Path

from activities import map_play as P
from test_map_detail import Playing
from world import map_detail as D
from world.maps import windmill_meadow as W
from world.regions import GATES, MAPS, PASSABLE, Z, center

WEB = Path(__file__).parents[1] / 'web'
MEADOW = Z('windmill_meadow')
ROWS = MAPS[MEADOW]['rows']


def spread(start, chars, closed=()):
    """Every cell of these kinds that can be reached from start in straight steps."""
    seen, todo = {start}, [start]
    while todo:
        x, y = todo.pop()
        for q in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
            if q not in seen and q not in closed and ROWS[q[1]][q[0]] in chars:
                seen.add(q)
                todo.append(q)
    return seen


class Shape(unittest.TestCase):
    def test_the_river_feeds_the_ditch_the_pond_and_the_brook(self):
        water = spread((44, 20), '~+')
        for name, cell in dict(sluice=(41, 12), ditch=(15, 20), pond=(11, 38), brook=(30, 38)).items():
            self.assertIn(cell, water, name)

    def test_the_boats_have_water_all_the_way(self):
        path = next(d[5] for d in W.DECALS if d[0] == 'flow')
        for (a, b), (c, d) in zip(path, path[1:]):
            for n in range(41):
                x, y = round(a+(c-a)*n/40), round(b+(d-b)*n/40)
                self.assertIn(ROWS[y][x], '~+', (x, y))

    def test_the_lane_is_the_only_way_to_the_ranch(self):
        ranch = max(GATES[MEADOW], key=lambda g: g['x'])
        goal = (ranch['x'], ranch['y'])
        self.assertIn(goal, spread((40, 25), PASSABLE))
        for x in (56, 57):  # closed by two cells anywhere between the wall and the hedge
            self.assertNotIn(goal, spread((40, 25), PASSABLE, {(x, 23), (x, 24)}), x)

    def test_all_grain_can_be_walked_through(self):
        land = spread((32, 24), PASSABLE)
        grain = {(x, y) for y, row in enumerate(ROWS) for x, c in enumerate(row) if c == ','}
        self.assertGreater(len(grain), 400)
        self.assertEqual(set(), grain - land)

    def test_every_field_says_what_grows_there(self):
        boxes = {d[5]: d[1:5] for d in W.DECALS if d[0] == 'grain'}
        for y, row in enumerate(ROWS):
            for x, c in enumerate(row):
                if c == ',':
                    mine = [n for n, edge in enumerate(W.SHAPES) if W.inside(x, y, edge)]
                    self.assertEqual(1, len(mine), (x, y))
                    a, b, e, f = boxes[mine[0]]
                    self.assertTrue(a <= x <= e and b <= y <= f, (x, y))

    def test_the_picture_of_a_field_is_the_field(self):
        """Cells of grain and the outlines to the pixel come from the same shapes."""
        js = f'''import {{plots, landOf}} from {json.dumps((WEB / 'maps/windmill_meadow_fields.js').as_uri())}
          const list=plots(landOf({json.dumps(D.look('windmill_meadow'))})).slice(0,{len(W.FIELDS)}), out=[]
          for(let y=2;y<46;y++) for(let x=2;x<62;x++) out.push([x,y,Math.max(...list.map(q=>q.margin(x*24+12,y*24+12)))])
          console.log(JSON.stringify(out))'''
        out = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=60)
        self.assertEqual('', out.stderr)
        for x, y, margin in json.loads(out.stdout):
            if ROWS[y][x] == ',':
                self.assertGreater(margin, -5, (x, y))
            elif ROWS[y][x] == '.':
                self.assertLess(margin, 5, (x, y))

    def test_nothing_wild_comes_between_people_and_what_they_do(self):
        for spot in W.PLAY:
            x, y = spot['at']
            for i in range(x-3, x+4):
                for j in range(y-3, y+4):
                    self.assertTrue(W.quiet(i, j), (spot['id'], i, j))

    def test_what_is_drawn_large_blocks_what_it_covers(self):
        for cell in ((40, 12), (42, 12), (33, 36), (56, 34), (57, 34), (56, 33), (57, 33), (3, 35), (5, 35)):
            self.assertNotIn(ROWS[cell[1]][cell[0]], PASSABLE, cell)

    def test_the_water_below_the_gate_runs_between_straight_walls(self):
        script = '''
          const T=await import(%s),m=T.buildModel(%s,%s),left=new Set(),right=new Set()
          for(let k=2;k<22;k++) { const row=m.water(41,12).subarray(k*24,k*24+24); left.add(row.findIndex(v=>v>=0)); right.add(row.findLastIndex(v=>v>=0)) }
          console.log(JSON.stringify([[...left],[...right]]))''' % (json.dumps((WEB/'terrain.js').as_uri()), json.dumps(ROWS), json.dumps(D.look('windmill_meadow')))
        left, right = json.loads(subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, check=True).stdout)
        for side in (left, right):
            self.assertLessEqual(max(side)-min(side), 2, side)


class Grain(unittest.TestCase):
    def test_it_opens_behind_people_and_rises_again(self):
        js = f'''import {{grain}} from {json.dumps((WEB / 'maps/windmill_meadow_grain.js').as_uri())}
          globalThis.ImageData=class{{}}
          globalThis.document={{createElement:()=>({{getContext:()=>({{putImageData(){{}}}})}})}}
          const look={json.dumps(D.look('windmill_meadow'))}, rows={json.dumps(ROWS)}
          let list=[]
          const c={{drawImage:(p,sx,sy,w,h,x,y)=>list.push([Math.floor(sx/32),x,y])}}
          const frame=(t,people,wet=0)=>{{list=[];const objects=[];grain({{look,rows,view:{{x:480,y:120,w:300,h:200}},t,c,objects,people,wet}});objects.forEach(o=>o[1]());return JSON.stringify(list)}}
          const count=n=>list.filter(p=>p[0]===n).length, lean=()=>list.reduce((s,p)=>s+p[0],0)/list.length
          frame(100,[]);const before=[count(8),count(9)]
          const a=frame(101,[[540,260]]), same=a===frame(101,[[540,260]]);const under=count(8)
          frame(106,[]);const kept=count(8)
          frame(113,[]);const rising=[count(8),count(9)]
          frame(120,[]);const after=[count(8),count(9)], dry=lean()
          frame(120,[],1)
          console.log(JSON.stringify({{before,same,under,kept,rising,after,rain:lean()>dry+.5}}))'''
        out = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=60)
        self.assertEqual('', out.stderr)
        got = json.loads(out.stdout)
        self.assertEqual([0, 0], got['before'])
        self.assertTrue(got['same'], 'two cameras see the same grain')
        self.assertGreater(got['under'], 1)
        self.assertEqual(got['under'], got['kept'])
        self.assertEqual(0, got['rising'][0])
        self.assertGreater(got['rising'][1], 1)
        self.assertEqual([0, 0], got['after'])
        self.assertTrue(got['rain'], 'rain bends it')


class Ground(unittest.TestCase):
    def test_painting_it_does_not_hold_up_the_game(self):
        """The ground is baked while people walk. All of it takes under a second; distances to every
        piece of every road for every pixel took half a minute. Processor time, so that a busy
        computer does not matter much.
        """
        js = f'''import {{ground}} from {json.dumps((WEB / 'map_detail.js').as_uri())}
          const look={json.dumps(D.look('windmill_meadow'))}, rows={json.dumps(ROWS)}, f=()=>{{}}, from=process.cpuUsage().user
          for(let y=0;y<rows.length;y++) for(let x=0;x<rows[0].length;x++) ground({{rect:f,oval:f,line:f,glow:f}},look,rows,x,y,x*24,y*24,()=>.5)
          console.log((process.cpuUsage().user-from)/1e6)'''
        out = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=120)
        self.assertEqual('', out.stderr)
        self.assertLess(float(out.stdout), 6)


class Things(unittest.TestCase):
    solo, setUp, hour, go, press = False, Playing.setUp, Playing.hour, Playing.go, Playing.press
    MINE = [s['id'] for s in W.PLAY]

    def use(self, key, i=0, dx=0):
        """Presses there; where the friend stands already, one walks to a place beside them first."""
        self.go(key, i, dx)
        self.press(key, i)
        for _ in range(40):
            if not self.f.walk_to[i]:
                break
            self.f.tick_players(.05)
        self.assertIsNone(self.f.walk_to[i], key)

    def test_everything_answers(self):
        self.assertGreaterEqual(len(self.MINE), 10)
        for key in self.MINE:
            self.hour(12)
            self.use(key)
            self.f.rest[0] = None
            self.assertIn(key, {r['id'] for r in self.f.play_view(0)['play']})

    def test_two_can_fly_kites_and_lie_in_the_nest(self):
        for key in ('mead_kite', 'mead_nest', 'mead_picnic'):
            self.use(key, 0, -10)
            self.use(key, 1, 20)
            self.assertEqual([key, key], [r['id'] for r in self.f.rest], key)
            self.assertNotEqual(self.f.rest[0]['seat'], self.f.rest[1]['seat'])
            self.f.rest = [None, None]

    def test_hands_reach_what_they_work_at(self):
        """No arm longer than an arm, for either side and for as long as the hands are there."""
        work = {s['id']: s for s in W.PLAY if 'work' in s}
        self.assertEqual({'mead_sluice', 'mead_rope', 'mead_crow', 'mead_pins', 'mead_sheaf', 'mead_champion'}, set(work))
        for key in work:
            self.use(key, 0, -10)
            self.use(key, 1, 10)
            row = next(r for r in self.f.play_view(0)['play'] if r['id'] == key)
            self.assertEqual({0, 1}, {by[5] for by in row['by']}, key)  # each has a side
            self.f.now += work[key].get('hold', P.WORK_TIME)+.1
            self.assertNotIn('by', next(r for r in self.f.play_view(0)['play'] if r['id'] == key))
        rows = [dict(id=k, x=s['at'][0], y=s['at'][1]-1, n=3, hold=s.get('hold', P.WORK_TIME), work=s['work']) for k, s in work.items()]
        out = subprocess.run(['node', '--input-type=module', '-e', """
          globalThis.document={documentElement:{lang:'zh',hasAttribute:()=>false,classList:{contains:()=>false}},createElement:()=>({getContext:()=>({putImageData(){}})})}
          globalThis.ImageData=class{};globalThis.localStorage={getItem:()=>null};globalThis.location={search:''}
          const {hands}=await import(%s), art={rect(){},oval(){},line(){}}, c={drawImage(){},save(){},restore(){}}, bad=[]
          for(const q of %s) q.work.forEach(([dx,dy,face],side)=>{ for(let s=0;s<q.hold;s+=.05) {
            const x=q.x*24+12+dx, y=(q.y+1)*24+12+dy, own=hands[q.id]({art,c,t:s},x,y,s,side,{...q,by:[[0,s,dx,dy,face,side]]})
            const [lx,ly]=own.lean||[0,0]; own.under?.(); own.over?.()
            for(const h of own.hands) if(h&&(Math.abs(h[0]-x-lx)>13.5||h[1]-y-ly<-24.5||h[1]-y-ly>-2)) bad.push([q.id,side,s,h[0]-x-lx,h[1]-y-ly]) } })
          console.log(JSON.stringify(bad.slice(0,8)))""" % (json.dumps((WEB/'maps/windmill_meadow_live.js').as_uri()), json.dumps(rows))],
                             capture_output=True, text=True)
        self.assertEqual('[]', out.stdout.strip(), out.stderr[-900:])

    def test_one_works_where_the_friend_is_not(self):
        """The two sides of a thing: whoever stands on one leaves the other to the one who comes."""
        for key in ('mead_crow', 'mead_pins', 'mead_sheaf'):
            s = P.SPOTS[key]
            x, y = center(*s['at'])
            for side, (dx, dy, _) in enumerate(s['work']):
                for u, v in ((0, 0), (0, 25), (3-6*side, 6), (6*side-3, -8)):
                    self.f.now += 9
                    self.f.players[1].update(region=MEADOW, pos=[x+dx+u, y+dy+v])
                    self.use(key, 0, dx)
                    row = next(r for r in self.f.play_view(0)['play'] if r['id'] == key)
                    self.assertEqual([1-side], [by[5] for by in row['by'] if by[0] == 0], (key, side, u, v))

    def test_the_grain_opens_around_whoever_works_in_it(self):
        js = f'''import {{grain}} from {json.dumps((WEB / 'maps/windmill_meadow_grain.js').as_uri())}
          globalThis.ImageData=class{{}}
          globalThis.document={{createElement:()=>({{getContext:()=>({{putImageData(){{}}}})}})}}
          const look={json.dumps(D.look('windmill_meadow'))}, rows={json.dumps(ROWS)}, out=[]
          let list=[], t=100
          const c={{drawImage:(p,sx,sy,w,h,x,y)=>list.push([Math.floor(sx/32),x,y+28,w])}}
          for(const [x,y] of [[181,436],[227,436]]) {{
            t+=30; list=[]; const objects=[]
            grain({{look,rows,view:{{x:60,y:320,w:300,h:240}},t,c,objects,people:[[204,446]],feet:[[x,y,true]],wet:0}}); objects.forEach(o=>o[1]())
            // What still stands in front of the body, from the hat to the belt.
            out.push(list.filter(([f,u,v,w])=>f<8&&v>y+3&&v-16<y-6&&u+w-4>x-8&&u+4<x+8).length, list.filter(p=>p[0]===8).length)
          }}
          console.log(JSON.stringify(out))'''
        out = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=60)
        self.assertEqual('', out.stderr)
        left, flat, right, flat2 = json.loads(out.stdout)
        self.assertEqual([0, 0], [left, right])
        self.assertGreater(min(flat, flat2), 8)

    def test_the_pinwheels_are_planted_together_and_fresh_the_next_day(self):
        top = P.SPOTS['mead_pins']['top']
        for n in range(top):
            self.use('mead_pins', n % 2)
        self.assertEqual(top, self.f.play_built('mead_pins'))
        self.use('mead_pins')
        self.assertEqual(top, self.f.play_built('mead_pins'))
        self.hour(11)
        self.assertEqual(0, self.f.play_built('mead_pins'))

    def test_each_pinwheel_has_its_own_place_beside_the_road(self):
        self.assertEqual(P.SPOTS['mead_pins']['top'], len(W.PINS))
        for n, (x, y) in enumerate(W.PINS):
            self.assertEqual('.', ROWS[round(y)][round(x)], (x, y))
            for a, b in W.PINS[:n]:
                self.assertGreater(abs(x-a)+abs(y-b), 1, (x, y))

    def test_two_can_do_the_same_thing_side_by_side(self):
        for key in [k for k in P.SPOTS if k.startswith('mead_') and P.SPOTS[k].get('wide')]:
            x, y = P.SPOTS[key]['at']
            left, right = P.SPOTS[key]['wide']
            for cell in {x+left, x, x+right}:
                self.assertIn(ROWS[y][cell], PASSABLE, (key, cell))
                self.use(key, 0, (cell-x)*24)
                self.f.rest[0] = None
                self.assertIn(key, {r['id'] for r in self.f.play_view(0)['play']}, cell)

    def test_an_old_save_never_starts_inside_something_new(self):
        """Walls, water and vegetables stand where one could walk before the map was redrawn."""
        for y, row in enumerate(ROWS):
            for x, c in enumerate(row):
                if 2 <= x < 62 and 2 <= y < 46 and c in '~#':
                    self.f.players[0].update(region=MEADOW, pos=center(x, y))
                    self.f.unstick()
                    a, b = (int(v//24) for v in self.f.players[0]['pos'])
                    self.assertIn(MAPS[self.f.players[0]['region']]['rows'][b][a], PASSABLE, (x, y))

    def test_a_hint_leaves_the_thing_in_use_free(self):
        """The things are found by where the hint is offered (map_detail.js thingAt)."""
        want = dict(mead_swing='oak', mead_hay='rick', mead_kite='kitebench', mead_sluice='sluice', mead_rope='millrope',
                    mead_bees='hive', mead_crow='strawman', mead_pins='pinrow', mead_sheaf='stookmat',
                    mead_champion='champion')
        cells = [[want[p['id']], p['at'][0]+d, p['at'][1]] for p in W.PLAY if p['id'] in want
                 for d in range(p['wide'][0], p['wide'][1]+1)]
        script = '''
          globalThis.ImageData=class{};globalThis.document={documentElement:{classList:{contains:()=>false}},createElement:()=>({getContext:()=>({putImageData(){}})})}
          const url=%s,D=await import(url+'map_detail.js'),L=await import(url+'world/labels.js'),{propSprite}=await import(url+'map_props.js')
          const look={things:%s},c={measureText:s=>({width:s.length*8})},out=[]
          for(const [kind,,,v=0] of look.things) D.baked(kind+':'+v,propSprite(kind,v))
          for(const [kind,i,j] of %s) {
            const x=i*24+12,y=j*24+12,thing=D.thingAt(look,x,y-15),mine=look.things.filter(q=>q[0]===kind).some(q=>Math.abs(q[2]*24+21-thing.y)<1&&Math.abs(q[1]*24+12-x)<100)
            L.begin(0,0,{x:x-300,y:y-200,w:640,h:360},out.length*9,[]);L.person(x,y,0,14).forEach(L.keepFree);L.keepFree(thing.free)
            L.placeHints(c,[{text:'F 试一试\\n好大的窝呀',x,y,up:0,tag:true,color:'#fff'},null],9)
            const h=L.taken().at(-1),f=thing.free
            out.push([kind,i,mine,!!f&&h[0]<f[2]&&h[2]>f[0]&&h[1]<f[3]&&h[3]>f[1]])
          }
          console.log(JSON.stringify(out))''' % (json.dumps(WEB.as_uri()+'/'), json.dumps(W.PROPS), json.dumps(cells))
        got = json.loads(subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, check=True).stdout)
        self.assertEqual([[k, x, True, False] for k, x, _ in cells], got)


del Playing  # its own cases run in test_map_detail

if __name__ == '__main__':
    unittest.main()
