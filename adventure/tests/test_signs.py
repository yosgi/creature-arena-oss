import gzip
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

from field.catalog import WORLD
from field.signs import GOALS, migrate_signs
from field.wild import Field
from rooms import saves
from rooms.room import Room
from world.places import SPOTS
from world.regions import (
    GATES, HOME, MAPS, NAMES, OUTDOORS, SIGNS, TOWN, Z, ZONES, center, clear, next_gate, route,
    sign_landing,
)


class SignTest(unittest.TestCase):
    def setUp(self):
        self.f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], False, seed=3)
        self.a, self.b = self.f.players

    def run_until_idle(self, seat, steps=500):
        for _ in range(steps):
            self.f.tick(.075)
            if not self.f.walk_to[seat]:
                break

    def place(self, seat, z, cell_xy):
        self.f.players[seat].update(region=z, pos=center(*cell_xy))

    def test_signs_layout(self):
        self.assertEqual(len(SIGNS), OUTDOORS)
        self.assertEqual(WORLD['signs'][TOWN][0], TOWN)
        for z, x, y, name in SIGNS:
            self.assertTrue(name.startswith(NAMES[z]))
            # in large towns the signpost stands on the paved square
            self.assertIn(MAPS[z]['rows'][y][x], '.,=' if ZONES[z].get('town') else '.,')
            # The landing cell can be reached from the centre and is on no exit.
            landing = sign_landing(z)
            self.assertTrue(clear(center(*landing), z))
            self.assertTrue(route(HOME, center(*landing), z, travel=True))
            self.assertFalse(any((g['x'], g['y']) == (x, y) for g in GATES[z]))

    def test_town_unlocked_at_start(self):
        self.assertEqual(self.f.signs, [{TOWN}, {TOWN}])
        self.assertEqual(self.f.view(0)['signs'], [TOWN])

    def test_unlock_by_walking_and_reading(self):
        f = self.f
        self.place(0, 5, (32, 24))
        f.act(0, 'sign', 5)
        self.assertEqual(f.walk_to[0][1], ('sign', 5))
        self.run_until_idle(0)
        self.assertIn(5, f.signs[0])
        self.assertTrue(f.want_save)
        self.assertIn(5, f.signs[1])  # for the friend too, wherever they are
        self.assertIn('风车草原路牌', f.log[0][-1])
        self.assertEqual(f.view(0)['signs'], [5, TOWN])
        # The second look: progress of the zone and a hint for the next place.
        f.act(0, 'sign', 5)
        text = f.view(0)['notice'][1]
        self.assertIn('已调查', text)
        self.assertIn('物种', text)
        self.assertIn('下一处', text)

    def test_cannot_read_sign_of_another_region(self):
        f = self.f
        f.act(0, 'sign', 5)  # the trainer is in Tide town
        self.assertIsNone(f.walk_to[0])
        for bad in (-1, 12, 99, '5', None, [5], 5.0):
            f.act(0, 'sign', bad)
            f.act(0, 'warp', bad)
        self.assertEqual(f.signs[0], {TOWN})
        self.assertEqual(self.a['region'], TOWN)

    def test_warp_to_unlocked_sign(self):
        f = self.f
        f.signs[0].add(7)
        self.place(0,TOWN,sign_landing(TOWN))
        before = f.warped[0]
        f.act(0, 'warp', 7)
        self.assertEqual(self.a['region'], TOWN)  # the friend is far away and is asked first
        f.act(1, 'along', [f.departing_view(1)['ticket'], True])
        self.assertEqual(self.a['region'], 7)
        self.assertEqual(self.a['pos'], center(*sign_landing(7)))
        self.assertGreaterEqual(f.grace[0], f.now + 3 - 1e-9)
        self.assertEqual(f.warped[0], before + 1)
        self.assertEqual(self.b['region'], 7)  # friends travel together
        self.assertIn('星落湖', f.view(0)['notice'][1])

    def test_warp_rejections(self):
        f = self.f
        # not unlocked
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], TOWN)
        self.assertEqual(f.notices[0][1], '现在走不开')
        f.signs[0].add(3)
        # indoors
        self.a.update(region=OUTDOORS, pos=center(5, 7))
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], OUTDOORS)
        self.a.update(region=TOWN, pos=HOME.copy())
        f.act(0,'warp',3)
        self.assertEqual(self.a['region'],TOWN)
        self.assertIn('靠近',f.notices[0][1])
        self.place(0,TOWN,sign_landing(TOWN))
        # busy: talking, fishing or on the way somewhere
        f.life.talk[0] = 1
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], TOWN)
        f.life.talk[0] = None
        f.walk_to[0] = (HOME, ('gate', GATES[TOWN][0]))
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], TOWN)
        f.walk_to[0] = None
        # With a result open, act only accepts ok.
        f.results[0] = dict(kind='wildResult')
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], TOWN)
        f.results[0] = None
        # A friend in battle is not left behind.
        self.b['battling'] = True
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], TOWN)
        self.b['battling'] = False
        f.act(0, 'warp', 3)
        self.assertEqual(TOWN, self.a['region'])
        self.b['pos'] = [self.a['pos'][0]+40, self.a['pos'][1]]  # came over
        f.act(0, 'warp', 3)
        self.assertEqual([3, 3], [self.a['region'], self.b['region']])

    def test_warp_during_battle_is_ignored(self):
        f = self.f
        f.signs[0].add(3)
        m = next(m for m in f.local[TOWN].values())
        m['pos'] = [self.a['pos'][0] + 20, self.a['pos'][1]]
        f.start(0, m)
        f.act(0, 'warp', 3)
        self.assertEqual(self.a['region'], TOWN)
        f.fights[0].game.close()

    def test_solo_companion_follows(self):
        f = Field([dict(partner=0), dict(partner=1)], True, seed=4)
        f.signs[0].add(6)
        f.players[0].update(region=TOWN,pos=center(*sign_landing(TOWN)))
        f.act(0, 'warp', 6)
        self.assertEqual([p['region'] for p in f.players], [6, 6])
        self.assertNotEqual(f.players[0]['pos'], f.players[1]['pos'])
        self.assertTrue(all(clear(p['pos'], 6) for p in f.players))
        for _ in range(20):
            f.tick(.075)

    def test_goal_view(self):
        f = self.f
        g = f.view(0)['goal']
        self.assertEqual(g['id'], GOALS[0])
        # Haiyin moved to the gym beside the lighthouse: the arrow first points at its door in
        # town.
        self.assertEqual(g['z'], SPOTS['tide']['z'])
        self.assertEqual(GATES[TOWN][g['via']]['to'], SPOTS['tide']['z'])
        f.seen[0]['tide'] = '胜利'
        g = f.view(0)['goal']
        # The bamboo flute was not picked up yet: point at the flute first.
        self.assertEqual((g['id'], g['z']), ('flute', 5))
        self.assertEqual(g['via'], next_gate(TOWN, 5))
        self.assertEqual(GATES[TOWN][g['via']]['to'], 5)
        f.flags['road'] = 'done'
        self.assertEqual(f.view(0)['goal']['id'], 'wind')
        # Indoors: through the exit.
        self.a.update(region=OUTDOORS, pos=center(5, 7))
        self.assertEqual(f.view(0)['goal']['via'], 0)
        for k in GOALS:
            f.seen[0][k] = 'done' if k == 'lamplight' else '胜利'
        # The old school depends on the ending after class, not on a win (stories/school.py).
        f.flags['school_end'] = 'stay'
        f.flags['bay'] = f.flags['bay_photo'] = f.flags['bay_photo_given'] = '1'  # the bay also needs the old photo, brought to Ampharos
        f.flags['village'] = '散去幻境'  # the red rock valley only depends on the final decision
        f.flags['bridge'] = '1'  # the broken bridge is over once it has been crossed
        # All home goals are done: point on to the twin gym of Maple Bridge.
        self.assertEqual(f.view(0)['goal']['id'], 'maple')
        # The friend's progress does not affect one's own goal.
        self.assertEqual(f.view(1)['goal']['id'], 'tide')

    def test_after_the_woods_the_story_goes_in_order(self):
        """After the misty woods the goals follow the story one by one, without jumping to Maple
        Bridge because the woods used to be chapter four, and without falling levels.
        """
        f = self.f
        f.tide_story.update(active=True, accepted=True, met=True, heard=True, choice=['give','give'])
        f.visited = [set(range(OUTDOORS))]*2
        for p in f.players: p.update(region=Z('fog_woods'), pos=center(30, 25))
        f.fog_goal = f.tide_goal = lambda i: None
        f.flags.update(road='done', ranch_fraud='done', lake_net='free')
        f.seen[0]['tide'] = '胜利'
        order = []
        while (g := f.goal(0)) and len(order) < 9 and g['id'] != 'maple':
            if g['id'] == 'lamplight':
                order.append('photo')  # found in the bay, brought to Ampharos
                f.flags['bay_photo_given'] = '1'
                continue
            if g['id'] == 'stamp_desk':
                order.append('master')  # the station master of Maple Town, who saw the man go north
                f.has_read = lambda i, key, read=f.has_read: key == 'maple_lost' or read(i, key)
                continue
            k = next(k for k in GOALS if not f.goal_done(0, k))
            order.append(k)
            f.seen[0][k] = '胜利'
            f.flags[k] = 'done'
            if k == 'bay': f.flags['bay_photo'] = '1'
            f.flags['school_end'] = 'stay' if k == 'school' else f.flags.get('school_end')
            if f.flags['school_end'] is None: f.flags.pop('school_end')
        self.assertEqual(['wind', 'bay', 'photo', 'village', 'school', 'bridge', 'master'], order)
        self.assertEqual('maple', f.goal(0)['id'])
        levels = [SPOTS[k]['level'] for k in order+['maple'] if k not in ('photo', 'master')]
        self.assertEqual(sorted(levels), levels)

    def test_next_gate_reaches(self):
        for z in range(len(MAPS)):
            for dest in range(OUTDOORS):
                n = next_gate(z, dest)
                if z == dest:
                    self.assertIsNone(n)
                else:
                    self.assertIsNotNone(n)

    def test_map_view_data(self):
        f = self.f
        v = f.view(0)
        for key in ('signs', 'goal', 'warped'):
            self.assertIn(key, v)
        json.dumps(v, ensure_ascii=False)
        self.assertEqual(len(WORLD['signs']), OUTDOORS)

    def test_migrate_signs(self):
        # Visited Tide town, the windmill meadow and the photo studio (a room does not count);
        # read the lighthouse and the miners' shelter, which grant their zones.
        got = migrate_signs([[9, 5, Z('room.photo_studio')], [9]], [{Z('room.lighthouse'), Z('room.miner_shelter')}, set()],
                            [{'bay': 'x', 'evidence:room.lighthouse': 'y'}, {}])
        self.assertEqual(got[0], {9, 5, 9, 2, 11})
        self.assertEqual(got[1], {9})


