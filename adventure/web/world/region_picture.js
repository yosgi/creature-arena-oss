// What only the picture needs of a region, built when it is first drawn: room, lights, gym
// audience, sprites and water.
import { buildingLights } from '../fx.js'
import * as gyms from '../gyms.js'
import * as detail from '../map_detail.js'
import { BRIDGE_LAMPS, interior, gymStands, gymPracticeAreas } from '../places.js'
import { homeLights, homeRoom } from '../rooms/homes.js'
import { townRoom } from '../town_rooms.js'
import * as rooms from '../rooms/rooms.js'
import { index, art, tile, look } from './catalog.js'
import { RAIN } from '../weather.js'
import { live, loadArea } from './regions.js'
import { prop } from './props.js'
import { bakery, idle, idleWork, buildWaterFx, foamStep, side } from './terrain_chunks.js'

// First drawing: build what only the picture needs and start idle baking. at: where somebody stands,
// in pixels; the pictures around them are painted first.
export function show(R,at) {
  const {z,map,indoor,model}=R
  R.shown=true
  R.chunks=new Map(); R.partial=new Map(); R.props=new Map(); R.asked=new Map()
  R.waterFx=null; R.foamAt=0; R.water=false; R.baking=false; R.idleQueued=false; R.view=null; R.shaken=new Set()
  loadGymScenery(R,index.regionIds?.[z],map.gym,map.rows)
  // Rooms with a plan of their own (rooms/rooms.js) bring their light with them.
  const own=indoor && rooms.prepare(index.regionIds?.[z],map)
  R.room=own ? index.regionIds[z] : null
  R.roomImage=own || gyms.interior(art,index.regionIds?.[z],map,R) || (indoor?homeRoom(art,index.regionIds?.[z],map)||townRoom(art,index.regionIds?.[z],map)||interior(art,z-index.zones.length,map.furniture,index.regionIds?.[z],map.rows,map.gym):null)
  // The tree and rock sprites (4 of each) are baked one by one when idle, so that none pops in
  // after the fade.
  R.kinds=model?['T','R'].flatMap(k=>[0,1,2,3].map(n=>[k,n])):[]
  if(R.gym) R.lights=gyms.lights(map)
  else if(map.gym) {
    const {entry,checkpoints,stage}=map.gym
    R.lights=[[[5,entry-1],90],[stage,116],...checkpoints.map(p=>[p,84])]
      .map(([[x,y],r])=>({x:x*tile+12,y:y*tile+4,r,color:'#fff1bb'}))
  } else {
    R.lights=homeLights(index.regionIds?.[z])||(map.plan?[]:indoor?[{x:132,y:49,r:60,color:'#ffe67c'}]:[...buildingLights(map.buildings,tile),...detail.lights(look(z),map.buildings),...(look(z).decor==='canals'?BRIDGE_LAMPS:[])])
    if(!indoor) detail.prepare(look(z),bakery(),map.buildings,at)
    const live=indoor?[]:detail.forms(index.regionIds?.[z])
    if(live.length) art.loadWild(live).catch(()=>{})
  }
}
// While somebody walks towards a house whose room has a plan of its own, the room is painted a few
// milliseconds per frame, so that nothing stalls when the door opens.
const NEAR=130, plans=new Map()
let asked=0
// Near a road to another map, the houses and things at its other end are painted already.
const roads=new Set()
function roadAhead(map,x,y) {
  for(const g of map.gates) {
    const id=index.regionIds?.[g.to], key=id+g.landing
    if(g.kind!=='gate' || !g.landing || roads.has(key) || Math.hypot(g.x*tile+12-x,g.y*tile+12-y)>220) continue
    roads.add(key)
    loadArea(g.to).then(got=>{ if(bakery()) detail.paintedAround(look(g.to),got.buildings||[],[g.landing[0]*tile+12,g.landing[1]*tile+12],360,230,false) }).catch(()=>roads.delete(key))
  }
}
export function roomAhead(map,[x,y],minutes,env) {
  roadAhead(map,x,y)
  let door=null, least=NEAR
  for(const g of map.gates) {
    const d=Math.hypot(g.x*tile+12-x,g.y*tile+12-y)
    if(d<least && rooms.ours(index.regionIds?.[g.to])) { least=d; door=g }
  }
  if(!door) return
  const id=index.regionIds[door.to], data=plans.get(id)
  if(data) return rooms.ahead(id,data,{minutes:minutes??720,wet:env.wet||0,snow:!!env.snow})
  if(performance.now()-asked<1000) return  // offline, ask again a little later
  asked=performance.now()
  loadArea(door.to).then(got=>{ if(got.room) plans.set(id,{room:got.room}) }).catch(()=>{})
}
// A room entered before it was painted ahead (a load, a friend's door): it is painted in slices while
// the screen is still dark, instead of in one long frame.
export const waits=R=>!R.shown && R.indoor && !!R.map.room && rooms.ours(index.regionIds?.[R.z]) && !rooms.painted(index.regionIds[R.z],R.map)
export function paintSoon(R,s) {
  R.late=true
  rooms.ahead(index.regionIds[R.z],R.map,{minutes:s.scene.minutes??720,wet:RAIN[s.scene.trip?.sky]||0},24)
}
// Whether the ground around `at` is painted; the picture under the fade asks for it. Without a worker
// it is painted within each frame's budget, and nobody waits.
function ground(R,[x,y],w=360,h=230) {
  if(!bakery()) return true
  const s=side*tile, end=(p,n)=>Math.min(Math.ceil(n/side)-1,Math.floor(p/s))
  for(let j=Math.max(0,Math.floor((y-h)/s));j<=end(y+h,R.model.H);j++) for(let i=Math.max(0,Math.floor((x-w)/s));i<=end(x+w,R.model.W);i++) if(!R.chunks.has(i+','+j)) return false
  return true
}
// Outdoors the fade after an arrival starts when the ground, the houses and things around the trainer are painted:
// a sign must never hang in the air. seat: whose arrival, begun at `from`; true while it is still dark.
const PATIENCE=2.5, dark=new Map()
export function settling(R,seat,at,from,now) {
  if(R.indoor || !at) return false
  let d=dark.get(seat)
  if(!d || d.R!==R || d.from!==from) dark.set(seat,d={R,from,since:now,done:false})
  if(d.done) return false
  d.done=now-d.since>PATIENCE || detail.paintedAround(look(R.z),R.map.buildings,at)&&(!R.model||ground(R,at))
  return !d.done
}
export const settled=(seat,from)=>{ const d=dark.get(seat); if(d) d.from=from }
export function warm(R) {
  if(!R.model) return
  // The water atlases are built when idle; on entering only terrain is drawn, and the animation
  // appears once they are ready.
  if(!R.water && R.foamAt<Infinity) {
    R.water=true
    if(R.waterFx) idleWork(()=>foamStep(R))
    else idle(()=>{ if(!live(R)) return R.water=false; buildWaterFx(R) })
  }
  if(!R.baking && R.kinds.length) {
    R.baking=true
    const next=()=>{ if(!live(R) || !R.kinds.length) return R.baking=false; const [k,n]=R.kinds.shift(); prop(R,k,n); idleWork(next) }
    idleWork(next)
  }
}
const GYM_SPECTATORS={
  'room.sandstone_gym':['sandshrew','diglett','geodude','graveler','onix'],
  'room.deepwood_gym':['gloom','venonat','zubat','ekans','bellsprout'],
  'room.fog_gym':['krabby','shellder','marill','seel','slowpoke'],
  'room.gorge_gym':['voltorb','magnemite','pikachu','electabuzz','abra'],
}
// Scenery only: these figures never enter the target or collision lists. Audience and practice
// ground are kept in the region (R.gymAudience / R.gymPractice).
function loadGymScenery(R,id,gym,rows) {
  const forms=gym && GYM_SPECTATORS[id]
  const gymAudience=R.gymAudience=[]
  R.gymPractice=[]
  if(!forms)return
  art.loadWild(forms,['Idle']).catch(error=>console.warn('Gym spectator art unavailable',error))
  const [stageCol,stageRow]=gym.stage
  const centerX=(stageCol+1.5)*tile,centerY=(stageRow+.5)*tile
  for(const {x,y,side,seats,tierHeight} of gymStands(id,gym)){
    for(const [tier,capacity] of seats.entries())for(let seat=0;seat<capacity;seat++){
      const n=tier*4+seat
      const u=x+(seat+.5-capacity/2)*65/capacity,v=y-47+(tier+1)*tierHeight
      const face=(Math.round(Math.atan2(u-centerX,centerY-v)*4/Math.PI)+8)%8
      gymAudience.push({x:u,y:v,face,
        look:(n+tier+(side<0?0:3)+stageCol)%8,form:tier===seats.length-1&&seat===1?forms[side<0?0:2]:null})
    }
  }
  R.gymPractice=gymPracticeAreas(id,rows,gym).map((court,i)=>({
    ...court,first:forms[i%forms.length],second:forms[(i+2)%forms.length],
    trainer:(i+stageCol)%8,phase:i*.63+stageRow*.1,
  }))
}
