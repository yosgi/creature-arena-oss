"""Whoever arrives somewhere never sees a place without its ground and houses (web/world/arrival.js):
not on opening the page, by a door, by a flight, nor while two trainers are on two maps, and on a
slow computer they wait in the dark only for a limited time."""
import json
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

from picture import WEB, draw, game
from transport.static_data import DATA, INFO
from world.regions import GATES, Z, center

# A painter that finishes `speed` jobs per frame, and what each seat saw in every frame.
SLOW = """
  let speed=1
  const jobs=[], asked=[]
  globalThis.Worker=class{constructor(){globalThis.painter=this} terminate(){} postMessage(m){jobs.push(m);asked.push(m)}}
  globalThis.fetch=async url=>({ok:true,json:async()=>JSON.parse(JSON.stringify(D.maps[/region-(\\d+)/.exec(url)[1]]))})
  const px=n=>({data:new Uint8ClampedArray(n*n*4),w:n,h:n})
  const work=()=>{for(let left=speed;left>0&&jobs.length;left--){const m=jobs.shift()
    painter.onmessage({data:m.prop?{prop:m.prop+':'+m.v,...px(9),ax:4,ay:8}:m.foam?{id:m.id,foam:px(9),shimmer:px(9),at:new Map()}:{id:m.id,x:m.x,y:m.y,...px(192)}})}}
  const {regions,loadArea}=await import(url+'world/regions.js')
  const bare=(z,me)=>{const R=regions.get(z),v=W.viewOf(me);let n=0
    if(R.indoor)return 0
    for(let j=Math.floor(v.y/192);j<Math.min(R.height,v.y+v.h)/192;j++)for(let i=Math.floor(v.x/192);i<Math.min(R.width,v.x+v.w)/192;i++)if(!R.chunks.has(i+','+j))n++
    return n}
  // Frames of both seats. where: [[region, [x, y]], ...]. Gives per seat: frames in the dark before
  // it opened, and frames it saw with ground missing.
  const play=async(where,frames)=>{
    const seen=[0,1].map(()=>({dark:0,bare:0}))
    for(let n=0;n<frames;n++){
      const states=[0,1].map(me=>({me,s:{...D.view[me],players:D.view[me].players.map((p,i)=>({...p,region:where[i][0],pos:where[i][1]}))}}))
      now+=1/60; W.frame(now,states)
      for(const {s,me} of states){
        W.drawView(canvas(),s,me,450,270,now,{split:true,clip:me===1,defer:true,pts:where.map(q=>q[1]),tags:['1P','2P'],focus:[null,null]})
        if(W.openTo(me))seen[me].bare+=bare(where[me][0],me)>0; else seen[me].dark++
      }
      work()
      if(n%4===0)await new Promise(d=>setTimeout(d,n%40?0:45))
    }
    return seen
  }
  const go=async(z,seats=[0,1])=>{const data=await loadArea(z);for(const i of seats)W.enterRegion(z,data,i)}
"""


def maps(data):
    data['maps'] = {z: DATA['region-%d.json' % z] for z in map(Z, ('starfall_lake', 'ranch', 'tide_town', 'windmill_meadow', 'room.bakery'))}


def play(body, zone='starfall_lake', at=((20, 20), (21, 20))):
    return draw(game(zone, at), SLOW+body, maps)


def spot(x, y):
    return json.dumps(list(center(x, y)))


class Ground(unittest.TestCase):
    def test_opening_the_page_shows_nothing_before_its_ground(self):
        a, b = play('out(await play([[D.z,%s],[D.z,%s]],400))' % (spot(20, 20), spot(21, 20)))
        self.assertEqual([0, 0], [a['bare'], b['bare']])
        self.assertGreater(a['dark'], 5)
        self.assertLess(a['dark'], 240)
        # One picture: both halves brighten together.
        self.assertLessEqual(abs(a['dark']-b['dark']), 1)

    def test_out_of_a_room_the_ground_is_ready_before_the_door_opens(self):
        room, town = Z('room.bakery'), Z('tide_town')
        landing = next(g['landing'] for g in GATES[room] if g['to'] == town)
        got = play("""
          await play([[D.z,[190,190]],[D.z,[214,190]]],600)
          speed=0 // nothing more is painted once they are outside
          await go(%d); out(await play([[%d,%s],[%d,%s]],60))""" % (town, town, spot(*landing), town, spot(*landing)),
            'room.bakery', ((8, 8), (9, 8)))
        for seat in got:
            self.assertEqual(0, seat['bare'])
            # A moment for the small tiles the page itself still puts together.
            self.assertLessEqual(seat['dark'], 3)

    def test_two_maps_at_once_wait_each_for_their_own_ground(self):
        a, b = Z('ranch'), Z('windmill_meadow')
        got = play("""
          await play([[D.z,%s],[D.z,%s]],300)
          await go(%d,[0]); await go(%d,[1]); out(await play([[%d,%s],[%d,%s]],500))""" % (
            spot(20, 20), spot(21, 20), a, b, a, spot(26, 34), b, spot(28, 24)))
        for seat in got:
            self.assertEqual(0, seat['bare'])
            self.assertGreater(seat['dark'], 5)

    def test_one_who_stays_is_not_put_in_the_dark_by_the_other(self):
        got = play("""
          await play([[D.z,%s],[D.z,%s]],400)
          await go(%d,[0]); out(await play([[%d,%s],[D.z,%s]],300))""" % (
            spot(20, 20), spot(21, 20), Z('ranch'), Z('ranch'), spot(26, 34), spot(21, 20)))
        self.assertEqual([0, 0, 0], [got[0]['bare'], got[1]['bare'], got[1]['dark']])

    def test_a_flight_within_a_map_waits_as_well(self):
        got = play("""
          speed=2; await play([[D.z,%s],[D.z,%s]],60)
          speed=1; out(await play([[D.z,%s],[D.z,%s]],400))""" % (spot(12, 12), spot(13, 12), spot(52, 36), spot(53, 36)))
        self.assertEqual([0, 0], [seat['bare'] for seat in got])

    def test_a_gym_opens_when_its_room_is_lit(self):
        for zone in ('room.wind_gym', 'room.tide_gym'):
            got = play("""
              const X=await import(url+'rooms/rooms.js'), id=%s, rows=[]
              for(let n=0;n<900;n++){
                now+=1/60; W.frame(now,[0,1].map(me=>({me,s:D.view[me]})))
                const lit=X.painted(id,regions.get(D.z).map)
                for(const me of [0,1]) W.drawView(canvas(),D.view[me],me,450,270,now,{split:true,clip:me===1,defer:true,tags:['1P','2P'],focus:[null,null]})
                rows.push([lit,W.openTo(0),W.openTo(1)])
                if(lit && rows.length>5 && rows.at(-5)[0]) break
              }
              const from=rows.findIndex(q=>q[0])
              out([from>0, rows.slice(0,from).some(q=>q[1]||q[2]), rows.at(-1)])""" % json.dumps(zone), zone, ((12, 19), (14, 19)))
            self.assertEqual([True, False, [True, True, True]], got)

    def test_a_keeper_greets_when_the_room_is_seen(self):
        got = play("""
          for(const v of D.view)v.scene.keeper=['x','馆主',0,12,14,'欢迎光临']
          let opened=0, before=0, first=0, last=0
          for(let n=1;n<1200;n++){
            now+=1/60; W.frame(now,[0,1].map(me=>({me,s:D.view[me]}))); texts.length=0
            for(const me of [0,1]) W.drawView(canvas(),D.view[me],me,450,270,now,{split:true,clip:me===1,defer:true,tags:['1P','2P'],focus:[null,null]})
            if(!opened && W.openTo(0)) opened=n
            if(texts.some(q=>q[0].includes('欢迎'))) { if(opened) { first||=n; last=n } else before++ }
            if(opened && n>opened+300) break
          }
          out([opened>1,first-opened,last-opened])""", 'room.tide_gym', ((12, 19), (14, 19)))
        self.assertTrue(got[0])
        self.assertLessEqual(got[1], 2)
        self.assertAlmostEqual(240, got[2], delta=3)

    def test_nobody_waits_longer_than_the_limit(self):
        # A painter that never answers: the rough ground of the map after four seconds.
        got = play('speed=0; out(await play([[D.z,%s],[D.z,%s]],280))' % (spot(20, 20), spot(21, 20)))
        for seat in got:
            self.assertTrue(235 <= seat['dark'] <= 245, seat)
            self.assertGreater(seat['bare'], 20)


