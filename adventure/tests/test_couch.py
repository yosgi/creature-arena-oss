"""Two on one screen (couch.html): checks of the source files, and the maths of the split camera."""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

from transport.resources import FILES

WEB = Path(__file__).parents[1] / 'web'


class CouchFiles(unittest.TestCase):
    def test_pages_are_served(self):
        for url in ('/couch.html', '/couch.js', '/pad.js', '/core.js'):
            self.assertIn(url, FILES)
            self.assertTrue(FILES[url].exists(), url)

    def test_each_seat_is_told_its_walking_keys_until_it_has_walked(self):
        js = (WEB / 'game/walk_hint.js').read_text()
        self.assertIn("[['W', 'A', 'S', 'D'], ['↑', '←', '↓', '→']]", js)
        self.assertIn('walkHint()', (WEB / 'game/controller.js').read_text().split('export function padInput(p) {')[1][:20])
        api = (WEB / 'game/couch_api.js').read_text()
        self.assertEqual(2, api.count('#padHint, #walkHint'))  # seen through the upper page, and glides along
        node = shutil.which('node')
        if not node:
            self.skipTest('needs node')
        start = js.index('export function afterStep')
        code = 'const JUMP = 40\n'+js[start:js.index('\n}\n', start)+3].replace('export ', '')+'''
          let left=72; const seen=[], go=(a,b)=>seen.push(left=afterStep(left,a,b))
          go(null,[0,0,9]); go([0,0,9],[0,0,9]); go([0,0,9],[30,0,9]); go([30,0,9],[300,0,9]); go([30,0,9],[31,0,5]); go([0,0,5],[30,30,5]); go([0,0,5],[0,8,5])
          console.log(JSON.stringify(seen.map(Math.round)))'''
        out = subprocess.run([node, '-e', code], capture_output=True, text=True, timeout=20)
        self.assertEqual([72, 72, 42, 42, 42, 42, 34], json.loads(out.stdout), out.stderr)

    def test_the_walking_keys_stand_above_the_large_button(self):
        """Further in they lay on the sign of the way out of a room."""
        js = (WEB / 'game/walk_hint.js').read_text()
        start = js.index('export function aboveDock')
        code = js[start:js.index('\n}\n', start)+3].replace('export ', '')+'''
          const screen={width:1280,height:720}
          console.log(JSON.stringify([aboveDock({left:18,right:188,top:630},176,screen),aboveDock({left:1036,right:1257,top:600},232,screen)]))'''
        out = subprocess.run(['node', '-e', code], capture_output=True, text=True, timeout=20)
        self.assertEqual([[106, 100], [1141, 130]], json.loads(out.stdout), out.stderr)

    def test_with_large_text_they_stand_beside_the_menu(self):
        js = (WEB / 'game/walk_hint.js').read_text()
        start = js.index('export function besideMenu')
        code = js[start:js.index('\n}\n', start)+3].replace('export ', '')+'''
          const screen={width:1280,height:720}, bar={width:270,height:56}, left={left:20,right:260,bottom:420}, right={left:1020,right:1260,bottom:420}
          console.log(JSON.stringify([besideMenu([153,280],bar,left,screen),besideMenu([1127,280],bar,right,screen),besideMenu([153,200],bar,left,screen),besideMenu([153,280],bar,undefined,screen)]))'''
        out = subprocess.run(['node', '-e', code], capture_output=True, text=True, timeout=20)
        self.assertEqual([[405, 280], [875, 280], [153, 200], [153, 280]], json.loads(out.stdout), out.stderr)

    def test_panels_cross_unseen_when_the_sides_change(self):
        js = (WEB / 'game/couch_api.js').read_text()
        start = js.index('export const crossing')
        code = js[start:js.index('\n', js.index('translate: \'0 0\', opacity: seen', start))].replace('export ', '')+'''
          console.log(JSON.stringify(crossing(640,.4)))'''
        out = subprocess.run(['node', '-e', code], capture_output=True, text=True, timeout=20)
        frames = json.loads(out.stdout)
        # On the old side until it is gone, on the new one from there: never seen on the way.
        self.assertEqual(['640px 0', '640px 0', '0 0', '0 0'], [f['translate'] for f in frames], out.stderr)
        self.assertEqual([.4, 0, 0, .4], [f['opacity'] for f in frames])
        self.assertEqual(frames[1]['offset'], frames[2]['offset'])

    def test_same_origin_frames_allowed(self):
        server = (Path(__file__).parents[1] / 'server/server.py').read_text()
        self.assertIn("frame-ancestors 'self'", server)
        self.assertNotIn("frame-ancestors 'none'", server)

    def test_second_seat_keeps_its_own_key(self):
        game = (WEB / 'game/page.js').read_text()
        self.assertIn("couchSeat === 2 ? 'couch2.' : ''", game)

    def test_host_core_is_default_with_old_path_behind_switch(self):
        # The host draws the picture (core.js) by default. With ?core=0 the two frames still draw
        # their own, with the holes and the clipping of the upper one.
        couch = (WEB / 'couch.js').read_text()
        self.assertIn("get('core') !== '0'", couch)
        self.assertIn("import('./core.js')", couch)
        self.assertIn('holes: (a && guard(() => a.hud()))', couch)
        self.assertIn('top: true', couch)
        # The host only uses drawing modules, not the interface (field.js).
        core = (WEB / 'core.js').read_text()
        self.assertNotIn("from './field.js'", core)
        self.assertNotIn("import('./field.js')", core)
        self.assertIn("from './world.js'", core)
        # While the host draws the field, a seat page draws no world (and builds no terrain) and
        # is transparent.
        game = (WEB / 'game/frame.js').read_text()
        self.assertIn('if (!hosted && (!state?.fight', game)
        self.assertIn('html[data-hosted] body { background:transparent !important }', (WEB / 'css/couch.css').read_text())

    def test_host_owns_sound_and_arenas_in_core_mode(self):
        # With the host there is one sound output in the host (seat pages pass theirs on with
        # their seat), and battles open in the host's seat frame. With ?core=0 neither exists and
        # seat pages do it themselves.
        couch = (WEB / 'couch.js').read_text()
        self.assertIn('const sound = coreMode ?', couch)
        self.assertIn('const arenaShells = coreMode ?', couch)
        self.assertIn("'./arena-seat.html?couch=' + seat", couch)
        self.assertIn('s.el.contentWindow.prologueEngine = owner', couch)
        self.assertIn('sound,\n  arenas,', couch)
        self.assertIn('/arena-seat.html', FILES)
        self.assertTrue(FILES['/arena-seat.html'].exists())
        # The frame relies on what the battle page already does: find the seat from the address of
        # its parent, the owner through parent.prologueEngine, and send keys to
        # parent.parent.couchHost.
        battle = (WEB / 'battle.html').read_text()
        for v in ("new URL(parent.location.href).searchParams.get('couch')", 'const owner=parent.prologueEngine',
                  'parent.parent.couchHost?.key'):
            self.assertIn(v, battle)
        game = ''.join((WEB / 'game' / f).read_text() for f in ('sound.js', 'arena.js'))
        self.assertIn("const hostSound = () => couchHost()?.sound || null", game)
        self.assertIn("const arenaHost = () => couchHost()?.arenas || null", game)
        # A seat page only unlocks sound itself (creates an AudioContext) when there is no host
        # sound.
        self.assertEqual(1, game.count('audio.unlock()'))
        self.assertIn('(h ? h.unlock() : audio.unlock())', game)

    def test_split_screen_keys_reach_the_host_before_the_evolution_screen(self):
        # With the evolution picture first, an evolution of 1P's partner would block the keyboard
        # of both.
        game = (WEB / 'game/keyboard.js').read_text()
        keys = game[game.index('window.onkeydown = (e) => {'):]
        self.assertLess(keys.index('couchHost().key(e, true)'), keys.index('ceremony.active()'))

    def test_arena_has_pad_channel(self):
        self.assertIn('arenaPadRead', (WEB / 'battle.html').read_text())
        self.assertIn('func pad_input', (Path(__file__).resolve().parents[2] / 'scripts/ui/pad_battle_hud.gd').read_text())


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class SplitCamera(unittest.TestCase):
    def run_node(self, body):
        script = "const f=await import(%s);%s" % (json.dumps((WEB / 'field.js').as_uri()), body)
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    def test_merge_and_split(self):
        r = self.run_node("""
          const W=400,H=225
          const near=f.splitCamera([100,100],[160,100],W,H)
          const a=[100,100], b=[900,100]
          const c1=f.splitCamera(a,b,W,H), c2=f.splitCamera(b,a,W,H)
          const x1=f.splitCamera([0,0],[W/2-1e-6,0],W,H).cx, x2=f.splitCamera([0,0],[W/2+1e-6,0],W,H).cx
          console.log(JSON.stringify({near:[near.cx,near.cy,near.apart<0], p1:a[0]-c1.cx, p2:b[0]-c2.cx,
            apart:c1.apart>0, jump:Math.abs(x1-x2), vertical:f.splitCamera([0,0],[0,1000],W,H).cy}))
        """)
        # close together: both cameras are at the middle, and the pictures match
        self.assertEqual([130, 100, True], r['near'])
        # far apart: each stands in the middle of their own half
        self.assertAlmostEqual(-100, r['p1'])
        self.assertAlmostEqual(100, r['p2'])
        self.assertTrue(r['apart'])
        self.assertLess(r['jump'], 1e-5)  # between merged and split the camera moves without a jump
        self.assertAlmostEqual(225 / 4, r['vertical'])

    def test_a_hall_stays_whole_while_both_fit_and_parts_without_a_jump(self):
        r = self.run_node("""
          const C=await import(%s), W=400, H=225, inside=(u,v)=>[u-W/2,v-H/2]
          const at=(a,b)=>C.lookUp(C.halves(C.gather([a,b],W,H),W,H,inside),[a,b],44)
          const out={whole:[],jump:0,off:0}
          for(const [dx,dy] of [[1,0],[0,1],[.8,.6]]) for(const top of [150,215,400]) {
            let old=null
            for(let d=1;d<600;d++) {
              const a=[300,top], b=[300+dx*d,top+dy*d], parts=at(a,b), q=Math.max(dx*d/W,dy*d/H)
              if(q<.73) out.whole.push(parts.every(p=>!p.half))
              parts.forEach((p,i)=>{ const [x,y]=[a,b][i], u=x-p.at[0], v=y-p.at[1]; if(u<30||u>W-30||v<20||v>H-8) out.off++ })
              if(old) parts.forEach((p,i)=>{ out.jump=Math.max(out.jump,Math.hypot(p.at[0]-old[i].at[0],p.at[1]-old[i].at[1])) })
              old=parts
            }
          }
          console.log(JSON.stringify({...out,whole:out.whole.every(Boolean)}))
        """ % json.dumps((WEB / 'world/camera.js').as_uri()))
        self.assertTrue(r['whole'])
        self.assertEqual(0, r['off'])  # both trainers stay in the picture
        self.assertLess(r['jump'], 8)  # for a step of one pixel


    def test_a_rebuilt_page_reads_on_from_the_same_line(self):
        """A refresh from the server rebuilds the page: a talk read up to its third line stays
        there, and only a new talk starts at the beginning.
        """
        r = self.run_node("""
          const was={point:{ticket:7},line:2}
          console.log(JSON.stringify([f.readOn(was,{ticket:7})?.line,f.readOn(was,{ticket:8}),f.readOn(null,{ticket:7})]))
        """)
        self.assertEqual([2, None, None], r)
        page = (WEB / 'field/dialogue.js').read_text()
        mount = page[page.index('export function keepReading('):]
        self.assertLess(mount.index('reading={point:storyPoint'), mount.index('storyPoint=null'))

    def test_companion_stops_and_does_not_snap_between_blocked_candidates(self):
        r = self.run_node("""
          const free=(x,y)=>!(x<90 && y<100)
          let p=f.companionStep(null,100,100,0,-18,44,1/60,free)
          const initial=p.pos.slice()
          for(let i=0;i<120;i++)p=f.companionStep(p,100,100,i%8,-18,44,1/60,free)
          const stationary=JSON.stringify(p.pos)===JSON.stringify(initial) && !p.moving
          let max=0, clear=true
          for(let i=0;i<90;i++){
            const prev=p.pos
            p=f.companionStep(p,100+i,100,6,-18,44,1/60,free)
            max=Math.max(max,Math.hypot(p.pos[0]-prev[0],p.pos[1]-prev[1]))
            clear=clear && free(...p.pos)
          }
          for(let i=0;i<120;i++)p=f.companionStep(p,189,100,i%8,-18,44,1/60,free)
          console.log(JSON.stringify({stationary,max,clear,stopped:!p.moving,gap:Math.hypot(p.pos[0]-189,p.pos[1]-100)}))
        """)
        self.assertTrue(r['stationary'])
        self.assertTrue(r['clear'])
        self.assertTrue(r['stopped'])
        self.assertLessEqual(r['max'], 2.51)
        self.assertGreater(r['gap'], 30)
        self.assertLess(r['gap'], 55)

    def test_companion_walk_does_not_flicker_at_snapshot_rate(self):
        r = self.run_node("""
          const free=(x,y)=>true
          let p=f.companionStep(null,100,100,6,-18,44,1/60,free)
          let owner=100,server=100,changes=0,max=0
          for(let i=0;i<240;i++){
            if(i%5===0)server+=7.5
            owner+=(server-owner)*(1-Math.exp(-19/60))
            const prev=p
            p=f.companionStep(p,owner,100,6,-18,44,1/60,free)
            if(p.moving!==prev.moving)changes++
            max=Math.max(max,Math.hypot(p.pos[0]-prev.pos[0],p.pos[1]-prev.pos[1]))
          }
          for(let i=0;i<90;i++){
            owner+=(server-owner)*(1-Math.exp(-19/60))
            const prev=p
            p=f.companionStep(p,owner,100,6,-18,44,1/60,free)
            if(p.moving!==prev.moving)changes++
          }
          console.log(JSON.stringify({changes,max,gap:Math.abs(owner-p.pos[0]),stopped:!p.moving}))
        """)
        self.assertEqual(r['changes'],2)
        self.assertLessEqual(r['max'],2.51)
        self.assertTrue(r['stopped'])
        self.assertAlmostEqual(r['gap'],44,delta=2)

    def test_companion_follows_bend_around_wall(self):
        r = self.run_node("""
          const free=(x,y)=>(x>=25&&x<=190&&y>=88&&y<=112)||(x>=169&&x<=190&&y>=15&&y<=112)
          let p=f.companionStep(null,100,100,6,-18,44,1/60,free), max=0, clear=true
          const go=(x,y,face)=>{
            const old=p.pos
            p=f.companionStep(p,x,y,face,-18,44,1/60,free)
            max=Math.max(max,Math.hypot(p.pos[0]-old[0],p.pos[1]-old[1]))
            clear=clear&&free(...p.pos)
          }
          for(let i=1;i<=80;i++)go(100+i,100,6)
          for(let i=1;i<=80;i++)go(180,100-i,4)
          for(let i=0;i<90;i++)go(180,20,4)
          console.log(JSON.stringify({max,clear,pos:p.pos,stopped:!p.moving}))
        """)
        self.assertTrue(r['clear'])
        self.assertLessEqual(r['max'],2.51)
        self.assertAlmostEqual(r['pos'][0],180,delta=2)
        self.assertAlmostEqual(r['pos'][1],64,delta=2)
        self.assertTrue(r['stopped'])

    def test_merged_layers_draw_both_outlines(self):
        # On a merged screen both layers draw the action outlines of both seats; on a split screen
        # or in different zones only their own.
        r = self.run_node("""
          const s={players:[{region:3},{region:3}]}, own={primary:'duel'}, other={primary:'throw',wild:7}
          const merged=f.focusPlan(s,1,own,{0:other,1:own}).map(([k,v])=>[k,v.primary])
          const alone=f.focusPlan(s,0,own,null).map(([k])=>k)
          const apart=f.focusPlan({players:[{region:3},{region:4}]},0,own,{0:own,1:other}).map(([k])=>k)
          const empty=f.focusPlan(s,0,own,{0:own,1:null}).map(([k])=>k)
          console.log(JSON.stringify({merged,alone,apart,empty}))
        """)
        self.assertEqual([[0, 'throw'], [1, 'duel']], r['merged'])
        self.assertEqual([0], r['alone'])
        self.assertEqual([0], r['apart'])
        self.assertEqual([0], r['empty'])

    def test_shell_forwards_world_events_and_takes_host_camera(self):
        # Target circle, warp fade and throw effects of a seat page are kept there and passed to
        # the host; the camera sent back by the host is only used when the zone matches.
        r = self.run_node("""
          const w=await import(%s)
          const got=[]
          w.forward((k,...a)=>got.push([k,...a]))
          w.setMarker([10,20,1]); w.markArrival(); w.addEffect(1,[7,'caught','pidgey',0,0,5,5])
          w.setMarker([1,2,3],0,9); w.markArrival(0)
          const local=[!!w.marker, w.effects.length]
          w.hostView({x:1,y:2,w:3,h:4},[[5,6]],7)
          const wrong=w.view
          w.hostView({x:1,y:2,w:3,h:4},[[5,6]],w.region)
          console.log(JSON.stringify({kinds:got.map(g=>g[0]),effect:got[2].slice(1),local,wrong,view:w.view,pos:w.couchPos}))
        """ % json.dumps((WEB / 'world.js').as_uri()))
        # what goes to the seat (kept by the host itself) is not passed on again
        self.assertEqual(['marker', 'arrival', 'effect'], r['kinds'])
        self.assertEqual([1, [7, 'caught', 'pidgey', 0, 0, 5, 5]], r['effect'])
        self.assertEqual([True, 1], r['local'])
        self.assertIsNone(r['wrong'])
        self.assertEqual({'x': 1, 'y': 2, 'w': 3, 'h': 4}, r['view'])
        self.assertEqual([[5, 6]], r['pos'])

    def test_music_player_follows_the_same_rules(self):
        # What the music player does: generated music, mp3 (loaded again only for another piece;
        # cut stops the generated one at once), and stop (after a reset the next mp3 loads from
        # the start). Host and seat pages share this code.
        r = self.run_node("""
          const {musicPlayer}=await import(%s)
          const log=[], audio={music:(s,i)=>log.push(['music',s&&s.mode,!!i]), duck:(a,b)=>log.push(['duck',a,b])}
          const song={paused:true,src:'',loop:false,volume:1,pause(){this.paused=true;log.push(['pause'])},play(){this.paused=false;log.push(['play',this.src]);return Promise.resolve()}}
          const set=musicPlayer(audio,song)
          set({scene:{mode:'field'},rest:true})
          set({track:'menu',volume:.2})
          set({track:'menu',volume:.3,cut:true})
          set({})
          set({track:'menu',volume:.3})
          set({reset:true})
          set({track:'menu',volume:.3})
          console.log(JSON.stringify({log,volume:song.volume}))
        """ % json.dumps((WEB / 'audio.js').as_uri()))
        self.assertEqual([['pause'], ['music', 'field', False], ['duck', 0.8, 1],
                          ['music', None, False], ['play', './menu.mp3'],
                          ['music', None, True],
                          ['pause'], ['music', None, False],
                          ['music', None, False], ['play', './menu.mp3'],
                          ['pause'], ['music', None, False],
                          ['music', None, False], ['play', './menu.mp3']], r['log'])
        self.assertEqual(0.3, r['volume'])

    def test_couch_passes_focus_to_both_layers(self):
        couch = (WEB / 'couch.js').read_text()
        self.assertEqual(2, couch.count('prompts, focus, top'))
        self.assertIn('focus: ownFocus()', (WEB / 'field.js').read_text())

    def test_partner_outline_traces_the_dressed_sprite(self):
        # The outline of the companion is drawn in her current clothes, so hats and helmets are
        # not covered. world.js draws it.
        src = (WEB / 'world/overlays.js').read_text()
        body = src[src.index("if(spec.shape==='partner')"):src.index("if(spec.shape==='desk')")]
        self.assertIn('art.hero(art.dressed(p.look,p.outfit,p.accessories)', body)


if __name__ == '__main__':
    unittest.main()
