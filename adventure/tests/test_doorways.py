"""In the cell of an open door the key always leads through the door (web/field/nearby.js). A thing, a
person or an egg that can only be used from there could therefore never be used at all.

Asked of the page itself, for every map and every part of the story. Whatever a new map adds to
places, map details, eggs, furniture or people is looked at without a change here. To run it alone:
    cd adventure && PYTHONPATH=server:tests:tools python3 -m unittest test_doorways
"""
import importlib.util
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

from activities import map_play, skills
from stories import eggs
from transport.static_data import DATA, INFO
from world.places import SPOTS
from world.regions import GATES, MAPS, OUTDOORS, PASSABLE, REGION_IDS, SIGNS, TILE, center

HERE = Path(__file__).resolve().parents[1]
WEB = HERE/'web'
PARTS = 7  # Stage.station: how much of the story is over
HOURS = (6, 10, 18.3, 22)
CODE = """
const fs=await import('node:fs'), D=JSON.parse(fs.readFileSync(%s,'utf8')), url=%s
const none=()=>{}, ctx=()=>new Proxy({},{get:(o,k)=>k in o?o[k]:none,set:(o,k,v)=>(o[k]=v,true)})
globalThis.document={documentElement:{lang:'zh',classList:{contains:()=>false},hasAttribute:()=>false},createElement:()=>({width:9,height:9,style:{},getContext:ctx})}
const W=await import(url+'world.js'), C=await import(url+'field/context.js'), n=await import(url+'field/nearby.js')
W.initWorld(D.info,new Proxy({imgs:{}},{get:(o,k)=>k in o?o[k]:none}))
const FEET=[[0,0],[-9,-9],[9,9],[9,-9],[-9,9]], ROUND=[[1,0],[-1,0],[0,1],[0,-1]]
const only=[], never=[]; let asked=0
for(const {z,map,things} of D.maps) {
  const doors=new Set(map.gates.map(g=>g.x+','+g.y)), free=(i,j)=>'.=+,'.includes(map.rows[j]?.[i]??'T')
  // Wherever one can walk to from a door without standing in one.
  const reached=new Set(), next=map.gates.flatMap(g=>ROUND.map(([u,v])=>[g.x+u,g.y+v]))
  while(next.length) {
    const [i,j]=next.pop(), key=i+','+j
    if(reached.has(key) || doors.has(key) || !free(i,j)) continue
    reached.add(key)
    for(const [u,v] of ROUND)next.push([i+u,j+v])
  }
  const works=(thing,[i,j])=>{
    for(const [u,v] of FEET) for(let face=0;face<8;face++) {
      const pos=[i*24+12+u,j*24+12+v], me={face,pos,region:z}, scene={people:[],keeper:null,lines:[null,null],signs:[],routes:[],glints:[],...thing.scene}
      C.setState({players:[me,{face:0,pos:[-900,-900],region:z}],scene:{...scene,trip:{spots:[],...scene.trip}}},0)
      n.forgetInteract(); n.promptNear(...pos)
      if(JSON.stringify(n.interact)===JSON.stringify(thing.id)) return true
    }
    return false
  }
  // From near to far, so most things are found at once.
  const cells=(thing,list)=>[...list].map(q=>q.split(',').map(Number)).map(q=>[Math.hypot(q[0]-thing.at[0],q[1]-thing.at[1]),q]).filter(q=>q[0]<=6).sort((a,b)=>a[0]-b[0]).map(q=>q[1])
  const left=[]
  W.enterRegion(z,map)
  for(const thing of things) { asked++; if(!cells(thing,reached).some(q=>works(thing,q)))left.push(thing) }
  // Without the doors: is it a door that is in the way?
  W.enterRegion(z,{...map,gates:[]})
  for(const thing of left) {
    const at=cells(thing,doors).filter(q=>works(thing,q))
    ;(at.length?only:never).push([z,thing.what,thing.at,at])
  }
}
fs.writeFileSync(%s,JSON.stringify([asked,only,never]))
"""


