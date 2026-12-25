"""How the browser draws easter eggs (web/world/eggs.js) and pages the journal page of them."""
import dataclasses
import json
import re
import subprocess
import unittest
from pathlib import Path

from rooms.session import Adventure

WEB = Path(__file__).resolve().parents[1] / 'web'


# A canvas that takes every call and draws nothing.
CANVAS = '''
  const c=()=>new Proxy({},{get:(o,k)=>k in o?o[k]:k==='measureText'?s=>({width:s.length*5}):/Gradient$/.test(k)?()=>({addColorStop(){}}):()=>{},set:(o,k,v)=>(o[k]=v,true)})
  const none=()=>{}, art={rect:none,oval:none,line:none,glow:none,sprite:none,hero:none,imgs:{}}
  globalThis.ImageData=class{};document.createElement=()=>({getContext:c});'''


def node(script, also=''):
    code = 'globalThis.document={documentElement:{lang:"zh"}};const E=await import(%s);%s' % (
        json.dumps((WEB / 'world/eggs.js').as_uri()),
        ''.join('const %s=await import(%s);' % (name, json.dumps((WEB / path).as_uri()))
                for name, path in (part.split('=') for part in also.split())) + script)
    out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


class View(unittest.TestCase):
    def test_a_partner_steps_beside_its_trainer_and_looks(self):
        got = node('''
          const rows=Array(20).fill('.'.repeat(20)), s={scene:{trip:{eggs:{hint:[[300,100,'x'],null]}}},players:[{moving:false}]}
          const start={pos:[100,170],moving:false,face:0,walkPhase:0,idlePhase:0}
          let f=start; for(let i=0;i<60;i++)f=E.notice(s,0,f,[100,150],null,rows,.03)
          const away=E.notice({...s,players:[{moving:true}]},0,start,[100,150],null,rows,.03)
          let g=start; for(let i=0;i<60;i++)g=E.notice(s,0,g,[100,150],[124,150],rows,.03)
          console.log(JSON.stringify([f.pos.map(Math.round),f.moving,f.face,g.pos[0]<100,away===start]))''')
        pos, moving, face, other_side, unchanged = got
        self.assertEqual([[125, 153], False], [pos, moving])
        self.assertIn(face, (5, 6))  # 5 is north-east, 6 east
        self.assertTrue(other_side, 'the friend stands there')
        self.assertTrue(unchanged, 'nothing while walking')

    def test_the_follower_glides_and_stays_attached(self):
        got = node('''
          let f=null; const act={at:[200,100],face:6,walk:1}
          f=E.lead({pos:[150,100],walkPhase:0,idlePhase:0},act,[100,100],.05)
          const first=f.pos[0]; for(let i=0;i<80;i++)f=E.lead(f,act,[100,100],.05)
          console.log(JSON.stringify([first>150&&first<200,Math.round(f.pos[0]),f.trail,Math.round(f.length)]))''')
        self.assertEqual([True, 200, [[100, 100]], 100], got)

    def test_sprites_are_loaded_before_the_scene(self):
        got = node('''console.log(JSON.stringify([E.forms(null,null),E.forms({eggs:{found:[],hint:[[1,2,'a'],null],ball:[null,['a','pichu',false]],
          scene:{cast:{x:{form:'mareep'},y:{look:3}}}}},{eggs:{a:{forms:['growlithe']}}})]))''')
        self.assertEqual([[], ['pichu', 'mareep', 'growlithe']], got)

    def test_sounds_play_once_and_only_on_one_page(self):
        got = node('''
          const heard=[], s=(id,...at)=>({players:(at.length?at:[7,7]).map(region=>({region})),
            scene:{trip:{eggs:{scene:{id:1,sounds:id?[[id,'confirm']]:[]}}}}}), beep=c=>heard.push(c)
          E.sounds(s(0),0,beep,false);E.sounds(s(2),0,beep,false);E.sounds(s(2),0,beep,false);E.sounds(s(3),1,beep,true)
          const together=heard.length; E.sounds(s(4,2,7),1,beep,true) // the first seat is on another map
          console.log(JSON.stringify([together,heard]))''')
        self.assertEqual([1, ['confirm', 'confirm']], got)
        got = node('''
          const s=(id,offline)=>({players:[{region:7,offline},{region:7}],scene:{trip:{eggs:{scene:{id:1,sounds:id?[[id,'confirm']]:[]}}}}})
          const heard=[]; for(const [id,offline] of [[0,true],[1,true],[2,false]])E.sounds(s(id,offline),1,c=>heard.push(id),true)
          console.log(JSON.stringify(heard))''')
        self.assertEqual([1], got)  # while the first one has no connection the second page plays it

    LATE = """
      let now=100; performance.now=()=>now*1000
      const cues=n=>[...Array(n)].map((_,i)=>[i+1,'cue'+(i+1)])
      // A page: heard(n cues of the scene, seconds since the last update, what is different for the
      // first trainer). Between two updates of the server lies a tenth of a second.
      const page=(couch,me=0)=>{const got=[]; return (n,after=.1,first={},fx)=>{now+=after; got.length=0
        const s={players:[{region:7,...first},{region:7}],scene:{trip:{eggs:{scene:n?{id:1,sounds:cues(n)}:null},bond:{fx}}}}
        E.sounds(s,me,x=>got.push(x),couch); B.sounds(s,me,x=>got.push(x),couch); return got.slice()}}
    """

    def test_nothing_sounds_again_or_late_after_a_break(self):
        for couch in ('true', 'false'):
            for name, away in dict(
                    battle='', result='', reconnect='', asleep='',  # no update meanwhile
                    marked="p(2,.1,{onMap:false});p(3,.1,{onMap:false});",
                    other_map="p(0,.1,{region:3});p(0,.1,{region:3});").items():
                with self.subTest(name, couch=couch):
                    got = node(self.LATE+"""
                      const p=page(%s), before=[p(0),p(1),p(2)]
                      %s
                      const back=p(4,%s,{},['five',7]), again=p(4,.1,{},['five',7]), next=p(5), poke=p(5,.1,{},['poke',8])
                      console.log(JSON.stringify([before,back,again,next,poke]))
                    """ % (couch, away, '.1' if away else '3'), 'B=world/bond.js')
                    self.assertEqual([[[], ['cue1'], ['cue2']], [], [], ['cue5'], ['jump']], got)

    def test_the_states_a_sleeping_tab_missed_stay_silent(self):
        got = node(self.LATE+"""
          const p=page(false);p(0);p(1)
          const rush=[p(1,30),...[2,3,4].map(n=>p(n,.003))];console.log(JSON.stringify([rush,p(5),p(6)]))""", 'B=world/bond.js')
        self.assertEqual([[[]]*4, ['cue5'], ['cue6']], got)

    def test_a_scene_that_begins_while_the_page_runs_is_heard_from_its_first_cue(self):
        got = node(self.LATE+"const p=page(true);console.log(JSON.stringify([p(0),p(2),p(2)]))", 'B=world/bond.js')
        self.assertEqual([[], ['cue1', 'cue2'], []], got)

    def test_one_pair_of_speakers_hears_every_cue_once(self):
        # The first trainer walks in or comes back while the second one watches.
        got = node("""
          const P=[E,await import(%s)], all=[]; let now=100; performance.now=()=>now*1000
          for(let k=0;k<80;k++){now+=.1
            const on=k<20||k>=50, n=Math.floor(k/9), s={players:[{region:7,onMap:on},{region:7,onMap:true}],scene:{trip:{eggs:{scene:{id:1,sounds:[...Array(n)].map((_,i)=>[i+1,i+1])}}}}}
            for(const me of [0,1]) if(me||on) P[me].sounds(s,me,x=>all.push(x),true)}
          console.log(JSON.stringify(all))""" % json.dumps((WEB / 'world/eggs.js').as_uri()+'?second'))
        self.assertEqual([1, 2, 3, 4, 5, 6, 7, 8], got)

    def test_a_page_knows_whether_the_other_trainer_sees_the_map(self):
        game = Adventure()
        game.open_picker()
        game.choose(0, [0])
        game.choose(1, [1])

        def seen():
            return [p['onMap'] for p in game.view(1)['players']]
        self.assertEqual([True, True], seen())
        game.field.results[0] = dict(kind='wildResult', result='victory')
        self.assertEqual([False, True], seen())

    def test_poses_of_the_server_are_known(self):
        from stories.eggs import POSES
        source = (WEB / 'world/eggs.js').read_text(encoding='utf-8')
        for pose in POSES:
            self.assertRegex(source, r"=== '%s'" % pose)

    def test_the_journal_shows_no_total(self):
        page = (WEB / 'field/egg_page.js').read_text(encoding='utf-8')
        self.assertIsNone(re.search(r"tr\(", page))
        self.assertIn('.eggWall', (WEB / 'popup.js').read_text(encoding='utf-8'))

    def test_a_state_nobody_can_draw_does_not_stop_the_map(self):
        got = node(CANVAS + '''
          const out=[]
          for(const k of ['nope','constructor','toString','campfire']) out.push([M.single({art,c:c(),t:1},k,1,1),M.lampsAt(k,1,1).length])
          const posted=[], worker={postMessage:m=>posted.push(m.prop)}
          M.prepare({things:[]},worker)
          M.single({art,c:c(),t:2},'nope',1,1);M.single({art,c:c(),t:2},'bench',1,1)
          console.log(JSON.stringify([out,posted]))''', 'M=map_detail.js')
        self.assertEqual([[[True, 0], [True, 0], [True, 0], [True, 1]], ['bench']], got)

    def test_every_prop_and_picture_of_every_egg_can_be_drawn(self):
        from sample_egg import SAMPLE
        from stories import eggs
        from stories import registry
        kinds, drawn, pictures = node('console.log(JSON.stringify([P.KINDS,Object.keys(I.all("eggs")),Object.keys(I.all("eggPictures"))]))',
                                      'P=map_props.js I=maps/index.js')
        table = [SAMPLE, *(egg for episode in registry.EPISODES for egg in episode.eggs)]
        for egg in table:
            for name, take in egg.takes.items():
                states = [*take.stays.items(), *(step[1:] for step in eggs.flat(take.steps+take.short) if step[0] == 'prop')]
                for prop, state in states:
                    with self.subTest(egg=egg.id, take=name, prop=prop):
                        self.assertTrue(egg.id+'.'+prop in drawn or state in kinds, 'nothing draws '+str(state))
                for kind, *_ in take.picture.things:
                    self.assertIn(kind, kinds, egg.id+'.'+name)
        known = {egg.id+'.'+part for egg in table for part in (*egg.props, *egg.takes)}
        self.assertLessEqual({*drawn, *pictures}, known, 'drawings of no egg')

    def test_the_server_knows_the_names_the_browser_can_draw(self):
        from stories import egg_names, eggs
        kinds, drawn, people, outfits = node(CANVAS + '''
          console.log(JSON.stringify([P.KINDS,Object.keys(I.all("eggs")),T.PEOPLE.length,Object.keys(T.OUTFIT_LOOKS)]))''',
                                             'P=map_props.js I=maps/index.js T=trainer_art.js')
        self.assertEqual([], [kind for kind in kinds if not egg_names.pictured(kind)])
        self.assertEqual([], [key for key in drawn if not egg_names.drawn(*key.split('.'))])
        self.assertEqual((people, set(outfits)), (egg_names.looks(), egg_names.outfits()))
        for word in 'lit cold raw done open out wet broken constructor nonsense'.split():
            self.assertEqual(word in kinds, egg_names.pictured(word), word)
        page = (WEB / 'field/egg_page.js').read_text(encoding='utf-8')
        table = lambda name: set(re.findall(r'(\w+): \[', re.search(r'const %s = \{(.*?)^\}' % name, page, re.S | re.M)[1]))
        self.assertEqual((table('SKY'), table('GROUND')), (set(eggs.SKIES), {*eggs.GROUNDS}-{''}))

    def test_a_person_of_a_place_keeps_its_size(self):
        got = node('''
          const b=n=>({width:n,height:n/2})
          console.log(JSON.stringify([S.placeScale('farm_dog','story',b(30)),S.placeScale('farm_dog','story',b(10)),S.placeScale('x','clue',b(17)),S.placeScale('x','boss',b(50)),S.placeScale('x','clue',null)]))''', 'S=world/place_size.js')
        self.assertEqual([1, 2, 2, 1, 1], got)
        sizes = node(CANVAS + '''
          const seen=[], a={...art,imgs:{dogIdle:{bounds:{width:20,height:20}}},sprite:(...q)=>seen.push(+q[5].toFixed(2))}
          const cast={x:{at:[50,50],form:'dog',face:0,place:['farm_dog','story']},y:{at:[50,50],form:'dog',face:0}}
          const s={scene:{trip:{eggs:{scene:{id:1,cast}}}}}, objects=[]
          E.objects({art:a,c:c(),t:0,view:{x:0,y:0,w:300,h:300},ids:{dog:'dog'},objects},s);objects.forEach(o=>o[1]())
          console.log(JSON.stringify(seen))''')
        self.assertEqual([1.5, .95], sizes)

    def test_sleep_lies_down_without_a_sheet_of_its_own(self):
        low, usual = node('''
          const run=pose=>{const k=[];const c={translate(){},rotate(){},scale:(x,y)=>k.push(y)};E.stand(c,{pose:pose&&[pose,pose+1,2],face:0},0,0,1);E.stand(c,{pose:pose&&[pose,pose+1,2],face:0},0,0,2);return k}
          console.log(JSON.stringify([run('sleep').at(-1),run('nod').at(-1)??1]))''')
        self.assertLess(low, .85)
        self.assertGreater(usual, .89)

    def test_a_person_sleeps_lying_down(self):
        person, creature = node('''
          const run=who=>{const k=[0];const c={translate(){},rotate:r=>k.push(r),scale(){}};const a={...who,pose:['sleep',who.look??who.form,9],face:0};E.stand(c,a,0,0,1);E.stand(c,a,0,0,3);return k.at(-1)}
          console.log(JSON.stringify([run({look:18}),run({form:'growlithe'})]))''')
        self.assertLess(person, -1.4)
        self.assertEqual(0, creature)

    def test_a_partner_grows_out_of_its_ball_and_shrinks_back(self):
        got = node('''
          let k=1;const c={translate(){},rotate(){},scale:x=>k=x}, at=(out,t)=>{k=1;E.stand(c,{key:'1dog',out,face:0},0,0,t);return +k.toFixed(2)}
          console.log(JSON.stringify([at(1,1),at(1,2),at(-1,3),at(-1,4),at(0,5)]))''')
        self.assertEqual([.05, 1, 1, .05, 1], got)

    def test_the_next_flight_starts_from_the_ground(self):
        got = node('''
          const y=[];const c={translate:(a,b)=>y.push(b),rotate(){},scale(){}}
          const at=(up,t)=>{E.stand(c,{form:'a',up,face:0},0,0,t);return y.at(-2)}
          at(1,1);const high=at(1,2);at(0,3);console.log(JSON.stringify([high,at(1,4)]))''')
        self.assertLess(got[0], got[1]-3)

    def test_a_bubble_at_the_top_edge_goes_below_the_speaker(self):
        text = 'The wind blew it out again, and the wood is wet. Somebody with a warm tail would be a real help.'
        got = node(CANVAS + '''
          const view={x:0,y:0,w:300,h:260}
          const [l,top,below]=B.placeBubble(150,40,200,70,0,view,75), usual=B.placeBubble(150,140,200,70,0,view,175)
          const boxes=[], g=c(); g.roundRect=(x,y,w,h)=>boxes.push([y,y+h])
          B.bubble(g,150,40,%s,0,view,12.5,1,'#fff',75)
          console.log(JSON.stringify([top,!!below,usual,boxes.every(([a])=>a>75)]))''' % json.dumps(text), 'B=world/bond.js')
        self.assertGreater(got[0], 75)
        self.assertEqual([True, [50, 64], True], got[1:])

    def test_a_bubble_moves_aside_for_the_buttons_of_the_page(self):
        got = node('''
          const view={x:0,y:0,w:300,h:260}, hits=([l,t],w,h,rows)=>rows.some(([a,b,c,d])=>l<c&&l+w>a&&t<d&&t+h>b)
          const coins=[210,60,296,84], ball=[230,90,296,120], out=[]
          const say=(...q)=>{const at=B.placeBubble(...q), [,,w,h]=q; out.push([at[0],at[1],!!at[2],hits(at,w,h,q[7]||[])])}
          say(150,40,170,40,0,view,75,[coins,ball])   // below the speaker, whose line ran under both
          say(150,140,120,40,0,view,175,[[190,80,260,110]])  // above, slides to the left
          say(150,140,120,40,0,view,175,[[0,70,300,120]])   // no room above: goes below
          say(150,140,120,40,0,view,175,[[0,0,300,260]])   // nowhere is free
          say(150,140,120,40,0,view,175,[])
          console.log(JSON.stringify(out))''', 'B=world/bond.js')
        low, slides, under, nowhere, usual = got
        self.assertEqual([True, False], low[2:])
        self.assertTrue(low[0]+9 <= 150 <= low[0]+170-9, 'the tail still points at the speaker')
        self.assertEqual([94, False, False], slides[1:])
        self.assertTrue(slides[0]+9 <= 150 <= slides[0]+120-9)
        self.assertEqual([185, True, False], under[1:])
        self.assertEqual([usual[:2], [90, 94]], [nowhere[:2], usual[:2]])

    def test_a_caption_moves_aside_for_the_buttons_and_the_people(self):
        got = node(CANVAS + '''
          const view={x:0,y:0,w:195,h:422}, stick=[8,330,80,402], keys=[110,320,190,410]
          const free=E.placeCaption(97,340,130,40,view,[stick,keys]), usual=E.placeCaption(97,340,130,40,view,[])
          const boxes=[], g=c(); g.roundRect=(x,y,w,h)=>boxes.push([x,y,x+w,y+h])
          const cast={a:{at:[97,300]}}, s={scene:{trip:{eggs:{scene:{id:1,cast,says:[[1,'','它把尾巴尖凑过去，火就着了。',0]]}}}}}
          L.begin(0,0,view,9,[stick,keys])
          E.draw(art,g,s,{me:0,ids:{},view,t:9,big:true,leads:[],pos:[],followers:[],heads:[]})
          console.log(JSON.stringify([free,usual,boxes]))''', 'L=world/labels.js')
        free, usual, boxes = got
        self.assertEqual([32, 340], usual)
        self.assertLessEqual(free[1]+40, 320)
        (l, t, r, b), = boxes
        for x0, y0, x1, y1 in ([8, 330, 80, 402], [110, 320, 190, 410], [85, 276, 109, 302]):
            self.assertFalse(l < x1 and r > x0 and t < y1 and b > y0)

    def test_the_couch_page_says_where_the_buttons_of_both_seats_are(self):
        couch = (WEB / 'couch.js').read_text(encoding='utf-8')
        self.assertIn('controls: buttonsOf(apis, innerWidth)', couch)
        self.assertIn('controls: buttonsOf([apis[i]], r.width)', couch)
        rule = re.search(r'const buttonsOf = (.*?)\n  const seats', couch, re.S)[1]
        got = node('const guard=f=>f(), buttonsOf=%s, seat={hud:()=>[[100,20,40,10]]};'
                   'console.log(JSON.stringify(buttonsOf([seat,null,seat],400)({x:50,y:60,w:200,h:100})))' % rule)
        self.assertEqual([[100, 70, 120, 75]]*2, got)

    def test_an_invitation_of_the_friend_keeps_the_small_key(self):
        got = node('''
          const ball=['a','pichu',false], chip=(r,o)=>{A.ballChip(r,{ball,...o});return r.chip}
          console.log(JSON.stringify([chip({chip:null},{}),chip({chip:'duel'},{}),chip({chip:'throw'},{}),chip({chip:'challenge'},{}),
            chip({chip:'mate'},{}),chip({chip:null},{quiet:true}),chip({chip:'duel'},{ball:null})]))''', 'A=actions.js')
        self.assertEqual(['ball', 'ball', 'throw', 'challenge', 'mate', None, 'duel'], got)


