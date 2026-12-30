// The field's picture for one or two cameras. It draws only and touches no interface DOM;
// interaction and interface are in field.js, and the parts of the picture are in world/.
// The current seat's region, map and camera, which field.js also reads, belong here (read-only
// there) and change only through the functions below. Interaction state the picture needs (target,
// outline, open doors, HUD margins) comes from field.js through bindField, so this module does not
// import field.js.
// frame(t, states) advances interpolation, followers, dust, leaves, effects and particles once per
// frame; drawView then draws each camera without changing any of that. draw(c,s,me,w,h,t) does
// both for a single seat.
import { tr } from './i18n.js'
import { camera as lakeCamera, forms as lakeForms } from './maps/starfall_lake_story.js'
import * as life from './life.js'
import * as north from './north.js'
import * as meadow from './maps/windmill_meadow_story.js'
import { markFaces } from './face_marks.js'
import { beside, camera as ranchCamera, herder as ranchHerder, lights as ranchLights, residentAside, talkSubject, withBlanket } from './ranch_people.js'
import { drawEmote } from './emotes.js'
import * as actions from './actions.js'
import { roadworks } from './roadworks.js'
import * as skills from './skills.js'
import * as swimmers from './swimmers.js'
import { rimOf } from './moon_rim.js'
import * as school from './school.js'
import * as bay from './bay.js'
import * as tide from './tide.js'
import * as mounts from './mounts.js'
import * as valley from './valley.js'
import { watchCast, speakerMarks, speakersSeen, subjectsOf, lookAt } from './talk.js'
import * as gyms from './gyms.js'
import * as bond from './world/bond.js'
import * as egg from './world/eggs.js'
import * as outOfWay from './world/aside.js'
import { hop as speakerHop } from './speakers.js'
import { fieldSigns, edgeArrow } from './signs.js'
import { MAPS } from './maps/index.js'
import {
  scenery as fixtures, followFox, heel, lostInFog, asideCamera, asidePartner, asideMist
} from './fog_art.js'
import { dreamBody, dreamHides, dreamRole, bare, hushed, dreamVeil } from './fog_dream.js'
import * as detail from './map_detail.js'
import { windowPanes, workshop, decorations, ferryBoat, gymSign } from './places.js'
import * as weather from './weather.js'
import * as wind from './wind.js'
import * as town from './town.js'
import { TALL, setMinutes } from './town_art.js'
import { drawHome } from './rooms/homes.js'
import { drawTownRoom } from './town_rooms.js'
import { pawOf, roomAbove } from './rooms/sprout.js'
import * as rooms from './rooms/rooms.js'
import {
  drawsBoulder, hash3, VARIANTS, SHIMMER_FRAMES, FOAM_FRAMES, FOAM_COLUMNS
} from './terrain.js'
import { fx, index, tile, art, ids, setCatalog, look, clamp } from './world/catalog.js'
import * as boards from './world/boards.js'
import {
  seatRegion, regions, arrivals, cur, setCurrent, frameNo, countFrame, makeRegion, trim, ready, wholeRoom
} from './world/regions.js'
import { prop } from './world/props.js'
import { coverOf } from './world/covers.js'
import { side, chunkStep, bakery, askChunk, prefetch, wakeBakery } from './world/terrain_chunks.js'
// The painter of ground and houses needs a while to start: a page that draws asks for it at once.
export { bakery as startPainter } from './world/terrain_chunks.js'
import { show, warm, roomAhead, placeAhead, waits, paintSoon } from './world/region_picture.js'
import { JUMP, gap, gapsNow, curtain, openedAt, forgetArrivals } from './world/arrival.js'
import { coarse, sandAt } from './world/coarse.js'
import { layersOf, groundShadows } from './world/light_layers.js'
import { lampsOutside } from './world/lamplight.js'
import { watchFire, firesSeen } from './world/firelight.js'
import { moodAt, blank } from './daylight.js'
import { splitCamera, halfPlane, clipTo, halves, gather, lookUp, drawSeam } from './world/camera.js'
import { arrange, bodyAt } from './world/split_view.js'
import { handled, shareOut } from './world/subjects.js'
import { castOf, hold, shown as partnerShown } from './world/staged.js'
import {
  frames, wildAt, companions, ashore, dropFrame, escortLook, escortDrawn, trailCompanion, ground
} from './world/motion.js'
import { focusPlan, drawFocusFor, throwEffect } from './world/overlays.js'
import * as labels from './world/labels.js'
import { floatAt, rodOf } from './rod.js'
import { begin as beginTop, NAMES, onTop, paint as paintTop } from './world/on_top.js'
import { draws, shift } from './world/free_room.js'
import { begin as coverings } from './world/reveal.js'
import { watch, watcher, faceTo } from './world/watcher.js'
export const onBeach=(z,[x,y])=>{ const R=regions.get(z); return !!R && !R.indoor && sandAt(R,Math.floor(x/tile),Math.floor(y/tile)) }
export { fx, index, art, tile, ids, battleSizes, look, landOf } from './world/catalog.js'
export { regionStats, loadArea, roomSize, wholeRoom } from './world/regions.js'
export { splitCamera, clipTo } from './world/camera.js'
export { companionStep } from './world/motion.js'
export { focusPlan } from './world/overlays.js'

const RIDER=1.7 // room a trainer on a horse takes behind a tree, in trainers on foot (world/reveal.js)
const ANSWERED=5 // seconds somebody looks out of a window after a knock
let stepAt=[0,0]
const lowSun=blank()
// State that field.js reads too (change it only through initWorld, requestRegion, enterRegion,
// resetWorld, setMarker, addEffect). region / map / indoor / width / height / model mirror the
// current seat's Region (cur). view is the camera drawn last (your own on a single-seat page);
// views[seat] / viewOf(seat) are the latest of each seat.
export let map, width, height, model=null, region=-1, requested=-1, indoor, view, marker, effects = []
export const views = {}
export const viewOf = me => views[me] || null
export { opened as openTo } from './world/arrival.js'
let lastTime
// This frame, set by frame() and only read by drawView: dt, each seat's interpolated
// position and region, and the budget for drawing terrain and sprites.
let dt=0, placed=[], placedIn=[], eyes=[], built=0, frameStart=0
// Hooks of field.js: target() the wild target, focus() this seat's action target, gateShown(i)
// whether a door is open, edgeRoom(view) margins for the partner arrow. The defaults apply until
// field.js binds them, or without it.
let hooks={target:()=>null,focus:()=>({primary:null,pick:null,wild:null}),gateShown:()=>true,
  edgeRoom:v=>({safe:[v.x,v.y,v.x+v.w,v.y+v.h],avoid:[]})}
export function bindField(h) { hooks=h }
// Couch cameras. couch.js gives both players' positions every frame (from one interpolation), and
// the upper layer draws only its own half.
let couch = null
export let couchPos = null
export function couchCamera(c) { couch = c }
export let couchAct=''
export function couchPrompt(text) { couchAct=text }
export function initWorld(data, tools) {
  setCatalog(data, tools)
  map = index
  life.configure(index)
  town.configure(index)
}
let arrivalAt=0
// Seats that were moved far within a map, and when; where they were in the last frame.
const jumps=[0,0], stood=[]
// The last frame in which a picture lacked something in view.
let lastGap=-9
// Whether the picture of this page is to be seen, or still dark after an arrival; the title card of
// a map waits for it. When the host draws the field it says so (hostView).
let open=true
export const opened=()=>open
// Somebody was just moved: nothing counts as seen until the next picture is drawn.
export const shut=()=>{open=false}
// Leaving a region or returning to the lobby drops camera, interpolation, followers and effects.
function forget() {
  view=marker=null
  marks.clear()
  for(const k of Object.keys(views)) delete views[k]
  frames.clear()
  companions.clear()
  effects=[]
}
// Without seat: a single-seat page, drop everything. With seat: only this seat changes region, drop
// only its own.
export function requestRegion(z,seat) {
  if(seat!=null) {
    seatRegion.delete(seat)
    delete views[seat]
    marks.delete(seat)
    frames.delete('p'+seat); companions.delete('f'+seat); companions.delete('escort'+seat)
    effects=effects.filter(f=>f.seat!==seat)
    return
  }
  requested=z
  forget()
}
// Back in the lobby: no current region, and the picture caches are freed too.
export function resetWorld() {
  region=-1
  setCurrent(null)
  regions.clear()
  seatRegion.clear()
  arrivals.clear()
  forgetArrivals()
  requestRegion(-1)
}
// Couch host picture (core.js in couch.html): seat pages (iframes) do not draw the field. The
// things below are recorded here as usual and also handed to the host by forward, which draws them
// per seat with its own clock. If fn returns a falsy value there is no host.
let fwd=null
export function forward(fn) { fwd=fn }
// The ring at the destination when walking by tapping the map. With seat (host) it belongs to that
// seat and appears only in its camera and in region z.
const marks=new Map()
export function setMarker(m,seat,z) {
  if(seat!=null) return marks.set(seat,[m[0],m[1],m[2],z])
  marker=m
  fwd?.('marker',m)
}
// Fade-in after travelling, also within a region; with seat only that seat's camera.
export function markArrival(seat) {
  if(seat!=null) arrivals.set(seat,performance.now()/1000)
  else { arrivalAt=performance.now()/1000; open=false; fwd?.('arrival') }
}
// Partners with a part of their own where they are now: at a door or a rope of the story.
const stands=(scene,i,R)=>R.gym && gyms.helping(scene,i) || scene.trip?.north?.helper?.[0]===i || town.performing(scene.trip,i)
const TALK_NEAR=170 // pixels around somebody who reads: people in there belong to the scene and do not chat
const WIDE=10 // pixels by which a creature of a story is wider than a person, to each side
const BESIDE=56 // pixels from a trainer to such a creature: their partner does not stand in it
// Followers have a normal size (longest side about 34 px), similar to wild creatures.
const partnerSize=bounds=>bounds ? clamp(34/Math.max(bounds.width,bounds.height),.72,.95) : .9
// The partner of a trainer who is busy keeps out of the picture (aside.js).
function partnerAside(R,scene,who,i,dt) {
  const p=who[i].p, j=1-i, other=who[j]?.p
  const creatures=(scene.trip?.spots||[]).filter(q=>(q.form||q.young) && q.x!==undefined).map(q=>[q.x*24+12,q.y*24+12,WIDE])
  // Whom nobody may hide just now and where somebody is about to walk (server/field/beside.py).
  const keep=!p.moving && outOfWay.kept(scene.trip?.clear,placed[i])
  const busy=scene.attend?.[i], at=keep ? keep.at : busy ? creatures.find(q=>Math.hypot(q[0]-busy[0],q[1]-busy[1])<6)||busy
    : !p.moving && creatures.find(q=>Math.hypot(q[0]-placed[i][0],q[1]-placed[i][1])<BESIDE)
  if(!at) return outOfWay.step(i)
  const friend=other?.region===p.region && placed[j] && !scene.trip?.apart
  const look=friend && !other.moving ? [outOfWay.body(j,placed[j])] : []
  const near=[...(scene.people||[]).map(q=>[q[3]*24+12,q[4]*24+12]),
    ...creatures,
    ...keep ? keep.near : [],
    ...R.gym && gyms.besideLeader(R,scene) || [],
    ...[friend && companions.get('f'+j)].filter(f=>f && !f.moving).map(f=>f.pos)]
    .filter(q=>Math.abs(q[0]-placed[i][0])<90 && Math.abs(q[1]-placed[i][1])<90 && Math.hypot(q[0]-at[0],q[1]-at[1])>6)
  return outOfWay.step(i,at,placed[i],p.moving,companions.get('f'+i),look,near,ground(R,scene).walkable,dt)
}
// Two partners at rest never share a place: that of 2P gives way, or that of 1P while 2P's is held where it is.
function partnersPart(scene,who,i,R,dt) {
  const j=1-i, p=who[i].p, together=who[j]?.p.region===p.region && placed[j] && !scene.trip?.apart
  if(!together || i!==(scene.attend?.[1] ? 0 : 1)) return outOfWay.part(i)
  const people=(scene.people||[]).map(q=>[q[3]*24+12,q[4]*24+12]).filter(q=>Math.hypot(q[0]-placed[i][0],q[1]-placed[i][1])<90)
  return outOfWay.part(i,placed[i],p.moving,companions.get('f'+i),companions.get('f'+j),[outOfWay.body(j,placed[j])],people,ground(R,scene).walkable,dt)
}
// Sprites needed by story spots and little followers, used by seat pages and the couch host when
// loading.
export function storyForms(trip) {
  const out=[]
  for(const s of trip?.spots||[]) {
    if(s.form)out.push(s.form)
    if(s.pet)out.push(s.pet)
    if(s.young)out.push('koffing')
  }
  for(const e of trip?.escorts||[]) if(e && e[0][0]!=='@')out.push(e[0])
  out.push(...egg.forms(trip,index), ...lakeForms(trip))
  return out
}
export function addEffect(seat,event,z) {
  effects.push({seat,event,start:performance.now()/1000,z})
  fwd?.('effect',seat,event)
}
// When the host draws the field, it passes this seat's camera (z is its region) and interpolated
// positions every frame, so that tapping the map, the minimap's frame and couchInfo in field.js can
// keep reading view / couchPos. frame does not run here, so the life of throws advances here.
export function hostView(v,pos,z,taken,seen=true,bodies=null) {
  hostStanding=v && bodies
  open=!!v && seen
  view=v && z===region ? v : null
  hostTaken=taken
  couchPos=pos || null
  const t=performance.now()/1000
  if(effects.some(f=>t-f.start>=2)) effects=effects.filter(f=>t-f.start<2)
}
// What must stay visible in this page's picture: rectangles in the world and the view they lie on.
let hostTaken=null, hostStanding=null
export const takenNow=()=>({rects:hostTaken||labels.takenByPage(),seen:view})
// Region data arrived: switch to its Region, reusing the cached one with its chunks and sprites if
// the data is the same. Without seat, a single-seat page: the exports of the current seat follow.
// With seat, only record it as the region this seat has entered. What only the picture needs is
// built on first drawing (show).
export function enterRegion(z,data,seat) {
  const old=regions.get(z)
  let R=old
  if(R?.data!==data) R=makeRegion(z,data)
  // Most recently entered goes last. New data for the same region also moves the seats that pointed
  // to the old one.
  regions.delete(z)
  regions.set(z,R)
  for(const [k,S] of seatRegion) if(old && S===old) seatRegion.set(k,R)
  // Another seat brought new data for the region this page's seat is in: follow it, or cur would
  // point to an object no longer cached and the picture would stay empty.
  if(old && old!==R && cur===old) {
    setCurrent(R)
    map=R.map; indoor=R.indoor; width=R.width; height=R.height; model=R.model
  }
  if(seat!=null) {
    seatRegion.set(seat,R)
    trim()
    arrivals.set(seat,performance.now()/1000)
    return
  }
  setCurrent(R)
  open=false // until its first picture says otherwise
  region=z; map=R.map; indoor=R.indoor; width=R.width; height=R.height; model=R.model
  trim()
  fx.clear()
  arrivalAt=performance.now()/1000
}
// co: couch information (the cam of several cameras, or couch of two iframe layers). If cam has
// focus, your own target also comes from it, since the host page has no field.js.
function drawFocus(c,s,me,pos,t,R,co,target,ground) {
  // With cam only its focus counts; without one there is none. Never borrow the target of this
  // page's seat.
  const own=co && co!==couch ? co.focus?.[me]||{} : hooks.focus()
  for(const [k,f] of focusPlan(s,me,own,co?.focus)) {
    // What hangs up high has its ring up there (`high`, set by the story, drawn with the thing).
    if(f?.pick?.id?.site && s.scene.trip?.spots?.some(q=>q.high && q.id===f.pick.id.site)) continue
    const at=f?.pick?.id?.play && f.pick.at
    drawFocusFor(c,s,k,pos,t,f,R,target,ground,at?detail.usedThing(index.regionIds?.[R.z],f.pick.id.play,look(R.z),at[0]*24+12,at[1]*24+21):null)
  }
}

