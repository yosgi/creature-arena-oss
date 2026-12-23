// The houses of Maple Bridge and the huts of the fishing village: which picture belongs to which
// room, and what moves in it. The walls and low furniture are baked into the room's picture; tall
// pieces are baked on their own and sorted with the people, so one can walk behind them.
// Everything that happens comes from the server (stories/homes.py) with its time, so both halves
// of a screen show the same.
import { bubble, wrap } from '../town.js'
import { kit, since } from './kit.js'
import { TOWN_HOMES } from './town_homes.js'
import { BAY_HOMES } from './bay_homes.js'
import { REMADE } from './remade.js'

const ALL={...TOWN_HOMES,...BAY_HOMES,...REMADE}, pieces=new Map(), clamp=(v,a,b)=>Math.max(a,Math.min(b,v))
export const isHome=id=>!!ALL[id]
export const homeLights=id=>ALL[id]?.lights?.map(([x,y,r,color='#ffdf8a'])=>({x,y,r,color}))
export function homeRoom(art,id,map) {
  const room=ALL[id]
  if(!room) return null
  pieces.set(id,(room.tall||[]).map(([y,x,top,w,h,paint])=>({y,x,top,image:art.bake(w,h,g=>{ g.translate(-x,-top); paint(kit(art,g)) })})))
  return art.bake(map.rows[0].length*24,map.rows.length*24,g=>room.paint(kit(art,g),map))
}

// The server's clock on this page: snapshots arrive 30 times a second, frames in between go on by
// the local clock.
let offset=null
function clock(h,t) {
  const now=h.t-t
  if(offset===null || Math.abs(now-offset)>.4) offset=now
  else offset+=(now-offset)*.04
  return t+offset
}

// A line is laid out and painted once.
const lines=new Map()
function saying(art,text) {
  if(!lines.has(text)) {
    if(lines.size>40) lines.clear()
    const rows=wrap(text.replace(/^「|」$/g,''),14), h=rows.split('\n').length*12+18, w=190
    lines.set(text,{w,h,image:art.bake(w*4,h*4,g=>{ g.scale(4,4); bubble(g,rows,w/2,h-7) })})
  }
  return lines.get(text)
}

export function drawHome(art,g,objects,id,region,s,pos,t,ids,view) {
  const trip=s.scene.trip, room=ALL[id]||{}
  if(!ALL[id] && !trip?.homes) return false
  const h=trip?.homes||{t,acts:{},says:[]}, now=clock(h,t)
  for(const p of pieces.get(id)||[]) objects.push([p.y,()=>g.drawImage(p.image,p.x,p.top)])
  if(room.forms) art.loadWild(room.forms,['Walk','Idle'])
  // A creature with its feet at x, y.
  const pet=(kind,x,y,{face=0,scale=.8,walk=false,phase=now,lift=0,sort=y}={})=>{ if(ids[kind]!=null) objects.push([sort,()=>art.sprite(ids[kind],x,y-lift,face,walk?'Walk':'Idle',scale,phase,false,true)]) }
  room.live?.({art,g,k:kit(art,g),objects,now,h,s,trip,ids,pet,put:(y,fn)=>objects.push([y,fn]),since:key=>since(h.acts,key,now),by:key=>h.acts[key]?.[2]||0,count:key=>h.acts[key]?.[0]||0,
    people:pos.filter((p,i)=>p&&s.players[i].region===region)})
  const says=new Map(h.says)
  for(const q of trip?.spots||[]) if(q.home && q.outfit) {
    const x=q.x*24+12, y=q.y*24+12, near=pos.find((p,i)=>p&&s.players[i].region===region&&Math.hypot(p[0]-x,p[1]-y)<60)
    const face=near ? (8+Math.round(Math.atan2(x-near[0],near[1]-y)*4/Math.PI))%8 : 0, hop=says.has(q.id)?Math.abs(Math.sin(now*7))*1.6:0
    objects.push([y,()=>art.hero(art.dressed(q.trainer,q.outfit),x,y-hop,face,null,.95)])
  }
  // Lines last, over everything.
  for(const [key,text] of h.says) {
    const q=trip.spots.find(p=>p.id===key)
    if(!q) continue
    const {image,w,h:tall}=saying(art,text), x=clamp(q.x*24+12,view.x+w/2+2,Math.max(view.x+w/2+2,view.x+view.w-w/2-2)), y=Math.max(view.y+tall+2,q.y*24+12-(q.outfit?37:room.over?.[key]??40))
    objects.push([9999,()=>g.drawImage(image,x-w/2,y-tall,w,tall)])
  }
  return !!ALL[id] && !REMADE[id]  // town_rooms.js adds what happens in those
}
