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
import { bakery, idle, idleWork, buildWaterFx, foamStep } from './terrain_chunks.js'

// First drawing: build what only the picture needs and start idle baking.
export function show(R) {
  const {z,map,indoor,model}=R
  R.shown=true
  R.chunks=new Map(); R.partial=new Map(); R.props=new Map(); R.asked=new Map()
  R.waterFx=null; R.foamAt=0; R.water=false; R.baking=false; R.idleQueued=false; R.view=null; R.shaken=new Set()
  loadGymScenery(R,index.regionIds?.[z],map.gym,map.rows)
  // Rooms with a plan of their own (rooms/rooms.js) bring their light with them.
  const own=indoor && rooms.prepare(index.regionIds?.[z],map)
  R.room=own ? index.regionIds[z] : null
  gyms.enter(index.regionIds?.[z],R)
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
    if(!indoor) detail.prepare(look(z),bakery(),map.buildings)
    const live=indoor?[]:detail.forms(index.regionIds?.[z])
    if(live.length) art.loadWild(live).catch(()=>{})
  }
}
// While somebody walks towards a house whose room has a plan of its own, the room is painted a few
// milliseconds per frame, so that nothing stalls when the door opens.
const NEAR=200, plans=new Map()
let asked=0
export function roomAhead(map,[x,y],minutes,env) {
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
  loadArea(door.to).then(got=>{ const plan=rooms.planOf(id,got); if(plan) plans.set(id,plan) }).catch(()=>{})
}
// A room entered before it was painted ahead (a load, a friend's door): it is painted in slices while
// the screen is still dark, instead of in one long frame.
export const waits=R=>!R.shown && R.indoor && !!rooms.planOf(index.regionIds?.[R.z],R.map) && !rooms.painted(index.regionIds[R.z],R.map)
// alone: nobody sees anything else meanwhile, so most of each frame may go into it.
export function paintSoon(R,s,alone) {
  R.late=true
  rooms.ahead(index.regionIds[R.z],R.map,{minutes:s.scene.minutes??720,wet:RAIN[s.scene.trip?.sky]||0},alone?40:12)
}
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