def stage():
    spec = importlib.util.spec_from_file_location('stage_server', HERE/'tools/stage/server.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.Stage({'rooms': {}})


def things():
    """{region: [thing]}: everything the key can be meant for, each alone on its map."""
    found = [{} for _ in MAPS]

    def add(z, what, at, value, **scene):
        row = dict(what=what, at=list(at), id=value, scene=scene)
        found[z].setdefault(json.dumps([value, row['at'], scene.get('trip')], sort_keys=True), row)

    def spot(s, z):
        add(z, f"place '{s['id']}' ({s['name']})", (s['x'], s['y']), dict(site=s['id']), trip=dict(spots=[s]))

    for s in SPOTS.values():
        spot(s, s['z'])
    for z, x, y, name in SIGNS:
        add(z, f'signpost ({name})', (x, y), dict(sign=z))
    for p in map_play.SPOTS.values():
        x, y = p['at']
        add(p['z'], f"thing '{p['id']}' ({p['name']})", (x, y), dict(play=p['id']),
            play=[dict({k: v for k, v in p.items() if not callable(v)}, x=x, y=y)])
    for o in skills.OBSTACLES:
        add(o['z'], f"obstacle {o['id']} ({o['kind']})", (o['x'], o['y']), dict(skill=o['id']), obstacles=[o])
    for egg in eggs.TABLE.values():
        if not egg.place and egg.start == 'press':
            add(egg.z, f"egg '{egg.id}' ({egg.name})", egg.at, dict(site=egg.key),
                trip=dict(eggs=dict(here=[[egg.key, *egg.at, egg.name, egg.verb, 1]])))
    for z, m in enumerate(MAPS):
        for n, (name, x, y, w, h, *_) in enumerate(m.get('furniture') or []):
            if name:  # without a name it only blocks (world/rooms)
                add(z, f'furniture {n} ({name})', (x+(w-1)/2, y+(h-1)/2), dict(prop=n))
        if m.get('inspect'):
            add(z, 'the thing of the room', m['inspect'], 'inspect')
    # What the game itself shows: places moved by a story, people, creatures, small things.
    s = stage()
    for part in range(PARTS):
        for hour in HOURS:
            s.new()
            s.station(part)
            s.clock(hour)
            for z in range(len(MAPS)):
                for p in s.f.players:
                    p.update(region=z, pos=list(center(GATES[z][0]['x'], GATES[z][0]['y'])), face=0)
                s.quiet()
                scene = s.room.game.view(0)['scene']
                for q in scene['trip'].get('spots', []):
                    spot(q, z)
                for q in scene.get('play') or []:
                    add(z, f"thing '{q['id']}' ({q['name']})", (q['x'], q['y']), dict(play=q['id']), play=[q])
                for q in scene['people']:
                    add(z, f'person {q[0]} ({q[1]})', q[3:5], dict(talk=q[0]), people=[q])
                if scene.get('keeper'):
                    add(z, f"the shop's helper ({scene['keeper'][0]})", scene['keeper'][3:5], 'counter',
                        keeper=scene['keeper'])
                gym = scene.get('gym')
                for n, x, y, verb in gym['devices'] if gym else []:
                    add(z, f'device {n} of the gym ({verb})', (x, y), dict(gym=dict(use=n)), gym=gym)
                for q in scene.get('gymStaff') or [] if gym else []:
                    add(z, f"gym trainer '{q['id']}'", [v//TILE for v in q['pos']], dict(gym=dict(talk=q['id'])),
                        gym=dict(gym, devices=[]), gymStaff=[q])
    return [list(rows.values()) for rows in found]


def check(rows, maps=None):
    """(how many were asked, those only usable from a doorway, those never usable by walking)."""
    maps = [dict(z=z, things=row, map=maps[z] if maps else DATA['region-%d.json' % z]) for z, row in enumerate(rows)]
    with tempfile.TemporaryDirectory() as tmp:
        given, got = Path(tmp)/'given.json', Path(tmp)/'got.json'
        given.write_text(json.dumps(dict(info=INFO['info.json'], maps=maps)))
        run = subprocess.run(['node', '--input-type=module', '-e',
                              CODE % (json.dumps(str(given)), json.dumps(WEB.as_uri()+'/'), json.dumps(str(got)))],
                             capture_output=True, text=True, timeout=170)
        if run.returncode:
            raise AssertionError(run.stderr[-2000:])
        return json.loads(got.read_text())


def report(only):
    return ''.join(f'\n  {REGION_IDS[z]}: {what} at {tuple(at)} can only be used from the doorway {tuple(cells[0])}, '
                   'where the key always opens the door. Move it, so that it can be used from a cell beside.'
                   for z, what, at, cells in only)


# On the island in the lake: one gets there on a partner's back, and nothing leads there on foot.
# The trunk there has two seats, so it is asked twice. So is the shadow at the spring: from the list of places, and as it is
# seen in the rain once the story of the lake is over (Stage.station).
BY_WATER = [['starfall_lake', "place 'lake_island' (返回湖岸)"], *[['starfall_lake', "place 'suicune' (泉边的影子)"]]*2,
            *[['starfall_lake', "thing 'lake_log' (岛上的老树干)"]]*2]


class Doorways(unittest.TestCase):
    maxDiff = None

    def test_nothing_has_to_be_used_from_a_doorway(self):
        rows = things()
        asked, only, never = check(rows)
        self.assertEqual(sum(map(len, rows)), asked)
        self.assertFalse(only, report(only))
        self.assertEqual(BY_WATER, sorted([REGION_IDS[z], what] for z, what, _, _ in never),
                         'things nobody can use on foot; move what is new here next to open ground')
        # Every kind of thing has been asked for, on every map with things of its own.
        whats = {thing['what'].split(' ')[0] for row in rows for thing in row}
        self.assertLessEqual({'place', 'signpost', 'thing', 'obstacle', 'furniture', 'person', 'the'}, whats)
        self.assertTrue(all(rows[:OUTDOORS]))

    def test_the_check_finds_what_it_looks_for(self):
        # A thing behind a wall, two cells from the door and three from the way in front of it.
        rows = ['TTTTTTT', 'TTTTTTT', 'TTTTTTT', 'TTT.TTT', 'T.....T', 'T.....T', 'TTTTTTT']
        door = dict(x=3, y=3, to=1, landing=[4, 24], name='松针坡', kind='gate', ferry=False)
        place = dict(DATA['region-0.json'], rows=rows, gates=[door])

        def spot(x, y):
            return dict(what="place 'x'", at=[x, y], id=dict(site='x'),
                        scene=dict(trip=dict(spots=[dict(id='x', x=x, y=y, name='x', kind='clue', form='')])))
        asked, only, never = check([[spot(3, 1), spot(3, 4), spot(3, 3), spot(0, 0)]], [place])
        self.assertEqual(4, asked)
        self.assertEqual([[0, "place 'x'", [3, 1], [[3, 3]]]], only)
        self.assertEqual([[0, "place 'x'", [0, 0], []]], never)
        self.assertIn("mist_pines: place 'x' at (3, 1) can only be used from the doorway (3, 3)", report(only))


class Ferries(unittest.TestCase):
    def test_the_head_of_a_pier_is_for_the_boat(self):
        """Water is on every side there, and the button cast a line instead: from every cell around it, corners too, in eight directions."""
        ferries = [(z, n, g['x'], g['y']) for z, gates in enumerate(GATES) for n, g in enumerate(gates) if g.get('ferry')]
        self.assertTrue(ferries)
        for z, n, x, y in ferries:
            rows = MAPS[z]['rows']
            cells = [(a, b) for a in (x-1, x, x+1) for b in (y-1, y, y+1) if rows[b][a] in PASSABLE]
            water = next((x+a, y+b) for a in range(-3, 4) for b in range(-3, 4) if rows[y+b][x+a] == '~')
            with tempfile.TemporaryDirectory() as tmp:
                path = Path(tmp)/'d.json'
                path.write_text(json.dumps(dict(info=INFO['info.json'], map=DATA['region-%d.json' % z])))
                js = """
                  const fs=await import('node:fs'), D=JSON.parse(fs.readFileSync(%s,'utf8')), url=%s
                  const none=()=>{}, ctx=()=>new Proxy({},{get:(o,k)=>k in o?o[k]:none,set:(o,k,v)=>(o[k]=v,true)})
                  globalThis.document={documentElement:{lang:'zh',classList:{contains:()=>false},hasAttribute:()=>false},createElement:()=>({width:9,height:9,style:{},getContext:ctx})}
                  const W=await import(url+'world.js'), C=await import(url+'field/context.js'), n=await import(url+'field/nearby.js')
                  W.initWorld(D.info,new Proxy({imgs:{}},{get:(o,k)=>k in o?o[k]:none})); W.enterRegion(%d,D.map)
                  const got=[]
                  for(const [i,j] of %s) for(let face=0;face<8;face++) {
                    const pos=[i*24+12,j*24+12]
                    C.setState({players:[{face,pos,region:%d},{face:0,pos:[-900,-900],region:%d}],scene:{people:[],keeper:null,lines:[null,null],signs:[],routes:[],glints:[],cast:%s,trip:{spots:[]}}},0)
                    n.forgetInteract(); n.promptNear(...pos); got.push(n.interact)
                  }
                  // Somebody nearer than the boat, whom one does not look at either: the key is for them, not for the boat.
                  const near=[]
                  for(const [i,j] of %s) for(let face=0;face<8;face++) {
                    const pos=[i*24+12,j*24+12], g=D.map.gates[%d], [p,q]=[2*i-g.x,2*j-g.y]
                    if(Math.max(Math.abs(p-i),Math.abs(q-j))>1||p===i&&q===j||Math.hypot(p-i,q-j)*21>n.INTERACTION_REACH.outdoor[1]||n.facingTarget(face,g.x*24+12-pos[0]-(p-i)*3,g.y*24+12-pos[1]-(q-j)*3)) continue
                    C.setState({players:[{face,pos:[pos[0]+(p-i)*3,pos[1]+(q-j)*3],region:%d},{face:0,pos:[-900,-900],region:%d}],scene:{people:[[7,'x',null,p,q]],keeper:null,lines:[null,null],signs:[],routes:[],glints:[],cast:null,trip:{spots:[]}}},0)
                    n.forgetInteract(); n.promptNear(pos[0]+(p-i)*3,pos[1]+(q-j)*3); near.push([n.interact?.talk===7, face, i, j])
                  }
                  got.push(...near.filter(([ok])=>!ok).map(q=>'boat first '+q))
                  console.log(JSON.stringify(got))""" % (json.dumps(str(path)), json.dumps(WEB.as_uri()+'/'), z, json.dumps(cells), z, z, json.dumps(water), json.dumps(cells), n, z, z)
                r = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=60)
            self.assertEqual('', r.stderr[-900:])
            self.assertEqual({n}, set(json.loads(r.stdout)), (REGION_IDS[z], cells))

if __name__ == '__main__':
    unittest.main()
