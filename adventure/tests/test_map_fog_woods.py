"""The map of the Misty Woods: its places and small things can be walked to, old saves are moved out
of what is a tree now, and the fog opens where somebody stands, a lamp burns or a bell was rung.
"""
import json
import subprocess
import unittest
from collections import deque
from pathlib import Path

from activities import map_play as P
from rooms.saves import REMODELED_REGIONS, town_walkable
from world import map_detail as D
from world.places import SPOTS
from world.regions import GATES, MAPS, PASSABLE, Z, cell, center, clear, neighbours

WEB = Path(__file__).parents[1] / 'web'
WOODS = Z('fog_woods')
HERE = {k: s for k, s in P.SPOTS.items() if s['z'] == WOODS}
FAKE = '''
  let made=0
  const context=log=>new Proxy({},{get:(o,k)=>k in o?o[k]:k==='createRadialGradient'?()=>({addColorStop(){}}):k==='createImageData'?(w,h)=>({data:new Uint8ClampedArray(w*h*4)}):(...a)=>{log?.push([String(k),o.globalCompositeOperation,...a.filter(v=>typeof v==='number')])},set:(o,k,v)=>(o[k]=v,true)})
  const logs=[], canvases=[]
  globalThis.document={createElement:()=>{made++;const log=[];logs.push(log);const c=context(log);const o={height:0,getContext:()=>c,log};let w=0;Object.defineProperty(o,'width',{get:()=>w,set:v=>{w=v;if(v%128===0&&v>128)canvases.push(v)}});return o}}
'''


def node(js):
    out = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=60)
    if out.returncode:
        raise AssertionError(out.stderr[-1500:])
    return json.loads(out.stdout)


class Tracks(unittest.TestCase):
    """The words speak of footprints: they have to be there, also under whoever stands and reads them."""
    def drawn(self, spots, view='{x:700,y:150,w:640,h:360}'):
        return node(f"""
          const {{tracks}}=await import({json.dumps((WEB/'maps/fog_woods_prints.js').as_uri())}), out=[], objects=[]
          tracks({{art:{{oval:(x,y,w,h,hue)=>out.push([x,y,w,h,hue])}},trip:{{spots:{json.dumps(spots)}}},view:{view},objects}})
          objects.forEach(o=>o[1]()); console.log(JSON.stringify([objects.map(o=>o[0]),out]))""")

    def test_the_rows_are_seen_beside_whoever_stands_on_them(self):
        for key, view in (('fog_print0', '{x:700,y:150,w:640,h:360}'), ('fog_print1', '{x:900,y:650,w:640,h:360}')):
            with self.subTest(key):
                depth, ovals = self.drawn([dict(id=key)], view)
                self.assertEqual([-1], depth)  # on the ground, under everybody
                x, y = center(SPOTS[key]['x'], SPOTS[key]['y'])
                pads = [q for q in ovals if q[2] == 2.4]
                free = [q for q in pads if not (abs(q[0]-x) < 14 and -44 < q[1]-y < 9)]
                self.assertGreaterEqual(len(free), 5)
                self.assertLess(min(abs(q[0]-x)+abs(q[1]-y) for q in pads), 24)
                light = lambda hue: sum(int(hue[n:n+2], 16) for n in (1, 3, 5))
                mud = light('#857254')
                self.assertIn('#85725499', {q[4] for q in ovals})
                # Clear enough to read, not so bright that it looks like something laid on the ground.
                self.assertTrue(all(100 < mud-light(q[4]) < 220 for q in pads))

    def test_they_begin_on_land_and_meet_the_water(self):
        rows = MAPS[WOODS]['rows']
        ways = node(f"""const {{TRACKS}}=await import({json.dumps((WEB/'maps/fog_woods_prints.js').as_uri())}); console.log(JSON.stringify(TRACKS))""")
        for way, wet in ((ways['fog_print0'], -1), (ways['fog_print1'], 0)):
            x, y = (int(v) for v in way[wet])
            self.assertTrue(any(rows[y+b][x+a] == '~' for a in (-1, 0, 1) for b in (-1, 0, 1)), way[wet])
            for a, b in way:
                self.assertIn(rows[int(b)][int(a)], PASSABLE, (a, b))

    def test_only_while_the_story_speaks_of_them(self):
        self.assertEqual([[], []], self.drawn([dict(id='fog_bridge')]))
        self.assertEqual([[], []], self.drawn([dict(id='fog_print0')], '{x:0,y:800,w:400,h:300}'))