// Before the views of a frame are drawn: how many times more of the world each shows than usual, for a story
// that both watch from afar. views: as for drawViews of the drawing module; w, h: the usual size of a view.
export function farther(views,w,h,t) {
  const [a,b]=views, z=a?.s.players[a.me].region, at=[placed[0],placed[1]]
  if(views.length!==2 || !a.cam?.split || !b.cam?.split || index.regionIds?.[z]!=='windmill_meadow' || [0,1].some(i=>!at[i] || placedIn[i]!==z || a.s.players[i]?.region!==z)) { meadow.noPicture(); return 1 }
  const P=a.cam.pts||at, cams=[0,1].map(i=>splitCamera(P[i],P[1-i],w,h))
  return meadow.step(a.s.scene.trip,at.map(p=>[...p]),cams.map(k=>[k.cx,k.cy]),w,h,t)
}

// Single seat: advance a frame, then draw this seat's camera (also for couch play with two iframe
// layers, where couchCamera sets camera and clipping).
export function draw(c,s,me,w,h,t) {
  frame(t,[{s,me}])
  drawView(c,s,me,w,h,t)
}
export const DARK='#132b33'
// A keeper greets whoever comes in when they see the room, not while it is still dark.
const greetFrom=i=>Math.max(arrivals.get(i) ?? arrivalAt,openedAt(i))
// Both players share the view of a small room. When whoever sees a picture arrived: whoever enters
// second causes no second fade.
const sharing=(R,s,me,cam)=>R.indoor && !!cam?.split && !!s.players[1-me]?.pos
const arrivedAt=(me,shared)=>shared ? Math.min(...[me,1-me].map(i=>arrivals.get(i) ?? Infinity)) : arrivals.get(me) ?? arrivalAt
export function frame(t,list) {
  wakeBakery()
  const used=new Set()
  for(const {s,me} of list) {
    const R=regions.get(s.players[me].region)
    if(ready(R,me)) used.add(R)
  }
  if(!used.size) return
  countFrame()
  for(const R of used) R.unpainted=waits(R)
  const alone=[...used].every(R=>R.unpainted)
  for(const R of used) {
    R.seen=frameNo
    regions.delete(R.z); regions.set(R.z,R)
    // Shown from the next frame on: the first picture is work enough for one.
    if(R.unpainted) paintSoon(R,list.find(({s,me})=>regions.get(s.players[me].region)===R).s,alone)
    if(R.unpainted) continue
    if(!R.shown) {
      const {s,me}=list.find(({s,me})=>regions.get(s.players[me].region)===R)
      show(R,s.players[me].pos)
    }
    if(frameNo-lastGap>2) warm(R)
  }
  trim()
  dt=Math.min(.1,Math.max(0,t-(lastTime || t)))
  const blend=1-Math.exp(-Math.min(.2,t-(lastTime || t-.03))*19)
  lastTime=t
  // Players: each seat takes the last state that contains it; crossing the lake on Lapras uses the
  // progress in that state. While separated in the foggy woods, each state hides the partner
  // (apart, no position), which must not replace the position from the partner's own state.
  const who=[]
  for(const {s} of list) town.sync(s.scene.trip,t)
  for(const {s} of list) s.players.forEach((p,i)=>{ if(p && !(p.apart && who[i] && !who[i].p.apart)) who[i]={p,s} })
  placed=who.map(({p,s},i)=>{
    const ride=s.scene.trip?.lakeRides?.[i]
    const at=ride?[ride[0]+(ride[2]-ride[0])*ride[4],ride[1]+(ride[3]-ride[1])*ride[4]]:p.pos
    // On the Maple Bridge train the timetable gives the position, without waiting for the server.
    const seat=town.rider(s.scene.trip,i,t)
    if(seat) { const q=[seat[0],seat[1]]; frames.set('p'+i,q); return q }
    return ashore('p'+i,regions.get(p.region)?.model,...at,blend,dt)
  })
  placedIn=who.map(({p})=>p.region)
  // A flight or a story can move somebody within a map: the ground there may be missing as well.
  // Two who are moved together do not go equally far, but it is one move.
  const far=[0,0]
  for(const {s,me} of list) {
    const z=s.players[me].region, was=stood[me], [a,b]=placed[me]
    if(was?.[0]===z) far[me]=Math.hypot(was[1]-a,was[2]-b)
    stood[me]=[z,a,b]
  }
  far.forEach((way,me)=>{ if(way>JUMP || way>120 && far[1-me]>JUMP) jumps[me]=t })
  // What the camera looks at: normally the player; while the village in Red Rock Valley vanishes,
  // the camera moves by itself (valley.eye). Merged and split views centre on this.
  // Whoever sits is on the seat, a step or two from where they stood.
  eyes=who.map(({p,s},i)=>{
    const R=regions.get(p.region), chair=R && !R.indoor && (seatOf(s,i,...placed[i],t) || workOf(s,i,...placed[i],t))
    return valley.eye(R?.map,(list.find(q=>q.me===i)?.s||s).scene.trip,chair?[chair.x,chair.y]:placed[i],t)
  })
  couchPos=eyes.map(p=>[...p])
  // Wild creatures: interpolate those of all states, so every camera shows them at the same
  // position.
  const wild=new Map()
  for(const {s,me} of list) for(const m of s.scene.wild) wild.set(m[0],[m,s.players[me].region])
  wildAt.clear()
  for(const [id,[m,z]] of wild) wildAt.set(id,ashore(id,regions.get(z)?.model,m[2],m[3],blend,dt))
  if (frames.size>90) for (const id of frames.keys()) if (typeof id==='number' && !wild.has(id)) dropFrame(id)
  mounts.step(t,dt,who,placed,index,z=>regions.get(z)?.map?.rows)
  // Followers and dust only for players in regions being drawn. The scene (obstacles, escorts)
  // comes from the state of a seat in the same region.
  who.forEach(({p,s},i)=>{
    const R=regions.get(p.region)
    if(!used.has(R)) { companions.delete('f'+i); companions.delete('escort'+i); return }
    const scene=(list.findLast(q=>q.s.players[q.me].region===p.region)?.s || s).scene
    const [a,b]=placed[i]
    // While riding, the follower is put away and escorts wait on the shore.
    if(mounts.leftBehind(i,p,companions)) return
    const lure=scene.trip?.school?.lure, part=egg.actorOf({scene},i) || pawOf(scene,i,p.lead), led=part ? egg.lead(companions.get('f'+i),part,placed[i],dt) : lure?.[0]===i && school.lure(companions.get('f'+i),lure,placed[i],dt)
    // The one that played left on an errand: the next in line comes out at its trainer, not over there.
    if(!led && egg.replaced(companions.get('f'+i),p.lead)) companions.delete('f'+i)
    const own=companions.get('f'+i), wild=art.imgs[ids[p.lead]+'Idle']?.bounds
    if(own) own.wide=wild ? Math.max(0,wild.width*partnerSize(wild)*(p.scale||1)/2-14) : 0
    const busy=!led && !stands(scene,i,R) && partnerAside(R,scene,who,i,dt)
    const apart=!led && !busy && partnersPart(scene,who,i,R,dt)
    if(led || busy || apart) companions.set('f'+i,led || busy || apart)
    else {
      trailCompanion(R,'f'+i,a,b,p.face,i?18:-18,dt,scene)
      const friend=who[1-i]?.p.region===p.region ? placed[1-i] : null
      companions.set('f'+i,egg.notice({scene,players:{[i]:p}},i,companions.get('f'+i),placed[i],friend,R.map.rows,dt))
    }
    // Escort: behind the player it follows, on the other side (at most one per player).
    const trip=scene.trip
    const escort=(trip?.escorts || (trip?.escort ? [trip.escort] : [])).find(e=>e && e[1]===i)
    const calls=ranchHerder(trip,companions.get('escort'+i),placed[i],dt)
    if(calls) companions.set('escort'+i,calls)
    else if(escortDrawn(escort)) trailCompanion(R,'escort'+i,a,b,p.face,i?-25:25,dt,scene,escort[3])
    else companions.delete('escort'+i)
    // No dust while separated: both cameras share the particles, which would give the partner's
    // steps away.
    if(p.moving && !R.indoor && !p.ride && !p.sneak && !trip?.apart && t-stepAt[i]>.26){
      stepAt[i]=t
      fx.tag(R.z)
      fx.dust(a,b,{dir:Math.sin(p.face*Math.PI/4)<0?0:Math.PI})
    }
  })
  egg.step(list,dt)
  // Shaken trees drop leaves once per tree and shake in each region, however many cameras see it.
  for(const R of used) {
    const now=new Set()
    for(const {s,me} of list) if(regions.get(s.players[me].region)===R) for(const [i,j] of s.scene.shakes) now.add(i+','+j)
    for(const k of now) if(!R.shaken.has(k)) {
      const [i,j]=k.split(',').map(Number), kind=R.map.rows[j]?.[i]
      // Only trees and standing rocks that are drawn drop leaves (same condition as drawing them):
      // lava and rock drawn as cliff can also be in shakes.
      if(R.indoor || !(kind==='T' || (kind==='R' && R.model && drawsBoulder(R.model,i,j)))) continue
      fx.tag(R.z)
      fx.leaves(i*tile+12,j*tile+21-40,8)
    }
    R.shaken=now
  }
  effects=effects.filter(f=>t-f.start<2)
  fx.update(dt)
  // Budget for terrain steps and sprites in this frame, shared by all cameras: always one, then
  // more while less than 6 ms are spent, at most 6.
  frameStart=performance.now()
  built=0
}
// Where somebody is drawn who sits: on the bench or swing (map_detail.js), gliding there and back.
const seatOf=(s,i,a,b,t)=>s.players[i].ride || s.scene.trip?.town?.rides?.[i] ? null : detail.sit(bond.bondOf(s)?.eat?{[i]:bond.mealSeat(s,i)}:s.scene.rest,i,a,b,t)
// The same for whoever has their hands on a thing of the map (`work` in PLAY).
const workOf=(s,i,a,b,t)=>s.players[i].ride || s.players[i].moving || s.scene.trip?.town?.rides?.[i] ? null : detail.busy(s.scene.play,i,a,b,t)
// Both trainers as rectangles on the screen of each seat, in widths of the view; null: not to be seen.
const standing=[null,null]
export const standingIn=seat=>standing[seat]
// The same for this page, whoever draws it.
export const standingNow=me=>hostStanding || (view ? standing[me] : null)
// The line between the halves, by whoever puts the second one on the screen, after that.
const seam={shown:0,ux:1,uy:0,off:0}
// Whether the two stand too far apart for one picture; and whether both cameras showed the same in the last frame.
let parting=false
export const partedHalves=()=>parting
// Whether one sees it: the pictures begin to part long before the line between them shows, and somebody who stops there
// has one picture before them (couch_sides.js).
const SEEN=20 // world pixels between the two pictures
let gapOfHalves=0
export const seenApart=()=>parting && gapOfHalves>=SEEN
const alike={t:-1,now:false,before:false}
export const seamOver=(c,w,h)=>drawSeam(c,w,h,seam.ux,seam.uy,seam.shown,seam.off)
// Draws one camera; call frame first. c is scaled, with its origin at the camera's upper left; w x
// h is the camera's size in world pixels. Without cam: a single seat, or couch play with two iframe
// layers (uses couch from couchCamera). With cam: several cameras on one page, and couch is
// ignored.
// - center [x,y]: centre in world pixels, default the player
// - split: merged view; splitCamera centres it from both interpolated positions (or cam.pts by
//   seat)
// - clip: true draws only this half of a merged view; or a polygon
// - defer: true returns the clip polygon (or null) instead of clipping, so that the caller clips
//   once when blitting
// - tags / prompts / focus: 1P/2P tags, key hints overhead and action outlines by seat, as in
//   couchCamera
// - target: the wild creature selected by this seat (default: field.js)
// - targets / talkers: in a merged view the selected creatures of both seats, and by seat what is said
//   to each (as in talks)
// - controls: (view) => rectangles of the seats' buttons on this picture, in the world
// - talkBoxes: the same for the dialogue boxes; windows: for what is open for one player, [{ seat, rect }]
// - right: the seat whose panels are on the right (world/split_view.js)
export function drawView(c,s,me,w,h,t,cam) {
  seam.shown=0
  const {sprite,hero,oval,line,rect,rnd} = art
  const co=cam||couch, target=cam ? cam.target??null : hooks.target()
  // Draw the region this seat is in, or only a background until it is ready.
  const R=regions.get(s.players[me].region)
  // A room that is not painted yet is lacking like missing ground: dark until it is there, or for as
  // long as anybody waits (arrival.js); then it is finished at once.
  const unpainted=ready(R,me) && R.unpainted && !R.shown
  if(unpainted) open=false
  if(!ready(R,me) || unpainted && curtain(me,R,arrivedAt(me,sharing(R,s,me,cam)),jumps[me],true,t)===1) {
    if(!cam && couch?.top) return c.clearRect(0,0,w,h)
    c.save()
    let poly=null
    if(Array.isArray(cam?.clip)) poly=cam.clip
    else if(cam?.clip && placed[me] && placed[1-me]) {
      const k=splitCamera((cam.pts||eyes)[me],(cam.pts||eyes)[1-me],w,h)
      poly=halfPlane(w,h,-k.ux,-k.uy)
    }
    if(poly && !cam.defer) clipTo(c,poly)
    rect(0,0,w,h,'#132b33')
    c.restore()
    return poly
  }
  if(!R.shown) show(R,s.players[me].pos)
  const lacked=gapsNow()
  R.seen=Math.max(R.seen,frameNo)
  // From here on region / map / indoor / width / height / model are this Region's and shadow those
  // of the current seat.
  const {z:region,map,indoor,width,height,model}=R
  const rides=s.scene.trip?.lakeRides||[]
  markFaces(s)
  // Positions come interpolated from frame. If this state's region differs from the one frame used
  // (an older state, the player has just passed a door), or frame does not know the player, use the
  // state as it is instead of coordinates from another region. Followers are drawn only when
  // regions match.
  const fresh=s.players.map((p,i)=>!!placed[i] && placedIn[i]===p.region)
  const pos=s.players.map((p,i)=>fresh[i] ? placed[i] : rides[i]?[rides[i][0]+(rides[i][2]-rides[i][0])*rides[i][4],rides[i][1]+(rides[i][3]-rides[i][1])*rides[i][4]]:p.pos)
  const looks=pos.map((p,i)=>fresh[i] ? eyes[i] : p)
  // Whoever has their hands on something on the meadow gets room from a friend standing there.
  if(index.regionIds?.[region]==='windmill_meadow') {
    const here=pos.map((p,i)=>!!p && fresh[i] && s.players[i].region===region)
    pos.splice(0,2,...meadow.room(s,pos.slice(),here,i=>detail.placeOf(s.scene.play,s.scene.rest,i),map.rows,t))
  }
  const talks=(co?.talks||[hooks.talk?.()]).filter(Boolean)
  // One picture for both trainers, in halves or whole: whatever reacts to a trainer reacts alike in it.
  const joined=!!(cam ? cam.split : couch?.pts) && s.players[1-me]?.region===region && !!pos[1-me]
  watch(pos.map((p,i)=>s.players[i].region===region ? p : null),me,{
    joined,zone:region,t,speakers:[0,1].map(i=>co?.talkers?.[i] ? speakersSeen([co.talkers[i]])[0] : null)})
  // A camera that a story leads shows what it wants to show; nothing lifts it for a dialogue.
  // turned: it has at least begun to move away from the trainers, or is not quite back.
  let led=false, turned=false, whole=false
  // left: by seat, how far a camera has gone away from its trainer to somebody who calls only them, 0-1.
  const left=[0,0]
  // lone: in two halves, how far beside each other the two are, 0-1; null in one picture.
  let lone=null
  // Tide Town's scenes follow the line on screen, so the dialogue is known before the camera.
  bay.listen(talks,t,pos.map((p,i)=>s.players[i].region===region?p:null))
  tide.begin(s.scene.trip,talks,pos.map((p,i)=>s.players[i].region===region?p:null),t)
  // A story that names its cast leaves the camera to it (staged.js).
  const stages=[0,1].map(i=>s.players[i]?.region!==region ? null : (co?.stages ? co.stages[i] : i===me && s.scene.trip?.stage) || null), staged=stages.some(Boolean)
  const lead=(k,u,v,aside=false)=>{
    if(staged)return [u,v]
    const to=([a,b,on,off])=>{ turned||=a!==u||b!==v; u=a; v=b; led||=!!on; if(off)left[k]=off }
    if(!indoor)to(tide.camera(k,u,v,t,joined))
    if(!indoor)to(bay.camera(s.scene.trip,k,u,v,t,joined,h))
    if(!indoor)to(north.camera(s.scene.trip,k,co?[k,1-k].filter(i=>pos[i]&&s.players[i].region===region).map(i=>pos[i]):[pos[k]],u,v,w,h,t))
    if(!indoor)to(meadow.camera(s.scene.trip,k,u,v,w,h,t,pos.filter((p,i)=>p && s.players[i].region===region && (i===k || split && lone===null || Math.hypot(p[0]-u,p[1]-v)<h/2)),lone===null?null:[...pos[k],lone]))
    if(!indoor && aside)to(asideCamera(s.scene.trip,k,u,v,t))
    if(!indoor)to(ranchCamera(s.scene.trip,k,u,v,pos[k],t,whole,split && !whole))
    if(!indoor)to(lakeCamera(s.scene.trip,k,u,v,t))
    // Somebody looks at something far away: the picture moves there with them.
    if(!indoor)to(detail.gaze(s.scene.play,k,u,v,t,whole))
    return [u,v]
  }
  // The canvas has 2 pixels per world pixel, so round the camera to half pixels for smoother
  // scrolling.
  const snap=v=>Math.round(v*2)/2
  // The buttons and cards of the page as rectangles on a view.
  const controls=v=>[...(cam ? cam.controls?.(v)||[] : hooks.edgeRoom(v)?.fixed||[])]
  // A gym has a high wall above its plan (rooms/shell.js: head), the roof of the tower the sky; the camera may look up there,
  // and does so the nearer somebody is to the stage below it.
  const head=!indoor ? 0 : R.room ? rooms.headOf(R.room) : roomAbove(index.regionIds?.[region]), raise=v=>v-head*.95*clamp((250-v)/170,0,1)
  const inside=(u,v)=>[clamp(u-w/2,0,Math.max(0,width-w)),clamp(raise(v)-h/2,-head,Math.max(-head,height-h))]
  // The upper left corner of a camera kept on the map; low: how far it may go beyond the lower edge.
  const corner=(u,v,low=0)=>[indoor && (width<=264 || width<=w)?snap((width-w)/2):snap(clamp(u,0,width-w)),
    indoor && (height+head<=240 || height+head<=h)?snap((height+head-h)/2+low)-head:snap(clamp(v+head,0,height+head-h+low))-head]
  const screen={x:0,y:0,w,h}, layered=!cam && !!couch?.pts // the two layers of the older couch picture each know only their own box
  const boxes=()=>led || !talks.length || layered ? [] : cam ? cam.talkBoxes?.(screen)||[] : hooks.edgeRoom(screen)?.talk||[]
  const split=!!pos[1-me] && !cam?.center && !Array.isArray(cam?.clip) && !!(cam ? cam.split : layered && !indoor)
  let x, y, half=null, cut=null, clip=Array.isArray(cam?.clip) ? cam.clip : null, apart=0, low=0, other=null, things=[[],[]]
  // Where somebody is drawn: on their seat, and higher on a mount (world/split_view.js).
  const stand=pos.map((p,i)=>{
    const chair=fresh[i] && !indoor && seatOf(s,i,...p,t), work=!chair && fresh[i] && !indoor && workOf(s,i,...p,t), on=chair||work
    return {at:on?[on.x,on.y]:p,up:mounts.lift(s.players[i],i)+meadow.jumpRoom(s,i,t),wide:chair?.pose==='swing'?16:0}
  })
  if(!split) { parting=true; gapOfHalves=SEEN } // in different places or in a battle: coming back is no parting (couch_sides.js)
  draws(split?'split':indoor?'room'+me:String(me),region,t)
  if(split) {
    // Each half of the screen has its own camera; together or apart: world/camera.js.
    const P=cam?.pts||couch?.pts||looks, hall=!!head, points=hall||R.gym?gather(P,w,h):P
    const cams=[0,1].map(i=>splitCamera(points[i],points[1-i],w,h))
    // One picture turns away for both or not at all; two halves that have parted each follow their own.
    const usual=halves(points,w,h,inside)
    whole=!usual[me].half
    // While Snorlax wakes up before both they share one picture (farther).
    const one=index.regionIds?.[region]==='windmill_meadow' && cam?.split ? meadow.onePicture() : null
    whole||=one?.k===1; led||=!!one?.led
    if(cams[me].apart>0 && one?.k!==1 && s.players[1-me].region===region) lone=Math.abs(looks[0][0]-looks[1][0])/(Math.hypot(looks[0][0]-looks[1][0],looks[0][1]-looks[1][1])||1)
    parting=!whole; gapOfHalves=Math.hypot(usual[0].at[0]-usual[1].at[0],usual[0].at[1]-usual[1].at[1])
    const centres=cams.map((k,i)=>{ const c=lead(i,k.cx,k.cy); return one?meadow.lookFrom(c,i,pos,w,h):c })
    // One picture has one camera: whatever a story wants of each of them, it stays whole until they part.
    if(alike.t!==t) { alike.before=alike.now && t-alike.t<1; alike.t=t }
    if(whole && !one && alike.before) centres[1]=centres[0]
    alike.now=whole && Math.hypot(centres[0][0]-centres[1][0],centres[0][1]-centres[1][1])<1 // as near as makes no difference
    const natural=halves(points,w,h,inside,centres)
    const parts=hall?lookUp(natural,P,44):natural
    apart=one?.k===1?Math.min(0,cams[me].apart):cams[me].apart
    const talkers=led?[]:[0,1].map(i=>co?.talkers?.[i] ? speakersSeen([co.talkers[i]])[0] : null)
    const lamb=i=>{ const q=talkSubject(s.scene.trip,co?.talkers?.[i]?.spot); return q ? [{box:[q[0]-18,q[1]-28,q[0]+18,q[1]+4]}] : [] }
    // A story leads the cameras: then only what it shows counts.
    things=led?indoor||lone===null?[[],[]]:meadow.faceBoxes(s.scene.trip,pos.map((p,i)=>s.players[i].region===region?p:null),t):shareOut([0,1].map(i=>[...subjectsOf(co?.talkers?.[i]),...lamb(i),
      ...handled(s.scene,i,{focus:co?.focus?.[i],at:stand[i].at,look:look(region),map:index.regionIds?.[region],room:R.room,rows:map.rows,
        thrown:effects.filter(f=>f.seat===i && (f.z==null || f.z===region)).map(f=>f.event)})]),stand.map(q=>q.at)).map((list,i)=>[...castOf(stages[i]),...list])
    // The line stays where it was while one of them looks at somebody far away.
    const people=stand.map((q,i)=>left[i] ? {...q,at:q.at.map((v,n)=>v+(natural[i].at[n]-usual[i].at[n])*left[i])} : q)
    const V=arrange({t,things,w,h,parts,people,corner,controls:indoor||led||one?[]:controls(screen),boxes:one?[]:boxes(),windows:led?[]:cam?.windows?.(screen)||[],
      oneTalk:!led && (!!cam?.oneTalk || !!stages[0]?.both && !!stages[1]?.both),speakers:talkers.some(Boolean)?talkers:[speakersSeen(talks)[0]],right:cam?.right??null,can:!led && !!cam && !(indoor && wholeRoom(region)),
      // The village of the valley shows its past while they stand somewhere else.
      bodies:P.every((p,i)=>Math.hypot(p[0]-stand[i].at[0],p[1]-stand[i].at[1])<60)})
    ;[x,y]=V.at[me].map(snap)
    if(V.half) { half=V.half[me]; const [u,v]=V.at[1-me].map(snap); other={view:{x:u,y:v,w,h},half:V.half[1-me]} }
    if(cam?.clip===true || layered && couch.top) {
      const own=half||halfPlane(w,h,-V.u[0]*(me?-1:1),-V.u[1]*(me?-1:1))
      if(cam) clip=own; else cut=own
      Object.assign(seam,{shown:V.shown,ux:V.u[0],uy:V.u[1],off:V.off})
    }
    low=Math.max(0,y+h-height)
  } else {
    let [cx,cy]=cam?.center||lead(me,looks[me][0],looks[me][1]+h*.02,!layered)
    const [px,py]=indoor?corner(cx-w/2,raise(cy)-h/2):inside(cx,cy), on=([a,b])=>[a-px,b-py]
    // For a dialogue the camera also makes room for the friend beside this player and for whoever
    // speaks. The friend counts only in the same dialogue, or the picture would move whenever they
    // walk by.
    const near=q=>q && q[0]>0 && q[0]<w && q[1]>0 && q[1]<h+44 ? q : null
    const people=pos.filter((_,i)=>i===me || s.scene.trip?.point?.along && s.players[i]?.region===region).map(on).filter(near)
    // And what the talk is about, when it lies where the box would be.
    const lies=talks.map(o=>talkSubject(s.scene.trip,o.spot)).find(Boolean)
    if(lies && near(on(lies)))people.push(on(lies))
    const [mx,my]=shift(indoor?'room'+me:me,t,w,h,indoor?[]:[on(pos[me])],indoor?[]:controls(screen),{boxes:boxes(),people,speaker:speakersSeen(talks).map(on).find(near)})
    low=Math.max(0,-my)
    ;[x,y]=indoor?corner(px,py+low,low):corner(px-mx,py-my,low)
    if(!layered) {
      const to=hold(me,t,{stage:stages[me],from:[x,y],people:[pos[me],...pos.filter((_,i)=>i!==me && stages[me]?.both && s.players[i]?.region===region)],boxes:boxes(),corner,w,h})
      if(to[1]!==y)low=Math.max(low,to[1]+h-height)
      ;[x,y]=to
    }
  }
  // The ground trembles a little when something heavy falls or snores.
  if(!indoor) {
    // An upright half may look past the edge of the map (split_view.js): only the trembling is kept on it.
    const tremble=(u,v)=>{ const by=meadow.shake(s.scene.trip,u+w/2,v+h/2,t); return by?[u,corner(u,v+by,low)[1]]:[u,v] }
    ;[x,y]=tremble(x,y)
    if(other)[other.view.x,other.view.y]=tremble(other.view.x,other.view.y)
  }
  view=R.view=views[me]={x,y,w,h}
  const hints=[null,null], behind=[], figures=[]
  if(!cam)hostTaken=hostStanding=null
  // Where both are to be seen on this screen, for the page (field/see_through.js).
  standing[me]=stand.map((q,i)=>{
    if(s.players[i].region!==region || i!==me && s.players[me].apart) return null
    const from=other && i!==me ? other.view : view
    return bodyAt([q.at[0]-from.x,q.at[1]-from.y],q).map(v=>v/w)
  })
  // And whom or what they are busy with.
  things.forEach((list,i)=>{ const from=other && i!==me ? other.view : view; for(const {box:[a,b,g,d]} of list) standing[me].push([a-from.x,b-from.y,g-from.x,d-from.y].map(v=>v/w)) })
  labels.begin(me,split?'both':me,view,t,controls(view),half,other)
  beginTop(c)
  const pixels=side*tile
  if(cut){
    c.clearRect(0,0,w,h)
    c.save()
    clipTo(c,cut)
  }
  if(clip && !cam.defer){
    c.save()
    clipTo(c,clip)
  }
  c.save()
  if(indoor) rect(0,0,w,h,'#122631')
  c.translate(-x,-y)
  const budget=()=>built===0 || (built<6 && performance.now()-frameStart<6) ? (built++,true) : (gap(),false)
  if(indoor) { c.drawImage(R.roomImage,0,0); gyms.ground(art,c,R,s.scene,view,t) }
  else for (let j=Math.max(0,Math.floor(y/pixels));j<Math.min(height,y+h)/pixels;j++)
    for (let i=Math.max(0,Math.floor(x/pixels));i<Math.min(width,x+w)/pixels;i++) {
      // Draw only a few chunks per frame within the budget, spread over a dozen frames; an arrival is
      // dark until then (world/arrival.js). Whoever runs faster than they come sees the rough ground.
      const img=R.chunks.get(i+','+j) || (bakery() ? askChunk(R,i,j) : budget() ? chunkStep(R,i,j) : null)
      if(img) c.drawImage(img,i*pixels,j*pixels)
      else { gap(); c.imageSmoothingEnabled=true; c.drawImage(coarse(R),i*side,j*side,side,side,i*pixels,j*pixels,pixels,pixels); c.imageSmoothingEnabled=false }
    }
  const objects=[], tour=s.scene.trip?.town, layers=indoor?null:layersOf(R), hidden=coverings(view,t), front=hidden.front
  for(const {x:u,y:v,face,look:trainer,form} of R.gymAudience){
    if(u<x-28||u>x+w+28||v<y-12||v>y+h+36)continue
    objects.push([v,()=>{
      if(form)sprite('wild_'+form,u,v,face,'Idle',.63,t*.55+u*.01,false,true)
      else hero(trainer,u,v,face,null,.73)
    }])
  }
  for(const {x:u,y:v,target,direction,first,second,trainer,phase} of R.gymPractice){
    if(u<x-48||u>x+w+48||v<y-12||v>y+h+36)continue
    const beat=(t*.68+phase)%1
    const lunge=(start)=>Math.max(0,1-Math.abs(beat-start)/.12)
    objects.push([v,()=>{
      const step=lunge(.35), reply=lunge(.77)
      const face=direction>0?6:2
      const trainee=(form,x,y,facing,time)=>{
        const id='wild_'+form, bounds=art.imgs[id+'Idle']?.bounds
        if(bounds)sprite(id,x,y,facing,'Idle',Math.min(.74,23/Math.max(bounds.width,bounds.height)),time,false,true)
      }
      if(target)hero(trainer,u-26*direction,v+3,face,null,.72)
      trainee(first,u+direction*((target?-5:-18)+(target?20:14)*step),v+3-4*step,face,t*.7+phase)
      if(!target)trainee(second,u+18-14*reply,v+3-4*reply,2,t*.7+phase+.5)
      if(step>.86||(!target&&reply>.86)){
        const hit=u+(target?23*direction:0), high=v-(target?12:7)
        line(hit-4,high,hit+4,high,'#ffe7a6',1)
        line(hit,high-4,hit,high+4,'#ffe7a6',1)
      }
    }])
  }
  for(const npc of s.scene.gymStaff||[]){
    const [u,v]=npc.pos
    const face=faceTo(u,v)
    objects.push([v,()=>{
      hero(art.dressed(...[npc.look].flat()),u,v,face,npc.approach?t*8:null,.95)
      if(npc.approach) onTop(c,()=>{
        c.save()
        c.fillStyle='#ffe99c'
        c.font='bold 12px system-ui'
        c.textAlign='center'
        c.fillText(tr('挑战！'),u,v-33)
        c.restore()
      })
    }])
  }
  const ownTrees=MAPS[index.regionIds?.[region]]?.trees
  const add=(i,j,kind)=>{
    const u=i*tile+12,v=j*tile+21
    const z=region, n=kind.length>1 ? map.gates.find(g=>g.x===i && g.y===j+1)?.to : kind==='T' && ownTrees ? ownTrees.pick(map.rows,i,j) : Math.floor(rnd(i*99+j)*4)
    const own=detail.house(kind), hides=coverOf(R,kind,n)
    if(hides) front(v,hides[0],u+hides[1],v+hides[2],hides[3],hides[4])
    objects.push([v,()=>{
      const shake=s.scene.shakes.some(([a,b])=>a===i&&b===j)
      // New tree and rock sprites share this frame's budget; those not reached are skipped (mostly
      // still under the fade).
      const key=kind+'-'+z+'-'+n
      if(own) detail.drawHouse({art,c,t,region,minutes:s.scene.minutes??720,dark:clamp((Math.abs((s.scene.minutes??720)/60-12)-5)/2,0,1),wet:env.wet,people:pos.filter((_,k)=>s.players[k].region===region)},kind,u,v)
      else if(town.ours(kind)) town.drawBuilding(art,c,kind,u,v,town.clock(s.scene.trip,t),lateHour,ids)
      else if(R.props.has(key) || budget()) c.drawImage(prop(R,kind,n),u-72+(shake?Math.sin(t*48)*3:0),v-128,144,140)
      if(kind==='city_gym'||kind.startsWith('gym_')) { gyms.breathe(art,c,kind,u,v,t); if(!gyms.drawsSpot(kind.slice(4))) gymSign(c,u-48,v-28) } // redone gyms have their own sign
      if(shake) for(let k=0;k<5;k++) oval(u+Math.sin(k*73+t*4)*17,v-32+((t*46+k*19)%32),2,1,'#fff095')
      if (kind==='mill') {
        c.save()
        c.translate(u,v-57)
        c.rotate(t*.58)
        for (let k=0;k<4;k++) {
          c.rotate(Math.PI/2)
          rect(-1,0,3,42,'#553736')
          rect(1,10,8,31,'#ffe6ae')
          for(let r=10;r<43;r+=6) rect(1,r,8,1,'#ae743c')
        }
        c.restore()
      }
      c.globalAlpha=1
    }])
  }
  const lava=!indoor && look(region).lava
  // Weather of this camera, changing gradually. Fog while separated and other scenes that control
  // the sky keep it plain.
  const trip=s.scene.trip
  // In Red Rock Valley's old village it is always evening: the nearer the camera, the more the sky
  // turns to evening and the weaker rain and fog.
  const dusk=!indoor&&MAPS[index.regionIds?.[region]]?.sky?.(trip,[x+w/2,y+h/2],t)||valley.mood(map,trip,[x+w/2,y+h/2])
  const env=weather.sense(joined?0:me,{sky:trip?.sky||'',brief:!!trip?.lakeRain,look:look(region),indoor,minutes:s.scene.minutes,quiet:trip?.fog===2,strength:1-dusk.k,
    near:!!trip?.spots?.some(q=>q.id==='raikou')},t)
  const clockNow=s.scene.minutes??720, lateHour=clockNow<360 || clockNow>=1056
  setMinutes(clockNow)
  if(!indoor) for (let j=Math.max(0,Math.floor(y/tile)-1);j<Math.min(map.rows.length,(y+h+56)/tile);j++)
    for (let i=Math.max(0,Math.floor(x/tile)-1);i<Math.min(map.rows[0].length,(x+w+24)/tile);i++) {
      const kind=map.rows[j][i]
      // Rock enclosed on all sides is already cliff terrain and gets no boulder; all other rock
      // does.
      if(kind==='T'||(kind==='R' && model && drawsBoulder(model,i,j))) add(i,j,kind)
      // Foam along the drawn shore, which here and there reaches into a land cell.
      const foam=R.waterFx?.at?.[j*map.rows[0].length+i]??-1
      if(foam>=0) {
        const g=(Math.floor(t*3.2+(i+j)*.35))%FOAM_FRAMES
        c.drawImage(R.waterFx.foam,foam%FOAM_COLUMNS*tile,((foam/FOAM_COLUMNS|0)*FOAM_FRAMES+g)*tile,tile,tile,i*tile,j*tile,tile,tile)
      }
      if(kind==='~' && R.waterFx) {
        // Glints: one per tile with staggered phases.
        const h=hash3(i,j,77), u=i*tile, v=j*tile
        const f=(Math.floor(t*5+h*SHIMMER_FRAMES))%SHIMMER_FRAMES
        c.drawImage(R.waterFx.shimmer,(h*VARIANTS|0)*tile,f*tile,tile,tile,u,v,tile,tile)
        if(lava && h<.12 && Math.sin(t*1.8+i*5+j*3)>.6) art.glow(u+12,v+12,14,'#ffac3d66')
      }
    }
  // Maple Bridge's paving, rails and bridge decks cover terrain and water.
  if(!indoor) town.ground(art,c,R,view)
  for (const [i,j,k] of map.buildings) if(k==='school') {
      const hides=coverOf(R,k)
      if(hides) front(j*tile+21,hides[0],i*tile+12+hides[1],j*tile+21+hides[2],hides[3],hides[4])
      school.building(art,c,objects,i,j,s.scene.trip,view,t)
    }
    else if(k!=='bay_hut' && Math.abs(i*tile-x-w/2)<w/2+Math.max(110,detail.house(k)?.paint[2]||0) &&
      Math.abs(j*tile-y-h/2)<h/2+Math.max(TALL[k]||detail.house(k)?210:140,detail.house(k)?.paint[3]||0)) add(i,j,k) // as far as its picture reaches: the wreck is 11 cells long
  // The low sun: long shadows below everything that stands, and at the feet of everyone.
  const sun=moodAt(clockNow,lowSun,{sky:dusk.sky,clear:env.fair,rain:env.wet,look:look(region),indoor})
  // The light on the water comes before everything that swims, sails or stands above it.
  const light={own:!!R.room,minutes:s.scene.minutes,rain:env.wet,clear:env.fair,indoor,t,sky:dusk.sky,look:look(region),layers,slot:me,fixed:R.lights,lights:[...town.lights(R,s.scene.trip,view,t)]}
  fx.lighting.water(c,view,light)
  if(!indoor) groundShadows(c,R,view,sun)
  const rim=rimOf(sun) // 0 indoors; creatures in the water stand out by the light of the moon
  art.sunlight(sun.shade,sun.morning?-1:1,dusk.long)
  if (indoor) {
    const home=index.regionIds?.[region], townHouse=R.room ? rooms.draw(art,c,objects,{id:R.room,map,scene:s.scene,env,t,people:pos.filter((_,i)=>s.players[i].region===region),pets:[0,1].map(i=>s.players[i]?.region===region && companions.get('f'+i)?.pos).filter(Boolean),others:[...s.scene.people||[],...[s.scene.keeper,s.scene.leaving].filter(Boolean)].map(q=>[q[3]*24+12,q[4]*24+12])}) : drawHome(art,c,objects,home,region,s,pos,t,ids,view) || drawTownRoom(art,c,objects,home,s,pos,t,ids)
    weather.panes(c,windowPanes(region-index.zones.length,index.regionIds?.[region],map.gym||map.hall||townHouse),env)
    if(!map.plan && !townHouse) workshop(art,map.furniture,t)
    if(!map.gym && !map.plan && !map.hall && !townHouse) {
      art.glow(132,49,14+Math.sin(t*4)*4,'#ffe67c95')
    }
  } else {
    north.under(art,c,s.scene.trip,view,t,pos.filter((p,i)=>p&&s.players[i].region===region))
    weather.ground(c,map,look(region),view,env,{low:fx.quality==='low'})
    decorations(art,look(region),t,x,y,w,h,map.fences,env,north.blow(s.scene.trip))
    wind.draw(c,map.rows,look(region),view,env,t,fx.quality==='low',detail.gustOf(index.regionIds?.[region]))
    fixtures(art,objects,look(region).scenery,view,t)
    // The host page has no field.js: decide from this seat's state whether a door is open (same
    // rule as gateShown there).
    const shown=cam ? i=>!s.scene.openGates || s.scene.openGates.includes(i) : hooks.gateShown
    if(look(region).things) {
      const hour=(s.scene.minutes??720)/60, play=s.scene.play||[]
      detail.things({art,c,objects,view,t,look:look(region),region,front,keep:labels.keepFree,id:index.regionIds?.[region],rows:map.rows,rest:s.scene.rest||[],ball:s.scene.beachBall,
        people:pos.filter((_,i)=>s.players[i].region===region), trainers:pos.map((p,i)=>s.players[i].region===region?p:null),
        // Where they are drawn, and whether they work there (`work` in PLAY).
        feet:pos.map((p,i)=>{ const at=p && s.players[i].region===region && fresh[i] && !s.players[i].moving && detail.busy(play,i,...p,t); return at?[at.x,at.y,true]:p }).filter((_,i)=>s.players[i].region===region),
        // Everybody on foot as [x, y, how to draw them alone], for a map that shows who is behind something.
        figures, wet:env.snow?0:env.wet, trip:s.scene.trip, shine:light.lights, shut:map.gates.filter((_,i)=>!shown(i)), row:id=>play.find(p=>p.id===id), minutes:s.scene.minutes??720, dark:clamp((Math.abs(hour-12)-5)/2,0,1),
        wild:(form,u,v,face,anim,scale,phase)=>sprite(ids[form],u,v,face,art.imgs[ids[form]+anim]?anim:'Idle',scale,phase,false,true)})
    }
    for(const [i,g] of map.gates.entries()) if(g.ferry&&shown(i)&&!detail.ownFerry(index.regionIds?.[region])) ferryBoat(art,g,t)
    for(const i of s.scene.roadworks||[]) roadworks(c,objects,map.gates[i],t)
  }
  if(!indoor) roomAhead(map,pos[me],s.scene.minutes,env)
  // The names over doors and at exits, and the marker on the way to the goal.
  const alone=bare(s.scene.trip,me), mute=hushed(s.scene.trip)||!!s.scene.trip?.misty?.dream
  const nameOf=z=>index.zones[z]||index.rooms[z-index.zones.length]||''
  boards.draw(art,c,objects,{map,region,view,t,goal:mute?null:s.scene.goal,mute,nameOf,
    people:pos.filter((p,i)=>p&&s.players[i].region===region),big:document.documentElement.classList.contains('big-text'),
    shown:i=>!s.scene.openGates || s.scene.openGates.includes(i)})
  // With several cameras each seat has its marker; a single seat draws only the one in its current
  // region.
  for(const mk of cam ? (joined?[0,1]:[me]).map(i=>marks.get(i)) : [R===cur && marker])
    if(mk && (!cam || mk[3]===region) && t-mk[2]<.5) oval(mk[0],mk[1],6,3,'#fff1abbb')
  const worn=s.players.map(p=>art.dressed(p.look,p.outfit,p.accessories))
  const decks=indoor?[]:mounts.deckCopies(c,index,region,map.rows,s,pos)
  if(!indoor)mounts.drawWater(art,c,index,region,map.rows,view,t,s)
  if(!indoor)swimmers.draw(art,c,index.swimmers,s.scene.trip?.swim,view,t,ids,rim)
  // Rooms have investigation spots too. While someone speaks, note where people at story spots are
  // drawn, to put the exclamation mark on the speaker at the end (talk.js).
  const cast=talks.length?watchCast(art,talks):null
  // A player or resident who has just started speaking hops twice.
  const talkHop=test=>Math.max(0,...talks.filter(test).map(o=>speakerHop(o.since)))
  school.draw(cast?.art||art,c,objects,s,me,view,pos,t,ids,indoor,!indoor && !!(cam?cam.split:couch?.pts))
  meadow.draw(cast?.art||art,c,objects,s.scene.trip,view,pos,t,front)
  if(s.scene.trip)life.landmarks(cast?.art||art,c,objects,s.scene.trip,view,pos[me],t,ids,s.players,front)
  // The fishing village in Shipwreck Bay (bay.js): houses, fire, Gyarados, the little Magikarp and
  // villagers.
  const people=pos.filter((_,i)=>s.players[i].region===region)
  const bayNow=s.scene.trip?.bay ? bay.stage(cast?.art||art,c,objects,s.scene.trip,view,people,t,undefined,front) : null
  const here=pos.map((p,i)=>s.players[i].region===region ? p : [-1e4,-1e4])
  if(map.village)valley.draw(cast?.art||art,c,objects,s.scene.trip,map,view,here,t,ids)
  const words=gyms.draw(art,cast?.art||art,c,objects,R,s,view,pos,t,ids)
  if(!indoor)fieldSigns(art,objects,index.signs,region,s.scene.signs,view,t,MAPS[index.regionIds?.[region]]?.stone,c)
  if(!indoor) town.draw(art,c,objects,R,s,s.scene.trip,view,pos,t,ids)
  if(!indoor) skills.draw(art,c,objects,s.scene,view,t,ids)
  for (const m of s.scene.wild) {
    const [id,key,a,b,face,walk,,rate,down,reason,,,mine,size,shiny,,emote,hooked]=m
    if(a<x-30||a>x+w+30||b<y-12||b>y+h+36) continue
    const [u,v]=wildAt.get(id)||[a,b]
    if(m[19] && !down){
      // In the water: a shadow from afar that surfaces when near.
      const near=Math.min(...pos.filter((_,i)=>s.players[i].region===region).map(q=>Math.hypot(q[0]-u,q[1]-v)))
      objects.push([v,()=>mounts.drawSwimmer(art,c,ids,m,u,v,t,hooked?0:near,s.scene.minutes<360||s.scene.minutes>=1080,dt,rim)])
      continue
    }
    const plain=down?1:egg.clearOf(s,id,u,v,dt,t)
    if(!down)figures.push([u,v,()=>sprite(ids[key],u,v,face,walk?'Walk':'Idle',.78*(size||1),t+id*.42,!!shiny)])
    objects.push([v,()=>{
      if(plain<1){ c.save(); c.globalAlpha*=plain }
      const hidden=(key==='ditto'||key==='scyther') && !down && Math.hypot(u-watcher(u,v)[0],v-watcher(u,v)[1])>90
      if(hidden){
        if(key==='ditto'){oval(u,v-5,9,8,'#817f85');oval(u-3,v-9,4,3,'#b7b0b5');rect(u+2,v-6,2,2,'#321d3c')}
        else for(let i=-2;i<=2;i++)line(u+i*3,v,u+i*4+Math.sin(t*8)*2,v-11,'#45884d',2)
      }else if(down){
        // Knocked out: lies on its side with stars circling, and a countdown ring at the feet
        // (green for your own, grey for the friend's).
        c.save()
        c.translate(u,v-4)
        c.rotate(Math.PI/2)
        sprite(ids[key],0,10,face,'Idle',.72*(size||1),0,!!shiny)
        c.restore()
        for(let k=0;k<3;k++){
          const a=t*2.6+k*2.09
          rect(u+Math.cos(a)*9-1,v-20+Math.sin(a)*3-1,3,3,'#ffe27a')
        }
        c.strokeStyle=mine?'#94ffbf':'#c9d3d6'
        c.lineWidth=2
        c.beginPath()
        c.arc(u,v+1,13,-Math.PI/2,-Math.PI/2+Math.PI*2*Math.min(1,down/20))
        c.stroke()
      }else{
        // A small hop while walking and gentle breathing while standing (fx.bob).
        const bb=fx.bob(t,id,walk)
        c.save()
        c.translate(u,v+bb.dy)
        c.scale(bb.sx,bb.sy)
        // Wild creatures are drawn slightly smaller, for a calmer map and to set them apart from
        // followers.
        sprite(ids[key],0,0,face,walk?'Walk':'Idle',.78*(size||1),t+id*.42,!!shiny)
        c.restore()
        if(shiny){art.glow(u,v-20,11,'#ffe07699');rect(u-3,v-21,7,1,'#fff8b1');rect(u,v-24,1,7,'#fff8b1')}
        // Just landed: dripping, with a wet ring at the feet.
        if(hooked){
          c.beginPath();c.ellipse(u,v+3,13,4,0,0,7);c.fillStyle='#5fc7e655';c.fill()
          for(let k=0;k<3;k++){ const d=(t*1.6+k/3)%1; rect(u-8+k*8,v-22+d*20,2,3,'#d6f6ff') }
        }
        // Temperament: heart affectionate, ? curious, ! about to attack, Zz asleep, note playful.
        if(emote && !hidden && !mute && !lostInFog(s.scene.trip,me,u,v,pos,s.players,region)) drawEmote(c,emote,u,v,t,25*(size||1)+4)
      }
      if(plain<1) c.restore()
    }])
  }
  s.players.forEach((p,i)=>{
    if(p.region!==region) return
    let [a,b]=pos[i]
    const id=ids[p.lead]
    // Size from the idle frame so changing gait never rescales a companion.
    const bounds=art.imgs[id+'Idle']?.bounds
    const size=partnerSize(bounds)
    // Followers were moved in frame and are only drawn here. People and creatures on the train are
    // drawn with its carriages (town.js); only names and key hints remain here.
    const aboard=!!tour?.rides?.[i]
    const follower=fresh[i] && !aboard && !mounts.hidesFollower(i,p) && !town.performing(s.scene.trip,i) && !detail.borrowed(s.scene,i) && !dreamRole(s.scene.trip,i) && companions.get('f'+i)
    if(follower && !(R.gym && gyms.helping(s.scene,i)) && s.scene.trip?.north?.helper?.[0]!==i) { // a follower helping with a door or rope is drawn by north.js
      const [px,py]=follower.pos, part=egg.actorOf(s,i)
      labels.partner(px,py).forEach(labels.keepFree)
      const wide=(bounds?.width||34)*size*(p.scale||1)/2, high=(bounds?.height||34)*size*(p.scale||1)
      const seen=part ? 1 : partnerShown(i,stages[i] || stages[1-i]?.both && stages[1-i],[px-wide,py-high,px+wide,py+2],pos.filter((_,k)=>s.players[k].region===region).map(([u,v])=>[u-7,v-26,u+7,v-4]),t)
      if(seen===1)figures.push([px,py,()=>sprite(id,px,py,follower.face,follower.moving?'Walk':'Idle',size*(p.scale||1),follower.moving?follower.walkPhase:follower.idlePhase,!!p.shiny,true)])
      const behind=!part && pos.some(([u,v],k)=>s.players[k].region===region && Math.abs(u-px)<16 && Math.abs(v-py)<20)
      if(seen)objects.push([behind ? -1 : py,()=>{
        c.save()
        if(behind)c.globalAlpha*=.5
        c.globalAlpha*=seen
        actions.focusRing(c,px,py+2,13,4,'#929a9a',.82)
        const pose=part && egg.stand(c,part,px,py,t,!!art.imgs[id+'Sleep']), anim=pose && art.imgs[id+pose] ? pose : follower.moving?'Walk':'Idle'
        // After the rain it shakes the water off.
        const dry=env.shake*Math.sin(t*46+i)*1.8
        if(env.shake)for(let k=0;k<4;k++)rect(px+(k-1.5)*7*(2-env.shake),py-14-Math.sin((1-env.shake)*Math.PI)*9+k%2*5,1,2,'#dff3ff')
        sprite(id,px+dry,py,part?egg.faceOf(part,t):follower.face,anim,size*(p.scale||1),anim==='Walk'?follower.walkPhase:follower.idlePhase,!!p.shiny,true)
        if(!part)bay.wear(c,s.scene.trip,i,px,py,bounds,size*(p.scale||1))
        if(p.lead==='machamp' && s.scene.trip?.north_scarf)north.knot(art,px+9,py-17,t)
        c.restore()
      }])
    }
    // Escort: behind the player it follows, on the other side (at most one per player).
    const trip=s.scene.trip
    const escort=(trip?.escorts || (trip?.escort ? [trip.escort] : [])).find(e=>e && e[1]===i)
    const companion=fresh[i] && escortDrawn(escort) && companions.get('escort'+i)
    if(companion && escort[0]==='hazefox'){
      // The Hazefox follows in its own way: it lies down at the player's feet when they stop
      // (fog_art.js).
      const fox=heel(i,companion.pos,pos[i],p.moving,t)
      objects.push([fox.y,()=>followFox(art,c,ids.hazefox,fox,trip.fox,t)])
    }else if(companion){
      const [ex,ey]=companion.pos
      const overlap=pos.some(([u,v],k)=>s.players[k].region===region && Math.abs(u-ex)<16 && Math.abs(v-ey)<20)
      objects.push([overlap ? -1 : ey,()=>{
        c.save()
        if(overlap)c.globalAlpha*=.5
        actions.focusRing(c,ex,ey+2,12,4,'#929a9a',.82)
        const look=escortLook(escort[0])
        if(look!==null)hero(look,ex,ey-(look===12?talkHop(o=>o.who==='阿牧'):0),companion.face,companion.moving?t*8:null,.95)
        else sprite(ids[escort[0]],ex,ey,companion.face,companion.moving?'Walk':'Idle',escort[2]||.62,companion.moving?companion.walkPhase:companion.idlePhase,false,true)
        c.restore()
      }])
    }
    // People on benches and swings are drawn on the seat (map_play.py).
    const up=mounts.lift(p,i)
    const chair=!indoor && fresh[i] && seatOf(s,i,a,b,t)
    const work=!chair && !indoor && !aboard && fresh[i] ? workOf(s,i,a,b,t) : null
    if(chair) [a,b]=[chair.x,chair.y]
    if(work) [a,b]=[work.x,work.y]
    const free=!chair && !work && !aboard && !p.ride && fresh[i], about=s.scene.conversation?.id||talks[0]?.spot||''
    const aside=free && !indoor ? beside(s.scene.trip,about,i,pos,p.region,t) : null
    if(aside) [a,b]=aside
    // Whoever stands in a conversation looks at the one who speaks.
    const line=free && !aside && !p.moving && p.region===region ? talks[i]||talks[0] : null, subject=line && s.scene.trip?.spots?.find(o=>o.id===about)
    const face=aside ? aside[3] : line ? lookAt(line,i,[a,b],pos.map((q,k)=>s.players[k].region===region?q:null),subject&&(subject.lake?[subject.px,subject.py]:[subject.x*24+12,subject.y*24+12])) ?? p.face : p.face
    const step=p.moving||aside?.[2]||!indoor && meadow.stepping(i)?t*(p.sneak?6:10):null, still=q=>q.region===region && !q.ride && !q.battling
    const held=(free && !indoor && !meadow.dozing(s,i,t) ? meadow.holds(art,c,s,i,pos,face,step,t) : null) || (free ? withBlanket(s.scene.trip,i,pos.map((q,k)=>k===i?[a,b]:s.players[k] && still(s.players[k])?q:null),a,face,step,t) : null)
    if(held?.x) a=held.x
    // What is written over the picture keeps clear of both and of what they use (world/labels.js).
    // The hint for A floats above each head, gold for 1P and blue for 2P. In a merged view both
    // layers draw both hints, so none is cut at the seam.
    if(p.region===region) {
      const high=chair ? 0 : meadow.nameLift(s,i,t) // in the air, or on Snorlax
      outOfWay.bodyAt(i,fresh[i]?placed[i]:pos[i],[a,b])
      const act=alone ? '' : co?.prompts ? co.prompts[i] : i===me && co ? couchAct : '', tag=co?.tags?.[i]
      const named=tag || (i!==me && !s.solo ? p.name : ''), size=named===tag?14:Math.min(90,String(named).length*7)
      labels.person(a,b,up+high,named?size:0).forEach(labels.keepFree)
      if(work)labels.person(...work.to).forEach(labels.keepFree)  // where they are on the way to
      // While hands are at work, or something above the head shows the result, there is no hint, nor for a footprint one stands on.
      const busy=s.scene.rest?.[i]?.[2]==='work' || s.scene.play?.some(q=>(q.home?.length || q.door && q.ago<ANSWERED) && Math.hypot(q.x*24+12-a,q.y*24+12-b)<64) || s.scene.trip?.sprout?.pads?.includes(i)
      // Where a story leads the view away from a trainer, their hint goes with them and does not stick to the edge.
      if(act && !busy && (i===me ? !turned || labels.sees(a,b) : !half && labels.sees(a,b)))hints[i]={text:act,x:a,y:b,up,tag:!!tag,color:tag==='2P'?'#9beaff':'#ffe58a'}
      const pick=(co && co!==couch ? co.focus?.[i] : i===me ? hooks.focus() : couch?.focus?.[i])?.pick, at=pick?.id?.play && pick.at
      if(hints[i] && pick) {
        // Two who fish side by side do the same thing, whatever cells they face. Over water and under a
        // door the hint goes below the feet: it would lie on the front of the house otherwise.
        const fishing=pick.kind==='fish'
        hints[i].id=fishing?'fish':pick.id
        const door=pick.kind==='door' && !indoor && labels.houseFront(pick.at,b)
        hints[i].below=fishing ? pick.at[1]*24+12>b+4 : !!door
        if(door){ labels.keepFree(door); labels.keepFree(boards.doorSign(map,nameOf,pick.id,document.documentElement.classList.contains('big-text'))) }
        // Whoever the hint is about stays in view, large ones too (Ampharos below the lighthouse).
        if(pick.kind==='spot' && pick.id?.site){ const [u,v]=pick.at.map(n=>n*24+12); hints[i].below=v<=b+4; labels.keepFree([u-15,v-40,u+15,v+4])
          if(s.scene.trip?.spots?.find(o=>o.id===pick.id.site)?.trainer!=null)hints[i].head=[u,v-42] }
      }
      if(R.room && Number.isInteger(pick?.id?.prop))rooms.about(R.room,pick.id.prop).forEach(labels.talkedAbout)
      if(at)labels.keepFree(detail.usedThing(index.regionIds?.[region],pick.id.play,look(region),at[0]*24+12,at[1]*24+21)?.free)
      if(!chair && !aboard)figures.push([a,b,()=>hero(art.dressed(p.look,p.outfit,p.accessories),a,b-up,face,step,p.sneak?.92:1)])
      if(!chair && !aboard)behind.push(p.ride?[a,b+4,me+':'+i,RIDER]:[a,work?b+3:b,me+':'+i])
    }
    objects.push([aboard?b+40:chair?chair.sort:work?b+3:p.ride?b+4:b+tide.nearer(i),()=>{
      const b=aboard?pos[i][1]-14:chair?chair.y:work?work.y:aside?aside[1]:pos[i][1]
      const tag=co?.tags?.[i]
      if (!aboard && !chair && !p.ride && (i===me || tag) && !dreamHides(s.scene.trip,i)) oval(a,b,9,3,p.sneak?'#8ffae4aa':tag==='2P'?'#8fe6ffbb':'#fff5a5bb')
      if(dreamRole(s.scene.trip,i) && !indoor)dreamBody(art,c,ids,s.scene.trip,i,a,b,face,p.moving,t)
      else if(aboard || p.ride){
        // as above; riders are drawn by mounts.js
      }else if(rides[i]){
        const [start,,end]=rides[i], facing=end>start?6:2
        if(i===me || !s.solo)sprite(ids.lapras,a,b+8,facing,'Walk',1.05,t)
        hero(art.dressed(p.look,p.outfit,p.accessories),a,b-14-(s.solo&&i!==me?11:0),facing,null,.88)
      }else if(chair) detail.seated(art,c,chair,(u,v,face,step=null,hands=null,low=null)=>hero((['jump','stomp'].includes(chair.pose)||chair.walk?q=>q:art.stowed)(art.dressed(p.look,p.outfit,p.accessories)),u,v,face,step,1,hands,low),t,art.wearColors(art.dressed(p.look,p.outfit,p.accessories)).pants)
      else if(work) detail.working({art,c,t},work,(u,v,face,hands,low)=>hero(art.stowed(art.dressed(p.look,p.outfit,p.accessories)),u,v,face,null,1,hands,low))
      else if(!p.moving && tide.drawTrainer(art,c,i,art.dressed(p.look,p.outfit,p.accessories),a,b,face,t));
      else if(!p.moving && s.scene.lines?.[i]){ const rod=rodOf(s.scene.lines[i],a,b,t); hero(art.stowed(art.dressed(p.look,p.outfit,p.accessories)),a,b,rod.face,null,1,rod.hands) }
      else if(held) {
        held.under?.(art)
        hero(art.stowed(art.dressed(p.look,p.outfit,p.accessories)),a,b-meadow.lift(s,i,t),held.face??face,step,1,held.hands,held.low)
        held.over?.(art)
      }
      else if(meadow.dozing(s,i,t))meadow.doze(art,c,s,i,a,b,t,(u,v)=>hero(art.dressed(p.look,p.outfit,p.accessories),u,v,0,null,1))
      else hero(art.dressed(p.look,p.outfit,p.accessories),a,b-talkHop(o=>o.seat===i)-bond.bondHop(s,i,t)-meadow.lift(s,i,t),face,step,p.sneak?.92:1)
      if(!chair && !p.ride && s.scene.trip?.valley?.wear?.[i])valley.wear(c,a,b,held?.face??face,p.sneak?.92:1)
      if(!chair && !p.ride && !aboard && !meadow.dozing(s,i,t))meadow.wear(art,c,s,i,a,b-meadow.lift(s,i,t),held?.face??face,t)
      const full=c.globalAlpha
      c.globalAlpha=full*egg.tagAlpha(i)
      if (reading.includes(i)) {} // whoever reads puts the own tag away: it would lie on the face of the one who speaks
      else if (tag) onTop(c,()=>{
        // A tag belongs to somebody in the picture; without them it would lie on the bar of a scene.
        if(bay.barred(bayNow,view,me,joined,b-24-up))return
        c.font='bold '+(document.documentElement.classList.contains('big-text')?12:9)+'px system-ui'
        c.textAlign='center'
        c.strokeStyle='#132d37'
        c.lineWidth=2
        c.lineJoin='round' // no spikes at the corners of a letter
        // Close together, the longer label of the one who is in a battle moves up a line.
        const label=p.battling?tag + ' · '+tr('对战中'):tag, other=pos[1-i]
        const over=p.battling && other && Math.abs(other[0]-a)<50 && Math.abs(other[1]-b)<16 ? 11:0
        // Two on one mount share a spot, so their tags stand side by side.
        const q=s.players[1-i], pair=p.ride && q.ride && other && Math.hypot(other[0]-a,other[1]-b)<3
        const x=pair ? a+mounts.tagSide(s.players,i,t)*10:a, y=b-28-over-(pair ? Math.max(up,mounts.lift(q,1-i)):up)-(chair ? 0 : meadow.nameLift(s,i,t))
        c.strokeText(label,x,y)
        c.fillStyle=tag==='2P'?'#9beaff':'#ffe58a'
        c.fillText(label,x,y)
      },NAMES)
      else if (i!==me && !s.solo) onTop(c,()=>{
        c.font='bold '+(document.documentElement.classList.contains('big-text')?12:9)+'px system-ui'
        c.textAlign='center'
        c.strokeStyle='#132d37'
        c.lineWidth=2
        const label=p.battling?tr('{name} · 对战中', { name: p.name }):p.name
        const y=b-28-up-(chair ? 0 : meadow.nameLift(s,i,t))
        c.strokeText(label,a,y)
        c.fillStyle='#c3fff2'
        c.fillText(label,a,y)
      },NAMES)
      c.globalAlpha=full
    }])
  })
  if(!indoor)mounts.addObjects(art,c,objects,ids,index,region,map.rows,s,me,pos,worn,view,t,decks)
  const together=sharing(R,s,me,cam)
  const reading=[0,1].filter(i=>(co?.talkers ? co.talkers[i] : i===me && talks.length) && s.players[i]?.region===region && pos[i])
  life.residents(art,objects,s.scene.people,t,indoor?0:env.wet,name=>talkHop(o=>o.who===name),c,
    s.scene.trip?.ranch && !indoor ? (name,u,v)=>residentAside(name,u,v,s.players,region,t) : undefined,
    (u,v)=>reading.some(i=>Math.hypot(pos[i][0]-u,pos[i][1]-v)<TALK_NEAR))
  tide.things(art,c,objects,s.scene.people,view,t)
  const keeper=indoor && s.scene.keeper, staff=keeper || indoor && s.scene.leaving
  if(staff)life.keeper(art,objects,staff,t,s.scene.gait||[])
  if(!indoor)bond.mealMat(art,objects,s)
  bond.raceFlag(art,objects,s,t)
  egg.objects({art,c,objects,view,t,ids,look:look(region),region,dark:clamp((Math.abs((s.scene.minutes??720)/60-12)-5)/2,0,1),people},s)
  if(!indoor)asidePartner(art,objects,me,worn[1-me],t)
  if(!indoor)for(const [n,q] of (joined && cam?.targets || [target]).entries()) if(q)behind.push([q[2],q[3],me+':wild'+n])
  hidden.add(c,objects,behind)
  if(!mute&&!alone)objects.push([-2,()=>drawFocus(c,s,me,pos,t,R,co,target,true)])
  const big=document.documentElement.classList.contains('big-text')
  // Behind a counter or at home people stand still and are talked to: their faces count like a trainer's.
  // So do both at a change of shift (scene.gait, life.keeper_view), when one walks to the other's place.
  const faces=[s.scene.keeper,s.scene.leaving].filter(q=>indoor && q)
  for(const q of s.scene.people||[]) {
    if(indoor && (!q[7] || s.scene.gait?.[2])) faces.push(q)
    else {
      labels.keepFree(labels.resident(q[3]*24+12,q[4]*24+12))
      if(!q[7])labels.standing(q[3]*24+12,q[4]*24+12)
    }
  }
  for(const q of faces)labels.person(q[3]*24+12,q[4]*24+12).forEach(labels.keepFree)
  const talk={me,pos:pos.map((q,i)=>s.players[i].region===region?q:null),view,t,big,names:s.players.map((p,i)=>!!co?.tags?.[i]||i!==me&&!s.solo),lift:s.players.map((p,i)=>mounts.lift(p,i))}
  // In a small room the hint goes under the feet while its trainer speaks: three boxes on top of each other hid the wall.
  hints.forEach((q,i)=>{ if(q&&(q.crowds=bond.crowding(c,s,talk,i))&&indoor)q.below=true })
  // The float is what somebody with a rod looks at.
  s.scene.lines?.forEach((q,i)=>{ if(q){ const [u,v]=floatAt(q,...pos[i]); labels.keepFree([u-10,v-12,u+10,v+8]) } })
  if(!indoor && hints.some(Boolean))for(const box of detail.houseBoxes(map.buildings))if(box[2]>view.x && box[0]<view.x+view.w && box[3]>view.y && box[1]<view.y+view.h)labels.building(box)
  const said=labels.placeHints(c,hints,big?12:9)
  // What has just been touched, also by the friend and after stepping aside.
  if(R.room) for(const [n,,age] of s.scene.touched||[]) if(age<rooms.TALK) rooms.about(R.room,n).forEach(labels.talkedAbout)
  // Lamps, fires and shows light the ground later and the people beside them now (lit_by.js).
  const glows=[...north.lights(s.scene.trip),...(indoor?[]:ranchLights(s.scene.trip)),...bay.lights(bayNow),...egg.lights(s),...light.lights]
  art.lampsOnPeople(R.room?rooms.lampsNow(R.room):fx.quality==='low'?null:lampsOutside(light,glows,view))
  // The fire of creatures is a lamp too, but not for people's sides: it would flicker over everyone.
  watchFire(c)
  objects.sort((a,b)=>a[0]-b[0]).forEach(o=>o[1]())
  const fires=firesSeen()
  art.lampsOnPeople(null)
  mounts.drawDrops(c,region,t)
  for (const f of effects) if((f.z==null || f.z===region) && !s.players[f.seat]?.apart) throwEffect(c,f,t)
  // With several cameras draw only this region's particles.
  fx.draw(c,view,cam?region:undefined)
  // A room of rooms/ lights itself; everywhere else fx.lighting draws the light of the hour and of
  // windows, lamps and the players' lanterns. life.light only adds the lighthouse and fireflies.
  const lamps=(co?pos.filter((_,i)=>s.players[i].region===region):[pos[me]]).map(([a,b])=>R.room?{x:a,y:b-8,r:46,color:'#fff8a3'}:{x:a,y:b-8,r:look(region).veil?104:52,color:look(region).veil?'#ffe6bf':'#ffcf94',hand:true})
  art.sunlight(0)
  if(R.room) rooms.lighting(c,R.room,[...lamps,...egg.lights(s),...fires])
  else fx.lighting(c,view,{...light,lights:[...lamps,...glows,...fires]})
  if(map.village)valley.glows(art,c,s.scene.trip,map,view,dusk.k,t)
  life.light(c,art.rnd,region,map,view,s.scene.minutes??720,t,env.snow?0:1-env.wet)
  life.details(art,c,s.scene,region,pos.map((q,i)=>s.players[i].ride?mounts.riderFeet(s.players[i],i,q,t):q),t,s.players.map((p,i)=>s.scene.lines?.[i] && art.wearColors(art.dressed(p.look,p.outfit,p.accessories)).skin),s.players.map(p=>!!p.ride))
  school.overlay(art,c,s,me,view,pos,t,indoor,i=>fresh[i] && s.players[i].region===region && companions.get('f'+i)?.pos)
  if(!indoor && s.scene.trip)life.weather(art,c,s.scene.trip,region,view,t,ids,{slot:me,strength:1-dusk.k})
  weather.air(c,map,look(region),view,env,{low:fx.quality==='low',apart})
  if(bayNow)bay.overlay(art,c,bayNow,view,pos.map((p,i)=>s.players[i].region===region ? p : null),me,t)
  if(s.scene.trip?.lampNorth)bay.northLight(art,c,map.buildings,s.scene.minutes,t)
  tide.above(art,c,view,s.scene.people,{haiyin:s.scene.trip?.spots?.filter(q=>q.id==='tide'||q.id==='tide_rematch').map(q=>[q.x*24+12,q.y*24+12])[0]},t)
  if(s.scene.trip)life.trackedFootprints(art,c,s.scene.trip,pos[me],pos.filter((_,i)=>s.players[i].region===region))
  town.above(art,c,R,s,s.scene.trip,view,pos,t)
  north.overlay(art,c,s.scene.trip,view,t,ids,[0,1].filter(i=>s.players[i].region===region).flatMap(i=>[pos[i],fresh[i]&&companions.get('f'+i)?.pos]).filter(Boolean),pos.map((p,i)=>s.players[i].region===region ? p : null))
  // Action targets come after the night tint, to be just as clear at night; then the names and signs,
  // over everything that stands in the picture (world/on_top.js), and then what is said.
  if(!mute&&!alone)drawFocus(c,s,me,pos,t,R,co,target)
  paintTop(c)
  bay.bars(art,bayNow,view,me,joined) // over the signs above people, which belong to the picture
  if(!indoor)meadow.overlay(art,c,s,view,pos.map((q,i)=>s.players[i].region===region?q:null),t)
  if(cast)speakerMarks(mute?{...art,rect(){}}:art,t,talks,{scene:s.scene,seen:cast.seen,forms:map.formNames||map.forms,
    faces:pos.filter((q,i)=>q && s.players[i].region===region),
    escort:i=>fresh[i] && s.players[i].region===region && companions.get('escort'+i)?.pos,
    // A player's mark floats above their name (1P / 2P).
    player:i=>s.players[i]?.region===region && pos[i] ? [pos[i][0],pos[i][1]-42] : null})
  words?.()
  if(egg.eggsOf(s))egg.draw(art,c,s,{...talk,ids,leads:s.players.map(p=>ids[p.lead]),
    followers:pos.map((_,i)=>fresh[i]&&s.players[i].region===region&&!mounts.hidesFollower(i,s.players[i])?companions.get('f'+i)?.pos:null),
    heads:talk.names.map((named,i)=>(named?41:34)+talk.lift[i])})
  bond.draw(art,c,s,{...talk,room:!bond.bondOf(s)?.race?null:cam?{avoid:cam.controls?.(view)||[]}:hooks.edgeRoom(view)})
  // For a few seconds after entering, the shop's helper greets, unless the owner is there too.
  if(keeper && !s.scene.gait?.[2] && !s.scene.conversation && t-(together ? Math.max(greetFrom(0),greetFrom(1)) : greetFrom(me))<4)gyms.bubble(c,keeper[3]*24+12,keeper[4]*24-22,keeper[5],view)
  // The reflection in the well and Ninetales' memory cover everything.
  if(map.village)valley.overlay(art,c,s.scene.trip,map,view,t,ids)
  for(const o of said)actions.drawOverhead(c,o.text,o.x,o.y,o.color,big?12:9,o.second)
  const room=cam?null:hooks.edgeRoom(view)
  // Online, a partner in the same region but out of view gets an arrow, name and distance at the
  // edge.
  s.players.forEach((p,k)=>{
    // Not in couch play, where both are always on screen, nor for AI companions and friends who are
    // offline.
    if(co || s.solo || k===me || !p || p.offline || p.region!==region || !pos[k]) return
    const [a,b]=pos[k]
    const meters=Math.round(Math.hypot(a-x-w/2,b-y-h/2)/16)
    edgeArrow(c,view,a,b,'#8fe6ff',(p.name||tr('队友'))+' '+meters+'m',t,big,room)
  })
  tide.flash(c,view)
  if(!indoor)asideMist(c,me,view,t)
  if(!indoor)dreamVeil(art,c,s.scene.trip,me,view,pos,t)
  // Raised for a dialogue at the lower edge of a map, the picture ends in the dark behind the box.
  if(!indoor && low && y+h>height+.5) {
    for(let n=0;n<6;n++) rect(x,height-4*n-4,w,4,'rgba(18,38,49,'+(.9-n*.15).toFixed(2)+')')
    rect(x,height,w,y+h-height,'#122631')
  }
  // Beside a window at the left or right edge of a map as well.
  if(!indoor && (x<-.5 || x+w>width+.5)) {
    const edge=x<0?0:width, out=x<0?-1:1
    for(let n=0;n<6;n++) rect(out<0?4*n:width-4*n-4,y,4,h,'rgba(18,38,49,'+(.9-n*.15).toFixed(2)+')')
    rect(out<0?x:edge,y,out<0?-x:x+w-width,h,'#122631')
  }
  const lacking=gapsNow()>lacked, dark=curtain(me,R,arrivedAt(me,together),jumps[me],lacking,t)
  // First what somebody waits for, then the place they may go to next, then the rest of the map.
  if(lacking) lastGap=frameNo
  else if(frameNo-lastGap>2 && !placeAhead(map,indoor,pos[me],w,h) && !indoor) prefetch(R)
  open=dark<1
  if(dark>0) {
    c.globalAlpha=dark
    rect(x,y,w,h,DARK)
  }
  c.restore()
  if(clip && !cam.defer) { c.restore(); seamOver(c,w,h) }
  if(cut){
    c.restore()
    seamOver(c,w,h)
    // The lower layer's (1P) buttons must stay visible: cut their positions out of this picture.
    const ratio=w/innerWidth
    for(const [u,v,bw,bh] of couch.holes||[])c.clearRect(u*ratio-1,v*ratio-1,bw*ratio+2,bh*ratio+2)
  }
  return clip
}
