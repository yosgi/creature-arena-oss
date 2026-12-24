"""What Jigglypuff draws on the faces (web/face_marks.js) belongs under the nose, never over the eyes."""
import json
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / 'web'


def node(script):
    head = ("globalThis.document={documentElement:{lang:'zh'}};globalThis.localStorage={getItem:()=>null};"
            "globalThis.location={search:''};const M=await import(%s),G=await import(%s);" % (
                json.dumps((WEB / 'face_marks.js').as_uri()), json.dumps((WEB / 'gear_art.js').as_uri())))
    out = subprocess.run(['node', '--input-type=module', '-e', head+script], capture_output=True, text=True,
                         check=True)
    return json.loads(out.stdout)


# Rectangles [x, y, w, h, colour] of one mark, in rows of the sheet: the feet are at the end of row 31.
RECTS = '''
  const rects=(kind,view,bob)=>{const out=[],g={fillStyle:'',fillRect(x,y,w,h){out.push([x,y+32,w,h,this.fillStyle])}}
    M.drawMark(g,kind,view,bob);return out}
  console.log(JSON.stringify(Object.fromEntries(M.MARKS.map(k=>[k,Object.fromEntries(['front','side','back'].map(v=>[v,rects(k,v,0)]))]))))'''
# Eyes of every face (trainer_art.js): columns and rows, end not included.
EYES = {'front': [(-4, -2, 16, 19), (2, 4, 16, 19)], 'side': [(3, 5, 16, 19)]}


class FaceMarks(unittest.TestCase):
    def test_no_stroke_touches_an_eye(self):
        for kind, views in node(RECTS).items():
            for view, eyes in EYES.items():
                self.assertGreater(len(views[view]), 3)
                for x, y, w, h, _ in views[view]:
                    for a, b, top, bottom in eyes:
                        self.assertFalse(x < b and x+w > a and y < bottom and y+h > top, (kind, view, x, y))

    def test_the_moustache_lies_between_the_nose_and_the_mouth(self):
        marks = node(RECTS)
        for kind in ('moustache', 'curls'):
            for view in EYES:
                *pen, mouth = marks[kind][view] if view == 'side' else marks[kind][view][:-1]
                under_the_nose = [r for r in pen if r[4] == pen[0][4] and 19 <= r[1] < 20.5]
                self.assertGreaterEqual(len(under_the_nose), 3, (kind, view))
                self.assertNotEqual(pen[0][4], mouth[4])
                self.assertEqual(20.5, mouth[1])

    def test_nothing_is_drawn_on_the_back_of_a_head(self):
        for kind, views in node(RECTS).items():
            self.assertEqual([], views['back'], kind)

    def test_every_direction_follows_the_head(self):
        """gear_art.js paints it with the head: up with each breath and step, for all four views."""
        got = node('''
          const top=(direction,bob)=>{const ys=[],g=new Proxy({},{get:(o,k)=>k==='fillRect'?(x,y)=>ys.push(y):()=>{},set:()=>true})
            G.drawGear(g,{drawn:'moustache'},{direction,layer:'front',walking:false,frame:0,bob});return ys.length?Math.min(...ys):null}
          console.log(JSON.stringify([0,1,2,3].map(d=>[top(d,0),top(d,-1)])))''')
        for direction, (rest, up) in enumerate(got):
            if direction == 1:  # seen from behind
                self.assertIsNone(rest)
            else:
                self.assertEqual(rest-1, up)

    def test_nothing_is_drawn_on_a_closed_helmet(self):
        art = json.dumps((WEB / 'trainer_art.js').as_uri())
        got = node('''
          const {OUTFIT_LOOKS}=await import(%s), armor=[]
          const mark=(outfit,accessories={})=>{const s={players:[{outfit,accessories}],scene:{trip:{mead:{worn:['curls']}}}};M.markFaces(s);return s.players[0].accessories.drawn||''}
          for(const [k,v] of Object.entries(OUTFIT_LOOKS))if((mark(k)==='')!==!!v.armor)armor.push(k)
          console.log(JSON.stringify([armor,mark('knight'),mark('knight',{head:'crown'}),mark('knight',{head:'star_pins'}),mark('')]))''' % art)
        self.assertEqual([[], '', 'curls', '', 'curls'], got)

    def test_the_faces_are_clean_again_in_the_morning(self):
        got = node('''
          const s={players:[{accessories:{hand:'silver_sword'}},{accessories:{}}],scene:{trip:{mead:{worn:['curls','bird'],hair:'curls'}}}}, out=[]
          const look=()=>out.push([s.players[0].accessories,s.players[1].accessories,M.markedLook(18),M.markedLook(17)])
          M.markFaces(s);look();const same=s.players[0].accessories;M.markFaces(s);out.push(same===s.players[0].accessories)
          s.scene.trip.mead={worn:[null,null],hair:''};M.markFaces(s);look();s.scene.trip=null;M.markFaces(s);look()
          console.log(JSON.stringify(out))''')
        drawn = {'id': 18, 'accessories': {'drawn': 'curls'}}
        clean = [{'hand': 'silver_sword'}, {}, 18, 17]
        self.assertEqual([[{'hand': 'silver_sword', 'drawn': 'curls'}, {}, drawn, 17], True, clean, clean], got)


if __name__ == '__main__':
    unittest.main()