class Layout(unittest.TestCase):
    def reach(self, start, shut=()):
        seen, todo = {start}, deque([start])
        while todo:
            for q in neighbours(*todo.popleft()):
                if q not in seen and q not in shut and MAPS[WOODS]['rows'][q[1]][q[0]] in PASSABLE:
                    seen.add(q)
                    todo.append(q)
        return seen

    def test_every_district_story_place_and_small_thing_can_be_walked_to(self):
        seen = self.reach((10, 24))
        places = {'halt': (18, 6), 'nets': (24, 10), 'hollow': (30, 18), 'clearing': (53, 13), 'gate': (59, 24),
                  'still pool': (14, 36), 'lower shore': (48, 35), 'ditch': (47, 42), 'deep wood': (30, 40), 'cabin': (23, 6),
                  **{k: (s['x'], s['y']) for k, s in SPOTS.items() if s['z'] == WOODS},
                  **{g['name']: (g['x'], g['y']) for g in GATES[WOODS]}, **{k: s['at'] for k, s in HERE.items()}}
        for name, at in places.items():
            self.assertIn(at, seen, name)

    def test_nobody_stands_on_the_low_stump_of_the_fox(self):
        seen = self.reach((10, 24))
        self.assertFalse(clear(center(32, 26), WOODS))
        self.assertTrue({(31, 27), (33, 27), (32, 28), (32, 27), (32, 25)} <= seen)

    def test_nobody_on_the_road_seems_to_stand_on_the_rim_of_the_stump(self):
        """Its upper edge lies below the lowest place on the road behind it, so ground shows between feet and wood."""
        (x, y), = [(i, j) for kind, i, j, *_ in D.PROPS['fog_woods'] if kind == 'fw_foxstump']
        self.assertTrue(clear(center(x, y-1), WOODS))
        top = node(f"""
          const {{Pix}}=await import({json.dumps((WEB/'maps/pix.js').as_uri())}), things=(await import({json.dumps((WEB/'maps/fog_woods_things.js').as_uri())})).default
          const [w,h,ax,ay,paint]=things.fw_foxstump, p=new Pix(w,h,ax,ay); paint(p,0)
          let top=h
          for(let j=h-1;j>=0;j--)for(let i=ax-17;i<=ax+17;i++)if(p.data[(j*w+i)*4+3]>200)top=j
          console.log(JSON.stringify(top-ay))""")
        self.assertGreater(y*24+21+top, y*24)

    def test_no_open_ground_is_cut_off(self):
        """The terrain turns ground nobody can get to into rock, bare brown slabs in the picture. Whatever is closed
        is closed by a tree or a thing in the map's own tables."""
        from world.maps.fog_woods import ISLET
        rows = MAPS[WOODS]['rows']
        rock = {(x, y) for y, r in enumerate(rows) for x, k in enumerate(r) if k == 'R'}
        self.assertEqual(rock, {(x, 36) for x in ISLET})
        shut = {tuple(q) for g in GATES[WOODS] for q in g.get('fence', ())}
        seen = self.reach((10, 24), shut)
        self.assertTrue({(13, 35), (8, 32), (3, 35), (4, 38), (8, 41), (12, 40)} <= seen)  # all around the pool

    def test_a_bell_in_the_picture_is_a_bell_one_can_ring(self):
        js = f'''import {{BELLS}} from {json.dumps((WEB / 'maps/fog_woods_live.js').as_uri())}
          console.log(JSON.stringify(BELLS))'''
        posts = {(x, y) for kind, x, y, *_ in D.PROPS['fog_woods'] if kind == 'fw_bellpost'}
        bells = node(js)
        self.assertEqual(posts, {(x, y) for _, x, y in bells})
        for key, x, y in bells:
            self.assertEqual((x, y+1), HERE[key]['at'])

    def test_the_gate_is_a_pair_of_stones_on_both_sides_of_the_road(self):
        a, b = sorted((x, y) for kind, x, y, *_ in D.PROPS['fog_woods'] if kind == 'fw_gate')
        gate = next(g for g in GATES[WOODS] if (g['x'], g['y']) == (59, 24))
        self.assertEqual((a[0], b[0]), (59, 59))
        self.assertTrue(a[1] < gate['y'] < b[1])
        self.assertTrue({(59, y) for y in range(a[1]+1, b[1])} <= {tuple(q) for q in gate['fence']})

    def test_both_see_the_eyes_in_the_hollow_log(self):
        log = next((x, y) for kind, x, y, *_ in D.PROPS['fog_woods'] if kind == 'fw_hollowlog')
        eyes = log[0]*24+12-29, log[1]*24+21-18
        x, y = HERE['fw_den']['at']
        for step in HERE['fw_den']['wide']:
            left, foot = (x+step)*24+12, y*24+12
            # A person is drawn about 11 to each side and 40 up from the feet.
            self.assertFalse(left-11 < eyes[0] < left+11 and foot-40 < eyes[1] < foot, step)

    def test_the_net_keeps_away_from_the_door_and_the_sign_from_granny(self):
        for kind, x, y, *_ in D.PROPS['fog_woods']:
            if kind == 'fw_net':
                self.assertFalse(any((a, b) in {(22, 7), (23, 7), (24, 7), (23, 8)} for a in range(x, x+4) for b in (y-1, y)), (x, y))

    def test_the_timber_track_runs_from_the_halt_to_the_clearing_and_can_be_crossed(self):
        rows = MAPS[WOODS]['rows']
        rail = next(d for d in D.DECALS['fog_woods'] if d[0] == 'fw_rails')[5]
        self.assertTrue(any(16 <= x <= 20 and 6.5 < y < 8 for x, y, _ in rail))  # along the platform
        self.assertGreater(rail[-1][0], 53)
        shut = [(x, y) for x, y, _ in rail if x > 11 and rows[round(y)][round(x)] in 'TR']
        self.assertEqual(shut, [])

    def test_mushrooms_grow_in_places_not_everywhere(self):
        from world.looks import LOOKS
        self.assertNotIn('mushroom-purple', str(LOOKS['fog_woods'].get('detail')))
        groups = next(d for d in D.DECALS['fog_woods'] if d[0] == 'fw_shrooms')[5]
        self.assertLess(sum(3.2*far*far for _, _, far, _ in groups), 64*48*.04)

    def test_an_old_save_in_what_is_a_tree_now_is_moved_out(self):
        self.assertIn(WOODS, REMODELED_REGIONS)
        for old in ((4, 14), (22, 38), (50, 28), (56, 34), (32, 13)):
            pos = town_walkable(center(*old), WOODS)
            self.assertTrue(clear(pos, WOODS), (old, cell(pos)))


