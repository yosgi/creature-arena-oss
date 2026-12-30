// The houses of Maple Bridge and the huts of the fishing village: which picture belongs to which
// room, and what moves in it. The walls and low furniture are baked into the room's picture; tall
// pieces are baked on their own and sorted with the people, so one can walk behind them.
// Everything that happens comes from the server (stories/homes.py) with its time, so both halves
// of a screen show the same.
import { wrap } from '../town.js'
import { kit, since } from './kit.js'
import { TOWN_HOMES } from './town_homes.js'
import { BAY_HOMES } from './bay_homes.js'
import { SIGNS } from './sprout.js'
import { REMADE } from './remade.js'
import { nearBy } from '../world/watcher.js'
import { keepFree, resident } from '../world/labels.js'
import { onTop, SAYS } from '../world/on_top.js'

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

// A line is laid out and painted once; its tail is drawn apart, so that a bubble moved aside from the
// buttons at the edge still points at whoever speaks.
const lines=new Map(), FONT="800 9px 'Avenir Next Rounded','PingFang SC','Noto Sans SC',system-ui,sans-serif"
function saying(art,g,text) {
  if(!lines.has(text)) {
    if(lines.size>40) lines.clear()
    const rows=wrap(text.replace(/^「|」$/g,''),14).split('\n'); g.font=FONT
    const w=Math.ceil(Math.max(...rows.map(r=>g.measureText(r).width)))+18, h=rows.length*12+10
    lines.set(text,{w,h,image:art.bake(w*4,h*4,c=>{ c.scale(4,4); c.fillStyle='#5a2c26'; c.beginPath(); c.roundRect(0,0,w,h,6); c.fill(); c.fillStyle='#fffdf6'; c.beginPath(); c.roundRect(1.4,1.4,w-2.8,h-2.8,5); c.fill(); c.fillStyle='#5a2c26'; c.font=FONT; c.textAlign='center'; c.textBaseline='middle'; rows.forEach((r,n)=>c.fillText(r,w/2,11.5+n*12)) })})
  }
  return lines.get(text)
}
// Things on the wall speak from below, so that the bubble does not hide what they do.
const BELOW=new Set(['home_taste','home_floss','home_bells','home_light','home_ring','home_stamp','home_mist','home_soup','home_net','home_print','home_shell','home_lamp','sprout_pudding'])
const BUTTONS=48 // width of the buttons at the outer edges of the screen, in world pixels

export function drawHome(art,g,objects,id,region,s,pos,t,ids,view) {
  const trip=s.scene.trip, room=ALL[id]||{}
  if(!ALL[id] && !trip?.homes) return false
  const h=trip?.homes||{t,acts:{},says:[]}, now=clock(h,t)
  for(const p of pieces.get(id)||[]) objects.push([p.y,()=>g.drawImage(p.image,p.x,p.top)])
  if(room.forms) art.loadWild(room.forms,['Walk','Idle'])
  // A creature with its feet at x, y.
  const pet=(kind,x,y,{face=0,scale=.8,walk=false,phase=now,lift=0,sort=y}={})=>{ if(ids[kind]!=null) objects.push([sort,()=>art.sprite(ids[kind],x,y-lift,face,walk?'Walk':'Idle',scale,phase,false,true)]) }
  room.live?.({art,g,k:kit(art,g),objects,now,t,h,s,trip,ids,pet,put:(y,fn)=>objects.push([y,fn]),since:key=>since(h.acts,key,now),by:key=>h.acts[key]?.[2]||0,count:key=>h.acts[key]?.[0]||0,
    people:pos.filter((p,i)=>p&&s.players[i].region===region)})
  const says=new Map(h.says)
  for(const q of trip?.spots||[]) if(q.home && q.outfit) {
    const x=q.x*24+12, y=q.y*24+12, near=nearBy(pos.filter((p,i)=>p&&s.players[i].region===region),x,y,60)
    const face=near ? (8+Math.round(Math.atan2(x-near[0],near[1]-y)*4/Math.PI))%8 : 0, hop=says.has(q.id)?Math.abs(Math.sin(now*7))*1.6:0
    keepFree(resident(x,y))
    objects.push([y,()=>art.hero(art.dressed(q.trainer,q.outfit),x,y-hop,face,null,.95)])
  }
  // Lines last, over everything. The newest keeps its place; one said just before moves up out of its way, or
  // goes when there is no room.
  const placed=trip?.sprout?.code?.length ? [SIGNS] : []
  for(const [key,text] of [...h.says].reverse()) {
    const q=trip.spots.find(p=>p.id===key)
    if(!q) continue
    const {image,w,h:tall}=saying(art,g,text), at=q.x*24+12, low=BELOW.has(key) || key==='sprout_guide' && !!trip.sprout && (!!trip.sprout.show || trip.sprout.pads.some(p=>p>=0)), // above the guide are those who stand before the mirror
      side=view.w-w>BUTTONS*2?BUTTONS:3
    const x=clamp(at,view.x+w/2+side,Math.max(view.x+w/2+side,view.x+view.w-w/2-side)), foot=clamp(at,x-w/2+9,x+w/2-9)
    let y=low?q.y*24+36:Math.max(view.y+3,q.y*24+12-(q.outfit?37:room.over?.[key]??40)-tall-6)
    const over=placed.filter(([a,b,c,d])=>x-w/2<c+3 && x+w/2>a-3 && y<d+8 && y+tall>b-8)
    if(over.length) {
      const up=Math.min(...over.map(r=>r[1]))-tall-9
      if(low || up<view.y+3 || y-up>46) continue
      y=up
    }
    placed.push([x-w/2,y,x+w/2,y+tall])
    const edge=low?y+1.4:y+tall-1.4, tip=low?y-6:y+tall+6
    keepFree([x-w/2,y,x+w/2,y+tall]) // the key hints of the players stay off what is said
    onTop(g,()=>{ // above the name tags, which else lie on the words
      g.fillStyle='#5a2c26'; g.beginPath(); g.moveTo(foot-5,edge); g.lineTo(foot+5,edge); g.lineTo(foot+(at-foot)*.2,tip); g.fill(); g.imageSmoothingEnabled=true; g.drawImage(image,x-w/2,y,w,tall); g.imageSmoothingEnabled=false
      g.fillStyle='#fffdf6'; g.beginPath(); g.moveTo(foot-3.2,edge); g.lineTo(foot+3.2,edge); g.lineTo(foot+(at-foot)*.2,tip+(low?2.4:-2.4)); g.fill()
    },SAYS)
  }
  return !!ALL[id] && !REMADE[id]  // town_rooms.js adds what happens in those
}
