"""The host of couch play never gives up drawing for good (web/world/couch_core.js), and a picture that fails to
decode once is asked for again (web/art.js)."""
import json
import unittest
from pathlib import Path

from test_labels import node
from transport.resources import FILES

WEB = Path(__file__).resolve().parents[1]/'web'

HOST = """
  const {keepCore}=await import(url+'world/couch_core.js'), log=[], timers=[]
  let time=0, drawing=false; console.error=()=>{}
  const later=(f,ms)=>timers.push([time+ms,f])
  const settle=()=>new Promise(d=>setTimeout(d,0))
  // Lets `ms` pass, one timer after the other.
  const pass=async ms=>{ const end=time+ms; await settle()
    for(;;){ timers.sort((a,b)=>a[0]-b[0]); if(!timers.length||timers[0][0]>end) break; const [at,f]=timers.shift(); time=at; f(); await settle() }
    time=end }
  const host=load=>keepCore({load,later,now:()=>time,up:()=>{drawing=true;log.push(['up',time])},down:()=>{drawing=false;log.push(['down',time])}})
"""


class Host(unittest.TestCase):
    def test_it_takes_over_again_after_a_failed_start(self):
        got = node(HOST+"""
          let left=3, ready=false
          host(async()=>({isReady:()=>ready,init:async()=>{ if(left-->0) throw new Error('EncodingError'); ready=true }}))
          await pass(1000); const during=drawing
          await pass(60000); out([during,drawing,log])""")
        # Down at once: the seats draw. Attempts after 2, 4 and 8 seconds, and up only when it is ready.
        self.assertEqual([False, True, [['up', 0], ['down', 0], ['up', 14000]]], got)

    def test_a_slow_start_ends_with_the_host(self):
        got = node(HOST+"""
          let ready=false, done; host(async()=>({isReady:()=>ready,init:()=>new Promise(d=>{done=()=>{ready=true;d()}})}))
          await pass(14000); const before=drawing; await pass(2000); const late=drawing; done(); await pass(10); out([before,late,drawing])""")
        self.assertEqual([True, False, True], got)

    def test_failed_frames(self):
        got = node(HOST+"""
          const h=host(async()=>({isReady:()=>true,init:async()=>{}})), e=new Error('x'); await pass(100)
          for(let n=0;n<29;n++) h.missed(e); h.drew(); for(let n=0;n<29;n++) h.missed(e)
          const few=drawing; h.missed(e); const many=drawing; await pass(1900); const early=drawing; await pass(200); const back=drawing
          // While it goes on failing the pauses grow, and it goes on trying.
          const at=[]; for(let k=0;k<6;k++) { for(let n=0;n<30;n++) h.missed(e); const from=time; while(!drawing) await pass(500); at.push(time-from) }
          await pass(61000); h.drew(); for(let n=0;n<30;n++) h.missed(e); const from=time; while(!drawing) await pass(500)
          out([few,many,early,back,at,time-from])""")
        self.assertEqual([True, False, False, True, [4000, 8000, 16000, 30000, 30000, 30000], 2000], got)

    def test_couch_page_uses_it(self):
        page = (WEB/'couch.js').read_text(encoding='utf-8')
        self.assertIn('/world/couch_core.js', FILES)
        self.assertIn('hosting.missed(e)', page)
        self.assertIn('hosting.drew()', page)
        self.assertEqual(1, page.count('hostCore = window.couchHost.core = null'))


class Decode(unittest.TestCase):
    def test_a_picture_is_asked_for_again(self):
        got = node("""
          await import(%s); const A=await import(url+'art.js'), asked=[]; let bad=2
          globalThis.setTimeout=(f=>(g,ms)=>f(g,ms/100))(setTimeout)
          globalThis.Image=class{ async decode(){ asked.push(this.src); if(bad-->0) throw new Error('EncodingError') } }
          const im=await A.decoded('tiles'), first=asked.splice(0); bad=99
          const end=await A.decoded('tiles').catch(e=>e.message)
          out([first,im.src,end,asked.length]); process.exit(0)""" % json.dumps((Path(__file__).parent/'fake_page.js').as_uri()))
        self.assertEqual([['./tiles.png', './tiles.png?again=1', './tiles.png?again=2'], './tiles.png?again=2', 'EncodingError', 5], got)


if __name__ == '__main__':
    unittest.main()
