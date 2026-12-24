"""The fire creatures carry lights itself after dark (web/world/firelight.js): moonlight multiplied
over yellow fire would make it green."""
import json
import subprocess
import unittest
from pathlib import Path

from creatures.field_data import FORMS
from picture import draw, game
from transport.resources import FILES, sprites

WEB = Path(__file__).resolve().parents[1]/'web'
FIRE = [(255, 247, 0), (223, 183, 0), (255, 231, 159)]  # the yellows of the flames in the sheets


def node(body):
    code = "const F=await import(%s), D=await import(%s);%s" % (
        *(json.dumps((WEB/name).as_uri()) for name in ('world/firelight.js', 'daylight.js')), body)
    run = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=60)
    if run.returncode:
        raise AssertionError(run.stderr[-2000:])
    return json.loads(run.stdout)


class Firelight(unittest.TestCase):
    CANVAS = """
      let m={a:2,b:0,c:0,d:2,e:-100,f:-60}, canvas={globalAlpha:1,getTransform:()=>({...m})}
      const row=face=>(8-face)%8, seen=()=>F.firesSeen().map(L=>[L.x,L.y,L.r])
    """

    def test_the_lamp_is_where_the_flame_is_drawn(self):
        got = node(self.CANVAS+"""
          const out=[]
          F.watchFire(canvas); F.addFire(canvas,'charmander',300,200,row(6),1); out.push(seen())
          F.watchFire(canvas); F.addFire(canvas,'charmander',300,200,row(2),1); out.push(seen())
          // Wild ones are drawn at (0, 0) of a canvas that was moved and made smaller.
          F.watchFire(canvas); m={a:1.6,b:0,c:0,d:1.6,e:500,f:340}; F.addFire(canvas,'charmander',0,0,row(6),1); out.push(seen())
          console.log(JSON.stringify(out))""")
        self.assertEqual([[[291, 187, 21]], [[309, 187, 21]], [[293, 190, 21]]], got)

    def test_only_fire_and_only_when_asked(self):
        got = node(self.CANVAS+"""
          const out=[]
          F.addFire(canvas,'charmander',0,0,0,1); out.push(seen())
          F.watchFire(canvas); F.addFire(canvas,'squirtle',0,0,0,1); F.addFire(canvas,'charizard',0,0,0,1); out.push(seen())
          canvas.globalAlpha=.1; F.addFire(canvas,'charmander',0,0,0,1); out.push(seen())
          F.nameForms([{id:'charmander'},{id:'squirtle'}])
          out.push([F.formOf(0),F.formOf('0'),F.formOf('wild_ho-oh'),F.formOf('lamp')])
          console.log(JSON.stringify(out))""")
        self.assertEqual([[], [], []], got[:3])
        self.assertEqual(['charmander', 'charmander', 'ho-oh', ''], got[3])

    def test_a_steed_shines_wherever_it_is_drawn_but_not_in_its_outline(self):
        got = node(self.CANVAS+"""
          const out=[], other={...canvas}
          F.watchFire(canvas); F.addLamp(canvas,30.4,50,58,'#ffb45c'); F.addLamp(other,30,50,58,'#ffb45c'); out.push(seen())
          F.addLamp(canvas,30,50,58,'#ffb45c'); out.push(seen())
          console.log(JSON.stringify(out))""")
        self.assertEqual([[[30, 50, 58]], [[30, 50, 58]]], got)
        steeds = (WEB/'steeds.js').read_text(encoding='utf-8')
        for name in ('drawRide', 'drawMoor'):  # ridden, waiting, trotting home and beside the teacher
            body = steeds.split('export function '+name)[1].split('\nexport function')[0]
            self.assertIn('shine(c,x,y,', body)

    def test_nothing_new_is_made_for_every_picture(self):
        self.assertTrue(node(self.CANVAS+"""
          const shot=()=>{F.watchFire(canvas);for(let i=0;i<9;i++)F.addFire(canvas,'rapidash',i*50,0,2,1);const l=F.firesSeen();return [l,...l]}
          const a=shot(), b=shot(); console.log(JSON.stringify(a.length>9&&a.every((q,i)=>q===b[i])))"""))

    def test_fire_stays_golden_at_night(self):
        """The same sum as in lighting.js: the light of the lamp over that of the night."""
        night, colors = node("""console.log(JSON.stringify([D.NIGHT,[...new Set(Object.values(F.FIRES).flat(2).map(q=>q[3]))]]))""")
        self.assertTrue(colors)
        for red, green, blue in FIRE[:2]:
            self.assertGreater(green*night['land'][1], red*night['land'][0], 'moonlight alone turns it green')
            for color in colors:
                lamp = [(int(color[i:i+2], 16)*.58+255*.42)/255 for i in (1, 3, 5)]
                light = [.85*a+.15*b for a, b in zip(lamp, night['land'])]
                self.assertGreater(red*light[0], 1.05*green*light[1])
                self.assertGreater(green*light[1], 1.5*blue*light[2])

    def test_every_flame_is_one_in_the_sheet(self):
        try:
            from PIL import Image
        except ImportError:
            self.skipTest('needs Pillow')
        table = node("console.log(JSON.stringify(F.FIRES))")
        self.assertLessEqual(set(table), set(FORMS))
        for form in set(table)-{'lanternwisp', 'lanternshade'}:  # paper all around the candle
            key = next(k for k in ('wild_'+form+'Idle', '0Idle') if k in sprites)
            w, h, _ = sprites[key]
            path = FILES.get('/'+key+'.png')
            if not path or not path.is_file():
                self.skipTest('needs the sprites')
            sheet = Image.open(path).convert('RGBA')
            for row, flames in enumerate(table[form]):
                cell = sheet.crop((0, row*h, w, row*h+h))
                left, _, right, _ = cell.getchannel('A').point(lambda a: 255*(a > 100)).getbbox()
                bottom = cell.getchannel('A').point(lambda a: 255*(a > 100)).getbbox()[3]
                for x, up, _, _ in flames:
                    u, v = (left+right)/2+x, bottom-up
                    near = [cell.getpixel((a, b)) for a in range(w) for b in range(h) if abs(a+.5-u) <= 4 and abs(b+.5-v) <= 4]
                    with self.subTest(form, row=row, at=(x, up)):
                        self.assertTrue(any(p[:3] in FIRE and p[3] > 100 for p in near))

    def test_the_picture_hands_the_fire_to_its_light(self):
        """Partners and wild ones in every layer of the couch, outdoors and in a room."""
        body = """
          const F=await import(url+'world/firelight.js'), {fx}=await import(url+'world/catalog.js'), given=[]
          for(const k of ['Idle','Walk']) for(const id of Object.values((await import(url+'world/catalog.js')).ids)) art.imgs[id+k]={width:32,height:32,bounds:{mid:16,bottom:30,width:20,height:20}}
          art.sprite=(id,x,y,face,anim,scale)=>F.addFire({globalAlpha:1,getTransform:()=>({a:1,b:0,c:0,d:1,e:0,f:0})},'charmander',x,y,0,scale)
          fx.lighting=Object.assign((c,view,o)=>given.push(o.lights.filter(L=>L.color==='#ff9d45').length),{water:none})
          couch([D.at,[D.at[0]+40,D.at[1]]],{},6)
          out(given.slice(-2))"""
        from world.regions import center
        got = draw(game(), body, lambda data: data.update(at=list(center(10, 14))))
        self.assertEqual(2, len(got))
        self.assertGreater(min(got), 0)


if __name__ == '__main__':
    unittest.main()
