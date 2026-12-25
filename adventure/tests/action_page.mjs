// The code of the page that decides about the action keys, without a picture: reads the static data and
// then one state per line, and answers with what the keys show and what a press would send now.
// Started by test_shown_is_done.py with the folder of the page.
import {createInterface} from 'node:readline'

class Element {
  dataset={}; style={setProperty(){},removeProperty(){}}; hidden=false; textContent=''; disabled=false
  classList={toggle(){},add(){},remove(){},contains:()=>false}
  get firstChild() { return this.child||=new Element() }
  append() {} replaceChildren() {} setAttribute() {} querySelector() { return null }
}
const elements={storyDialogue:null}
globalThis.document={documentElement:{lang:'zh',dataset:{},hasAttribute:()=>false},querySelector:()=>null,
  querySelectorAll:()=>[],addEventListener(){},createElement:()=>new Element(),
  getElementById:id=>id in elements ? elements[id] : elements[id]=new Element()}
globalThis.addEventListener=()=>{}
let clock=0
performance.now=()=>clock
const url='file://'+process.argv[2]+'/', load=p=>import(url+p)
const world=await load('world.js'), context=await load('field/context.js')
const nearby=await load('field/nearby.js'), dock=await load('field/action_dock.js')
let sent=null, maps=null, shown=-1
context.bindPage({send:(...message)=>{ sent=message },beep(){},toast(){}})

const ids={interact:'inspectPlace',challenge:'challenge',throw:'throwBall',mate:'mateButton',ride:'rideMain',counter:'counter'}
for await(const line of createInterface({input:process.stdin})) {
  const s=JSON.parse(line)
  if(!maps) { maps=s.maps; world.initWorld({field:s.world,partners:[]},{}); continue }
  clock=s.now*1000
  const me=s.players[s.seat]
  if(me.region!==shown) world.enterRegion(shown=me.region,maps[shown])
  context.setState({players:s.players,scene:s.scene,solo:s.solo},s.seat)
  const [x,y]=me.pos, dist=m=>Math.hypot(m[2]-x,m[3]-y)
  nearby.promptNear(x,y)
  nearby.aimNear(x,y)
  dock.layoutActions({players:s.players,scene:s.scene,solo:s.solo},s.seat,x,y,dist,nearby.target?.[8],false,null)
  const {primary,chip}=dock.actionNow, pick=nearby.interactPick
  // tooEarly() holds back a press at a key nobody has read yet.
  let held=false
  dock.tooEarly({target:{closest:()=>({id:ids[primary],dataset:{slot:'primary'}})},stopImmediatePropagation(){held=true},preventDefault(){}})
  sent=null
  if(primary==='interact') sent=nearby.interact?.sign!==undefined ? ['sign',nearby.interact.sign] : nearby.interactMessage(nearby.interact)
  else if(primary==='challenge') sent=['challenge',nearby.target[0]]
  else if(primary) sent=[primary,primary==='mate' ? dock.mateNow.label : elements.rideMain?.textContent]
  console.log(JSON.stringify({primary,chip,sent,held,kind:pick?.kind??null,at:pick?.at??null}))
}