class SaveTest(unittest.TestCase):
    def start(self, folder):
        r = Room()
        r.path = Path(folder) / 'save.gz'
        r.tokens = ['Alice', 'Bob']
        g = r.game
        for i in (0, 1):
            g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小' + str(i), look=i)))
        for i in (0, 1):
            g.choose(i, [i])
        return r

    def test_signs_survive_checkpoint(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.start(folder)
            f = r.game.field
            f.signs[0].update({3, 7})
            r.save()
            back = Room()
            back.path = r.path
            self.assertTrue(saves.restore(back, 'Alice'))
            self.assertEqual(back.game.field.signs, [{3, 7, TOWN}]*2)
            back.game.field.tick(.075)

    def test_old_save_grants_visited_signs(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.start(folder)
            f = r.game.field
            f.visited[0] += [5, 6]
            f.finds[1].add(OUTDOORS + 9)  # the miners' shelter is in the moonview cave
            r.save()
            v = json.loads(gzip.decompress(r.path.read_bytes()))
            del v['signs']
            r.path.write_bytes(gzip.compress(json.dumps(v, ensure_ascii=False).encode()))
            back = Room()
            back.path = r.path
            self.assertTrue(saves.restore(back, 'Bob'))
            ff = back.game.field
            self.assertEqual(ff.signs, [{TOWN, 2, 5, 6}]*2)
            self.assertIn('goal', back.game.view(0)['scene'])


class RegionMapNames(unittest.TestCase):
    """The names of doors on the map of a whole region (web/signs.js)."""
    SCRIPT = """
      const {writeNames,goalHere}=await import(%s), {gates,names,cells,w,h}=JSON.parse(process.argv[1])
      const hit=(a,b)=>a[0]<b[2]&&a[2]>b[0]&&a[1]<b[3]&&a[3]>b[1], bad=[]
      let boxes=[]
      const g={measureText:s=>({width:[...s].reduce((n,x)=>n+(x>'\\u2fff'?16:9),0)}),beginPath(){},fill(){},fillText(){},
        roundRect(x,y,w,h){boxes.push([x,y,x+w,y+h])}}
      for(const [i,j] of cells){
        const me=[i*9-1.5,j*9-1.5,i*9+10.5,j*9+10.5]
        boxes=[]
        writeNames(g,w*9,h*9,gates.map((q,n)=>[q.x*9+4.5,q.y*9+4.5,names[n]]),[me])
        if(boxes.length!==gates.length||boxes.some((a,n)=>hit(a,me)||boxes.some((b,m)=>m>n&&hit(a,b))))bad.push([i,j])
      }
      const house=gates.find(q=>q.kind==='door')
      console.log(JSON.stringify({bad,goals:[goalHere({z:house.to,x:4,y:4},0,gates),goalHere({z:0,x:7,y:8},0,gates),
        goalHere({z:9999,x:1,y:1},0,gates),goalHere(null,0,gates)],house}))
    """

    def test_the_great_wheel_has_its_name_on_the_map(self):
        """A parcel is sent there, and it has no door to be named by."""
        from field.catalog import WORLD
        town = WORLD['town']
        self.assertIn('摩天轮', [str(q['name']) for q in town['sights']])
        script = """
          const said=[], g=new Proxy({},{get:(t,k)=>k==='measureText'?s=>({width:s.length*16}):k==='fillText'?s=>said.push(s):()=>{},set:()=>true})
          const {minimap}=await import(%s), o=JSON.parse(process.argv[1])
          minimap({width:o.rows[0].length*9,height:o.rows.length*9,getContext:()=>g},{...o,gates:[],tile:24,region:1,indoor:false,players:[{pos:[60,60],region:1}],seat:0,solo:true,names:()=>''})
          console.log(JSON.stringify(said))""" % json.dumps((Path(__file__).parents[1]/'web/signs.js').as_uri())
        out = subprocess.run(['node', '--input-type=module', '-e', script, json.dumps(dict(rows=MAPS[town['zone']]['rows'], sights=town['sights']), default=str)],
                             capture_output=True, text=True, timeout=60)
        self.assertEqual(['摩天轮'], json.loads(out.stdout or 'null'), out.stderr[-900:])

    def test_names_cover_neither_the_trainer_nor_each_other(self):
        rows = MAPS[TOWN]['rows']
        gates = [dict(kind='door', to=g['to'], x=g['x'], y=g['y']) for g in GATES[TOWN] if g['kind'] == 'door']
        cells = [(x, y) for y, row in enumerate(rows) for x in range(len(row)) if clear(center(x, y), TOWN)]
        doors = [g['name'] for g in GATES[TOWN] if g['kind'] == 'door']
        for names in (doors, ['The Old Lighthouse']*len(doors)):
            data = dict(gates=gates, names=names, cells=cells, w=len(rows[0]), h=len(rows))
            url = json.dumps((Path(__file__).parents[1]/'web'/'signs.js').as_uri())
            run = subprocess.run(['node', '--input-type=module', '-e', self.SCRIPT % url, json.dumps(data)],
                                 capture_output=True, text=True, timeout=60)
            self.assertEqual('', run.stderr)
            got = json.loads(run.stdout)
            self.assertEqual([], got['bad'])
            # A goal in a house is marked on its door; one on another map not at all.
            self.assertEqual([got['house'], dict(z=0, x=7, y=8), None, None], got['goals'])


if __name__ == '__main__':
    unittest.main()


class RegionTiles(unittest.TestCase):
    def test_every_other_place_on_the_map_of_the_menu_answers_a_press(self):
        """Nobody travels there. A lit place said nothing, and one without a lit stone still did not."""
        script = """
          globalThis.window = globalThis
          const el = tag => ({tag, kids:[], style:{setProperty(){}}, dataset:{}, classes:new Set(), attrs:{},
            classList:{add(...c){}}, setAttribute(k,v){this.attrs[k]=v}, append(...k){this.kids.push(...k)}, replaceChildren(...k){this.kids=k}})
          const made = tag => { const e = el(tag); e.classList = {add:c=>e.classes.add(c)}; return e }
          globalThis.document = {createElement:made, createElementNS:(_, tag)=>made(tag), documentElement:made('html'), getElementById:()=>null, querySelector:()=>null, addEventListener(){}}
          globalThis.addEventListener ??= () => {}; globalThis.localStorage ??= {getItem:()=>null, setItem(){}}
          const {regionMap} = await import(%s), box = made('div'), zones = [0, 1, 2].map(n => ({name:'z'+n, title:'z'+n}))
          const index = {zones, parents:[], links:[[0, 1], [1, 2]], map:[[0, 0], [1, 0], [2, 0]], positions:[[0, 0], [1, 0], [2, 0]]}
          regionMap(box, {index, region:0, unlocked:[0, 1], visited:[0, 1, 2], revealed:[0, 1, 2], links:index.links, travel:false})
          const tiles = box.kids[0].kids[0].kids.filter(k => 'region' in k.dataset)
          console.log(JSON.stringify(tiles.map(t => { t.onclick?.(); return [t.tag, t.classes.has('told'), t.kids[2].textContent] })))
        """ % json.dumps((Path(__file__).resolve().parents[1]/'web/signs.js').as_uri())
        run = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual('', run.stderr)
        self.assertEqual([['div', False, '◆ 当前位置'], ['button', True, '要到石碑前'], ['button', True, '先去点亮石碑']],
                         json.loads(run.stdout))


class NoGoalArrow(unittest.TestCase):
    """Quest hints are only in the journal; the arrow at the edge of the screen only points at a
    human friend who is out of view, or at the finish of a race the two agreed on.
    """

    def test_field_draws_no_edge_arrow_to_the_goal(self):
        src = ''.join(p.read_text(encoding='utf-8') for p in [Path(__file__).resolve().parents[1] / 'web/field.js', *(Path(__file__).resolve().parents[1] / 'web/field').glob('*.js')])
        # The picture with the arrow to the friend is in world.js. Check both files: there is one
        # arrow to the friend, and one to the finish of a race.
        world = ''.join(p.read_text(encoding='utf-8') for p in [Path(__file__).resolve().parents[1] / 'web/world.js', *(Path(__file__).resolve().parents[1] / 'web/world').glob('*.js')])
        calls = [line for line in (src + world).splitlines() if 'edgeArrow(' in line and 'import' not in line]
        self.assertEqual(2, len(calls), calls)
        for name in ('队友', '终点'):
            self.assertEqual(1, sum(name in line for line in calls), name)
        for text in (src, world):
            self.assertNotIn('goalBadge(', text)
            self.assertNotIn('goalMarker', text)
            self.assertNotIn('journalLocalMap', text)
        self.assertIn('journalHint(goal)', src)
        life = (Path(__file__).resolve().parents[1] / 'web/life.js').read_text(encoding='utf-8')
        self.assertNotIn('goalBadge(', life)
        signs = (Path(__file__).resolve().parents[1] / 'web/signs.js').read_text(encoding='utf-8')
        self.assertNotIn('regionGoalPin', signs)


class NoFakeCreatures(unittest.TestCase):
    """The weather layer draws no fake partners: the three decorative Pikachu in the rain could
    not be clicked and confused players. The real Pichu in the rain is sent to its cell by the
    server (rain_pichu) and can be fought and caught as usual.
    """

    def test_weather_layer_draws_no_decorative_pikachu(self):
        src = (Path(__file__).resolve().parents[1] / 'web/life.js').read_text(encoding='utf-8')
        self.assertNotIn('ids.pikachu', src)
        self.assertNotIn('rainPichu', src)