class Curtain(unittest.TestCase):
    def ask(self, body):
        js = "const A=await import(%s);%s" % (json.dumps((WEB/'world/arrival.js').as_uri()), body)
        got = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=30)
        self.assertEqual('', got.stderr)
        return json.loads(got.stdout)

    def test_the_fade_starts_when_nothing_is_missing(self):
        got = self.ask("""const at=(t,lack)=>A.curtain(0,'a',10,0,lack,t)
          console.log(JSON.stringify([at(10,true),A.opened(0),at(11,true),at(11.1,false),A.opened(0),at(11.26,false),at(12,false),at(13,true)]))""")
        self.assertEqual([1, False, 1, 1, True], got[:5])
        self.assertAlmostEqual(.5, got[5], 2)
        # Running faster than the painter afterwards does not turn the picture dark.
        self.assertEqual([0, 0], got[6:])

    def test_two_who_are_moved_together_see_the_same_dark(self):
        for first in (0, 1):  # which half lacks something
            got = self.ask("""const both=(t,jump,lack)=>[0,1].map(i=>A.curtain(i,'a',10,jump,lack===i,t))
              both(10,0,-1); both(12,0,-1); both(13,13,%d)
              console.log(JSON.stringify([both(13.02,13,-1),both(13.18,13,-1),both(14,13,-1),both(14.1,13,0)]))""" % first)
            self.assertEqual([[1, 1], [.5, .5], [0, 0], [0, 0]], [[round(v, 2) for v in q] for q in got])

    def test_a_place_that_is_ready_fades_in_as_from_the_arrival(self):
        self.assertEqual([.5, 0], [round(v, 2) for v in self.ask(
            "console.log(JSON.stringify([10.16,11].map(t=>A.curtain(0,'a',10,0,false,t))))")])

    def test_no_half_shows_for_a_frame_what_the_other_turns_dark(self):
        # Moved together, and only the half drawn second lacks ground.
        got = self.ask("""const views=[{me:0},{me:1}], shown=[]
          const frame=(t,jump,lack)=>{const now=[0,0]
            A.inTurn(views,v=>{now[v.me]=A.curtain(v.me,'a',10,jump,v.me===lack,t)},v=>{now[v.me]=1});shown.push(now)}
          frame(12,0,-1);for(let n=0;n<3;n++)frame(13+n/60,13,1);frame(13.05,13,-1);frame(14,13,-1)
          console.log(JSON.stringify(shown))""")
        self.assertEqual([[0, 0], [1, 1], [1, 1], [1, 1], [1, 1], [0, 0]], got)

    def test_both_halves_fade_alike_when_the_shared_limit_is_used_up(self):
        # Moved together again and again; the painter never finishes, and only one half lacks ground.
        for lack in (0, 1):
            got = self.ask("""const views=[{me:0},{me:1}], odd=[]; let t=12, faded=0
              const frame=(jump,lack)=>{const now=[0,0]
                A.inTurn(views,v=>{now[v.me]=A.curtain(v.me,'a',10,jump,v.me===lack,t)},v=>{now[v.me]=1})
                if(now[0]!==now[1])odd.push([jump,t,now]); if(now[0]>0&&now[0]<1)faded++; t+=1/60}
              frame(0,-1);for(let j=1;j<9;j++)for(let n=0;n<60;n++)frame(j,%d)
              console.log(JSON.stringify([odd.slice(0,3),faded>20]))""" % lack)
            self.assertEqual([[], True], got)

    def test_two_who_come_through_a_door_a_moment_apart_share_one_fade(self):
        # Each seat hears of the new place by itself; the late one is seat 0 or 1, and ground may be missing.
        for late in (0, 1):
            for lack in (-1, 0, 1):
                with self.subTest(late=late, lack=lack):
                    got = self.ask("""const views=[{me:0},{me:1}], odd=[]; let t=12, faded=0
                      for(let n=0;n<60;n++,t+=1/60){const now=[0,0], from=i=>12+(i===%d?.027:0)
                        A.inTurn(views,v=>{now[v.me]=A.curtain(v.me,n<2&&v.me===%d?'room':'town',n<2&&v.me===%d?3:from(v.me),0,v.me===%d&&n<9,t)},v=>{now[v.me]=1})
                        if(n>=2&&now[0]!==now[1])odd.push([n,now]); if(now[0]>0&&now[0]<1)faded++}
                      console.log(JSON.stringify([odd.slice(0,3),faded>12,A.opened(0)&&A.opened(1)]))""" % (late, late, late, lack))
                    self.assertEqual([[], True, True], got)

    def test_who_comes_later_does_not_darken_the_other(self):
        got = self.ask("""const at=(i,from,lack,t)=>A.curtain(i,'town',from,0,lack,t)
          at(0,10,false,10); at(0,10,false,14)
          console.log(JSON.stringify([at(1,14,true,14),at(0,10,false,14.02),at(1,14,false,14.1),at(0,10,false,14.1)]))""")
        self.assertEqual([1, 0, 1, 0], got)

    def test_a_way_through_several_places_shares_one_limit(self):
        # Door after door while the painter never answers, with half a second in each place.
        got = self.ask("""let t=10,dark=0,first=null
          for(let n=0;n<16;n++){for(let k=0;k<30;k++,t+=1/60){const v=A.curtain(0,'p'+n,n,0,true,t);if(v===1)dark+=1/60}}
          t+=5;let later=0;for(let k=0;k<600;k++,t+=1/60)if(A.curtain(0,'z',99,0,true,t)===1)later+=1/60
          console.log(JSON.stringify([dark,later]))""")
        self.assertAlmostEqual(4, got[0], delta=.4)
        self.assertAlmostEqual(4, got[1], delta=.1)  # after a rest the next arrival has its own


# The interface of one page: a map, its state, and whether the picture is open.
PAGE = """
  import {el,slots,frame,press,letGo,read} from %s
  const url=%s, D=read(%s), sent=[], said=[], heard=[]
  const {updateSession}=await import(url+'game/session.js')
  const kb=await import(url+'game/keyboard.js'), walk=await import(url+'game/walking.js'), pads=await import(url+'game/controller.js')
  const F=await import(url+'field.js'), W=await import(url+'world.js')
  const none=()=>{}, art=new Proxy({imgs:{},bake:()=>({}),rnd:()=>.5,loadWild:async()=>{}},{get:(o,k)=>k in o?o[k]:none})
  W.initWorld(D.info,art)
  globalThis.WebSocket={OPEN:1}
  const show=on=>W.hostView({x:0,y:0,w:450,h:270},[[600,400],[624,400]],D.z,null,on)
  const state=change=>{const s=structuredClone(D.view);change?.(s);updateSession({state:s,me:0});return s}
  updateSession({ws:{readyState:1,send:m=>{const {action,value}=JSON.parse(m);sent.push([action,value])}},state:D.view,me:0})
  F.mount(el('ui'),(a,v)=>sent.push([a,v]),m=>said.push(m),(c)=>heard.push(c),none,async()=>{},none)
  el('pause').hidden=el('storyDialogue').hidden=el('reel').hidden=true
  globalThis.fetch=async()=>({ok:true,json:async()=>structuredClone(D.map)})
  const update=change=>F.update(state(change),0)
  update(); await new Promise(d=>setTimeout(d,30))
  // A click on a key of the dock, by key or finger: true if it got through.
  const click=id=>{
    const b=el(id); let through=true
    const target={closest:q=>q==='[data-slot]'&&b.dataset.slot?b:null}
    el('actionDock').on.click.forEach(f=>f({target,stopImmediatePropagation(){through=false},preventDefault:none}))
    if(through)b.onclick?.({})
    return through}
  const out=v=>{console.log(JSON.stringify(v));process.exit(0)}
"""


