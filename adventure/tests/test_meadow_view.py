"""How the browser draws and plays the story of Windmill Meadow (web/maps/windmill_meadow_story.js)."""
import json
import subprocess
import unittest
from pathlib import Path

STORY = Path(__file__).resolve().parents[1] / 'web/maps/windmill_meadow_story.js'
# A canvas that counts pictures and new canvases. `drawn` lists the heroes and pictures of a frame.
PAGE = '''
  let canvases=0; const drawn=[], none=()=>{}
  const ctx=()=>new Proxy({},{get:(o,k)=>k in o?o[k]:k==='measureText'?s=>({width:s.length*5}):k==='drawImage'?i=>drawn.push(i):()=>{},set:(o,k,v)=>(o[k]=v,true)})
  globalThis.document={documentElement:{lang:'zh',hasAttribute:()=>false,classList:{contains:()=>false}},createElement:()=>(canvases++,{getContext:ctx})}
  globalThis.ImageData=class{};globalThis.matchMedia=()=>({matches:false});globalThis.localStorage={getItem:()=>null};globalThis.location={search:''}
  const ovals=[],heroes=[],art={rect:none,line:none,glow:none,oval:(...a)=>ovals.push(a),sprite:none,hero:(...a)=>heroes.push(a),dressed:(...a)=>a,imgs:{}}
  const S=await import(%s), c=ctx(), view={x:1000,y:350,w:640,h:360}
  const mead=(now,more={})=>({now,worn:[null,null],hair:'',gust:-99,fx:[],says:[],shove:[null,null],song:null,doze:[null,null,null],hop:[null,null],
    crumbs:false,dark:false,wet:false,gone:false,trail:false,slide:[null,null],...more})
  const frame=(trip,t,pos=[[1250,590],[1280,620]])=>{const o=[];S.draw(art,c,o,trip,view,pos,t);o.sort((a,b)=>a[0]-b[0]).forEach(q=>q[1]())}
''' % json.dumps(STORY.as_uri())


