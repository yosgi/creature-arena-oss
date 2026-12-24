"""Heroes, costumes and gear: everything for sale is drawn, blades are straight, and scarves move."""
import json
import subprocess
import unittest
from pathlib import Path

from activities import shop

WEB = Path(__file__).resolve().parents[1]/'web'
HEAD = """
const T=await import(%s),O=await import(%s),G=await import(%s)
// Cells of one picture: direction 0 right, 1 up, 2 left, 3 down.
const cell=(spec,d,walking,f)=>{
  const px=new Map(),x0=(d*6+f)*T.CELL,y0=walking?32:0
  T.paintTrainer({fillRect(x,y){if(x>=x0&&x<x0+T.CELL&&y>=y0&&y<y0+32)px.set((x-x0)+','+(y-y0),this.fillStyle)}},spec)
  return px
}
""" % tuple(json.dumps((WEB/name).as_uri()) for name in ('trainer_art.js', 'outfit_art.js', 'gear_items.js'))


def node(code):
    done = subprocess.run(['node', '--input-type=module', '-e', HEAD+code], capture_output=True, text=True)
    if done.returncode:
        raise AssertionError(done.stderr[-2000:])
    return json.loads(done.stdout)


class Costumes(unittest.TestCase):
    def test_every_costume_is_for_sale_and_plain_data(self):
        keys, copied = node("""
const copy=JSON.parse(JSON.stringify(O.COSTUMES))
let same=true;const walk=(a,b)=>{for(const k in a){if(typeof a[k]==='function')same=false;else if(a[k]&&typeof a[k]==='object')walk(a[k],b[k])}}
walk(O.COSTUMES,copy);console.log(JSON.stringify([Object.keys(O.COSTUMES),same]))""")
        self.assertTrue(copied, 'looks are sent to a worker and must not hold functions')
        self.assertLessEqual(set(keys), set(shop.OUTFITS))
        self.assertFalse(set(keys) & set(shop.ACCESSORY_SLOTS))

    def test_the_heroes_have_different_outlines(self):
        shapes = node("""
console.log(JSON.stringify([...Array(8).keys()].map(n=>[...cell({...T.lookOf(n),hat:null},3,false,0).keys()].filter(k=>+k.split(',')[1]<20).sort())))""")
        for a in range(8):
            for b in range(a):
                self.assertGreater(len(set(shapes[a]) ^ set(shapes[b])), 12, (a, b))

    def test_blades_are_straight(self):
        """A blade lies along one line: its outline is the same on both sides of it, all the way
        to the tip. On the slant the line is x = -y; from the side the middle stays level.
        """
        out = node("""
const out={}
for(const key of ['silver_sword','flame_sword','shadow_dagger'])out[key]=[false,true].map(level=>G.ART[key](level).map(([x,y])=>[x,y]))
console.log(JSON.stringify(out))""")
        for key, (slanted, level) in out.items():
            slanted, level = ({(x, y) for x, y in cells} for cells in (slanted, level))
            self.assertGreater(len(slanted), 30, key)
            self.assertEqual(slanted, {(-y, -x) for x, y in slanted}, key)
            blade = {(x, y) for x, y in level if x > 5}
            self.assertGreater(len(blade), 12, key)
            middles = [min(ys)+max(ys) for ys in ([y for x, y in blade if x == at] for at in {x for x, _ in blade})]
            self.assertEqual(1, len(set(middles)), key)

    def test_the_scarf_hangs_at_rest_and_moves_when_walking(self):
        still, walk = node("""
const reach=(walking)=>[...Array(6).keys()].map(f=>{
  const s=T.lookOf(0),bare=cell({...s,scarf:null},0,walking,f),full=cell(s,0,walking,f)
  return [...full.keys()].filter(k=>!bare.has(k)).sort()
})
console.log(JSON.stringify([reach(false),reach(true)]))""")
        self.assertGreater(len({json.dumps(f) for f in walk}), 2)
        left = lambda frames: min((int(k.split(',')[0]) for f in frames for k in f), default=99)
        self.assertLess(left(walk), left(still), 'the tail trails only while walking')


if __name__ == '__main__':
    unittest.main()
