"""Sprites painted and measured away from the main thread (web/sprite_worker.js): the same pixels as
before, few pieces per frame, nothing kept without a limit.
"""
import json
import re
import subprocess
import unittest
from pathlib import Path

from transport import resources

WEB = Path(__file__).resolve().parents[1] / 'web'


def node(code):
    res = subprocess.run(['node', '--input-type=module', '-e', code], cwd=WEB, capture_output=True, text=True, timeout=60)
    if res.returncode:
        raise AssertionError(res.stderr)
    return json.loads(res.stdout)


class SpriteBakeryTest(unittest.TestCase):
    def test_workers_find_every_module(self):
        seen, todo = set(), ['sprite_worker.js', 'terrain_worker.js']
        while todo:
            name = todo.pop()
            if name in seen:
                continue
            seen.add(name)
            self.assertIn('/' + name, resources.FILES)
            path = WEB / name
            todo += [(path.parent / other).resolve().relative_to(WEB).as_posix()
                     for other in re.findall(r"from '(\.\.?/[\w./]+)'", path.read_text())]
        self.assertIn('trainer_art.js', seen)

    def test_worker_modules_load_without_a_page(self):
        self.assertEqual('ok', node("""
          globalThis.onmessage=null
          for(const name of ['sprite_measure','trainer_art','town_houses','bay_art','terrain'])await import('./'+name+'.js')
          console.log(JSON.stringify('ok'))"""))

    def test_trainer_bytes_are_the_painted_sheet(self):
        self.assertEqual([0, 0, 0], node("""
          const T=await import('./trainer_art.js'),out=[]
          for(const s of [T.lookOf(0),T.lookOf(3,T.OUTFIT_LOOKS.rose_dress),T.lookOf(5,T.OUTFIT_LOOKS.knight)]){
            const want=new Uint8ClampedArray(T.SHEET*64*4)
            T.paintTrainer({fillRect(x,y){const c=this.fillStyle;want.set([...[1,3,5].map(i=>parseInt(c.slice(i,i+2),16)),255],(y*T.SHEET+x)*4)}},s)
            out.push(T.trainerPixels(s).reduce((n,v,i)=>n+(v!==want[i]),0))
          }
          console.log(JSON.stringify(out))"""))

    def test_art_uses_no_name_it_does_not_have(self):
        # A helper that moved to another module only fails when its caller runs, such as the walk
        # strip of the battle intro.
        text = re.sub(r"//[^\n]*|/\*.*?\*/|'[^'\n]*'", '', (WEB / 'art.js').read_text(), flags=re.S)
        called = set(re.findall(r'(?<![.\w])([a-z]\w+)\(', text))
        known = set(re.findall(r'(?:function|const|let|,)\s+(\w+)', text)) | set(re.findall(r'[{,]\s*(\w+)\s*(?=[,}])', text))
        known |= {'if', 'for', 'while', 'switch', 'catch', 'return', 'function', 'matchMedia', 'fn', 'fetch', 'setTimeout',
                  'requestAnimationFrame', 'parseInt', 'async', 'await', 'import'}
        self.assertEqual(set(), called - known)

    def test_figures_are_measured_frame_by_frame(self):
        got = node("""
          const {measureSheet}=await import('./sprite_measure.js')
          const width=16,height=8,data=new Uint8ClampedArray(width*height*4)
          const dot=(x,y,a=255)=>data[(y*width+x)*4+3]=a
          dot(2,1);dot(4,6);dot(0,7,90)              // first cell; the last dot is only shadow
          dot(8+5,3)                                  // second cell
          console.log(JSON.stringify([measureSheet({data,width,height},8,8,2),measureSheet({data:new Uint8ClampedArray(256),width:8,height:8},8,8,1).anchors.length]))""")
        self.assertEqual([{'bounds': {'width': 3, 'height': 6, 'bottom': 7, 'mid': 3.5},
                           'anchors': [{'mid': 3.5, 'bottom': 7}, {'mid': 5.5, 'bottom': 4}]}, 1], got)

    def test_town_ground_is_baked_a_block_at_a_time(self):
        # One frame that baked the whole view took 0.1 s on entering Maple Bridge.
        town = resources.WORLD['town']
        rows = ['=' * 64] * 48
        got = node("""
          const town=await import('./town.js'),T=%s,rows=%s
          town.configure({town:T,forms:{}})
          const g=new Proxy({},{get:(o,k)=>k in o?o[k]:()=>({addColorStop(){}})})
          let slots=0,baked=0
          const art={rect(){},oval(){},line(){},mayBake:()=>slots-->0,bake(w,h,fn){baked++;fn(g);return {w,h}}}
          const R={z:T.zone,map:{rows},width:64*24,height:48*24},view={x:300,y:300,w:500,h:280},frames=[]
          for(let n=0;n<400;n++){slots=1;const was=baked;town.ground(art,{drawImage(){}},R,view);frames.push(baked-was)}
          console.log(JSON.stringify([Math.max(...frames),baked,R.town.tiles.size,frames.at(-1)]))""" % (json.dumps(town), json.dumps(rows)))
        self.assertEqual([1, 48, 48, 0], got)


if __name__ == '__main__':
    unittest.main()
