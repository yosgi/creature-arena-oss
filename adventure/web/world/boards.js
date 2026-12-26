// Names in the world: a plate over every house door, a pointed signboard at every road or ferry,
// and a mat at the way out of a room that says where it leads. Each board is painted once onto its
// own small canvas, so a frame only copies pictures. A golden marker bounces over the door or road
// that leads to the current goal.
import { HOUSES } from '../maps/index.js'
import { tr } from '../i18n.js'
import { painted } from '../map_detail.js'
import { FACE, keepFree } from './labels.js'

const T=24, SHARP=4, DARK='#2c2233', CREAM='#fff6dc'
const RED={back:'#8a4632',light:'#c67a4e',deep:'#5b2b28',ink:CREAM}
// Exits: warm planks. Doors: the plaque of the place. Rooms: a mat in the dark step below the door.
const WOOD={back:'#e2ae68',light:'#f9d798',deep:'#a86a3c',ink:'#4a2524'}
const PLAQUES={red:RED, blue:{back:'#3f5f86',light:'#7ea6c8',deep:'#263b5c',ink:CREAM}, green:{back:'#3f6b4e',light:'#7fae7c',deep:'#254534',ink:CREAM},
  slate:{back:'#4d5868',light:'#8c9aac',deep:'#2f3745',ink:CREAM}}
const MAT={back:'#35474f',light:'#5d7680',deep:'#1f2d34',ink:'#ffe9b8'}
// Buildings that already carry their own painted name; a second plate would only repeat it.
const NAMED=new Set(['town_inn','town_bread','town_tea','town_candy','town_post','town_flower','town_star','town_lantern','town_toy','town_depot','town_green','sprout'])
// Look of the building -> [height of the plate's middle over the doorstep, plaque].
const DOORS={mill:[44,'red'],light:[44,'red'],cave:[42,'slate'],wreck:[42,'slate'],station:[52,'blue'],signal:[44,'slate'],school:[40,'green'],
  town_clock:[46,'red'],town_flats:[46,'red'],bay_hut:[42,'blue'],blue:[42,'blue'],red:[42,'red'],city_gym:[54,'blue'],city_hall:[54,'blue'],
  gym_wind:[58,'blue'],gym_maple:[58,'red']}

export const plateOf=kind=>HOUSES[kind]?HOUSES[kind].plate:NAMED.has(kind)?null:DOORS[kind]||(kind?.startsWith('gym_')?[56,'red']:[42,'red'])
// The side of the map a road leaves by: 0 up, 1 right, 2 down, 3 left. A road in the middle of a map
// (the old mine, the platform) counts for the nearest edge.
export function heading(g,cols,rows) {
  const far=[g.y,cols-1-g.x,rows-1-g.y,g.x]
  return far.indexOf(Math.min(...far))
}
// Where a road's signpost stands: on the verge, beside the three cells people walk on.
export function postOf(g,way) {
  if(g.post) return g.post  // world/zones.py POSTS
  const x=g.x*T+12, y=g.y*T+12
  if(g.ferry) return [x-30,y+4]  // the boat lies on the other side
  return way===1 ? [x-14,y-25] : way===3 ? [x+14,y-25] : [x+(g.x>40?-31:31),y+(way===0?14:4)]
}

