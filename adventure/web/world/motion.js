// Movement between two states from the server: interpolated positions, and followers walking their
// player's route.
import { dryFeet } from './dry_feet.js'
import * as north from '../north.js'
import * as valley from '../valley.js'
import { tile, ids } from './catalog.js'

// frames: interpolated positions, players as 'p'+seat and wild creatures by id, shared by all
// cameras. companions: followers, 'f'+seat / 'escort'+seat.
// wildAt: where the wild creatures are drawn, on dry ground (dry_feet.js).
export const frames = new Map(), wildAt = new Map(), companions = new Map()
export function smooth(key,x,y,blend,snapDistance=50) {
  const old = frames.get(key)
  const point = !old || Math.hypot(old[0]-x,old[1]-y)>snapDistance ? [x,y] :
    [old[0]+blend*(x-old[0]),old[1]+blend*(y-old[1])]
  frames.set(key,point)
  return point
}
// The same for somebody on the ground, drawn on dry feet (dry_feet.js). What moves them inland belongs to
// the place where they really are: the smoothed one can stop a hair short of a cell of land, in the water.
// It glides by itself, never faster than a slow walk.
const drifts = new Map(), DRIFT = 60
export function ashore(key,model,x,y,blend,dt) {
  const old=frames.get(key), was=drifts.get(key), near=old && Math.hypot(old[0]-x,old[1]-y)<=50
  const [u,v]=smooth(key,x,y,blend), [p,q]=model ? dryFeet(model,x,y) : [x,y]
  let a=p-x, b=q-y
  if(was && near) {
    const far=Math.hypot(a-was[0],b-was[1]), k=Math.min(blend,DRIFT*dt/(far||1))
    a=was[0]+(a-was[0])*k; b=was[1]+(b-was[1])*k
  }
  drifts.set(key,[a,b])
  return [u+a,v+b]
}
// Where this wild creature (a row of scene.wild) is drawn, and the nearest one whose picture is within
// `reach` pixels of a tap.
export const drawnAt = m => wildAt.get(m[0]) || [m[2],m[3]]
export function wildUnder(list,x,y,reach,up=0) {
  const gap = m => { const [u,v]=drawnAt(m); return Math.hypot(u-x,v-y-up) }
  return list.filter(m=>gap(m)<reach).sort((a,b)=>gap(a)-gap(b))[0]
}
export function dropFrame(key) { frames.delete(key); drifts.delete(key) }
// Followers walk the route their player really took at a fixed distance along it, instead of
// chasing a direction that changes every frame.
export function companionStep(previous,x,y,face,side,spacing,dt,walkable) {
  const owner=[x,y], distance=(a,b)=>Math.hypot(a[0]-b[0],a[1]-b[1])
  const canReach=(a,b)=>{
    const n=Math.max(1,Math.ceil(distance(a,b)/4))
    for(let i=1;i<=n;i++)if(!walkable(a[0]+(b[0]-a[0])*i/n,a[1]+(b[1]-a[1])*i/n))return false
    return true
  }
  dt=Math.max(0,Math.min(dt,.1))
  if(!previous || distance(previous.anchor,owner)>140 || distance(previous.pos,owner)>155){
    const sin=Math.sin(face*Math.PI/4),cos=Math.cos(face*Math.PI/4)
    const offset=Math.min(Math.abs(side),spacing*.6)*Math.sign(side)
    const behind=Math.sqrt(spacing*spacing-offset*offset)
    const candidates=[[behind,offset],[behind,-offset],[spacing,0],[spacing/2,0],[0,offset],[0,-offset]]
    const points=candidates.map(([trail,lateral])=>[x+sin*trail+cos*lateral,y-cos*trail+sin*lateral])
    const pos=points.find(p=>walkable(...p)&&canReach(p,owner))||owner
    return {pos,anchor:owner,trail:[owner],length:distance(pos,owner),face,moving:false,
      motionTime:0,headingAt:pos,walkPhase:0,idlePhase:0}
  }

  let {pos,anchor,trail,length,headingAt,walkPhase,idlePhase,motionTime}=previous
  trail=trail.slice()
  // Record only real movement; corners are turned along the two walkable segments.
  if(distance(anchor,owner)>=.8 && walkable(...owner)){
    // When the player turns back, remove the overlapping part not walked yet, so that the follower
    // need not go around.
    let shortened=false
    for(let i=trail.length-2;i>=0;i--){
      if(distance(trail[i],owner)>1 || !canReach(trail[i],owner))continue
      trail=trail.slice(0,i+1)
      anchor=trail[i]
      length=distance(pos,trail[0])
      for(let n=1;n<trail.length;n++)length+=distance(trail[n-1],trail[n])
      shortened=true
      break
    }
    if(!shortened && distance(pos,owner)<=1){
      trail=[]
      anchor=pos
      length=0
    }
    const cornerX=[owner[0],anchor[1]],cornerY=[anchor[0],owner[1]]
    const route=canReach(anchor,owner)?[owner]:
      canReach(anchor,cornerX)&&canReach(cornerX,owner)?[cornerX,owner]:
      canReach(anchor,cornerY)&&canReach(cornerY,owner)?[cornerY,owner]:[]
    for(const point of route){
      const gap=distance(anchor,point)
      if(gap>.001){trail.push(point);length+=gap;anchor=point}
    }
  }
  // Catch up by the remaining length; spacing stays free after the player stops.
  let remaining=Math.min(150*dt,Math.max(0,length-spacing))
  let moved=0
  while(remaining>.001 && trail.length){
    const target=trail[0],gap=distance(pos,target)
    if(gap<.001){trail.shift();continue}
    const step=Math.min(gap,remaining)
    const next=[pos[0]+(target[0]-pos[0])*step/gap,pos[1]+(target[1]-pos[1])*step/gap]
    if(!canReach(pos,next))break
    pos=next
    moved+=step
    length=Math.max(0,length-step)
    remaining-=step
    if(step>=gap-.001)trail.shift()
  }
  let direction=previous.face
  if(distance(headingAt,pos)>=3){
    direction=(Math.round(Math.atan2(headingAt[0]-pos[0],pos[1]-headingAt[1])*4/Math.PI)+8)%8
    headingAt=pos
  }
  // Short gaps between snapshots do not change the animation. Walking follows the distance moved,
  // then a slow idle.
  motionTime=moved>.08?.22:Math.max(0,motionTime-dt)
  const moving=motionTime>0
  walkPhase+=moved/90
  if(!moving)idlePhase+=dt*.5
  return {pos,anchor,trail,length,face:direction,moving,motionTime,headingAt,walkPhase,idlePhase}
}
// Followers are mostly creatures (form names); '@12' is a person with that look (Amu from the
// ranch).
export const escortLook=key=>key[0]==='@'?Number(key.slice(1)):null
export const escortDrawn=e=>!!e && (escortLook(e[0])!==null || !!ids[e[0]])
// Where a follower may walk on this map right now. shut: ways of a gym that are closed.
export function ground(R,scene) {
  const {map}=R, g=scene.gym
  // A way of a gym that is closed now (gyms.js): nobody follows there, and whoever is caught on it comes
  // ashore with their trainer.
  const shut=(u,v)=>{ const k=g && !g.open && g.id!=='maple' && map.rows[v]?.[u]; return k==='=' ? !g.low : k==='+' && !!g.low }
  // Cells that a story closes for a while, like those under the sleeping Snorlax.
  const closed=new Set([...(scene.trip?.mead?.walls||[]),...(scene.trip?.bay?.walls||[])].map(([u,v])=>u+','+v))
  const walkable=(a,b)=>{
    const u=Math.floor(a/tile), v=Math.floor(b/tile)
    return '.,=+'.includes(map.rows[v]?.[u] || '#') && !shut(u,v) && !closed.has(u+','+v) && !north.shut(scene.trip,u,v) &&
      !(scene.obstacles||[]).some(o=>!o.open && o.x===u && o.y===v) &&
      !(scene.play||[]).some(q=>q.walls?.some(w=>w[0]===u && w[1]===v)) && !valley.blocked(map,scene.trip,u,v)
  }
  return {shut,walkable}
}
// apart: pixels to the trainer, where whoever walks along asks for more than usual.
export function trailCompanion(R,key,x,y,face,side,dt,scene,apart=0) {
  const {indoor}=R, g=scene.gym, {shut,walkable}=ground(R,scene)
  const old=companions.get(key)?.pos
  if(old && g && shut(Math.floor(old[0]/tile),Math.floor(old[1]/tile)) && !shut(Math.floor(x/tile),Math.floor(y/tile))) companions.delete(key)
  const spacing=apart||(key.startsWith('escort')?(indoor?44:62):(indoor?30:44))
  const next=companionStep(companions.get(key),x,y,face,side,spacing,dt,walkable)
  companions.set(key,next)
  return next
}