def page(body, zone='starfall_lake', change=None):
    g = game(zone, ((20, 20), (21, 20)))
    z = g.players[0]['region']
    data = json.loads(json.dumps(dict(info=INFO['info.json'], map=DATA['region-%d.json' % z], z=z, view=g.view(0))))
    data['view']['ready'] = [False, False]
    data['view']['scene']['trip'].update(title=[1, 0], point=None)  # the title card and the opening are over
    if change:
        change(data)
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp)/'data.json'
        path.write_text(json.dumps(data))
        js = PAGE % (json.dumps((Path(__file__).parent/'fake_page.js').as_uri()), json.dumps(WEB.as_uri()+'/'), json.dumps(str(path)))+body
        got = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=60)
    if got.returncode or got.stderr:
        raise AssertionError(got.stderr[-3000:])
    return json.loads(got.stdout)


class Page(unittest.TestCase):
    def test_no_key_tap_or_pad_acts_in_the_dark(self):
        got = page("""
          const button=el('inspectPlace');slots.primary=slots.chip=button
          const ids=['inspectPlace','sneak','quickBall','joinWild','acceptTrip','journalQuick','fieldMenu']
          const count=()=>ids.map(id=>el(id).clicked||0).reduce((a,b)=>a+b)
          const all=(pad=['a','x','y','rb'])=>{const before=count(), n=sent.length
            for(const k of ['e',' ','enter','f','q','r','y'])press(k)
            for(const k of pad)pads.padInput({x:0,y:0,held:{},press:{[k]:true}})
            F.tap({clientX:300,clientY:300})
            return [count()-before,sent.slice(n).filter(q=>q[0]!=='here').length]}
          show(false); const dark=all(['a','x','y','rb','l3','start']); show(true); update(); const lit=all()
          out([dark,lit[0]>0,lit[1]>0])""")
        self.assertEqual([[0, 0], True, True], got)

    def test_the_journal_key_never_answers_an_invitation(self):
        got = page("""
          show(true); update()
          let now=performance.now()+9999; performance.now=()=>now
          el('actionDock'); const n=id=>el(id).clicked||0, seen=[]
          for(const way of [()=>press('y'),()=>pads.padInput({x:0,y:0,held:{},press:{y:true}}),
                            ()=>press('c'),()=>pads.padInput({x:0,y:0,held:{},press:{rt:true}})]){
            const a=n('acceptTrip'), j=n('journalQuick'); way(); seen.push([n('acceptTrip')-a,n('journalQuick')-j]) }
          out(seen)""")
        self.assertEqual([[0, 1], [0, 1], [1, 0], [1, 0]], got)

    def test_a_new_friend_asks_first_who_makes_room(self):
        """The card told after the talk that the friend had been put into the box."""
        got = page("""
          const R=await import(url+'field/reward.js'), talk=el('storyDialogue')
          const gain={key:'pichu',level:9,boxed:true,count:7,source:'gift'}
          talk.hidden=false; R.joinCard(gain); const during=R.rewardOpen(); R.lateCard(); const still=R.rewardOpen()
          talk.hidden=true; R.lateCard(); const card=el('ui').children.find(e=>e.id==='catchReward')
          const says=()=>[card.querySelector('.cr-line').textContent,card.querySelector('.cr-actions').children.map(b=>b.textContent)]
          const asks=says(); card.open=false; R.dismissReward()
          R.joinCard({...gain,source:'throw'}); const thrown=says()
          out([during,still,asks,thrown])""")
        self.assertEqual([False, False], got[:2])
        self.assertIn('想和你一起走', got[2][0])
        self.assertEqual(['选一位', '先让它歇着'], got[2][1])
        self.assertIn('电脑箱', got[3][0])

    def test_two_who_ask_to_join_have_a_card_each_about_themselves(self):
        """Their number was told from the size of the book, which counts the second one as well; and the second card
        took the place of the first."""
        got = page("""
          const R=await import(url+'field/reward.js'), talk=el('storyDialogue'), sent0=sent.length
          let now=performance.now(); performance.now=()=>now
          const gain={level:9,boxed:true,count:8,source:'gift'}, seen=[]
          talk.hidden=false; R.joinCard({...gain,key:'pichu',n:6}); R.joinCard({...gain,key:'mareep',n:7}); talk.hidden=true
          for(let k=0;k<3;k++){
            R.lateCard(); const card=el('ui').children.find(e=>e.id==='catchReward')
            if(!R.rewardOpen()){seen.push(null);continue}
            const row=card.querySelector('.cr-actions'); seen.push(card.dataset.partner)
            row.children[0].onclick(); card.querySelectorAll?.('x')
            card.open=false; R.dismissReward(); now+=9999 }
          out(seen)""")
        self.assertEqual(['pichu', 'mareep', None], got)

    def test_presses_meant_for_a_result_do_not_read_the_talk_after_it(self):
        got = page("""
          let now=performance.now(); performance.now=()=>now
          const T=await import(url+'field/dialogue.js'), box=el('storyDialogue'), at=()=>box.querySelector('small').textContent
          const point=id=>({ticket:id,id:'t'+id,title:'甲',buttons:[],dialogue:Array.from({length:4},(_,k)=>({speaker:'甲',text:id+'短'+k}))})
          const mash=(n,gap)=>{const seen=[];for(let k=0;k<n;k++){now+=gap;box.querySelector('p').onclick();seen.push(at()[0])}return seen.join('')}
          T.resultClosed(); now+=80; T.updateStory(point(1)); const hurried=mash(6,180)
          now+=500; box.querySelector('p').onclick(); now+=300; box.querySelector('p').onclick(); const calm=at()[0]
          T.resultClosed(); now+=80; T.updateStory(point(2)); const endless=mash(14,180)
          now+=9000; T.updateStory(point(3)); const usual=mash(6,180)
          out([hurried,calm,endless.slice(0,7),endless.at(-1)>'1',usual.at(-1)>'1'])""")
        self.assertEqual(['111111', '2', '1111111', True, True], got)

    def test_no_press_in_a_talk_is_lost_and_none_skips_a_line(self):
        got = page("""
          let now=performance.now(); performance.now=()=>now
          const T=await import(url+'field/dialogue.js'), box=el('storyDialogue'), at=()=>box.querySelector('small').textContent
          const long='今天的风从海那边来，带着一点点盐的味道，还有谁家刚出炉的面包。', point=(id,n)=>({ticket:id,id:'t'+id,title:'甲',buttons:[],dialogue:Array.from({length:n},(_,k)=>({speaker:'甲',text:id+long+k}))})
          const tap=()=>{box.querySelector('p').onclick(); return [at(),T.lineHeld()]}, res=[]
          T.updateStory(point(1,3)); now+=200
          res.push(tap())            // still the press that opened it
          now+=300; res.push(tap())  // shows the rest
          now+=130; res.push(tap())  // turns the page
          now+=50; res.push(tap()); now+=130; res.push(tap())
          // Read to its end: one press.
          T.updateStory(point(2,3)); now+=3000; res.push(tap())
          // The friend pressed: the whole line is there for both.
          T.updateStory(point(3,3)); now+=600; const before=T.talkInfo().early; T.talkShown(); const after=T.talkInfo().early; now+=130; res.push(tap())
          // Right after the friend turned the page a press counts too, as long as it can only show the line.
          T.talkGo(2); const coming=T.talkHeld(); now+=50; T.talkShown(); now+=130; const shown=T.talkHeld()
          out([res,before,after,coming,shown])""")
        self.assertEqual([[['1 / 3', True], ['1 / 3', True], ['2 / 3', True], ['2 / 3', True], ['3 / 3', True],
                           ['2 / 3', True], ['2 / 3', True]], False, True, False, True], got)

    TALK = """
          let now=performance.now(); performance.now=()=>now
          const T=await import(url+'field/dialogue.js'), box=el('storyDialogue'), at=()=>box.hidden?'closed':box.querySelector('small').textContent
          Object.defineProperty(box,'innerHTML',{set(){box.querySelector('.storyChoices').kids=[]}})
          const long='今天的风从海那边来，带着一点点盐的味道，还有谁家刚出炉的面包。', point=(id,n,buttons=[])=>({ticket:id,id:'t'+id,title:'甲',buttons,dialogue:Array.from({length:n},(_,k)=>({speaker:'甲',text:id+long+k}))})
          const wait=ms=>{for(const end=now+ms;now<end;){now=Math.min(end,now+15);frame()}}
          const button=n=>box.querySelector('.storyChoices').children[n]
          const next=()=>button(0).onclick(), res=[]
    """

    def test_a_talk_left_to_change_the_team_goes_on_where_it_was(self):
        got = page(self.TALK+"""
          const talk=(ticket,on,first='x')=>({...point(1,5),id:'gym',ticket,on,dialogue:point(1,5).dialogue.map((r,k)=>k?r:{...r,text:first+r.text})})
          const open=p=>{T.updateStory(p); res.push(at())}
          open(talk(1)); T.talkGo(4)
          open(talk(2,true))          // the recommended team, straight from her page
          T.updateStory(null); open(talk(3))        // came back with the same team
          T.talkGo(2); T.updateStory(null); open(talk(4,true))
          T.updateStory(null); open(talk(5,true,'y')) // she begins differently now
          T.talkGo(3); T.updateStory(null); open({...talk(6,true,'y'),id:'other'})
          T.updateStory(null); open(talk(7,false,'y')); T.talkGo(4); T.updateStory(null)
          const more=talk(8,true,'y'); more.dialogue.splice(2,0,{speaker:'甲',text:'新的一句'})
          open(more)                  // something new in the middle is not passed over
          T.talkGo(4); T.keepReading(); open({...more,ticket:9}) // the page was rebuilt in between
          out(res)""")
        self.assertEqual(['1 / 5', '5 / 5', '1 / 5', '3 / 5', '1 / 5', '1 / 5', '1 / 5', '3 / 6', '5 / 6'], got)

    def test_after_the_duel_that_settled_it_only_the_choice_is_left(self):
        got = page(self.TALK+"""
          const talk=(ticket,on,first='x')=>({...point(1,5),id:'dragon',ticket,on,dialogue:point(1,5).dialogue.map((r,k)=>k?r:{...r,text:first+r.text})})
          const open=p=>{T.updateStory(p); res.push(at())}
          open(talk(1)); T.talkGo(4)
          open({...point(2,2),id:'settle'})     // straight from the talk: let a duel decide
          T.updateStory(null)                   // the duel
          open(talk(3,'end','y'))               // the friend is here now, so it begins with other words
          T.updateStory(null); open(talk(4))    // left and asked again: from the beginning
          out(res)""")
        self.assertEqual(['1 / 5', '1 / 2', '5 / 5', '1 / 5'], got)

    def test_two_who_read_together_both_get_the_time_to_read(self):
        got = page(self.TALK+"""
          // Whoever shows the line, a press of the friend is kept and turns one page when both had time.
          for(const [n,later] of [[1,70],[2,150],[3,430],[4,690]]){
            T.updateStory(point(n,3)); T.talkTogether(()=>{}); wait(600); T.talkShown(); wait(later)
            next(); const soon=at(); wait(690-later); const before=at(); wait(40); const after=at(); wait(400); res.push([soon,before,after,at()])}
          // One who keeps pressing cannot rush the friend through.
          T.updateStory(point(5,3)); T.talkTogether(()=>{}); wait(460)
          let presses=0; const from=now; while(at()!=='closed'&&presses<99){next();presses++;wait(90)}
          res.push(now-from>=2090)
          // A page the friend turned meanwhile is not turned again by the press that was kept.
          T.updateStory(point(6,4)); T.talkTogether(()=>{}); wait(600); T.talkShown(); wait(100); next(); T.talkGo(1); wait(900); res.push(at())
          // Alone nothing waits.
          T.talkTogether(null); T.updateStory(point(7,3)); wait(600); next(); wait(130); next(); res.push(at())
          // The friend's page still brings a line heard here before.
          T.updateStory(point(8,2)); T.updateStory(point(9,1)); T.updateStory(point(8,2)); T.talkTogether(()=>{}); T.talkComing(1500); wait(460); next(); res.push([at(),T.talkInfo().early])
          out(res)""")
        self.assertEqual([['1 / 3', '1 / 3', '2 / 3', '2 / 3']]*4
                         + [True, '2 / 4', '2 / 3', ['1 / 2', True]], got)

    def test_the_press_that_shows_a_line_never_chooses(self):
        got = page(self.TALK+"""
          const floors=[0,1,2,3,4,5].map(n=>['go'+n,n+' 楼'])
          for(const both of [false,true]){
            const id=both?2:1
            T.updateStory(point(id,1,floors)); T.talkTogether(both?()=>{}:null); wait(700)
            button(2).onclick(); wait(200); button(2).onclick(); wait(440); button(2).onclick(); res.push([at(),sent.filter(q=>q[0]==='resolve').length])
            wait(460); button(2).onclick(); res.push([at(),sent.filter(q=>q[0]==='resolve').at(-1)?.[1]])}
          // Words heard before: the press that opened the talk counts no more than on new ones.
          T.talkTogether(null); T.updateStory(point(3,2)); T.updateStory(point(4,1)); T.updateStory(point(3,2)); res.push(T.lineHeld())
          wait(200); next(); res.push(at()); wait(260); next(); res.push(at())
          out(res)""")
        self.assertEqual([['1 / 1', 0], ['closed', [1, 'go2']], ['1 / 1', 1], ['closed', [2, 'go2']],
                          False, '1 / 2', '2 / 2'], got)

    def test_a_region_that_arrives_during_a_battle_is_entered_afterwards(self):
        """The buttons of the field are gone then; the answer used to be lost, and the player stood in the dark for good."""
        got = page("""
          const find=document.getElementById, res=[]; let gone=false, fail=false, asked=0
          document.getElementById=id=>gone&&id==='atlas'?null:find.call(document,id)
          const load=async()=>{asked++; await new Promise(d=>setTimeout(d,20)); if(fail)throw new Error('lost'); return {ok:true,json:async()=>structuredClone(D.map)}}
          globalThis.fetch=load
          const {regions}=await import(url+'world/regions.js'), rest=ms=>new Promise(d=>setTimeout(d,ms))
          for(const z of [3,4]) { fail=z===4
            const there=s=>{s.players.forEach(p=>{p.region=z})}
            update(there); gone=true; await rest(60); gone=false; fail=false
            const before=W.region; update(there); await rest(60); update(there)
            res.push([before===z,W.region===z,!el('fieldMenu').disabled]) }
          // Ordinary doors ask once.
          const n=asked; update(s=>{s.players.forEach(p=>{p.region=5})}); update(s=>{s.players.forEach(p=>{p.region=5})}); await rest(60)
          out([res,W.region,asked-n])""")
        self.assertEqual([[[False, True, True], [False, True, True]], 5, 1], got)

    def test_joining_a_battle_works_a_moment_after_it_took_the_key(self):
        got = page("""
          let now=performance.now(); performance.now=()=>now; show(true); update()
          const joined=()=>sent.splice(0).filter(q=>q[0]==='joinWild').map(q=>q[1]), res=[]
          const near=id=>s=>{s.scene.joinWild={id,name:'毽子草'}}, tap=()=>{click('joinWild'); return joined()}
          update(near('a')); res.push(tap()); now+=450; update(near('a')); res.push(tap()); now+=60; update(near('a')); res.push(tap())
          // Another battle, or the same one after it was gone, waits again.
          update(near('b')); res.push(tap()); now+=510; res.push(tap()); update(); update(near('b')); res.push(tap())
          out(res)""")
        self.assertEqual([[], [], ['a'], [], ['b'], []], got)

    def test_the_third_key_works_a_moment_after_it_came(self):
        got = page("""
          let now=performance.now(); performance.now=()=>now; show(true); update()
          const res=[]
          const near=s=>{s.scene.joinWild={id:'a',name:'毽子草'};s.scene.counter=null
            const [x,y]=s.players[0].pos; s.scene.wild=[[901,'ampharos',x+20,y,6,0,5,.5,0,'',0,0,0,1,0,0,0,0,'weak',0]]
            s.scene.trip.spots=[{id:'q',x:x/24-.5,y:y/24-1.5,name:'长椅',label:'看看长椅',kind:'story',form:''}]}
          const ids={extra:'inspectPlace',chip:'throwBall'}, tap=slot=>!click(ids[slot])
          update(near); const third=['throwBall','inspectPlace','joinWild'].map(id=>el(id).dataset.slot)
          res.push(tap('extra'),tap('chip')); now+=450; update(near); res.push(tap('extra')); now+=60; update(near); res.push(tap('extra'))
          update(); update(near); res.push(tap('extra'))
          out([third,res])""")
        self.assertEqual([['chip', 'extra', 'primary'], [True, False, True, False, True]], got)

    def test_an_arena_that_could_not_be_loaded_stops_nothing(self):
        """The browser's own error page stands in its frame then, and asking that for anything throws. One
        that becomes ready while both look at the same battle still puts its sound in the middle."""
        got = page("""
          const {engine}=await import(url+'game/arena.js'); await import(url+'game/couch_api.js')
          const list=el('x').classList, api=globalThis.couchApi||window.couchApi; let updates=0; engine.update=()=>{updates++}
          engine.frame={classList:list,contentWindow:new Proxy({},{get(){throw Error('SecurityError')}})}
          api.sharedBattleLayout(true); api.mixAudio()
          const pans=[], arena={arenaPush(){},arenaAudioSettings(){},addEventListener(){},arenaSharedAudio:on=>pans.push(on)}
          engine.frame={classList:list,contentWindow:arena}
          engine.ready(arena); api.sharedBattleLayout(false); api.sharedBattleLayout(true)
          out([updates>0,pans])""")
        self.assertEqual([True, [True, False, True]], got)

    def test_back_in_the_menu_closes_the_menu(self):
        """The bar of one's own invitation lies in the menu: B there closes the menu and keeps the invitation."""
        got = page("""
          show(true); update(); el('pause').hidden=true; globalThis.matchMedia=()=>({matches:true}) // no exit animation
          const sheet=el('fieldSheet'), take=el('declineTrip'), back=el('closeSheet'), bar=el('requestBar'); let count=0
          sheet.tagName='DIALOG'; sheet.open=true; sheet.id='fieldSheet'; take.hidden=back.hidden=false
          const list=[take,back]; sheet.querySelectorAll=()=>list; sheet.contains=e=>list.includes(e)
          el('ui').querySelectorAll=q=>q==='dialog[open]'&&sheet.open?[sheet]:[]
          el('ui').querySelector=q=>q==='dialog[open]'&&sheet.open?sheet:null
          take.matches=q=>q.includes('#declineTrip.cancel'); back.matches=q=>q.includes('#closeSheet')
          take.closest=q=>q.split(',').some(k=>k.trim()==='#requestBar')?bar:null
          const before=[take.clicked||0,back.clicked||0]
          pads.padInput({x:0,y:0,held:{},press:{b:true}})
          out([(take.clicked||0)-before[0],(back.clicked||0)-before[1]])""")
        self.assertEqual([0, 1], got)

    def test_the_battle_key_says_what_it_does_while_the_friend_fights(self):
        got = page("""
          let now=performance.now(); performance.now=()=>now; show(true)
          const res=[], beast=mate=>s=>{const [x,y]=s.players[0].pos; s.scene.wild=[[901,'ampharos',x+20,y,6,0,5,.5,0,'',0,0,0,1,0,0,0,0,'weak',0]]; s.scene.trip.mateFight=mate}
          for(const mate of [null,'help','wait']){update(beast(mate)); now+=600; frame(); update(beast(mate)); res.push([el('challenge').dataset.label,el('challenge').dataset.difficulty||''])}
          out(res)""")
        self.assertIn('野生宝可梦', got[0][0])
        self.assertEqual('weak', got[0][1])
        self.assertIn('去帮忙', got[1][0])
        self.assertIn('还在战斗', got[2][0])
        self.assertEqual(['', ''], [got[1][1], got[2][1]])

    def test_a_shop_sells_nothing_to_the_presses_of_the_talk_before(self):
        got = page("""
          let now=performance.now(); performance.now=()=>now; show(true)
          const shop=await import(url+'shop.js'), box={classList:{add(){},remove(){}}}
          const buys=ms=>{now+=ms; return !shop.buyRests()}
          const before=buys(0); shop.shopOpens(box)
          out([before,buys(200),buys(300),buys(400),buys(700),buys(50)])""")
        self.assertEqual([True, False, False, False, True, True], got)

    def test_the_press_that_closes_something_does_not_reach_the_keys_below(self):
        got = page("""
          let now=performance.now(); performance.now=()=>now; show(true)
          globalThis.matchMedia=()=>({matches:true}) // no exit animation
          const ask=document.querySelector.bind(document), shown=new Set()
          // The fake page has no styles or selectors: what is open is looked up by its part of the list.
          document.querySelector=q=>q.includes(',')?q.split(',').find(k=>k==='dialog[open]'?el('fieldSheet').open:shown.has(k))||null:ask(q)
          const find=document.getElementById; document.getElementById=id=>['gymGreeting','mapRegions','signposts'].includes(id)?null:find(id)
          const near=s=>{s.scene.joinWild={id:'a',name:'毽子草'};s.scene.counter=null
            const [x,y]=s.players[0].pos; s.scene.wild=[[901,'ampharos',x+20,y,6,0,5,.5,0,'',0,0,0,1,0,0,0,0,'weak',0]]
            s.scene.trip.spots=[{id:'q',x:x/24-.5,y:y/24-1.5,name:'长椅',label:'看看长椅',kind:'story',form:''}]}
          const talk={ticket:7,id:'x',dialogue:[{speaker:'旁白',text:'一'}],buttons:[]}
          const card=q=>[()=>{shown.add(q)},()=>{shown.delete(q)}]
          const things={
            menu:[()=>F.openMenu('settings'),()=>el('closeSheet').onclick()],
            sheet:[()=>el('fieldSheet').showModal(),()=>el('fieldSheet').close()],
            shop:[()=>update(s=>{near(s);s.scene.conversation={id:3,name:'小店',text:'看看吧',goods:['竹蜻蜓',30,'会飞']}}),()=>update(near)],
            talk:[()=>update(s=>{near(s);s.scene.trip.point=talk}),()=>update(near)],
            result:card('.battle-result'), pause:card('#pause:not([hidden])'), evolution:card('#evoCeremony.open'),
            game:card('#townPlay.show')}
          const keys=()=>['throwBall','joinWild','inspectPlace'].map(id=>click(id)), res={}
          update(near); now+=600; frame(); const free=keys()
          for(const [name,[open,close]] of Object.entries(things)){
            open(); for(let n=0;n<72;n++){now+=16;frame()}
            const during=keys().slice(0,2); close(); update(near); const row=[]
            for(const ms of [60,90,250,120]){now+=ms;frame();update(near);row.push(keys())} // 60, 150, 400 and 520 ms later
            res[name]=[during,...row]}
          out([free,res])""")
        free, res = got
        self.assertEqual([True]*3, free)
        rest = [False]*3  # throwing keeps the small key, so the bench is on the third, which rests as well
        self.assertEqual(8, len(res))
        for name, row in res.items():
            with self.subTest(name):
                self.assertEqual([[False, False], rest, rest, rest, [True]*3], row)

    def test_throwing_and_battling_rest_after_a_talk_but_talking_does_not(self):
        got = page("""
          let now=performance.now(); performance.now=()=>now; show(true)
          let pale=''
          Object.assign(el('actionDock').style,{setProperty:(k,v)=>{if(k==='--rest')pale=v},removeProperty:k=>{if(k==='--rest')pale=''}})
          const wild=down=>s=>{s.scene.counter=null;s.scene.trip.spots=[]
            const [x,y]=s.players[0].pos; s.scene.wild=[[901,'ampharos',x+20,y,6,0,5,.5,down,'',0,0,0,1,0,0,0,0,'weak',0]]}
          const spot=s=>{wild(0)(s);s.scene.wild=[];const [x,y]=s.players[0].pos
            s.scene.trip.spots=[{id:'q',x:x/24-.5,y:y/24-1.5,name:'长椅',label:'看看长椅',kind:'story',form:''}]}
          const talk={ticket:7,id:'x',dialogue:[{speaker:'旁白',text:'一'}],buttons:[]}, res={}
          for(const [id,near] of [['challenge',wild(0)],['throwBall',wild(5)],['inspectPlace',spot]]){
            now+=2000; frame(); update(near); const first=click(id), slot=el(id).dataset.slot // new on the key: at once
            update(s=>{near(s);s.scene.trip.point=talk}); now+=700; frame(); update(near)
            const row=[]
            for(const ms of [60,90,250,120]){now+=ms;frame();row.push([click(id),pale])}
            res[id]=[slot,first,row.map(q=>q[0]),row.map(q=>q[1])]}
          out(res)""", 'windmill_meadow', lambda data: data['view']['players'][0].update(pos=center(23, 24)))  # open grass
        pale = ['0.43', '0.54', '0.87', '']
        # Each press that comes too early keeps the ball back a little longer: they still belong to the battle.
        self.assertEqual({'challenge': ['primary', True, [False]*3+[True], pale],
                          'throwBall': ['primary', False, [False]*4, ['0.43', '0.47', '0.68', '0.51']],
                          'inspectPlace': ['primary', True, [True]*4, pale]}, got)

    PRESSES = """
          let now=performance.now(); performance.now=()=>now; show(true)
          const spot=(id,name,verb,form='')=>({id,x:0,y:0,name,label:verb+name,kind:'story',form})
          const put=(...spots)=>s=>{s.scene.counter=null;s.scene.wild=[];const [x,y]=s.players[0].pos
            s.scene.trip.spots=spots.map(q=>({...q,x:x/24-.5,y:y/24-1.5}))}
          const beast=(down,id=901)=>s=>{put()(s);const [x,y]=s.players[0].pos
            s.scene.wild=[[id,'ampharos',x+20,y,6,0,5,.5,down,'',0,0,0,1,0,0,0,0,'weak',0]]}
          const at=(ms,near)=>{now+=ms;update(near);frame()}, done=id=>{const n=el(id).clicked||0;el(id).clicked=0;return n}
    """

    def test_a_press_at_a_new_button_waits_a_moment_and_is_not_lost(self):
        got = page(self.PRESSES+"""
          const bench=put(spot('a','长椅','看看')), well=put(spot('b','水井','看看')), key='inspectPlace', res=[]
          at(2000,bench); res.push(click(key)); done(key)              // appears in an empty place: at once
          at(100,well); res.push(click(key),done(key))                 // took its place just now
          at(100,well); res.push(click(key),done(key))                 // pressed again: still once
          at(300,well); res.push(done(key)); at(100,well); res.push(done(key),click(key)); done(key)
          at(500,bench); click(key); at(100,well); at(600,well); res.push(done(key)) // something else by then
          at(500,bench); at(20,well); click(key); at(100,put()); at(400,put()); res.push(done(key)) // gone
          at(500,bench); at(20,beast(0)); res.push(click('challenge')); at(500,beast(0)); res.push(done('challenge'),click('challenge'))
          out(res)""", 'windmill_meadow', self.MEADOW)
        self.assertEqual([True, False, 0, False, 0, 1, 0, True, 0, 0, False, 0, True], got)

    def test_a_battle_that_begins_right_after_a_press_does_not_end_the_waiting(self):
        # The press is remembered for a moment, and then the page of the battle has no such key any more.
        got = page(self.PRESSES+"""
          const C=await import(url+'field/context.js'), byId=document.getElementById, key='inspectPlace', res=[]
          const bench=put(spot('a','长椅','看看')), well=put(spot('b','水井','看看'))
          const gone=()=>{document.getElementById=id=>id===key?null:byId(id)}, back=()=>{document.getElementById=byId}
          const pressed=()=>{at(2000,bench); at(20,well); click(key); done(key)}
          const after=()=>{pressed(); at(500,well); return done(key)} // the next press waits and works as ever
          pressed(); gone(); for(let n=0;n<9;n++){now+=100;frame()} back(); frame(); res.push(done(key),after())
          pressed(); const was=C.state; C.setState({...was,scene:{kind:'wildFight'}},0); now+=500; frame()
          C.setState(was,0); frame(); res.push(done(key),after())
          pressed(); F.mount(el('ui'),(a,v)=>sent.push([a,v]),none,none,none,async()=>{},none)
          at(500,well); res.push(done(key),after())
          out(res)""", 'windmill_meadow', self.MEADOW)
        self.assertEqual([0, 1]*3, got)

    def test_an_error_in_one_frame_does_not_end_the_waiting(self):
        got = page(self.PRESSES+"""
          const key='inspectPlace', query=document.querySelector, bench=put(spot('a','长椅','看看')), well=put(spot('b','水井','看看'))
          document.querySelector=()=>{throw Error('once')}; let failed=false
          try{frame()}catch{failed=true} document.querySelector=query
          at(2000,bench); at(20,well); click(key); done(key); now+=500; frame()
          out([failed,done(key)])""", 'windmill_meadow', self.MEADOW)
        self.assertEqual([True, 1], got)

    def test_a_door_that_is_new_on_the_key_is_not_opened_by_a_press_before_it(self):
        got = page(self.PRESSES+"""
          const key='inspectPlace', res=[], pale=new Set(), N=await import(url+'field/nearby.js')
          Object.assign(el('actionDock').style,{setProperty:k=>pale.add(k),removeProperty:k=>pale.delete(k)})
          const bench=put(spot('a','长椅','看看')), [x,y]=D.view.players[0].pos
          at(2000,bench); W.map.gates.push({x:Math.floor(x/24),y:Math.floor(y/24)-1,kind:'door',name:'家',to:0}); const door=s=>{put()(s);s.scene.openGates=null}
          at(20,door); res.push(N.interactPick?.kind,click(key),pale.has('--fresh')); done(key)
          at(500,door); res.push(done(key),click(key),pale.has('--fresh'))
          out(res)""", 'windmill_meadow', self.MEADOW)
        self.assertEqual(['door', False, True, 0, True, False], got)

    def test_the_last_presses_of_a_battle_throw_no_ball(self):
        got = page(self.PRESSES+"""
          const res=[], key='throwBall'
          at(2000,beast(0)); at(100,beast(20)); res.push(el(key).dataset.slot)
          const row=[]; for(let n=0;n<4;n++){ row.push(click(key)); at(150,beast(19)) }
          at(400,beast(18)); res.push(row,click(key))
          at(3000,put()); at(1000,beast(14)); res.push(click(key))     // came back to it: nothing to wait for
          at(100,beast(20,902)); const mash=[]; for(let n=0;n<14;n++){ mash.push(click(key)); at(120,beast(19,902)) }
          res.push(mash.indexOf(true)>=9)                              // whoever never stops waits no longer than that
          out(res)""", 'windmill_meadow', self.MEADOW)
        self.assertEqual(['primary', [False]*4, True, True, True], got)

    def test_the_companion_is_also_found_in_the_bag(self):
        """For one player: she walks behind, so one hardly ever looks at her."""
        got = page("""
          show(true); const B=await import(url+'field/bag.js'), C=await import(url+'field/context.js'), res=[]
          const rows=(solo,near)=>{ el('exits').kids=[]; update(s=>{s.solo=solo;s.players[1].name='小薇';s.scene.people=[];s.scene.trip.bond=near?{near:true,room:{}}:{say:[]}})
            el('exits').kids=[]; B.localStops(C.state.scene)
            return el('exits').kids.filter(b=>b.innerHTML.includes('小薇')).map(b=>[!b.disabled,b.innerHTML.includes('找小薇')]) }
          out([rows(true,true),rows(true,false),rows(false,true)])""")
        self.assertEqual([[[True, True]], [[False, True]], []], got)

    @staticmethod
    def MEADOW(data):
        data['view']['players'][0].update(pos=center(23, 24))  # open grass

    def test_a_held_direction_rests_in_the_dark_and_goes_on_afterwards(self):
        got = page("""
          const axis=()=>sent.splice(0).filter(q=>q[0]==='axis').map(q=>q[1])
          show(true); update(); axis(); press('d'); const before=axis()
          show(false); walk.steer(); walk.steer(); const dark=axis()
          show(true); walk.steer(); const after=axis()
          show(false); walk.steer(); axis(); letGo('d'); press('w'); letGo('w'); show(true); walk.steer(); walk.steer()
          out([before,dark,after,axis()])""")
        self.assertEqual([[[1, 0]], [[0, 0, 1]], [[1, 0]], [[0, 0]]], got)  # 1: the key is still held

    def test_dialogue_notices_and_sounds_wait_for_the_picture(self):
        got = page("""
          const talk={ticket:7,id:'x',dialogue:[{speaker:'旁白',text:'一'},{speaker:'旁白',text:'二'}],buttons:[]}
          show(false); heard.length=0
          const arrive=s=>{s.scene.trip.point=talk;s.scene.notice=[1,'来到了','notice']}
          update(arrive); press('e'); F.resume(D.view,0)
          const dark=[el('storyDialogue').hidden,said.length,heard.length,el('ui').classList.contains('arriving')]
          // The notice is no longer sent when the picture opens.
          const later=state(s=>{s.scene.trip.point=talk})
          F.update(later,0); show(true); F.resume(later,0)
          out([dark,[el('storyDialogue').hidden,said,heard.length>0,el('ui').classList.contains('arriving')]])""")
        self.assertEqual([[True, 0, 0, True], [False, ['来到了'], True, False]], got)

    def test_the_server_hears_once_that_the_place_is_seen(self):
        got = page("""
          const told=()=>sent.splice(0).filter(q=>q[0]==='here'&&q[1]).map(q=>q[1][0]+(q[1][1]===D.z))
          show(false); told(); update(); update(); const dark=told()
          show(true); update(); update(); const lit=told()
          F.room('other'); update(); const again=told()
          update(s=>{s.players[0].pos[0]+=400}); const jumped=told(); show(true); update(s=>{s.players[0].pos[0]+=400})
          out([dark,lit,again,jumped,told()])""")
        self.assertEqual([[], ['seentrue'], ['seentrue'], [], ['seentrue']], got)

    def test_every_notice_of_a_dark_is_shown_in_order_with_its_sound(self):
        got = page("""
          let now=Math.ceil(performance.now()); performance.now=()=>now
          show(false); heard.length=0
          // The server sends only the newest, again and again; the third was already told in a dialogue.
          for(const n of [[1,'一','a'],[1,'一','a'],[2,'二','b'],[3,'三','c'],[3,'三','c',true],[4,'四','d']]) update(s=>{s.scene.notice=n})
          const dark=[said.length,heard.length], at=[]
          show(true); const s=state()
          for(let n=0;n<90;n++){const had=said.length; F.resume(s,0); if(said.length>had)at.push(n); now+=100}
          // Afterwards a single notice shows at once, as ever.
          update(s=>{s.scene.notice=[5,'五','e']}); update(s=>{s.scene.notice=[6,'六','f']})
          out([dark,said,heard.filter(c=>'abcdef'.includes(c)).join(''),at])""")
        self.assertEqual([[0, 0], ['一', '二', '四', '五', '六'], 'abcdef'], got[:3])
        self.assertEqual(3, len(got[3]))
        self.assertTrue(all(b-a >= 24 for a, b in zip(got[3], got[3][1:])), got[3])

    def test_a_notice_out_of_the_dark_is_not_pushed_away_by_the_next(self):
        # Twenty states a second. One notice at 0, one `gap` seconds later; the picture opens at `dark`.
        table = {2.5: ((0, 0, 2.5), (.5, .5, 2.9), (1, 1, 3.4), (1.5, 1.5, 3.9), (2, 2, 4.4), (2.4, 2.4, 4.8),
                       (2.6, 2.6, 5), (3.5, 3.5, 5.9), (4, 4, 6.4)),
                 6: ((0, 0, 6), (2.6, 2.6, 6), (3.5, 3.5, 6), (4, 4, 6.4)),
                 # Without a dark the next one takes the place at once, as ever.
                 1: ((0, 0, 1),)}
        for gap, rows in table.items():
            for dark, first, second in rows:
                with self.subTest(gap=gap, dark=dark):
                    got = page("""
                      let now=Math.ceil(performance.now()); performance.now=()=>now
                      const t0=now, DARK=%f, GAP=%f, at=[]; show(DARK===0); update() // dark 0: open for a while already
                      for(let n=0;n<160;n++){const t=n*.05, had=said.length; now=t0+t*1000
                        if(DARK && t>=DARK)show(true)
                        update(s=>{s.scene.notice=t<GAP?[1,'一','a']:[2,'二','b']}); F.resume(state(),0)
                        for(const text of said.slice(had))at.push([text,t])}
                      out(at)""" % (dark, gap))
                    self.assertEqual(['一', '二'], [q[0] for q in got])
                    for want, q in zip((first, second), got):
                        self.assertAlmostEqual(want, q[1], delta=.06)

    def test_quick_notices_after_an_arrival_are_not_late_for_long(self):
        for gap in (.5, 1, 2):
            late = page("""
              let now=Math.ceil(performance.now()); performance.now=()=>now; const t0=now, GAP=%f, late=[]
              show(false); update(s=>{s.scene.notice=[1,'来到了','a']}); show(true)
              for(let n=0;n<1300;n++){const t=n*.05, k=Math.floor((t-1)/GAP), had=said.length; now=t0+t*1000
                update(s=>{s.scene.notice=t<1?[1,'来到了','a']:k<30?[100+k,'n'+k,'b']:null}); F.resume(state(),0)
                for(const x of said.slice(had))if(x[0]==='n')late.push(t-1-x.slice(1)*GAP)}
              out(late)""" % gap)
            self.assertEqual(30, len(late))
            self.assertLess(max(late[:4]), 2)
            self.assertLess(max(late[4:]), .06, gap)

    def test_a_notice_that_waits_behind_the_arrival_is_not_lost_at_the_next_door(self):
        got = page("""
          let now=Math.ceil(performance.now()); performance.now=()=>now; const t0=now, next=D.z+1, at=[]
          show(false); update(s=>{s.scene.notice=[1,'来到了','a']})
          for(let n=0;n<200;n++){const t=n*.05, had=said.length, out=t>=2, z=out?next:D.z; now=t0+t*1000
            if(t>=2.2)W.enterRegion(next,D.map)
            // The new map is dark until 3, and a notice comes with it.
            W.hostView({x:0,y:0,w:450,h:270},[[600,400],[624,400]],z,null,!out||t>=3)
            const s=state(s=>{s.scene.notice=t<1?[1,'来到了','a']:t<2?[2,'拿到了钥匙','b']:t<5?[3,'面包店','c']:null;if(out)s.players[0].region=next})
            F.update(s,0); F.resume(s,0)
            for(const x of said.slice(had))at.push([x,+t.toFixed(1)])}
          out([at,heard.filter(c=>'abc'.includes(c)).join('')])""")
        self.assertEqual([[['来到了', 0], ['拿到了钥匙', 3], ['面包店', 5.4]], 'abc'], got)

    def test_waiting_notices_stay_behind_on_a_change_of_map_but_a_gain_comes_along(self):
        got = page("""
          const R=await import(url+'field/reward.js'), gain=[7,0,'pikachu',5,0,1,0,2,'gift',0,'normal']
          update(); show(false); said.length=0
          update(s=>{s.scene.notice=[1,'一','a']}); update(s=>{s.scene.notice=[2,'二','b'];s.scene.gain=gain})
          // The next map is another number for the same ground; a notice comes with the door, one while it loads.
          const next=D.z+1, there=(s,n)=>{s.players[0].region=next;s.scene.notice=n}
          update(s=>there(s,[3,'三','c'])); update(s=>there(s,[3,'三','c'])); update(s=>there(s,[4,'四','d']))
          await new Promise(d=>setTimeout(d,30))
          const seen=()=>W.hostView({x:0,y:0,w:450,h:270},[[600,400],[624,400]],next,null,true)
          const s=state(s=>there(s,null)), card=R.rewardOpen()
          let now=Math.ceil(performance.now()); performance.now=()=>now
          seen(); for(let n=0;n<90;n++){F.resume(s,0);now+=100}
          out([card,said,R.rewardOpen()])""")
        self.assertEqual([False, ['三', '四'], True], got)

    def test_a_creature_gained_in_the_first_dark_gets_its_card_and_an_old_one_none(self):
        for first, later, cards in ((None, [7, 0, 'pikachu', 5, 0, 1, 0, 2, 'gift', 0, 'normal'], True),
                                    ([7, 0, 'pikachu', 5, 0, 1, 0, 2, 'gift', 0, 'normal'], None, False)):
            got = page("""
              const R=await import(url+'field/reward.js')
              show(false); F.room('AAAA'); update(s=>{s.scene.gain=%s})
              if(%s) update(s=>{s.scene.gain=%s})
              const dark=R.rewardOpen(); update(s=>{s.scene.gain=%s}); show(true); F.resume(state(s=>{s.scene.gain=%s}),0)
              out([dark,R.rewardOpen()])""" % (json.dumps(first), json.dumps(bool(later)), json.dumps(later),
                                                json.dumps(first), json.dumps(first)))
            self.assertEqual([False, cards], got)

    def test_the_browser_keeps_its_own_keys_in_the_dark(self):
        got = page("""
          const stopped=k=>{let n=false;press(k,{preventDefault(){n=true}});return n}
          const all=()=>['F5','F11','F12','Tab','e',' ','Enter','ArrowUp'].map(stopped)
          show(false); const dark=all(); letGo('ArrowUp')
          // On the way to a map that does not load.
          show(true); globalThis.fetch=async()=>{throw Error('offline')}
          F.update(state(s=>{s.players[0].region=D.z+1}),0); out([dark,F.arriving(),all()])""")
        ours = [False]*4+[True]*4
        self.assertEqual([ours, True, ours], got)

    def test_what_waits_never_waits_longer_than_the_limit(self):
        got = page("""
          let now=Math.ceil(performance.now()); performance.now=()=>now
          show(false); update(s=>{s.scene.notice=[1,'来到了','notice']})
          const s=state(), at=[]
          for(let n=0;n<70;n++){now+=100;F.resume(s,0);at.push(said.length)}
          out(at.indexOf(1))""")
        self.assertTrue(40 <= got <= 52, got)

    def test_the_limit_counts_from_the_first_picture_of_the_place(self):
        # Two seconds until something draws the map, then the longest dark (PATIENCE).
        got = page("""
          let now=Math.ceil(performance.now()); performance.now=()=>now
          W.requestRegion(D.z); W.enterRegion(D.z,D.map); update(s=>{s.scene.notice=[1,'来到了','notice']})
          const s=state(), at=[]
          for(let n=0;n<130;n++){now+=100;if(n>=20)show(n>=60);F.resume(s,0);at.push(said.length)}
          out(at.indexOf(1))""")
        self.assertEqual(60, got)

    def test_the_limit_starts_again_when_the_host_takes_over_the_picture(self):
        # Couch: the page draws its dark map itself until the host does, which has to load it first.
        got = page("""
          let now=Math.ceil(performance.now()); performance.now=()=>now
          const loading=()=>W.hostView(null,null,D.z,null,false)
          show(false); update(s=>{s.scene.notice=[1,'来到了','notice']})
          const s=state(), at=[]
          for(let n=0;n<130;n++){now+=100;n<10?show(false):n<40?loading():show(n>=80);F.resume(s,0);at.push(said.length)}
          out(at.indexOf(1))""")
        self.assertEqual(80, got)

    def test_the_limit_holds_when_the_picture_comes_and_goes(self):
        for dark in ('show(false)', 'n%2?show(false):W.hostView(null,null,D.z,null,false)',
                     'n%20?show(false):W.hostView(null,null,D.z,null,false)',
                     'W.hostView({x:0,y:0,w:9,h:9},[[1,1],[1,1]],n%2?D.z:D.z+1,null,false)'):
            got = page("""
              let now=Math.ceil(performance.now()), at=null; performance.now=()=>now
              show(false); update(s=>{s.scene.notice=[1,'来到了','a']}); const s=state()
              for(let n=0;n<300&&at===null;n++){now+=100;%s;F.resume(s,0);if(said.length)at=n/10}
              out(at)""" % dark)
            self.assertTrue(got and got < 7.5, (dark, got))

    def test_a_place_that_nothing_draws_does_not_wait_for_ever(self):
        got = page("""
          let now=Math.ceil(performance.now()); performance.now=()=>now
          W.requestRegion(D.z); W.enterRegion(D.z,D.map); update(s=>{s.scene.notice=[1,'来到了','notice']})
          const s=state(), at=[]
          for(let n=0;n<130;n++){now+=100;F.resume(s,0);at.push(said.length)}
          out(at.indexOf(1))""")
        self.assertTrue(40 <= got <= 52, got)


