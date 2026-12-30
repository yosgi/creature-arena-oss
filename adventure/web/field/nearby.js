// What is near enough to interact with: distances, the choice among people, things and wild
// creatures, and the target of the action keys. The buttons themselves are in action_dock.js.
import { tr } from '../i18n.js'
import { map, tile, index, region, indoor, look } from '../world.js'
import * as skills from '../skills.js'
import * as gyms from '../gyms.js'
import * as actions from '../actions.js'
import * as mounts from '../mounts.js'
import { clamp, state, seat, title } from './context.js'

// target: the wild creature the action keys refer to; selected: the id of the one tapped.
export let target, selected
export function aim(m) { target=m }
export function select(id) { selected=id }
// Whoever rides Suzuno's course (server/stories/reins.py) has only the horse and the flags to mind.
export const onCourse=p=>p?.ride?.lent>0 && p.ride.lent<4
// Value the interact key sends.
export let interact
export function forgetInteract() { interact=null }
// What a press sends: always the very thing on the button.
export const interactMessage=what=>what.gym ? ['gym',what.gym] : what.site ? ['site',what.site] : ['interact',what]

export function gateShown(i) {
  return !state.scene.openGates || state.scene.openGates.includes(i)
}
// Targets out of throwing range can still be selected, for a battle.
export function inReach(m) {
  return !!(m?.[7] || m?.[9])
}
// Prompts appear only right in front of the target: pixels [when facing it, when not] (a tile is
// 24). Further away, everything one passes would take the button, and there would be no free spot
// to mount or dismount. The server's range (46) is wider, so a press never misses. Walking by
// tapping the map uses its own entry.
// somebody: a person or creature of a story straight ahead, when nothing else is in reach. ahead: the
// same for furniture, whose pictures are larger than their cells; without it the button would turn to
// the friend while one looks at the thing.
export const INTERACTION_REACH={somebody:[56,0], ahead:[56,0], outdoor:[38,26], indoor:[35,26], surface:[34,26], furniture:[33,33], wild:[52,38], sign:[44,44]}
export function withinInteraction(d, kind, inside=false, front=true) {
  const limit=INTERACTION_REACH[kind] ?? INTERACTION_REACH[inside?'indoor':'outdoor']
  return d<limit[front?0:1]
}
// For things several tiles large (big trees, statues, piers) whose centre is out of reach: the
// distance from the centre to the nearest walkable tile is added. 0 if it or a tile beside it can
// be stood on.
export function standOff(open,a,b) {
  if(open(a,b)) return 0
  let best=Infinity
  for(let j=-2;j<=2;j++) for(let i=-2;i<=2;i++)
    if(open(a+i,b+j)) best=Math.min(best,Math.hypot(Math.max(0,Math.abs(i)-.5),Math.max(0,Math.abs(j)-.5))*24)
  return best===Infinity ? 0 : Math.max(0,best-12)
}
export function reachableWild(m,x,y) {
  if(!m) return false
  // Creatures in the water are within reach only while riding on it, from a little further since
  // mounts are large.
  if(m[19]) return !!state.players[seat].ride && !mounts.onLand(state.players[seat]) && inReach(m) && Math.hypot(m[2]-x,m[3]-y)<98
  return inReach(m) && withinInteraction(Math.hypot(m[2]-x,m[3]-y)-(m[0]===target?.[0]?REACH_KEEP:0),'wild',false,facingTarget(state.players[seat].face,m[2]-x,m[3]-y))
}
export function catchLabel(m,p) {
  if (!m) return ''
  const [id,key,x,y,face,walking,level,rate,down,reason,quiet,rear]=m
  const label=(m[14]?'✦ ':'')+map.names[key]+' Lv.'+level
  // Fainted creatures: either trainer may throw. The chip has room for one line; the opening story
  // explains the rules.
  if(down) return [label,rate?tr('投球 {rate}%', { rate }):tr('靠近投球'),tr('{down}秒', { down })].join(' · ')
  if(!inReach(m)) return (key==='ditto'||key==='scyther'?'？':label)+' · '+tr('靠近')
  if(reason) return label+' · '+(m[17]===1?tr('钓上岸')+' · ':'')+reason
  const bonus=[quiet?tr('潜行'):'',rear?tr('背后'):''].filter(Boolean).join('·')
  return label+' · '+tr('投球 {rate}%', { rate })+(bonus?' ('+bonus+')':'')
}
// Choosing what the interact key does: people, story spots and signs count as TALK_BONUS pixels
// nearer, so doors, paths, glints, trees and rocks behind do not take over while standing beside a
// person. Standing in a doorway, the door always wins (see promptNear and actions.decide). prev is the
// last choice (JSON key): it is kept while present and at most KEEP_INTERACT pixels worse than the
// best, so the button does not flicker. Wild creatures and friends are ranked together with this
// result in actions.pickAction.
export const TALK_BONUS=24
export const KEEP_INTERACT=10
// Grade of the battle that a press at this place leads to. A verb from the server names what the press
// does instead, such as singing to a boss.
export const gradeOf=s=>s.verb?undefined:s.grade??s.difficulty
export const ROUND=44 // pixels to where a thing is used from: at its side, but not behind it
export const REACH_KEEP=8 // pixels further away at which the button still is for the same thing
// Story spots with a person or creature (rather than tracks or crates). An elite not tracked down
// yet has only traces.
export const livingSpot=s=>(s.kind!=='elite' || s.stage>=4) && !!(s.form || s.trainer!=null)
// Facing: 0 south, 2 west, 4 north, 6 east. A front sector of about 100 degrees takes precedence.
// min: how well it has to be faced; what the button is for already needs less (FRONT_KEEP).
export const FRONT_KEEP=.3
// Whoever did not walk but was moved a step to the side (field/placing.py) still means the same thing.
const MOVED_KEEP=34
export function facingTarget(face,dx,dy,min=.64) {
  const distance=Math.hypot(dx,dy)
  const angle=face*Math.PI/4
  return distance>2 && (-Math.sin(angle)*dx+Math.cos(angle)*dy)/distance>=min
}
export function pickInteract(offers, prev=null) {
  let best=null, score=Infinity
  const pool=offers.some(o=>o.front)?offers.filter(o=>o.front):offers
  const rank=o=>o.d-(o.talk?TALK_BONUS:0)
  for(const o of pool) {
    const s=rank(o)
    if(s<score) { score=s; best=o }
  }
  if(best && prev!=null) {
    const held=pool.find(o=>JSON.stringify(o.id)===prev)
    if(held && rank(held)<=score+KEEP_INTERACT) return held
  }
  return best
}
// Right beside a creature or person of the story the key is theirs, not that of a bench next to them,
// unless one stands exactly where the bench is used from. Changes the offers.
export function yieldToStory(offers) {
  if(offers.some(o=>o.live && o.id?.site && o.d<=INTERACTION_REACH.outdoor[0])) for(const o of offers) if(o.id?.play && !o.exact) o.front=false
  return offers
}
// far: people just out of reach but in front. They count only when nothing nearer does; without them
// the button would turn to the friend two steps away from somebody one walks up to.
export const pickNear=(offers, far, prev=null)=>pickInteract(offers.length ? offers : far, prev)
// Whether one can walk straight from pixel (x,y) to the cell [i,j]: only open cells in between. The
// last cell counts only with whole, since people and things stand on theirs.
export function straight(open, x, y, [i,j], whole=false) {
  const u=i*24+12, v=j*24+12, steps=Math.ceil(Math.hypot(u-x,v-y)/6)
  for(let n=1;n<=steps;n++) {
    const a=Math.floor((x+(u-x)*n/steps)/24), b=Math.floor((y+(v-y)*n/steps)/24)
    if((whole || a!==i || b!==j) && !open(a,b)) return false
  }
  return true
}
// Something to do beside the trainer (map_play.py): distance and direction to the thing itself or to
// the row below it, where people stand to use it, whichever is closer. Without this, stepping
// aside for the other one or a step back would turn the key over to the friend. null: out of reach.
// held: it has the button already, and keeps it for so many pixels more.
export function playReach(open, x, y, face, p, held=0) {
  // post: the place to stand, when it is not in front of the thing. A wide thing has one such place in
  // front of each seat. exact: they stand right there.
  const [a,v]=p.post||[p.x,p.y+1], [from,to]=p.wide||[0,0], k=clamp(Math.floor(x/24)-a,from,to), i=p.x+k, u=a+k
  const limit=INTERACTION_REACH.outdoor.map(n=>n+held), at=(a,b)=>[a*24+12-x,b*24+12-y], thing=at(i,p.y), stand=at(u,v), d=Math.hypot(...thing), near=Math.hypot(...stand)
  const front=facingTarget(face,...thing,held?FRONT_KEEP:undefined)
  if(near<limit[0] && straight(open,x,y,[u,v],true)) return {at:[i,p.y],d:Math.min(d,near),front:front || !!p.first || near<36,exact:near<14}
  return d<limit[front?0:1] && near<ROUND ? {at:[i,p.y],d,front} : null
}
// Whether one stands right in front of something painted much larger than its cell and looks at it. body: the
// box of its picture in pixels, [left, top, right, bottom], bottom at its feet. Measured to its nearest edge:
// from its middle one would be told only at some of its sides.
export const BODY_REACH=26
export function besideBody(open, x, y, face, [a,b,c,d]) {
  const u=clamp(x,a,c), v=clamp(y,b,d), gap=Math.hypot(u-x,v-y)
  if(gap>=BODY_REACH || !facingTarget(face,...(gap>2 ? [u-x,v-y] : [(a+c)/2-x,(b+d)/2-y]))) return false
  return straight(open,x,y,[Math.floor(u/24),Math.floor(v/24)])
}
// Whether this trainer works at one of the small things just now; whoever only looks (eye) does not.
export const busyHands=(play,me)=>!!play?.some(p=>!p.eye && p.by?.some(q=>q[0]===me))
// Whoever stands in the middle of an easter egg's scene watches: no prompts over the actors until
// they turn to go home. Only a doorway still lets them through (promptNear).
export const watching=(scene,x,y)=>!!scene && !scene.home && Object.values(scene.cast||{}).some(a=>Math.hypot(a.at[0]-x,a.at[1]-y)<100)
// Automatic target of battle and throw: the previous one is kept while in range and at most
// KEEP_TARGET pixels further than the nearest, so two creatures close together do not swap. near is
// already sorted (the friend's fainted ones last, then by distance).
export const KEEP_TARGET=12
export function pickWild(near, prev, dist) {
  if(!near.length) return null
  const held=prev==null ? null : near.find(m=>m[0]===prev)
  return held && dist(held)<=dist(near[0])+KEEP_TARGET ? held : near[0]
}
// Whoever serves in this shop now, as [value the key sends, name, more], or null while nobody stands
// behind the counter. The counter in front of them is no thing of its own: its button is the shop.
export function shopkeeper(scene, room) {
  if(!room?.keeper) return null
  if(scene.keeper) return ['counter',scene.keeper[0],{live:true,verb:tr('买东西')}]
  const [a,b]=room.keeper, owner=scene.people.find(q=>Math.abs(q[3]-a)<.3 && Math.abs(q[4]-b)<.3)
  return owner ? [{talk:owner[0]},owner[1],{live:true}] : null
}
// Whether the friend stands on the way from (x, y) to a thing at (u, v).
export function between([a,b], x, y, u, v) {
  const n=Math.hypot(u-x,v-y)||1, along=((a-x)*(u-x)+(b-y)*(v-y))/n
  return along>4 && along<n && Math.abs((a-x)*(v-y)-(b-y)*(u-x))/n<12
}
// The wild one that battle and throw are meant for, or null. hush: a scene is going on for this
// trainer (server/stories/scenes.py), or they sit and the key is for getting up, so nothing wild is aimed at and there are no buttons for it.
export const aimWild=(hush, preferred, locked, prev, dist)=>hush ? null : preferred.includes(locked) ? locked : pickWild(preferred,prev,dist)
// The wild creature the keys are for, from where the trainer stands now.
export function aimNear(x,y) {
  const a=state.scene, face=state.players[seat].face, dist=m=>Math.hypot(m[2]-x,m[3]-y)
  const front=m=>facingTarget(face,m[2]-x,m[3]-y)
  const near=a.wild.filter(m=>reachableWild(m,x,y)).sort((a,b)=>Number(front(b))-Number(front(a)) || dist(a)-dist(b))
  const preferred=near.filter(m=>front(m)===front(near[0]))
  const locked=near.find(m=>m[0]===selected)
  if(!a.wild.some(m=>m[0]===selected && dist(m)<260) || (target?.[0]===selected && !locked))select(null)
  aim(aimWild(a.trip?.hush?.[seat] || a.rest?.[seat] || onCourse(state.players[seat]),preferred,locked,target?.[0],dist))
}
// Collects what can be interacted with nearby and puts one into interactPick (layoutActions places
// the button). An offer has d distance, id the value sent to the server, kind (OFFER_KINDS in
// actions.js), detail the small text on the button, talk whether it counts as talking.
// crowded: something to use or somebody is close by, or ahead within two or three steps, although perhaps
// not in reach; trees, rocks and water do not count. Then the button is not for the friend.
export const NEAR_SOMEBODY=60
export const USE_REACH=[46,46] // what the server allows (beside), from any side of a thing one uses
export let interactPick=null, deskNear=false, somebodyNear=false, crowded=false
// Whoever has just come through a door stands in it: a second press would lead straight back. The
// key rests, for everything, until they take a step or a moment has passed.
export const DOOR_REST=1000
let cameIn=null
export const justCameIn=(came,now,x,y)=>!!came && now-came.t<DOOR_REST && Math.hypot(came.x-x,came.y-y)<10
let stood=null // where the trainer stood and looked when the button was last looked at
export function promptNear(x,y) {
  if(cameIn?.region!==region)cameIn={region,x,y,t:cameIn?performance.now():-1e9}
  const near=INTERACTION_REACH[indoor?'indoor':'outdoor'], open=(i,j)=>'.=+,'.includes(map.rows[j]?.[i]??'T')   // walkable tiles, same as PASSABLE in regions.py
  const offers=[], far=[], peer=state.players[1-seat], friend=peer?.region===state.players[seat].region && peer?.pos, serves=indoor ? shopkeeper(state.scene,map.room) : null
  const face=state.players[seat].face
  const prevKey=interactPick?JSON.stringify(interactPick.id):null, slack=state.scene.aside?MOVED_KEEP:REACH_KEEP
  interact=interactPick=null
  deskNear=somebodyNear=crowded=false
  const notice=(d,front,live,u,v)=>{
    if(live && d<NEAR_SOMEBODY) somebodyNear=true
    if(d<(live || front && !(friend && between(friend,x,y,u,v)) ? NEAR_SOMEBODY : near[0])) crowded=true
  }
  const offer=(a,b,id,kind,detail,talk=false,limit=near,extra)=>{
    const held=JSON.stringify(id)===prevKey
    const beside=!!extra?.body && besideBody(open,x,y,face,extra.body)
    const d=Math.hypot(a*24+12-x,b*24+12-y), front=facingTarget(face,a*tile+tile/2-x,b*tile+tile/2-y,held?FRONT_KEEP:undefined) || !!extra?.home&&d<20
    if(!actions.PLAIN.includes(kind)) notice(d,front,extra?.live,a*24+12,b*24+12)
    // (standing on the mark of a thing in a house counts as facing it, not the furniture behind)
    // a number is the spot's own range (large scenes with several people), regardless of facing
    if(!beside && Array.isArray(limit) && d>=limit[0]+24+held*slack) return
    const most=(Array.isArray(limit) ? limit[front?0:1]+standOff(open,a,b) : limit)+held*slack
    const made=()=>({d,id,kind,talk,at:extra?.mark||[a,b],front,...actions.offerText(detail,extra)})
    if(d<most) offers.push(made())
    else if(beside) far.push({...made(),front:true,far:true,beside})
    else if((extra?.live && limit===near && withinInteraction(d-held*slack,'somebody',indoor,front) || extra?.box && withinInteraction(d,'ahead',indoor,front) && !(friend && between(friend,x,y,a*24+12,b*24+12))) && straight(open,x,y,[a,b])) far.push({...made(),far:true})
  }
  // Riders can talk, read signs and enter doors (the steed stops and lets them off), but trees,
  // rocks, shores and benches need dismounting first. No prompts at a gallop, or they would flicker
  // all the way.
  const riding=state.players[seat].ride, mounted=mounts.onLand(state.players[seat])
  // (hands: they hold something and can only walk away, stories/scenes.py)
  if(state.scene.trip?.hands || state.scene.lines[seat] || riding && (!mounted || riding.ph!=='ride' || riding.v>(riding.seat?20:96))) return
  if(onCourse(state.players[seat])) return
  // A scene at Starfall Lake leads them: nothing is offered, no fishing either (stories/lake_stage.py).
  if(state.scene.trip?.lake?.held?.includes(seat)) return
  // The hands are on something: nothing more is offered until it is done (map_play.py).
  if(busyHands(state.scene.play,seat)) return
  if(state.scene.trip?.bond?.race) return // both only have to run (activities/bond.py)
  const gates=()=>map.gates.forEach((g,i)=>gateShown(i)&&offer(g.x,g.y,i,'door',g.kind==='gate'?title(g.to):g.kind==='door'?g.name:g.sign||'',false,g.ferry?near[0]:near,
    {verb:g.stairs?g.stairs==='up'?tr('上楼'):tr('下楼'):g.kind==='gate'?tr('前往'):g.kind==='door'?tr('进门'):tr('出门')}))
  // On the head of a pier water is on every side: where the boat is, the key is for the boat.
  const boat=()=>offers.find(o=>o.kind==='door' && map.gates[o.id]?.ferry)
  if(justCameIn(cameIn,performance.now(),x,y) && map.gates.some(g=>g.kind!=='gate' && Math.hypot(g.x*24+12-x,g.y*24+12-y)<near[0])) { crowded=true; return }
  // In a doorway the key always leads through it: whoever else is there, one could not leave otherwise.
  const enter=()=>{
    const door=offers.find(o=>o.kind==='door' && o.at[0]===Math.floor(x/tile) && o.at[1]===Math.floor(y/tile))
    if(door) { interactPick={...door,doorway:true}; interact=door.id }
    return !!door
  }
  // Walking away is allowed in any scene, so whoever watches still gets the door they stand in.
  if(watching(state.scene.trip?.eggs?.scene,x,y)) {
    gates()
    // A button that belongs to the scene itself (stories/scenes.py: OWN).
    const own=!enter() && (state.scene.trip.spots||[]).find(s=>s.own)
    if(own) { offer(own.x,own.y,{site:own.id},'spot',own.label||own.name,true,74,{verb:own.verb}); interactPick=offers.find(o=>o.id.site===own.id)||null; interact=interactPick?.id??null }
    return
  }
  // A thing to use may have furniture painted around it: right before that the key uses it, and only further off
  // it is something to look at. (sites: the places to use, with what they send)
  const sites=indoor ? [...(state.scene.trip?.spots||[]).filter(s=>!livingSpot(s) && ![undefined,tr('查看')].includes(s.verb||actions.spotPrompt(s.label||'').verb)).map(s=>[s.id,s.x,s.y]),...(state.scene.trip?.eggs?.here||[]).map(([key,a,b])=>[key,a,b])] : []
  const usedAs=([,a,b,w,h])=>sites.find(([,i,j])=>i>=a && i<a+w && j>=b && j<=b+h)?.[0]
  const things=new Set(indoor ? map.furniture.map(usedAs).filter(Boolean) : [])
  for(const s of state.scene.trip?.spots||[])if(!s.roadMoving&&!s.flee&&!s.wonNow&&!gyms.enters(state.scene,s.id))offer(s.x,s.y,{site:s.id},'spot',s.label||s.name,true,s.reach?s.reach-2:gyms.leaderReach(state.scene,s.id)||(things.has(s.id)?USE_REACH:near),
    {home:s.home,mark:s.mark,body:s.body,live:livingSpot(s),difficulty:gradeOf(s),battleKind:s.kind,...(s.label?actions.spotPrompt(s.label):{}),...(s.verb?{verb:s.verb}:{}),...s.offer,
    ...(s.strokes?{detail:actions.withStrokes(actions.spotPrompt(s.label||s.name).detail,s.strokes)}:{})})
  // Whoever watches Snorlax wake up (stories/meadow.py: road_gather) has only their part in that to do.
  if(state.scene.trip?.mead?.crowd?.includes(seat)) { interactPick=offers.find(o=>o.id.site==='mead_hand')||null; interact=interactPick?.id??null; return }
  // What lies right in front of the hands comes before whatever else is around: s.first, set only close by.
  const first=(state.scene.trip?.spots||[]).find(s=>s.first), held=first && offers.find(o=>o.id.site===first.id)
  if(held) { interactPick={...held,d:0,front:true}; interact=held.id; return }
  const post=!indoor && index.signs?.[region]
  // Easter eggs with a button of their own (stories/eggs.py). The server walks up to it.
  for(const [key,a,b,label,verb,on] of state.scene.trip?.eggs?.here||[]) offer(a,b,{site:key},'spot',label,!!on,on?74:things.has(key)?USE_REACH:near,{verb})
  if(post) offer(post[1],post[2],{sign:region},'sign',tr('石碑'),true,near,{verb:state.scene.signs?.includes(region)?tr('快速旅行'):tr('解锁')})
  // Whoever stands behind a counter is spoken to across it.
  const across=(a,b)=>map.room?.keeper?.[0]===a && map.room.keeper[1]===b ? [58,50] : near
  for(const [n,name,,a,b] of state.scene.people) offer(a,b,{talk:n},'talk',name,true,across(a,b),{live:true})
  if(state.scene.keeper) offer(state.scene.keeper[3],state.scene.keeper[4],'counter','talk',state.scene.keeper[0],true,across(state.scene.keeper[3],state.scene.keeper[4]),{live:true,verb:tr('买东西')})
  for(const [a,b,id,kind,detail,talk,limit,verb] of gyms.offers(state.scene,[x,y])) offer(a,b,id,kind,detail,talk,limit,{verb})
  // Nobody buys from behind the counter.
  const behind=map.room?.keeper && map.inspect && y<map.inspect[1]*tile
  if(indoor && !behind) offer(...(map.inspect||[5,2]),'inspect','inspect',state.scene.trip?.lamp?.item||map.item)
  gates()
  for(const i of state.scene.roadworks||[]) offer(map.gates[i].x,map.gates[i].y,i,'sign',tr('前面还在修路'),false,58,{verb:tr('看看')})
  for(const [name,z,a,b,,n] of state.scene.routes) if(region===z) offer(a,b,{route:n},'route',name)
  for(const [a,b] of state.scene.glints) offer(a,b,[a,b],'glint',tr('亮光'))
  // Small things such as sitting, swinging and sand castles (map_play.py).
  if(!indoor && !mounted) for(const p of state.scene.play||[]) {
    const r=playReach(open,x,y,face,p,prevKey===JSON.stringify({play:p.id})?slack:0), [u,v]=[p.x*24+12,p.y*24+12]
    if(!p.water) notice(Math.hypot(u-x,v-y),facingTarget(face,u-x,v-y),false,u,v)
    if(r) offers.push({...r,id:{play:p.id},kind:'spot',talk:false,water:!!p.water,...actions.offerText(p.name,{verb:p.verb})})
  }
  if(!indoor) for(const o of skills.offers(state.scene)) offer(o.x,o.y,{skill:o.id},'skill','',false,near,{verb:skills.label(o),obstacle:o})
  if(indoor) {
    map.furniture.forEach((f,prop)=>{
      const [name,a,b,w,h]=f
      if(offers.some(o=>o.id.site && o.id.site===usedAs(f))) return
      if(!name) return // it only stands there; a thing of the story speaks for it
      const col=clamp(Math.floor(x/tile),a,a+w-1)
      const row=clamp(Math.floor(y/tile),b,b+h-1)
      const [i,j]=map.room?.keeper||[], shop=serves && i>=a && i<a+w && b===j+1
      // The thing named at the end of a counter keeps its own cell; nobody buys from behind.
      if(shop && (behind || col===map.inspect?.[0])) return
      if(shop) offer(col,row,serves[0],'talk',serves[1],true,INTERACTION_REACH.furniture,{...serves[2],box:[a,b,w,h]})
      else offer(col,row,{prop},'furniture',f.title,false,INTERACTION_REACH.furniture,{box:[a,b,w,h]})
    })
  }
  // Trees and rocks are offered only when nothing else is in reach, and not again while there is nothing
  // left to find; fishing when nothing else is within about a tile, or one looks at the water. People and
  // creatures nearby come first, and while one is close by no fishing is offered, even facing
  // water: step away to cast.
  // Nor while an easter egg plays: one press too many would cast a line and end the scene.
  if(!indoor && !mounted && !state.scene.trip?.eggs?.scene && !offers.some(o=>o.live && o.d<30) && !far.some(o=>o.beside)) {
    // What has just been pulled ashore lies at the water: first that, then the next cast.
    // Nobody casts at somebody of the story who swims there (swims) and is within reach.
    const swimmer=(state.scene.trip?.spots||[]).some(s=>s.swims && offers.some(o=>o.id?.site===s.id) && facingTarget(face,s.x*tile+tile/2-x,s.y*tile+tile/2-y))
    const ashore=(state.scene.wild||[]).some(m=>m[17]===1 && Math.hypot(m[2]-x,m[3]-y)<72)
    const any=offers.length>0, otherNear=offers.some(o=>o.d<=INTERACTION_REACH.surface[0])
    // In front of a bench, bird table or the like, trees and rocks beside it do not take the
    // button.
    const otherFront=offers.some(o=>o.front || o.id?.play && o.d<actions.SEAT_STEP)
    for(let j=Math.floor(y/tile)-1;j<=Math.floor(y/tile)+1;j++)
      for(let i=Math.floor(x/tile)-1;i<=Math.floor(x/tile)+1;i++){
        const kind=map.rows[j]?.[i]
        const fishing=kind==='~' && !look(region).lava
        // The host says whether one can fish from here and where the float lands (activities/casting.py).
        if(kind==='~' && (somebodyNear || ashore || swimmer || boat()) || fishing && !state.scene.cast) continue
        if(!fishing && (any || state.scene.spent?.some(([a,b])=>a===i && b===j))) continue
        if((kind==='T'||kind==='R'||kind==='~') && (!otherNear || (!otherFront && facingTarget(face,i*tile+tile/2-x,j*tile+tile/2-y)))) offer(i,j,fishing?'cast':[i,j],kind==='T'?'tree':kind==='R'?'rock':fishing?'fish':'lava',
          kind==='R'?tr('石块'):kind==='~'&&look(region).lava?tr('熔岩'):'',false,INTERACTION_REACH.surface)
      }
  }
  if(enter()) return
  // The work at a table comes before a chat with whoever stands behind one's back.
  const work=offers.filter(o=>o.id?.gym?.use!==undefined)
  if(work.length) for(const o of offers) if(o.id?.gym?.talk!==undefined && !(o.front && !work.some(w=>w.front))) o.front=false, o.d+=99
  // The boat comes before the water around it and a ride on it, not before somebody or something nearer.
  const ferry=boat()
  if(ferry && !offers.some(o=>o!==ferry && !actions.PLAIN.includes(o.kind) && o.d<ferry.d)) ferry.front=true
  // Elsewhere a mount to get on or off also counts as something nearer, and so does a creature (actions.decide).
  for(const o of offers) if(o.kind==='fish') o.at=state.scene.cast
  // Whoever neither walks nor turns keeps what the button is for as long as it is there, also when
  // somebody else comes by. Only a tree or the water gives way.
  const still=state.scene.aside || stood && stood[0]===face && Math.hypot(stood[1]-x,stood[2]-y)<1
  stood=[face,x,y]
  const same=still && [...offers,...far].find(o=>JSON.stringify(o.id)===prevKey && !actions.PLAIN.includes(o.kind))
  interactPick=same || pickNear(yieldToStory(offers),mounts.offers(index,state.scene).some(o=>o.id!=='land')?[]:far,prevKey)
  // The shop's self-service counter is the table in its room (the inspect spot).
  deskNear=offers.some(o=>o.kind==='inspect')
  if(interactPick) interact=interactPick.id
}
