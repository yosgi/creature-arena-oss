"""The dialogue box, the text box and the split of a couch picture leave the trainers in sight
(web/world/free_room.js, web/field/toast_place.js, web/world/camera.js), and the buttons of a phone
stay small but wide enough for a finger (web/css/small_screen.css)."""
import re
import unittest

from picture import draw, game
from test_labels import WEB, node


class TalkCamera(unittest.TestCase):
    BOX = '[[60,190,384,250]]'

    def test_trainers_and_speaker_stand_above_the_box(self):
        got = node("""
          const box=%s, feet=[[200,180],[224,215]]
          const up=F.lift(feet,null,box), both=F.lift(feet,[210,230],box)
          out([F.lift([[200,120]],null,box),F.lift([[20,215]],null,box),215+8-up<190,230+8-both<190,F.lift(feet,null,[])])""" % self.BOX)
        self.assertEqual([0, 0, True, True, 0], got)

    def test_nobody_leaves_the_picture_for_the_sake_of_the_speaker(self):
        got = node("""
          const up=F.lift([[200,60],[224,215]],[210,250],[[60,190,384,260]]); out([up,60-44-up>=0])""")
        self.assertTrue(got[1], got)

    def test_the_picture_does_not_nod_with_every_line_and_comes_back_after_the_talk(self):
        got = node("""
          const go=(t,boxes)=>F.shift('n',t,444,260,[[222,200]],[],{people:[[222,200]],speaker:null,boxes})[1], at=[]
          for(let n=0;n<=40;n++) at.push(go(n*.05,[[60,n%%10<5?180:196,384,250]]))
          const held=at.slice(12), gap=[go(2.1,[]),go(2.2,[]),go(2.3,[[60,190,384,250]])]
          let last; for(let n=0;n<=40;n++) last=go(2.4+n*.05,[])
          out([at[0]>-9,Math.max(...held)-Math.min(...held)<.2,gap.every(v=>Math.abs(v-held.at(-1))<.2),held.at(-1)<-10,Math.abs(last)])""".replace('%%', '%'))
        self.assertEqual([True, True, True, True, 0], got)

    def test_it_keeps_its_speed_beside_a_walker_and_never_passes_the_place(self):
        got = node("""
          const go=(slot,t,y)=>F.shift(slot,t,444,260,[[222,y]],[],{people:[[222,y]],speaker:null,boxes:[[60,190,384,250]]})[1]
          // 1P walks down behind the box at 90 px a second: how far the picture is behind, at worst
          let worst=0; for(let n=0;n<=90;n++){ const y=Math.min(150+n*1.5,240), v=go('w',n/60,y); worst=Math.max(worst,y+v-178) }
          // and stands still: every step on the way goes in one direction, the first one is gentle
          go('s',0,150); const at=[0]; for(let n=1;n<=60;n++) at.push(go('s',n/60,215))
          const steps=at.slice(1).map((v,n)=>at[n]-v)
          // a pause of the page (another tab) goes to the place at once
          out([worst<20,Math.min(...steps)>=0,steps[0]<2,Math.abs(at.at(-1)-at.at(-2))<.05,go('s',9,150)===0])""")
        self.assertEqual([True]*5, got)


class FriendBeside(unittest.TestCase):
    # The top of the picture while the friend walks up and down through the lower edge, in my own view.
    WALK = """
      const me=0, s0=D.view[0], box=[[60,205,384,262]], talk={who:'某人',look:3,kind:'person',since:0,text:'x'}
      const tops=(along,split=false,trip={})=>{const got=[]
        now+=5
        for(let n=0;n<300;n++){now+=1/60
          const at=[[612,424],[640,424+(split?60:85)+40*Math.sin(n/25)]]
          const s={...s0,players:s0.players.map((p,i)=>({...p,pos:at[i]})),scene:{...s0.scene,trip:{...s0.scene.trip,...trip,point:{id:'x',along}}}}
          W.frame(now,[{me,s}]); W.drawView(canvas(),s,me,450,270,now,{split,pts:at,talks:[talk],talkBoxes:()=>box,tags:['1P','2P']})
          if(n>90)got.push(W.viewOf(me).y)}
        return [Math.max(...got)-Math.min(...got),got.at(-1)]}
    """

    def test_only_a_friend_in_the_same_talk_moves_the_picture_of_one_trainer(self):
        got = draw(game('maple_bridge', ((3, 3), (3, 3))), self.WALK+"out([tops(false),tops(true),tops(false,true)].map(v=>v[0]))")
        self.assertEqual(0, got[0])
        self.assertGreater(got[1], 5)
        self.assertGreater(got[2], 5)

    def test_nothing_is_lifted_while_a_story_leads_the_camera(self):
        got = draw(game('shipwreck_bay', ((50, 37), (52, 37))), """
          const at=[[1212,900],[1260,900]], s0=D.view[0], talk={who:'某人',look:3,kind:'person',since:0,text:'x'}
          const top=(bay,box)=>{now+=5; const s={...s0,players:s0.players.map((p,i)=>({...p,pos:at[i]})),scene:{...s0.scene,trip:{...s0.scene.trip,bay}}}
            for(let n=0;n<120;n++){now+=1/60; W.frame(now,[{me:0,s}]); W.drawView(canvas(),s,0,450,270,now,{talks:[talk],talkBoxes:()=>box})}
            return W.viewOf(0).y}
          const bay={...s0.scene.trip.bay,phase:'rain',step:2,now:1}, box=[[60,100,384,262]]
          out([top(s0.scene.trip.bay,box)-top(s0.scene.trip.bay,[])>5,top(bay,box)-top(bay,[])])""")
        self.assertEqual([True, 0], got)

    def test_a_hint_leaves_the_picture_with_its_trainer(self):
        """Damai runs home and the view goes with him: what the trainer could do does not stick to the edge."""
        got = draw(game('ranch', ((13, 27), (14, 27))), """
          const s0=D.view[0], at=[[324,660],[348,660]], trip=s0.scene.trip, W0=450, H0=270
          const go=(split,runs)=>{const rows=[]; now+=9; const from=now
            for(let n=0;n<700;n++){now+=1/50
              const ranch={...trip.ranch,t:now,acts:runs&&n>50?{strap:{at:from+1,path:[[13,25],[45,25]],wait:1,speed:118}}:{}}
              const s={...s0,players:s0.players.map((p,i)=>({...p,pos:at[i]})),scene:{...s0.scene,trip:{...trip,ranch}}}
              W.frame(now,[{me:0,s}]); texts.length=0
              W.drawView(canvas(),s,0,W0,H0,now,{split,pts:at,tags:['1P','2P'],prompts:['F 坐下','K 坐下来']})
              const v=W.viewOf(0), inside=p=>p[0]>v.x-12&&p[0]<v.x+W0+12&&p[1]-16>v.y-12&&p[1]-16<v.y+H0+24
              rows.push([inside(at[0]),inside(at[1]),...['坐下','坐下来'].map(w=>texts.some(q=>String(q[0]).includes(w)&&(w==='坐下来'||!String(q[0]).includes('坐下来'))))])}
            return [rows.filter(r=>!r[0]).length>100,rows.filter(r=>!r[0]&&r[2]).length,rows.filter(r=>r[0]&&!r[2]).length,rows.filter(r=>!r[1]&&r[3]).length,rows[0],rows.at(-1)]}
          out([go(false,true),go(true,true),go(false,false)])""")
        for row, runs in zip(got, (True, True, False)):
            self.assertEqual([runs, 0, 0, 0, [True]*4, [True]*4], row)


