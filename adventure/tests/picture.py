"""Draws whole pictures of the world (web/world.js) without a browser, on canvases that only write
down their texts. For tests of what comes together there: cameras, labels, things of the server."""
import json
import subprocess
import tempfile
from pathlib import Path

from rooms.session import Adventure
from transport.static_data import DATA, INFO
from world.regions import Z, center

WEB = Path(__file__).resolve().parents[1]/'web'
SETUP = """
const fs=await import('node:fs'), D=JSON.parse(fs.readFileSync(%s,'utf8')), none=()=>{}, texts=[], seen=[]
const sheet=()=>({width:9,height:9,style:{},getContext:canvas})
const pixels=(w,h)=>({data:new Uint8ClampedArray(w*h*4),width:w,height:h})
const canvas=()=>new Proxy({},{get:(o,k)=>k in o?o[k]:k==='measureText'?s=>({width:[...s].reduce((n,x)=>n+(x>'\\u2fff'?10:5),0)}):
  k==='canvas'?sheet():k==='getImageData'?(x,y,w,h)=>pixels(w,h):k==='createImageData'?pixels:/^create/.test(k)?()=>({addColorStop:none,setTransform:none}):
  k==='getTransform'?()=>({a:1,b:0,c:0,d:1,e:0,f:0}):k==='fillText'?(s,x,y)=>texts.push([s,x,y]):none,set:(o,k,v)=>(o[k]=v,true)})
globalThis.document={documentElement:{lang:'zh',classList:{contains:()=>false},hasAttribute:()=>false},createElement:sheet}
globalThis.ImageData=class{constructor(a,w,h){Object.assign(this,typeof a==='number'?pixels(a,w):{data:a,width:w,height:h})}}
globalThis.innerWidth=1280
const url=%s, W=await import(url+'world.js'), L=await import(url+'world/labels.js')
const art=new Proxy({imgs:{},bake:(w,h,paint)=>{const s=sheet();paint?.(canvas(),w,h);return s},drawOn:(c,paint)=>paint(),rnd:()=>.5,loadWild:async()=>{}},{get:(o,k)=>k in o?o[k]:none})
W.initWorld(D.info,art)
for(const i of [0,1])W.enterRegion(D.z,D.map,i)
let now=100
// Draws both seats as the couch does and gives the texts of each: [text, x, y] in the world. at: the
// feet of both trainers; cam: more settings of the cameras.
const couch=(at,cam={},frames=2)=>{
  let out
  const [w,h]=cam.size||[450,270]
  const states=[0,1].map(me=>({me,s:{...D.view[me],players:D.view[me].players.map((p,i)=>({...p,pos:at[i]}))}}))
  for(let n=0;n<frames;n++){
    now+=1/60; W.frame(now,states)
    const far=W.farther(states.map(q=>({...q,cam:{split:true,pts:at,...cam}})),w,h,now)
    out=states.map(({s,me})=>{texts.length=0
      W.drawView(canvas(),s,me,Math.ceil(w*far),Math.ceil(h*far),now,{split:true,clip:me===1,defer:true,pts:at,tags:['1P','2P'],focus:[null,null],...cam})
      return texts.slice()})
  }
  return out
}
const out=v=>{console.log(JSON.stringify(v));process.exit(0)}
"""


def game(zone='starfall_lake', at=((10, 14), (12, 14))):
    """A couch game with both trainers on a map."""
    g = Adventure()
    g.open_picker()
    g.choose(0, [0])
    g.choose(1, [1])
    for p, cell in zip(g.players, at):
        p.update(region=Z(zone), pos=list(center(*cell)), face=0)
    g.field.wild.clear()
    return g


def draw(g, body, change=None):
    """Runs `body` with D.view[seat] of this game; change(data) may alter what the page gets."""
    zone = g.players[0]['region']
    data = dict(info=INFO['info.json'], map=DATA['region-%d.json' % zone], z=zone, view=[g.view(i) for i in (0, 1)])
    data = json.loads(json.dumps(data))
    if change:
        change(data)
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp)/'data.json'
        path.write_text(json.dumps(data))
        script = SETUP % (json.dumps(str(path)), json.dumps(WEB.as_uri()+'/'))+body
        got = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=120)
    if got.returncode or got.stderr:
        raise AssertionError(got.stderr[-3000:])
    return json.loads(got.stdout)