class Fog(unittest.TestCase):
    def draw(self, body):
        return node(f'''{FAKE}
          import {{fog, hue, noiseAt, THICK}} from {json.dumps((WEB / 'maps/fog_woods_fog.js').as_uri())}
          const view={{x:400,y:300,w:430,h:240}}, c=context()
          {body}''')

    def test_no_canvas_is_made_after_the_first_picture(self):
        """New canvases in every frame are what makes a game stutter."""
        out = self.draw('''fog(c,view,{t:1,thick:2,opens:[[600,400,0,1]]});const first=made
          for(let n=0;n<300;n++)fog(c,{...view,x:400+n*3},{t:1+n/60,thick:n%3,minutes:n*5,opens:[[600+n,400,0,1]]})
          console.log(JSON.stringify([first,made]))''')
        self.assertEqual(out[0], out[1])

    def test_it_opens_only_for_what_is_in_view(self):
        out = self.draw('''fog(c,view,{t:1,thick:2,opens:[[600,400,0,1],[620,420,60,.5],[9000,9000,80,1],[600,400,80,0]]})
          console.log(JSON.stringify(logs.flat().filter(q=>q[0]==='drawImage'&&q[1]==='destination-out').length))''')
        self.assertEqual(2, out)

    def test_the_banks_meet_at_their_edges(self):
        out = self.draw('console.log(JSON.stringify([0,31,77].map(y=>Math.abs(noiseAt(0,y)-noiseAt(128,y)))))')
        self.assertLess(max(out), 1e-9)

    def test_every_bank_is_one_draw_from_within_its_picture(self):
        """Two draws side by side show their common edge as a line across the fog."""
        out = self.draw('''fog(c,view,{t:1});let bad=0,n=0
          for(let k=0;k<400;k++){for(const l of logs)l.length=0
            const big=k%9===0?{x:0,y:0,w:1536,h:1152}:{...view,x:k*7.3,y:k*3.1}
            fog(c,big,{t:k*2.7,thick:k%3,opens:[]})
            const banks=logs.flat().filter(q=>q[0]==='drawImage'&&q[1]==='source-over');n+=banks.length
            for(const [,,u,v,w,h] of banks)if(!(u>=0&&v>=0&&u+w<=canvases.at(-1)&&v+h<=canvases.at(-1)))bad++}
          console.log(JSON.stringify([bad,n]))''')
        self.assertEqual([0, 800], out)

    def test_apart_one_sees_only_what_is_near(self):
        thick = self.draw('console.log(JSON.stringify(THICK))')
        self.assertGreater(thick['2'][0], .95)
        self.assertLess(thick['1'][0], .3)

    def test_the_evening_is_grey_and_violet_not_golden(self):
        js = f'''import {{moodAt}} from {json.dumps((WEB / 'daylight.js').as_uri())}
          const at=(h,look)=>{{const m=moodAt(h*60,undefined,{{look}});return [...m.land,m.sun[3]]}}
          console.log(JSON.stringify([16.9,17.8,18.2].map(h=>[at(h,{{fog:true,veil:true}}),at(h,{{fog:true}})])))'''
        for (r, _, b, sun), (r0, _, b0, sun0) in node(js):
            self.assertGreater(b, r-.03)
            self.assertGreater(r0, b0)
            self.assertLess(sun, sun0)

    def test_it_is_darker_at_night(self):
        day, night = self.draw('console.log(JSON.stringify([hue(720),hue(0)]))')
        self.assertLess(sum(night), sum(day) * .7)