class Seam(unittest.TestCase):
    def test_the_line_fades_with_the_distance_of_the_two_cameras(self):
        got = node("""
          const C=await import(url+'world/camera.js'), on=(a,b)=>[a-200,b-120]
          const at=d=>C.seamShown(C.halves([[500,400],[500+d,400]],400,240,on))
          const near=[]; for(let d=100;d<=320;d+=1) near.push(at(d))
          const lines=[]; const g={save(){},restore(){},beginPath(){},moveTo(...p){lines.push(p)},lineTo(...p){lines.push(p)},stroke(){}}
          C.drawSeam(g,400,240,1,0,0); const none=lines.length; C.drawSeam(g,400,240,1,0,1)
          out([at(150),at(200),at(320),Math.max(...near.slice(1).map((v,i)=>Math.abs(v-near[i])))<.06,none,lines.every(p=>p[0]===200),
            C.seamShown(C.halves([[500,400],[900,400]],400,240,()=>[0,0]))])""")
        self.assertEqual([0, 0, 1, True, 0, True, 0], got)


class TextBox(unittest.TestCase):
    def test_a_box_that_still_slides_in_is_placed_for_where_it_will_rest(self):
        got = node("""
          globalThis.DOMMatrix=class{constructor(s){[this.a,,,,this.e]=s.match(/-?[\\d.]+/g).map(Number)}}
          globalThis.getComputedStyle=el=>el.css
          const el=(size)=>({offsetParent:{getBoundingClientRect:()=>({left:0,top:0})},offsetLeft:640,offsetTop:115,offsetWidth:300,offsetHeight:44,
            css:{transform:`matrix(${size}, 0, 0, ${size}, -150, 0)`,transformOrigin:'150px 0px'},getBoundingClientRect:()=>({left:166,top:115,width:290,height:44})})
          out([1,1.5].map(size=>{const r=T.resting(el(size));return [r.left,r.top,r.width,r.height]}))""")
        self.assertEqual([[490, 115, 300, 44], [415, 115, 450, 66]], got)

    def test_a_new_box_leaves_the_place_of_the_hint_that_comes_back(self):
        got = node("""
          const mate=L.partner(200,110), who=[...L.person(200,150), ...mate], [hint]=T.hintsToCome(who)
          const top=T.bestTop([120,0,160,24],260,[...who,...T.hintsToCome(who)],50)
          out([hint[3]===mate[0][1],hit([120,top,280,top+24],hint)])""")
        self.assertEqual([True, False], got)


class Phone(unittest.TestCase):
    def test_folded_buttons_keep_their_names_and_a_fingers_width(self):
        css = (WEB/'css/small_screen.css').read_text()
        for name in ('#fieldMenu, #journalQuick', '.indoors #atlas'):
            rule = re.search(re.escape(name)+r' \{([^}]*)\}', css)
            self.assertIn('min-height:44px', rule.group(1))
        self.assertRegex(css, r'body:has\(#ui\.story-talking\) #photoButton[^}]*visibility:hidden')
        self.assertRegex(css, r'#atlas span \{[^}]*white-space:nowrap')
        self.assertRegex((WEB/'css/scenes.css').read_text(), r'html #mapTag \{[^}]*max-width:calc\(\(100\*var\(--vw\) - 24px\)/var\(--ui\)\); flex-wrap:wrap')
        page = (WEB/'field.js').read_text()
        for name in ('fieldMenu', 'journalQuick', 'quickBall'):
            self.assertRegex(page, r'<button id="%s"[^>]*?aria-label=' % name)
        self.assertIn('css/small_screen.css', (WEB/'index.html').read_text())


if __name__ == '__main__':
    unittest.main()