class Sheets(unittest.TestCase):
    def test_sleeping_sheets_are_sent_for_those_who_sleep(self):
        from sample_egg import SAMPLE
        from stories import eggs
        steps = (eggs.together(eggs.pose('dog', 'sleep', 2), eggs.pose('partner', 'sleep', 2)),)
        sleepy = dataclasses.replace(SAMPLE, takes={**SAMPLE.takes, 'big': dataclasses.replace(SAMPLE.takes['big'], steps=steps)})
        self.assertEqual({'charizard', 'growlithe', 'arcanine'}, eggs.sleepers([sleepy]))
        self.assertEqual(set(), eggs.sleepers([SAMPLE]))
        for who in ('mate', 'keeper'):
            bad = dataclasses.replace(SAMPLE.takes['big'], steps=(eggs.pose(who, 'sleep'),))
            with self.assertRaises(ValueError):
                eggs.check(dataclasses.replace(SAMPLE, takes={**SAMPLE.takes, 'big': bad}))

    def test_the_english_name_of_the_page_fits_its_tab_on_a_phone(self):
        words = (WEB.parent / 'i18n/en/interface.po').read_text(encoding='utf-8')
        name = re.search(r'msgid "路上的事"\nmsgstr "(.*)"', words)[1]
        self.assertLessEqual(len(name), len('Friends'))


class Release(unittest.TestCase):
    def test_a_release_runs_the_tests_of_the_eggs(self):
        script = (WEB.parents[1] / 'tools/cloudflare/build.sh').read_text(encoding='utf-8')
        for path in Path(__file__).parent.glob('test_egg*.py'):
            self.assertRegex(script, r'\b%s\b' % path.stem)


if __name__ == '__main__':
    unittest.main()