class Trees(unittest.TestCase):
    def test_they_differ_and_hide_nobody(self):
        rows = [''.join(r) for r in MAPS[WOODS]['rows']]
        js = f'''import trees from {json.dumps((WEB / 'maps/fog_woods_trees.js').as_uri())}
          const rows={json.dumps(rows)}, at=[]
          rows.forEach((r,j)=>[...r].forEach((k,i)=>{{if(k==='T')at.push([i,j,trees.pick(rows,i,j)])}}))
          const high=[...Array(trees.count).keys()].map(n=>{{const p=trees.paint(n);let y=0
            while(y<p.h&&!p.data.subarray(y*p.w*4,(y+1)*p.w*4).some(v=>v))y++;return [p.ay-y,p.w,p.h,p.ax,p.ay]}})
          console.log(JSON.stringify([at,high,trees.count,trees.logs]))'''
        at, high, count, logs = node(js)
        kind = {(x, y): n for x, y, n in at}
        self.assertEqual(count, len(set(kind.values())))  # every picture is used
        self.assertLess(max(list(kind.values()).count(n) for n in range(count)), len(at) * .12)
        same = [c for c, n in kind.items() if n in (kind.get((c[0]-1, c[1])), kind.get((c[0], c[1]-1)))]
        self.assertLess(len(same), len(at) * .06)
        # Fallen trunks lie alone; in a heap they look like a ladder.
        down = [c for c, n in kind.items() if n in logs]
        self.assertGreater(len(down), 5)
        self.assertEqual([], [(a, b) for a in down for b in down if a < b and max(abs(a[0]-b[0]), abs(a[1]-b[1])) < 3])
        for tall, w, h, ax, ay in high:
            self.assertEqual((144, 140, 72, 128), (w, h, ax, ay))
            self.assertLess(tall, 126)
        # Right below open ground nothing stands higher than somebody who walks there needs to be seen.
        for (x, y), n in kind.items():
            for far, most in ((1, 45), (2, 70), (3, 94)):
                if y >= far and any(q in '.,=+' for q in rows[y-far][max(0, x-1):x+2]):
                    self.assertLess(high[n][0], most, (x, y))
                    break


    def test_the_head_of_whoever_stands_anywhere_can_be_seen(self):
        rows = [''.join(r) for r in MAPS[WOODS]['rows']]
        shut = {tuple(q) for g in GATES[WOODS] for q in g.get('fence', ())}
        stand = [q for q in Layout.reach(self, (10, 24), shut) if q not in shut]
        self.assertGreater(len(stand), 900)
        js = f'''import t from {json.dumps((WEB / 'maps/fog_woods_trees.js').as_uri())}
          import T from {json.dumps((WEB / 'maps/fog_woods_things.js').as_uri())}
          import {{Pix}} from {json.dumps((WEB / 'maps/pix.js').as_uri())}
          const rows={json.dumps(rows)},props={json.dumps(D.PROPS['fog_woods'])},list=[],bad=[],P=[...Array(t.count).keys()].map(n=>t.paint(n))
          rows.forEach((r,j)=>[...r].forEach((k,i)=>{{if(k==='T')list.push([i,j,P[t.pick(rows,i,j)]])}}))
          for(const [k,i,j,v=0] of props){{const [w,h,x,y,f]=T[k],p=new Pix(w,h,x,y);f(p,v);p.ax=x;p.ay=y;list.push([i,j,p])}}
          {json.dumps(stand)}.forEach(([i,j])=>{{
            // In the middle of the cell and near its four edges: the head is 20 wide, 18 to 36 above the feet.
            for(const [dx,dy] of [[0,0],[0,-10],[0,9],[-9,0],[9,0]]){{ const px=i*24+12+dx,py=j*24+12+dy,seen=new Uint8Array(360)
              for(const [a,b,p] of list){{ const u=px-10-a*24-12+p.ax,v=py-36-b*24-21+p.ay
                if(b*24+21<=py||u>=p.w||v>=p.h||u<-20||v<-18)continue
                for(let y=0;y<18;y++)for(let x=0;x<20;x++)if(u+x>=0&&u+x<p.w&&v+y>=0&&v+y<p.h&&p.data[((v+y)*p.w+u+x)*4+3]>150)seen[y*20+x]=1 }}
              const share=seen.reduce((q,s)=>q+s,0)/360;if(share>.6)bad.push([i,j,dx,dy,share]) }} }})
          console.log(JSON.stringify(bad))'''
        self.assertEqual(node(js), [])