class Attacks(unittest.TestCase):
    ABSENT = 4+1  # the longest dark and a moment more

    def setUp(self):
        self.f = game('ranch', ((26, 34), (27, 34))).field
        self.f.tick_wild(0)
        self.f.grace[:] = [0, 0]
        self.f.now += 100

    def safe(self, i=0):
        self.f.notice_arrivals()
        return self.f.grace[i]-self.f.now

    def test_no_arrival_is_attacked_before_it_is_seen(self):
        f = self.f
        moves = dict(road=lambda: f.players[0].update(region=Z('starfall_lake'), pos=list(center(20, 20))),
                     flight=lambda: f.players[0].update(pos=list(center(45, 20))))
        for name, move in moves.items():
            f.now += 100
            move()
            self.assertGreater(self.safe(), self.ABSENT, name)

    def test_walking_on_is_no_arrival(self):
        self.f.players[0]['pos'][0] += 60
        self.assertLess(self.safe(), 0)

    def test_an_attack_in_that_time_is_refused(self):
        f = self.f
        m = dict(id=990, region=f.players[0]['region'], pos=list(f.players[0]['pos']))
        started = []
        f.start = lambda i, m: started.append(i)
        f.arrival(0)
        f.engage(0, m)
        self.assertEqual([], started)


class Painters(unittest.TestCase):
    """What paints beside the page (new Worker(..., { type: 'module' }))."""
    IMPORT = re.compile(r"""\b(?:import|export)\b[^'"();=]*['"](\.[^'"]+)['"]""")
    # Parses modules as the body of a static block: there await is an error everywhere but inside async
    # functions, just as at the top level of a painter. Gives {name: the error}.
    PARSE = r"""
      const bad = {}
      for (const [name, code] of Object.entries(JSON.parse(require('fs').readFileSync(0, 'utf8')))) {
        const body = code.replace(/\bimport\s*(?:[\w$*{}\s,]+?\bfrom\s*)?(['"])[^'"\n]+\1/g, '')
          .replace(/\bexport\s*(?:\*(?:\s*as\s+[\w$]+)?|\{[^}]*\})(?:\s*from\s*(['"])[^'"\n]+\1)?/g, '')
          .replace(/\bexport\s+default\b/g, 'void ').replace(/\bexport\s+(?=(?:const|let|var|async|function|class)\b)/g, '')
          .replace(/\bimport\.meta\b/g, '({})')
        try { new Function('class X { static {' + body + '\n} }') } catch (e) { bad[name] = e.message }
      }
      console.log(JSON.stringify(bad))"""

    def waits(self, codes):
        out = subprocess.run(['node', '-e', self.PARSE], input=json.dumps(codes), capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    def test_the_check_finds_every_way_to_wait(self):
        waiting = ["const a = await load()", "const f = async () => 1, a = await f()", "const a = 1; await f()", "await (f())",
                   "for await (const x of y) {}", "if (a) { await f() }", "export const a = await f(async () => 2)",
                   "export default await f()"]
        fine = ["const f = async () => { await g() }", "export async function f() { await g() }",
                "import a from './a.js'; export { a }; export * from './b.js'\nexport default { a } // await b"]
        self.assertEqual(set(waiting), set(self.waits({code: code for code in waiting+fine})))
        self.assertEqual(['./a.js', './b.js', './c.js', './d.js'], self.IMPORT.findall(
            "const n = 1; import a from './a.js'; import './b.js'\nexport { c,\n d } from './c.js'; export * from './d.js'"))

    def test_no_painter_waits_while_it_loads(self):
        """Requests sent to a module worker while it waits at its top level are lost: the ground was
        not painted and every arrival after loading a game stayed dark for seconds."""
        found = [(path.parent/name).resolve() for path in WEB.rglob('*.js') if 'arena' not in path.parts
                 for name in re.findall(r"new Worker\(new URL\('([^']+)', ?import\.meta\.url\), ?\{ ?type", path.read_text(encoding='utf-8'))]
        self.assertIn((WEB/'terrain_worker.js').resolve(), found)
        self.assertTrue(self.waits({'i18n.js': (WEB/'i18n.js').read_text(encoding='utf-8')}))
        for worker in found:
            ways, codes, todo = {worker: worker.name}, {}, [worker]
            while todo:
                path = todo.pop()
                code = codes[ways[path]] = path.read_text(encoding='utf-8')
                for name in self.IMPORT.findall(code):
                    file = (path.parent/name).resolve()
                    if file not in ways:
                        ways[file] = file.name+' < '+ways[path]
                        todo.append(file)
            self.assertEqual({}, self.waits(codes))


if __name__ == '__main__':
    unittest.main()
