"""同屏双人（couch.html）的静态检查和分屏镜头的数学检查。"""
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

    def test_same_origin_frames_allowed(self):
        server = (Path(__file__).parents[1] / 'server/server.py').read_text()
        self.assertIn("frame-ancestors 'self'", server)
        self.assertNotIn("frame-ancestors 'none'", server)

    def test_second_seat_keeps_its_own_key(self):
        game = (WEB / 'game.js').read_text()
        self.assertIn("couchSeat === 2 ? 'couch2.' : ''", game)

    def test_host_core_is_default_with_old_path_behind_switch(self):
        # 主机画面（core.js）默认开；?core=0 走原来两层 iframe 各画各的，挖洞和上层裁切都还在。
        couch = (WEB / 'couch.js').read_text()
        self.assertIn("get('core') !== '0'", couch)
        self.assertIn("import('./core.js')", couch)
        self.assertIn('holes: (a && guard(() => a.hud()))', couch)
        self.assertIn('top: true', couch)
        # 主机不引入界面（field.js），只用画面模块。
        core = (WEB / 'core.js').read_text()
        self.assertNotIn("from './field.js'", core)
        self.assertNotIn("import('./field.js')", core)
        self.assertIn("from './world.js'", core)
        # 座位页由主机画野外时不画世界（不建地形块），页面透明。
        game = (WEB / 'game.js').read_text()
        self.assertIn('if (!hosted && (!state?.fight', game)
        self.assertIn('html[data-hosted] body { background:transparent !important }', (WEB / 'style.css').read_text())

    def test_host_owns_sound_and_arenas_in_core_mode(self):
        # 主机模式：声音一份在主机（座位页带座位转交），战场开在主机的座位外壳里；?core=0 时两样都没有，座位页照旧自己来。
        couch = (WEB / 'couch.js').read_text()
        self.assertIn('const sound = coreMode ?', couch)
        self.assertIn('const arenaShells = coreMode ?', couch)
        self.assertIn("'./arena-seat.html?couch=' + seat", couch)
        self.assertIn('s.el.contentWindow.prologueEngine = owner', couch)
        self.assertIn('sound,\n  arenas,', couch)
        self.assertIn('/arena-seat.html', FILES)
        self.assertTrue(FILES['/arena-seat.html'].exists())
        # 外壳页靠战场页现有的约定：按 parent 的网址认座位、从 parent.prologueEngine 找主人、键盘交 parent.parent.couchHost。
        battle = (WEB / 'battle.html').read_text()
        for v in ("new URL(parent.location.href).searchParams.get('couch')", 'const owner=parent.prologueEngine',
                  'parent.parent.couchHost?.key'):
            self.assertIn(v, battle)
        game = (WEB / 'game.js').read_text()
        self.assertIn("const hostSound = () => couchHost()?.sound || null", game)
        self.assertIn("const arenaHost = () => couchHost()?.arenas || null", game)
        # 座位页只在没有主机声音时才自己解锁（建 AudioContext）。
        self.assertEqual(1, game.count('audio.unlock()'))
        self.assertIn('(h ? h.unlock() : audio.unlock())', game)

    def test_split_screen_keys_reach_the_host_before_the_evolution_screen(self):
        # 进化画面排在前面时，1P 的伙伴一进化，两个人的键盘就都没反应了。
        game = (WEB / 'game.js').read_text()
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
        self.assertEqual([130, 100, True], r['near'])      # 离得近：两边镜头都在中点，画面重合
        self.assertAlmostEqual(-100, r['p1'])               # 离远了：各自站在自己那半屏的中间
        self.assertAlmostEqual(100, r['p2'])
        self.assertTrue(r['apart'])
        self.assertLess(r['jump'], 1e-5)                    # 合并与分开之间镜头连续，不会跳
        self.assertAlmostEqual(225 / 4, r['vertical'])


    def test_a_rebuilt_page_reads_on_from_the_same_line(self):
        """服务器一刷新，页面整个重搭：读到第三句的对话接着第三句，换了一段才从头。"""
        r = self.run_node("""
          const was={point:{ticket:7},line:2}
          console.log(JSON.stringify([f.readOn(was,{ticket:7})?.line,f.readOn(was,{ticket:8}),f.readOn(null,{ticket:7})]))
        """)
        self.assertEqual([2, None, None], r)
        page = (WEB / 'field.js').read_text()
        mount = page[page.index('export function mount('):]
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
        # 评审 C5：合屏时两层都要画两个座位的动作目标轮廓；分屏、不同区域时只画自己的。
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
        # 座位页的落点圈、传送淡入、投球特效照常记在本页，同时转交主机；主机交回的镜头只在区域对得上时用。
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
        self.assertEqual(['marker', 'arrival', 'effect'], r['kinds'])   # 给座位（主机自己记）的不再转交
        self.assertEqual([1, [7, 'caught', 'pidgey', 0, 0, 5, 5]], r['effect'])
        self.assertEqual([True, 1], r['local'])
        self.assertIsNone(r['wrong'])
        self.assertEqual({'x': 1, 'y': 2, 'w': 3, 'h': 4}, r['view'])
        self.assertEqual([[5, 6]], r['pos'])

    def test_music_player_follows_the_same_rules(self):
        # 配乐的「放什么」：合成配乐、mp3（换曲才重载、cut 立刻停合成）、停（reset 时下次 mp3 从头载）。主机和座位页共用这一份。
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
        # 评审 C4：同伴的轮廓和场景里一样画换装后的样子（帽子、头盔不被描边盖住）。描边在 world.js 里画。
        src = (WEB / 'world.js').read_text()
        body = src[src.index("if(spec.shape==='partner')"):src.index("if(spec.shape==='desk')")]
        self.assertIn('art.hero(art.dressed(p.look,p.outfit,p.accessories)', body)


if __name__ == '__main__':
    unittest.main()