// ---- Painting ----
const baked=new Map()
let pen=null
const ruler=()=>pen||=document.createElement('canvas').getContext('2d')  // tests import this without a page
const font=size=>'800 '+size+"px system-ui,'PingFang SC',sans-serif"
function paint(key,w,h,draw) {
  const image=document.createElement('canvas')
  image.width=Math.ceil(w*SHARP); image.height=Math.ceil(h*SHARP)
  const g=image.getContext('2d')
  g.scale(SHARP,SHARP); draw(g)
  const out={image,w:image.width/SHARP,h:image.height/SHARP}
  baked.set(key,out)
  return out
}
const box=(g,x,y,w,h,c)=>{ g.fillStyle=c; g.fillRect(x,y,w,h) }
function shape(g,points,c) { g.fillStyle=c; g.beginPath(); for(const [x,y] of points) g.lineTo(x,y); g.closePath(); g.fill() }
function chevron(g,x,y,way,c,s=1) {
  g.save(); g.translate(x,y); g.rotate(way*Math.PI/2); g.scale(s,s)
  shape(g,[[0,-3.6],[4,1.2],[1.5,1.2],[1.5,3.8],[-1.5,3.8],[-1.5,1.2],[-4,1.2]],c)
  g.restore()
}
function words(g,text,x,y,size,c) { g.font=font(size); g.textAlign='center'; g.textBaseline='middle'; g.fillStyle=c; g.fillText(text,x,y) }
const measure=(text,size)=>{ ruler().font=font(size); return Math.ceil(ruler().measureText(text).width) }
// A plate with two short chains, hung over a door.
function plate(key,text,look,size) {
  const w=measure(text,size)+16, h=size+7
  return paint(key,w+2,h+6,g=>{
    for(const x of [7,w-7]) { box(g,x,0,2,6,DARK); box(g,x+.5,0,1,5,'#d8b878') }
    box(g,0,5,w+2,h+1,DARK); box(g,1,6,w,h-1,look.back)
    box(g,1,6,w,1.5,look.light); box(g,1,h+3,w,2,look.deep)
    for(const x of [3,w-3]) box(g,x,6+h/2-1.5,2,2,look.light)
    words(g,text,w/2+1,6+h/2-.3,size,look.ink)
  })
}
// A plank with a point on the side the road goes. Roads to the north and south get an arrow instead.
function plank(key,text,way,size) {
  const side=way===1||way===3, tip=side?8:0, w=measure(text,size)+(side?18:26), h=size+7, all=w+tip
  return paint(key,all+2,h+3,g=>{
    const x0=way===3?tip:0, outline=(d,c)=>{
      const l=x0+d, r=x0+w+2-d, m=(h+2)/2
      shape(g,way===1?[[l,d],[r,d],[r+tip,m],[r,h+2-d],[l,h+2-d]]:way===3?[[l,d],[r,d],[r,h+2-d],[l,h+2-d],[l-tip,m]]:[[l,d],[r,d],[r,h+2-d],[l,h+2-d]],c)
    }
    outline(0,DARK); outline(1,WOOD.deep); g.save(); g.beginPath(); g.rect(0,0,all+2,h-1); g.clip(); outline(1,WOOD.back); g.restore()
    box(g,x0+2,1,w-2,1.2,WOOD.light); box(g,x0+w*.2,h*.42,w*.12,.8,'#00000018'); box(g,x0+w*.66,h*.72,w*.16,.8,'#00000018')
    for(const x of [x0+3.4,x0+w-3.4]) box(g,x-.8,h/2+.2,1.6,1.6,WOOD.deep)
    if(!side) chevron(g,x0+11,h/2+1,way,'#b04a30',.95)
    words(g,text,x0+w/2+1+(side?0:5),h/2+1.2,size,WOOD.ink)
  })
}
function mat(key,text,size,stairs) {
  const w=measure(text,size)+28, h=size+8
  return paint(key,w+2,h+2,g=>{
    g.fillStyle=DARK; g.beginPath(); g.roundRect(0,0,w+2,h+2,4); g.fill()
    g.fillStyle=MAT.back; g.beginPath(); g.roundRect(1,1,w,h,3); g.fill()
    box(g,4,1.4,w-6,1,MAT.light); box(g,4,h-1,w-6,1.2,MAT.deep)
    if(stairs) for(let k=0;k<3;k++) box(g,7+k*3,h/2-3+k*2.6,3.4,2,'#ffd36b')
    else chevron(g,11.5,h/2+1,2,'#ffd36b',.95)
    words(g,text,w/2+7,h/2+1.2,size,MAT.ink)
  })
}
// The golden arrow over the goal's door. Its point is the bottom of the picture.
const marker=()=>baked.get('goal')||paint('goal',18,20,g=>{
  shape(g,[[4,1],[14,1],[14,9],[18,9],[9,19.5],[0,9],[4,9]],DARK)
  shape(g,[[5.2,2.2],[12.8,2.2],[12.8,10.2],[15.6,10.2],[9,17.8],[2.4,10.2],[5.2,10.2]],'#ffc93f')
  shape(g,[[5.2,2.2],[8,2.2],[8,14.6],[9,17.8],[2.4,10.2],[5.2,10.2]],'#fff0a0')
})
const step=way=>baked.get('step'+way)||paint('step'+way,20,20,g=>{ g.lineWidth=2.4; g.lineCap='round'; g.lineJoin='round'; g.strokeStyle='#fff7d8'; g.translate(10,10); g.rotate(way*Math.PI/2)
  g.beginPath(); g.moveTo(-6,3); g.lineTo(0,-3); g.lineTo(6,3); g.stroke() })

const put=(c,b,x,y)=>{ c.imageSmoothingEnabled=true; c.drawImage(b.image,x-b.w/2,y-b.h/2,b.w,b.h); c.imageSmoothingEnabled=false }