class Bridges(unittest.TestCase):
    def test_every_deck_is_a_whole_rectangle(self):
        rows = MAPS[WOODS]['rows']
        left = {(x, y) for y, r in enumerate(rows) for x, k in enumerate(r) if k == '+'}
        while left:
            deck, todo = set(), [next(iter(left))]
            while todo:
                q = todo.pop()
                if q in left:
                    left.discard(q)
                    deck.add(q)
                    todo.extend(neighbours(*q))
            xs, ys = [x for x, _ in deck], [y for _, y in deck]
            self.assertEqual(len(deck), (max(xs)-min(xs)+1)*(max(ys)-min(ys)+1), sorted(deck))


class Parting(unittest.TestCase):
    def test_the_mist_can_put_the_two_down_anywhere_there(self):
        for columns, lines in ((range(28, 33), range(19, 23)), (range(7, 11), range(12, 16))):
            self.assertEqual([], [(x, y) for y in lines for x in columns if not clear(center(x, y), WOODS)])


class Cabin(unittest.TestCase):
    def test_one_can_go_in_and_out(self):
        cabin = Z('room.fog_halt')
        door = next(g for g in GATES[WOODS] if g['to'] == cabin)
        back = next(g for g in GATES[cabin] if g['to'] == WOODS)
        self.assertEqual((23, 6), (door['x'], door['y']))
        self.assertTrue(clear(center(*door['landing']), cabin))
        self.assertTrue(clear(center(*back['landing']), WOODS))


if __name__ == '__main__':
    unittest.main()
