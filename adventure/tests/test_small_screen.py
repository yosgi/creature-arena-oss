"""The dialogue box, the text box and the split of a couch picture leave the trainers in sight
(web/world/free_room.js, web/field/toast_place.js, web/world/camera.js), and the buttons of a phone
stay small but wide enough for a finger (web/css/small_screen.css)."""
import unittest

from test_labels import node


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


if __name__ == '__main__':
    unittest.main()
