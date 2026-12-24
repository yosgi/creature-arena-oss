"""The dialogue box, the text box and the split of a couch picture leave the trainers in sight
(web/world/free_room.js, web/field/toast_place.js, web/world/camera.js), and the buttons of a phone
stay small but wide enough for a finger (web/css/small_screen.css)."""
import re
import unittest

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
          out([at[0]>-9,Math.max(...held)-Math.min(...held),gap.every(v=>v===held.at(-1)),held.at(-1)<-10,Math.abs(last)])""".replace('%%', '%'))
        self.assertEqual([True, 0, True, True, 0], got)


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
          const mate=L.partner(200,110), who=[...L.person(200,150), mate], [hint]=T.hintsToCome(who)
          const top=T.bestTop([120,0,160,24],260,[...who,...T.hintsToCome(who)],50)
          out([hint[3]===mate[1],hit([120,top,280,top+24],hint)])""")
        self.assertEqual([True, False], got)


class Phone(unittest.TestCase):
    def test_folded_buttons_keep_their_names_and_a_fingers_width(self):
        css = (WEB/'css/small_screen.css').read_text()
        for name in ('#fieldMenu, #journalQuick', '.indoors #atlas'):
            rule = re.search(re.escape(name)+r' \{([^}]*)\}', css)
            self.assertIn('min-height:44px', rule.group(1))
        page = (WEB/'field.js').read_text()
        for name in ('fieldMenu', 'journalQuick', 'quickBall'):
            self.assertRegex(page, r'<button id="%s"[^>]*?aria-label=' % name)
        self.assertIn('css/small_screen.css', (WEB/'index.html').read_text())


if __name__ == '__main__':
    unittest.main()