def node(script):
    out = subprocess.run(['node', '--input-type=module', '-e', PAGE+script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


class View(unittest.TestCase):
    def test_both_have_their_hands_on_what_they_do_with_snorlax(self):
        """Pushing touches its cheek, the bread and the flute are held, the friend fans or claps; nobody
        holds anything before or after."""
        got = node('''
          const at=[[1260,556],[1260,588]], out={}
          const go=(name,t0,more,i,secs)=>{ const s={players:[{region:5},{region:5}],scene:{trip:{mead:mead(t0,more)}}}; let h
            for(let k=0;k<=secs*20;k++) h=S.holds(art,c,s,i,at,6,null,t0+k/20)
            h?.under?.(art); h?.over?.(art)
            out[name]=h&&[Math.round(h.x-at[i][0]),h.hands,h.face] }
          go('nothing',10,{},0,1)
          go('push',20,{shove:[20,20]},0,1); go('push2',20,{shove:[20,20]},1,1)
          const move=(way,phase,n,at)=>({move:{way,phase,at,n,lead:0,both:true}})
          go('bread',40,move('bread','hands',2,40),0,.8); go('fan',40,move('bread','hands',2,40),1,.8)
          go('flute',60,move('flute','hands',2,60),0,.8); go('clap',60,move('flute','hands',2,60),1,.8); go('rest',60,move('flute','hands',2,60),1,3)
          go('eaten',80,move('bread','show',4,80),0,3); go('gone',100,{gone:true,...move('bread','hands',2,100)},0,1)
          console.log(JSON.stringify(out))''')
        self.assertEqual([None]*4, [got[k] for k in ('nothing', 'rest', 'eaten', 'gone')])
        self.assertEqual([29, 36], [got[k][0] for k in ('push', 'push2')])
        self.assertGreaterEqual(got['bread'][0], 8)
        self.assertGreaterEqual(got['flute'][0], 18)  # beside the friend in front, not behind them
        for k in ('push', 'push2', 'bread', 'fan', 'flute', 'clap'):
            self.assertEqual(6, got[k][2], k)
            for x, y in got[k][1]:
                self.assertTrue(6 <= x <= 13 and -24 <= y <= -2, (k, x, y))

    def test_sounds_go_on_after_a_restart_of_the_server(self):
        got = node('''
          const st=(now,fx)=>({solo:true,players:[{pos:[1300,600],region:5},{pos:[1300,600],region:5}],scene:{trip:{mead:{now,fx}}}}), out=[]
          const hear=(id,now)=>S.sounds(st(now,[[id,'pat',now,0,'']]),0).filter(q=>q[0]==='bump').length
          for(let k=1;k<=5;k++)out.push(hear(k,10+k*2))
          out.push(hear(5,20)); S.sounds(st(30,[]),0)
          for(let k=1;k<=3;k++)out.push(hear(k,30+k*2))
          console.log(JSON.stringify(out))''')
        self.assertEqual([1]*5+[0]+[1]*3, got)  # the same sound twice stays silent

    def test_the_button_says_sing_and_not_boss(self):
        from test_meadow_story import game, lead, run
        f = game()
        run(f, 9)
        spot = lambda: next(s for s in f.trip_view(0)['spots'] if s['id'] == 'road')
        boss = spot()
        lead(f, 'jigglypuff')
        run(f, .3)
        song = spot()
        self.assertEqual('唱首歌', str(song['verb']))
        self.assertTrue(boss['difficulty'] and song['difficulty'])
        out = subprocess.run(['node', '--input-type=module', '-e', '''
          globalThis.document={documentElement:{lang:'zh',classList:{contains:()=>false},hasAttribute:()=>false},querySelector:()=>null,getElementById:()=>null}
          globalThis.localStorage={getItem:()=>null};globalThis.location={search:''}
          const n=await import(%s);console.log(JSON.stringify([%s].map(d=>n.gradeOf(d)??null)))''' % (
              json.dumps((STORY.parents[1] / 'field/nearby.js').as_uri()),
              ','.join(json.dumps(dict(verb=str(s.get('verb') or ''), difficulty=s['difficulty'])) for s in (boss, song)))],
            capture_output=True, text=True, check=True)
        self.assertEqual([boss['difficulty'], None], json.loads(out.stdout))

    def test_the_second_seat_hears_its_scene_while_the_first_is_busy(self):
        got = node('''
          let n=0, t=10; document.documentElement.hasAttribute=()=>true
          const play=(me,first)=>{t+=5; const s={solo:false,players:[{pos:[1300,600],region:5,onMap:true,...first},{pos:[1300,600],region:5,onMap:true}],
            scene:{trip:{mead:{now:t,fx:[[++n,'roll',t,0,'']]}}}}; return [S.sounds(s,me).length,s]}
          const busy={onMap:false}, out=[play(0,{})[0],play(1,{})[0],play(1,busy)[0],play(1,{region:4})[0],play(1,{offline:true})[0]]
          const [,s]=play(1,{}); s.players[0].onMap=false; out.push(S.sounds(s,1).length)
          const far=play(1,{onMap:false,pos:[1300,600]})[1]; far.players[1].pos=[300,190]; far.scene.trip.mead.fx=[[++n,'roll',t,0,'']]
          out.push(S.sounds(far,1).length); console.log(JSON.stringify(out))''')
        # One page at a time; what it kept silent about does not sound late; busy ears do not count.
        self.assertEqual([1, 0, 1, 1, 1, 0, 0], got)

    def test_the_server_says_who_is_on_the_map(self):
        from rooms.session import Adventure
        from test_meadow_story import game
        room = Adventure()
        room.field = f = game()
        room.players, room.kind = f.players, 'field'
        on_map = lambda: [p['onMap'] for p in room.view(1)['players']]
        self.assertEqual([True, True], on_map())
        f.players[1]['pos'] = [300, 190]
        f.begin_trial(0, 'road', False)
        self.assertEqual([False, True], on_map())
        f.finish_trial(f.fights[0], 'B')  # reading the result
        self.assertEqual([False, True], on_map())
        f.close_result(0)
        self.assertEqual([True, True], on_map())

    def test_sounds_fade_with_the_distance(self):
        got = node('''
          let n=0, t=10; const at={near:[1300,600],away:[1000,600],far:[300,190]}
          const loud=(kind,me,mine,other,couch=false,seat=0,z=5)=>{t+=5; document.documentElement.hasAttribute=()=>couch
            const s={solo:false,players:[],scene:{trip:{mead:{now:t,fx:[[++n,kind,t,seat,'']]}}}}
            s.players[me]={pos:at[mine],region:5}; s.players[1-me]={pos:at[other],region:z}
            return S.sounds(s,me).map(q=>q[1].volume)[0]??0}
          console.log(JSON.stringify([loud('roll',0,'near','far'),loud('roll',1,'away','near'),loud('roll',1,'far','near'),
            loud('roll',0,'far','near',true),loud('bird',0,'far','near',false,0),loud('bird',1,'near','far',false,0)]))''')
        near, away, far, couch, own, others = got
        self.assertEqual(1, near)
        self.assertTrue(0 < away < 1)
        self.assertEqual(0, far)
        self.assertEqual(1, couch)  # one screen for two: the closer one counts
        self.assertEqual([1, 0], [own, others])  # a whistle comes from whoever whistles

    def test_no_hands_clap_for_a_friend_who_is_elsewhere(self):
        got = node('''
          const at=both=>!!S.holds(art,c,{players:[{region:5},{region:5}],scene:{trip:{mead:mead(10,{move:{way:'flute',phase:'hands',at:9.6,n:2,lead:0,both}})}}},1,[[1250,590],[1230,600]],6,null,100)
          console.log(JSON.stringify([at(true),at(false)]))''')
        self.assertEqual([True, False], got)

    def test_the_captain_is_in_one_place_only(self):
        got = node('''
          const boy=doing=>[{id:'mead_maili',mead:'mead_maili',doing,trainer:2,outfit:'fisher',x:50,y:24,px:1212,py:588,face:0}]
          const birds=(doing,worn)=>{drawn.length=0;frame({mead:mead(10,{worn:[worn,null],gone:true}),spots:boy(doing)},100);return drawn.length}
          console.log(JSON.stringify([birds('scare',null),birds('scare','bird'),birds('wet',null)]))''')
        self.assertEqual([5, 4, 2], got)  # in the rain two of them look out from under his hat

    def test_nothing_written_covers_the_face_and_the_belly_of_snorlax(self):
        got = node('''
          const L=await import(%s), hit=(a,b)=>a[0]<b[2]&&a[2]>b[0]&&a[1]<b[3]&&a[3]>b[1], out=[]
          for(const state of [{},{nap:'bread'},{nap:'bread',up:true},{nap:'flute'}]) for(const dx of [-90,-60,0,60]) {
            const home={bread:[28,19],flute:[54,13]}[state.nap], [x,y]=home?[home[0]*24+12+dx,home[1]*24+45]:[1370+dx,625]
            const view={x:x-300,y:y-200,w:640,h:360}, feet=[[x,y],[x+22,y]]
            const trip={mead:mead(10,{crumbs:true,...state,says:[['A',9.5,'原来你在这里睡觉呀，好大的肚子！']]}),spots:[]}
            L.begin(0,0,view,100+out.length,[]); const o=[]; S.draw(art,c,o,trip,view,feet,100)
            const body=L.taken().slice(), [said]=L.placeHints(c,[{text:'F 拍一拍\\n卡比兽',x,y,up:0,tag:true,color:'#fff'},null],9)
            const hint=L.taken().at(-1); S.overlay(art,c,{scene:{trip}},view,feet,100)
            const bubble=L.taken().at(-1)
            out.push([body.length,body.some(b=>hit(b,hint)),body.some(b=>hit(b,bubble)),bubble!==hint&&!hit(bubble,hint)])
          }
          console.log(JSON.stringify(out))''' % json.dumps((STORY.parents[1]/'world/labels.js').as_uri()))
        self.assertEqual([[2, False, False, True]]*16, got)

    def test_a_frame_makes_no_new_canvas_once_the_pictures_are_painted(self):
        got = node('''
          const states=[{crumbs:true},{crumbs:true,shove:[10,null]},{crumbs:true,move:{way:'bread',phase:'hands',at:10,n:2,lead:0,both:true}},
            {move:{way:'flute',phase:'show',at:10,n:4,lead:0,both:true}},{move:{way:'fight',phase:'show',at:10,n:0,lead:0,both:true}},{nap:'bread'},{nap:'flute',up:true}]
          const walk=()=>{for(const s of states)for(let k=0;k<300;k++)frame({mead:mead(10+k/30,s),spots:[]},100+k/30)}
          walk(); const first=canvases, a=performance.now(); walk()
          console.log(JSON.stringify([first,canvases-first,(performance.now()-a)/(300*states.length)]))''')
        self.assertLess(got[0], 90)
        self.assertEqual(0, got[1])
        self.assertLess(got[2], 1)  # milliseconds of script for one frame


if __name__ == '__main__':
    unittest.main()