// ---- Placing ----
// What to draw for one gate: {kind, text, way, x, y (middle of the board), foot, look}, or null when
// the building already shows its name.
export function boardOf(g,map,nameOf) {
  const cols=map.rows[0].length, rows=map.rows.length, x=g.x*T+12
  if(g.kind==='stairs') return {kind:'stairs',x,y:14,foot:70}  // its sign is part of the room
  // Rooms with a front wall: the sign hangs on it beside the door, where nobody can stand before it.
  if(g.kind==='exit'&&map.room) return {kind:'exit',text:g.sign||nameOf(g.to),x,y:g.y*T+(rows>12?-21:20),foot:-1,beside:x<cols*T*.62?1:-1}
  if(g.kind==='exit') return {kind:'exit',text:g.sign||nameOf(g.to),x,
    y:rows>12?g.y*T-21:g.y*T+13,foot:-1}  // in tall rooms the buttons of the page cover the step below the door
  if(g.kind==='door') {
    const [,,look]=map.buildings.find(b=>b[0]===g.x&&b[1]===g.y-1)||[], p=plateOf(look), v=g.y*T-3
    return {kind:'door',text:p&&g.name,x,y:v-(p?p[0]:46),foot:v+.5,look:p&&PLAQUES[p[1]],house:look}
  }
  const [u,v]=postOf(g,heading(g,cols,rows))
  // The board of a ferry that has its own place ashore points at the boat, not at the edge of the map.
  const way=g.ferry&&g.post?(g.y*T+12<v-T?0:g.y*T+12>v+T?2:g.x*T+12>u?1:3):heading(g,cols,rows)
  return {kind:'gate',text:nameOf(g.to),way,x:u,y:v-31,foot:v}
}
const sizeOf=big=>big?12:9.5, keyOf=(b,size)=>b.kind+size+b.text+(b.way??'')+(b.look?.back||'')
// The name over the door of gate i, as a box that no hint may cover (labels.js), or null.
export function doorSign(map,nameOf,i,big) {
  const b=layout(map,nameOf)[i], p=b?.kind==='door' && b.text && baked.get(keyOf(b,sizeOf(big)))
  return p ? [b.x-p.w/2,b.y-p.h/2,b.x+p.w/2,b.y+p.h/2,FACE] : null
}
const layouts=new WeakMap()
function layout(map,nameOf) {
  if(!layouts.has(map)) layouts.set(map,map.gates.map(g=>boardOf(g,map,nameOf)))
  return layouts.get(map)
}

// objects take [sort, draw]; shown(i) says whether a gate is open now; people are the positions of
// the trainers here. A board sorts behind trainers close to it, so it never covers them or the hint
// over their heads, and it turns pale while someone walks behind the house.
export function draw(art,c,objects,{map,nameOf,shown,goal,mute,region,people,view,t,big}) {
  const size=sizeOf(big), exits=map.gates[0]?.kind==='exit'
  layout(map,nameOf).forEach((b,i)=>{
    if(b.x<view.x-90||b.x>view.x+view.w+90||b.y<view.y-50||b.y>view.y+view.h+60||!shown(i)||b.house&&!painted(b.house)) return
    const key=keyOf(b,size)
    let picture=b.text&&baked.get(key)
    if(b.text&&!picture) {
      if(!art.mayBake()) return
      picture=b.kind==='exit'?mat(key,b.text,size,!!map.gates[i].stairs):b.kind==='door'?plate(key,b.text,b.look,size):plank(key,b.text,b.way,size)
    }
    const ours=goal&&(goal.via===i||goal.via==null&&goal.z!==region&&map.gates[i].to===goal.z)
    // The way out stays readable: no text over its sign or its arrow (labels.js).
    if(b.kind==='exit') {
      const u=picture&&b.x+(b.beside?b.beside*(picture.w/2+23):0)
      if(picture) keepFree([u-picture.w/2,b.y-picture.h/2,u+picture.w/2,b.y+picture.h/2])
      if(ours) keepFree([b.x-10,b.y-36,b.x+10,b.y-9])
    }
    // The name over a door stays readable as well: hints go under the feet there.
    if(b.kind==='door'&&picture) keepFree([b.x-picture.w/2,b.y-picture.h/2+5,b.x+picture.w/2,b.y+picture.h/2])
    const near=people.filter(([x,y])=>Math.abs(x-b.x)<74&&y>b.foot-60&&y<b.foot+70)
    // A name on a house front belongs to the house: sorted behind somebody at its side, the house covered it.
    const sort=exits?-1:b.kind==='door'?b.foot:Math.min(b.foot,...near.map(([,y])=>y-.5))
    const hidden=b.kind==='door'&&people.some(([x,y])=>Math.abs(x-b.x)<50&&y<b.foot-8&&b.foot-y<74)
    if(b.kind==='gate'&&!mute) objects.push([-3,()=>{ const g=map.gates[i]; c.globalAlpha=.34+.26*Math.sin(t*2.6); put(c,step(b.way),g.x*T+12,g.y*T+12); c.globalAlpha=1 }])
    objects.push([sort,()=>{
      if(hidden) c.globalAlpha=.4
      if(b.kind==='gate') {
        art.oval(b.x,b.foot+1,7,2.4,'#14334255')
        art.rect(b.x-2.5,b.foot-32,5,33,DARK); art.rect(b.x-1.5,b.foot-32,3,32,'#a5673c'); art.rect(b.x-1.5,b.foot-32,1,32,'#dda263')
      }
      if(picture) put(c,picture,b.x+(b.beside?b.beside*(picture.w/2+23):0),b.y)
      if(ours) put(c,marker(),b.x,b.y-(b.kind==='exit'?20:picture?picture.h/2+13:20)-Math.abs(Math.sin(t*3.4))*5)
      c.globalAlpha=1
    }])
  })
}
