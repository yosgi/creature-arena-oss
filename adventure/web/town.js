// Maple Bridge outdoors: the loop train, paving and street scenery, passers-by, stalls and activity
// grounds, evening shows, and the rails and leaf piles in the maple forest. Buildings are in
// town_art.js, interiors in town_rooms.js, panels and keys of the minigames in town_games.js.
// Trains, people and fountains depend only on the server time (trip.town.t), so both halves of a
// screen and both computers see the same. Timetable and loop geometry come from index.town.train
// (public in town_train.py); trainAt / carAt are its translation.
import { lampOn, starsOut } from './maps/maple_bridge_eggs.js'
import { hall } from './maps/maple_state.js'
import { houses } from './maps/maple_bridge_life.js'
import { freight } from './maps/maple_bridge_things.js'
import { person, umbrella } from './maps/maple_bridge_people.js'
import { deskLady } from './town_rooms.js'
import { tr } from './i18n.js'
import { above as aboveTail, mine } from './world/labels.js'
import { onTop, SAYS } from './world/on_top.js'
import { faceNear } from './world/watcher.js'
import {TOWN_KINDS,drawBuilding,buildingGlow,wheelAt,carouselAt} from './town_art.js'


let index=null, T=null
export function configure(data) { index=data; T=data?.town||null }
export const isTown=z=>!!T && z===T.zone
export const isWood=z=>!!T && z===T.wood
export const ours=kind=>TOWN_KINDS.has(kind)
const TILE=24, PI=Math.PI
const mod=(a,b)=>((a%b)+b)%b
const clamp=(v,a,b)=>Math.max(a,Math.min(b,v))
const face8=(dx,dy)=>(8+Math.round(Math.atan2(-dx,dy)*4/PI))%8
// Creatures that appear here, loaded on the first visit.
const EXTRAS=['pichu','sentret','mapleling','magikarp','eevee','marill','igglybuff','pidgey','chikorita','togepi','jigglypuff','vulpix','growlithe','psyduck','butterfree']
let asked=false
export function prepare(art) {
  if(asked) return
  asked=true
  art.loadWild(EXTRAS.filter(k=>index.forms[k]),['Walk','Idle','Sleep']).catch(()=>{})
}

// ---- Clock ----
let offset=null, lastStamp=null
// Called every frame: nudges the clock towards each new server time, and jumps when it is far off
// (just entered or reconnected).
export function sync(trip,t) {
  const now=trip?.town?.t
  if(trip?.town?.drawings) { hall.drawings=trip.town.drawings; hall.paint=(art,g,x,y,d)=>doodle(art,g,x,y,d,.33) }
  if(now==null || now===lastStamp) return
  lastStamp=now
  const want=now-t
  offset=offset==null || Math.abs(want-offset)>.6 ? want : offset+(want-offset)*(want>offset?.25:.03)
}
// How many seconds the little train is behind its timetable, and since when it stands without light, or null
// (stories/maple_eggs.py). Every caller asks clock() first, which brings the newest numbers.
let rail=[0,null]
export const clock=(trip,t)=>{ if(trip?.town?.rail) rail=trip.town.rail; return offset==null ? trip?.town?.t||0 : t+offset }

// ---- Loop train ----
function travelled(t,gap) {
  const {speed:v,ease:e}=T.train, total=gap/v+e
  if(t<=0) return 0
  if(t>=total) return gap
  if(t<e) return v/e/2*t*t
  if(t>total-e) return gap-v/e/2*(total-t)**2
  return v*(t-e/2)
}
export function trainAt(now) {
  const {lap,legs}=T.train, t=mod((rail[1]??now)-rail[0],lap)
  for(let n=0;n<legs.length;n++) {
    const [go,arrive,start,gap]=legs[n]
    if(t<go) return {d:start,stop:n,next:n,left:go-t}
    if(t<arrive) return {d:start+travelled(t-go,gap),stop:null,next:(n+1)%legs.length,left:arrive-t}
  }
  return {d:legs[0][2],stop:0,next:0,left:0}
}
export function trackAt(d) {
  const {track,length,radius:q}=T.train
  d=mod(d,length)
  for(const [kind,size,[x,y],a] of track) {
    if(d<=size) {
      if(kind==='line') return [x+Math.cos(a)*d,y+Math.sin(a)*d,a]
      const k=a+d/q
      return [x+Math.cos(k)*q,y+Math.sin(k)*q,k+PI/2]
    }
    d-=size
  }
  return [0,0,0]
}
export const carAt=(now,n)=>trackAt(trainAt(now).d-n*T.train.car)
export function woodCars(now) {
  const [every,speed,cars,y,length]=T.train.wood, n=Math.floor(now/every), head=mod(now,every)*speed-60
  if(head-cars*T.train.car>length+60) return []
  return Array.from({length:cars},(_,k)=>n%2 ? [length-head+k*T.train.car,y,PI] : [head-k*T.train.car,y,0])
}
// Which carriage and seat: a passenger's position on the map.
const SEAT=[-13,12]
function seatAt(now,car,i) {
  const [x,y,a]=carAt(now,car), s=car===0 ? -15+i*9 : SEAT[i]
  return [x+Math.cos(a)*s,y+Math.sin(a)*s,a]
}
export function rider(trip,i,t) {
  const ride=trip?.town?.rides?.[i]
  return ride ? seatAt(clock(trip,t),ride.car,i) : null
}

// A carriage is a rotated rectangle on the ground, extruded upwards; the south sides are visible,
// also in turns.
const mix=(hex,k)=>{
  const n=parseInt(hex.slice(1),16), f=v=>clamp(Math.round(k>0?v+(255-v)*k:v*(1+k)),0,255)
  return '#'+[n>>16,n>>8&255,n&255].map(v=>f(v).toString(16).padStart(2,'0')).join('')
}
function corners(x,y,a,back,front,wide) {
  const c=Math.cos(a), s=Math.sin(a)
  return [[back,-wide],[front,-wide],[front,wide],[back,wide]].map(([u,v])=>[x+c*u-s*v,y+s*u+c*v])
}
function poly(g,points,color,edge) {
  g.beginPath()
  points.forEach(([x,y],n)=>n?g.lineTo(x,y):g.moveTo(x,y))
  g.closePath()
  g.fillStyle=color
  g.fill()
  if(edge) { g.strokeStyle=edge; g.lineWidth=1; g.stroke() }
}
// The walls facing south. paint(draw point, length, direction) adds windows and gold trim.
function walls(g,pts,low,high,color,paint) {
  for(let n=0;n<4;n++) {
    const [ax,ay]=pts[n], [bx,by]=pts[(n+1)%4], len=Math.hypot(bx-ax,by-ay)
    const ny=-(bx-ax)/len*-1, nx=(by-ay)/len
    // Corners run clockwise with outer normal (dy, -dx); draw only walls facing south.
    const south=-(bx-ax)/len
    if(south<=.02) continue
    const shade=mix(color,-.24*(1-south)-(nx>0?.06:0))
    poly(g,[[ax,ay-low],[bx,by-low],[bx,by-high],[ax,ay-high]],shade,'#2c2233')
    paint?.((u,h)=>[ax+(bx-ax)*u,ay+(by-ay)*u-h],len,n,shade)
  }
}
const quad=(g,at,u0,u1,h0,h1,color)=>poly(g,[at(u0,h0),at(u1,h0),at(u1,h1),at(u0,h1)],color)
const PAINT=['#b8322f','#2d7f86','#d8912c','#6b4f96','#c4472f']
const GOLD='#ffd36b', DARK='#2c2233'

function wheels(art,g,x,y,a,roll) {
  g.save(); g.globalAlpha=.32
  poly(g,corners(x+3,y+4,a,-24,24,13),'#132630')
  g.restore()
  const c=Math.cos(a), s=Math.sin(a)
  if(Math.abs(c)<.35) return
  for(const u of [-14,14]) {
    const px=x+c*u-s*11*Math.sign(c||1), py=y+s*u+Math.abs(c)*11
    art.oval(px,py,4.2,4.2,DARK); art.oval(px,py,2.8,2.8,'#8a8f98')
    art.line(px,py,px+Math.cos(roll)*2.6,py+Math.sin(roll)*2.6,'#e9edf2',1)
  }
}
// who: passengers of this carriage [{u position along it, draw(x,y)}].
function carriage(art,g,n,x,y,a,roll,who,names,lit) {
  const color=PAINT[n%PAINT.length], pts=corners(x,y,a,-21,21,11)
  wheels(art,g,x,y,a,roll)
  poly(g,pts.map(([u,v])=>[u,v-3]),mix(color,-.5),DARK)
  poly(g,corners(x,y,a,-18,18,8.5).map(([u,v])=>[u,v-4]),'#6d4630')
  const c=Math.cos(a), s=Math.sin(a)
  // Seat backs, two rows per carriage.
  for(const u of [-19,-3,13]) {
    const p=corners(x+c*u,y+s*u,a,-1.5,1.5,8.5)
    poly(g,[...p.map(([q,w])=>[q,w-10])],'#e0a45c','#5a3524')
  }
  who.map(p=>({...p,x:x+c*p.u-s*(p.v||0),y:y+s*p.u+c*(p.v||0)})).sort((p,q)=>p.y-q.y).forEach(p=>p.draw(p.x,p.y-2))
  walls(g,pts,2,12,color,(at,len,_,shade)=>{
    quad(g,at,0,1,9.5,11.5,GOLD)
    const many=Math.max(1,Math.round(len/12))
    for(let k=0;k<many;k++) quad(g,at,(k+.18)/many,(k+.82)/many,4,8,mix(shade,.22))
  })
  // The north side is only a gold line, which shows that the carriage is open.
  g.strokeStyle=GOLD; g.lineWidth=1.4; g.beginPath()
  pts.forEach(([u,v],k)=>k?g.lineTo(u,v-12):g.moveTo(u,v-12)); g.closePath(); g.stroke()
  for(const [u,v] of pts) { art.rect(u-1,v-20,2,9,DARK); art.oval(u,v-21,1.8,1.8,lit?'#fff3b0':'#ffdf8c') }
  if(names) {
    const text=names.filter(Boolean).join(' & ')
    g.font='bold 7px system-ui'; g.textAlign='center'
    const w=Math.max(26,g.measureText(text).width+10), py=Math.max(...pts.map(p=>p[1]))-9
    art.rect(x-w/2-1,py-1,w+2,11,DARK); art.rect(x-w/2,py,w,9,'#fff2cf')
    g.fillStyle='#9b2f28'; g.fillText(text,x,py+7)
  }
}
function engine(art,g,x,y,a,roll,who,lit) {
  const c=Math.cos(a), s=Math.sin(a), red=PAINT[0]
  wheels(art,g,x,y,a,roll)
  const cab=()=>{
    const pts=corners(x,y,a,-22,-3,12)
    poly(g,pts.map(([u,v])=>[u,v-3]),'#5e2023',DARK)
    who.map(p=>({...p,x:x+c*p.u,y:y+s*p.u})).sort((p,q)=>p.y-q.y).forEach(p=>p.draw(p.x,p.y-1))
    walls(g,pts,2,15,red,at=>{ quad(g,at,0,1,12.5,14.5,GOLD); quad(g,at,.25,.75,5,10,mix(red,.25)) })
    for(const [u,v] of pts) art.rect(u-1,v-38,2,24,DARK)
    const roof=corners(x,y,a,-24,-1,14).map(([u,v])=>[u,v-37])
    walls(g,roof.map(([u,v])=>[u,v+37]),37,40,'#8e2527')
    poly(g,roof.map(([u,v])=>[u,v-3]),'#d9493c',DARK)
    poly(g,corners(x,y,a,-20,-5,9).map(([u,v])=>[u,v-41]),'#ef7a5c')
  }
  const boiler=()=>{
    const pts=corners(x,y,a,-4,22,9.5)
    walls(g,pts,3,20,red,(at,len)=>{
      quad(g,at,0,1,5,7,GOLD)
      for(let k=1;k<4;k++) if(len>20) quad(g,at,k/4-.02,k/4+.02,4,20,GOLD)
    })
    poly(g,pts.map(([u,v])=>[u,v-20]),mix(red,.1),DARK)
    poly(g,corners(x,y,a,-4,20,5).map(([u,v])=>[u,v-21]),mix(red,.32))
    // Round headlight and small nose.
    const fx=x+c*23, fy=y+s*23
    if(s>-.5) { art.oval(fx,fy-12,6*Math.max(.35,Math.abs(s)),7,DARK); art.oval(fx,fy-12,4.6*Math.max(.35,Math.abs(s)),5.6,'#ffe9a0') }
    if(lit) art.glow(fx+c*10,fy+s*10-8,26,'#fff0a0aa')
    // Brass dome and chimney.
    const dx=x+c*4, dy=y+s*4; art.oval(dx,dy-24,5,5,DARK); art.oval(dx,dy-24.5,3.8,3.8,'#ffcf5c')
    const hx=x+c*15, hy=y+s*15
    art.rect(hx-3.5,hy-36,7,16,DARK); art.rect(hx-2.5,hy-35,5,15,'#4a4653'); art.rect(hx-5.5,hy-39,11,5,DARK); art.rect(hx-4.5,hy-38,9,3,GOLD)
  }
  if(s>.15) { cab(); boiler() } else if(s<-.15) { boiler(); cab() } else { boiler(); cab() }
}
function steam(art,g,now,at,strong) {
  // Smoke leaves the chimney where it was at that moment, so it trails behind.
  for(let k=0;k<7;k++) {
    const age=mod(now*1.5+k/7*1.6,1.6)
    const [x,y,a]=at(now-age*.55), life=age/1.6
    g.globalAlpha=(1-life)*(strong?.9:.6)
    const r=3+life*(strong?13:9)
    art.oval(x+Math.cos(a)*15+Math.sin(k*9)*3*life,y+Math.sin(a)*15-39-life*26,r,r*.86,'#ffffff')
  }
  g.globalAlpha=1
}
// key: what somebody says; it keeps clear of the other labels (world/labels.js).
function bubble(g,text,x,y,color='#5a2c26',size=9,key='') {
  g.font='bold '+size+'px system-ui'; g.textAlign='center'
  const rows=text.split('\n'), w=Math.max(...rows.map(r=>g.measureText(r).width))+12, h=rows.length*(size+3)+7
  let mid=x
  // Placed now, written after the light with the names (world/on_top.js).
  if(key) { const at=aboveTail(key,x,y,w,h); mid=at[0]+w/2; y=at[1]+h; x=Math.max(at[0]+9,Math.min(at[0]+w-9,x)) }
  onTop(g,()=>{
    g.font='bold '+size+'px system-ui'; g.textAlign='center'
    g.fillStyle='#2c2233'; g.beginPath(); g.roundRect(mid-w/2-1,y-h-1,w+2,h+2,7); g.fill()
    g.beginPath(); g.moveTo(x-5,y); g.lineTo(x,y+6); g.lineTo(x+5,y); g.fill()
    g.fillStyle='#fffaf0'; g.beginPath(); g.roundRect(mid-w/2,y-h,w,h,6); g.fill()
    g.beginPath(); g.moveTo(x-4,y-1); g.lineTo(x,y+4); g.lineTo(x+4,y-1); g.fill()
    g.fillStyle=color; rows.forEach((r,n)=>g.fillText(r,mid,y-h+size+3+n*(size+3)))
  },SAYS)
}
// Wrap long sentences to two or three lines, so bubbles do not cross half the screen.
const CJK=/[\u3400-\u9fff]/
export function wrap(text,n=13) {
  const out=[]
  for(const part of text.split('\n')) {
    let rest=part
    if(!CJK.test(part)) { // letters are half as wide, and lines break between words
      let row=''
      for(const word of part.split(' ')) {
        if(row&&(row+' '+word).length>n*2) { out.push(row); row=word }
        else row=row?row+' '+word:word
      }
      out.push(row)
      continue
    }
    while(rest.length>n+2) {
      let cut=n
      for(let k=n+1;k>n-5;k--) if('，。；：！？、…」'.includes(rest[k-1])) { cut=k; break }
      while(cut>2&&'，。；：！？、…～」』）'.includes(rest[cut]))cut-- // no line starts with a closing mark
      out.push(rest.slice(0,cut)); rest=rest.slice(cut)
    }
    out.push(rest)
  }
  return out.join('\n')
}
export {bubble}

const PASSENGERS={2:[{look:0,outfit:'grandpa',u:-1,id:'grandpa'}],3:[{look:5,outfit:'rose_dress',u:0},{look:6,outfit:'trainer',u:-13}],1:[]}
// Passengers look out (south), in the engine ahead.
function drawTrain(art,g,objects,s,trip,view,now,t,ids,night) {
  if(rail[1]!=null) night=0  // the lamps are out
  const town=trip.town, at=n=>carAt(now,n), on=(x,y)=>x>view.x-70&&x<view.x+view.w+70&&y>view.y-40&&y<view.y+view.h+90
  const st=trainAt(now), roll=st.d/4
  const toot=now-town.toot<1.4, leaving=st.stop!=null && st.left<1.6
  for(let n=0;n<town.cars;n++) {
    const [x,y,a]=at(n)
    if(!on(x,y)) continue
    const who=[]
    for(const p of PASSENGERS[n]||[]) {
      if(p.id==='grandpa' && town.away) continue
      if((town.rides||[]).some((r,i)=>r?.car===n && Math.abs((n?SEAT[i]:0)-p.u)<8)) continue
      const awake=p.id==='grandpa' && (town.awake || town.says?.some(q=>q[0]==='grandpa'))
      who.push({u:p.u,draw:(u,v)=>{
        art.hero(art.dressed(p.look,p.outfit),u,v,0,null,.82)
        if(p.id==='grandpa' && !awake) { g.fillStyle='#fff8cc'; g.font='bold 8px system-ui'; g.fillText('Z z',u+10,v-26-Math.sin(t*2)*2) }
      }})
    }
    ;(town.rides||[]).forEach((r,i)=>{
      const p=s.players[i]
      if(!r || r.car!==n || !p) return
      const waving=now-r.wave<1.6
      who.push({u:n?SEAT[i]:-15+i*9,v:-3,draw:(u,v)=>{
        const hop=waving||toot&&!n?Math.abs(Math.sin(t*9))*3:0
        art.hero(art.dressed(p.look,p.outfit,p.accessories),u,v-hop,n?0:face8(Math.cos(a),Math.sin(a)),null,.86)
        if(waving) { const k=Math.sin(t*14)*3; art.oval(u+9+k*.4,v-24-hop,2.4,2.4,'#ffd9b0'); art.line(u+6,v-15,u+9+k*.4,v-22-hop,'#ffd9b0',2) }
      }})
      const id=ids[p.lead], box=art.imgs[id+'Idle']?.bounds
      if(n && box) who.push({u:SEAT[i]+(i?-1:1)*4,v:5,draw:(u,v)=>art.sprite(id,u,v-(waving?Math.abs(Math.sin(t*9+1))*3:0),0,'Idle',clamp(20/Math.max(box.width,box.height),.35,.7),t,!!p.shiny,true)})
    })
    objects.push([y+10,()=>n?carriage(art,g,n,x,y,a,roll,who,n===4?town.names:null,night):engine(art,g,x,y,a,roll,who,night)])
  }
  const [ex,ey]=at(0)
  if(on(ex,ey)) objects.push([ey+60,()=>{
    steam(art,g,now,q=>carAt(q,0),toot||leaving)
    if(toot||leaving) bubble(g,tr('呜——'),ex,ey-66-Math.abs(Math.sin(t*8))*2,'#b8322f',10)
  }])
}

// ---- Ground: paving, rails, bridges, race track. Baked in blocks of 8x8 tiles, at most 48 per
// region: larger ones take 50-100 ms ----
const AREA=8
const noise=(x,y)=>{ const v=Math.sin(x*127.1+y*311.7)*43758.5; return v-Math.floor(v) }
function district(x,y) { return y>=33 ? 'park' : x>=43 && y>=17 ? 'new' : x<22 && y>=17 ? 'market' : 'plaza' }
const PAVE={plaza:['#e2cba6','#d7bd95','#ecd8b6','#b99b78'],market:['#cf9b74','#c08a64','#dbaa82','#9a6c4e'],
  park:['#e4c48f','#d9b67f','#efd3a2','#b8945f'],new:['#c6d2d6','#b7c5cb','#d6dfe1','#8fa1aa']}
function paveCell(art,x,y,rows) {
  const {rect}=art, d=district(x,y), [a,b,light,edge]=PAVE[d], u=x*TILE, v=y*TILE
  const road=(i,j)=>'=+#'.includes(rows[j]?.[i]||'T')
  rect(u,v,TILE,TILE,edge)
  if(d==='market') {
    for(let j=0;j<4;j++) for(let i=-1;i<3;i++) {
      const px=Math.max(0,i*10+(j%2)*5), pw=Math.min(TILE,i*10+(j%2)*5+9)-px
      if(pw>0) rect(u+px,v+j*6,pw,5,noise(x*4+i,y*4+j)>.5?a:noise(i+x,j-y)>.4?b:light)
    }
  } else if(d==='new') {
    for(let j=0;j<2;j++) for(let i=0;i<2;i++) rect(u+i*12,v+j*12,11,11,noise(x*2+i,y*2+j)>.55?a:noise(x-i,y+j)>.5?light:b)
    if((x+y)%6===0) rect(u+5,v+5,2,2,'#7fe0d0')
  } else if(d==='park') {
    for(let j=0;j<3;j++) for(let i=0;i<3;i++) rect(u+i*8,v+j*8,7,7,noise(x*3+i,y*3+j)>.6?light:(i+j+x+y)%2?a:b)
  } else for(let j=0;j<3;j++) {
    const s=j%2?6:0
    for(let i=-1;i<2;i++) { const px=Math.max(0,i*12+s), pw=Math.min(TILE,i*12+s+11)-px; if(pw>0) rect(u+px,v+j*8,pw,7,noise(x*2+i,y*3+j)>.6?light:noise(x+i,y*7+j)>.45?a:b) }
  }
  // Kerb stones.
  if(!road(x,y-1)) { rect(u,v,TILE,3,'#f6ead0'); rect(u,v+3,TILE,1,edge) }
  if(!road(x,y+1)) { rect(u,v+TILE-3,TILE,3,'#f6ead0'); rect(u,v+TILE-1,TILE,1,edge) }
  if(!road(x-1,y)) rect(u,v,3,TILE,'#f6ead0')
  if(!road(x+1,y)) rect(u+TILE-3,v,3,TILE,'#f6ead0')
}
function rails(art,g,points,seen,step=8) {
  // points(d) gives [x,y,a]. All sleepers come before the rails, so they never cover them in turns.
  // Only what may touch the block is drawn; seen(x,y,margin) tells.
  const {length,at}=points
  for(let d=0;d<length;d+=step) {
    const [x,y,a]=at(d)
    if(!seen(x,y,20)) continue
    const c=Math.cos(a), s=Math.sin(a)
    g.lineCap='butt'
    art.line(x-s*11,y+c*11+1,x+s*11,y-c*11+1,'#3d2b2a',4.5)
    art.line(x-s*11,y+c*11,x+s*11,y-c*11,'#9a6a45',3)
  }
  for(const side of [-7,7]) for(const [w,color,dy] of [[4,'#3b3440',1],[2.4,'#aab4c0',0],[1,'#eef3f8',-.6]]) {
    g.strokeStyle=color; g.lineWidth=w; g.beginPath()
    let on=false
    for(let d=0;d<=length;d+=6) {
      const [x,y,a]=at(d), u=x-Math.sin(a)*side, v=y+Math.cos(a)*side+dy
      if(!seen(x,y,40)) on=false
      else if(on) g.lineTo(u,v)
      else { g.moveTo(u,v); on=true }
    }
    g.stroke()
  }
}
// The loop's points, worked out once: every block with a piece of it asks for all of them.
const lap=new Map()
const lapAt=d=>{ if(!lap.has(d)) lap.set(d,trackAt(d)); return lap.get(d) }
function groundTile(art,R,gx,gy) {
  const {rect,oval,line}=art, rows=R.map.rows, X=gx*AREA*TILE, Y=gy*AREA*TILE, size=AREA*TILE
  return art.bake(size,size,g=>{
    g.translate(-X,-Y)
    const seen=(x,y,m)=>x>X-m && x<X+size+m && y>Y-m && y<Y+size+m
    const each=fn=>{ for(let y=gy*AREA;y<Math.min(rows.length,(gy+1)*AREA);y++) for(let x=gx*AREA;x<Math.min(rows[0].length,(gx+1)*AREA);x++) fn(x,y,rows[y][x]) }
    if(isWood(R.z)) {
      const y=T.train.wood[3]
      each((x,j,k)=>{ if((j===29||j===30) && k!=='~') for(let n=0;n<5;n++) rect(x*TILE+noise(x,n+j)*22,j*TILE+(j===29?14:0)+noise(n,x)*10,3,2,['#a68d6d','#8e7659','#c2aa84'][n%3]) })
      each((x,j,k)=>{ if(j===T_WOOD_ROW && k==='~') { rect(x*TILE,y-13,TILE,27,'#5a3b2b'); rect(x*TILE,y-13,TILE,2,'#c58c55'); rect(x*TILE,y+12,TILE,2,'#c58c55') } })
      return rails(art,g,{length:64*TILE,at:d=>[d,y,0]},seen)
    }
    const race=T.race, inRace=(x,y)=>{ const e=k=>((x-race.x)/(race.rx+k))**2+((y-race.y)/(race.ry+k))**2; return e(1.1)<=1 && e(-1.1)>=1 }
    each((x,y,k)=>{
      if(k==='=' && !inRace(x,y) && y>5 || k==='#' && y>9) paveCell(art,x,y,rows)
      else if((k==='.'||k===',') && noise(x*3,y*5)>.62) {
        // Fallen red leaves and small flowers on the grass.
        for(let n=0;n<3;n++) { const u=x*TILE+noise(x,n)*20, v=y*TILE+noise(n,y+x)*20; oval(u,v,2.4,1.5,['#d9532f','#e88a35','#c23a34'][n]) }
      }
    })
    // A large maple leaf mosaic in the square, with the fountain at its centre.
    const [fx,fy]=T.fountain, px=(fx+.5)*TILE, py=fy*TILE
    oval(px,py,88,66,'#b1573f'); oval(px,py,84,62,'#f0dcb6'); oval(px,py,78,57,'#c96b46'); oval(px,py,75,54,'#e9cfa3')
    g.save(); g.translate(px,py+4)
    g.fillStyle='#c8553a'; g.beginPath()
    for(let n=0;n<11;n++) { const a=-PI/2+(n-5)*.5, r=n%2?70:38; g.lineTo(Math.cos(a)*r,Math.sin(a)*r*.74) }
    g.lineTo(6,30); g.lineTo(6,48); g.lineTo(-6,48); g.lineTo(-6,30); g.closePath(); g.fill(); g.restore()
    // Race track.
    const cx=race.x*TILE+12, cy=race.y*TILE+12, rx=race.rx*TILE, ry=race.ry*TILE
    // Paved tiles under the track become grass first, so no stone corners show outside the ellipse.
    each((x,y,k)=>{ if(k==='=' && inRace(x,y)) { rect(x*TILE,y*TILE,TILE,TILE,'#c1bb82'); for(let n=0;n<7;n++) rect(x*TILE+noise(x*3,n+y)*22,y*TILE+noise(n,x+y*5)*22,2,2,['#beb977','#c8c299','#707d5a','#84965a'][n%4]) } })
    const ring=(k,w,color)=>{ g.strokeStyle=color; g.lineWidth=w; g.beginPath(); g.ellipse(cx,cy,rx+k,ry+k,0,0,7); g.stroke() }
    ring(0,58,'#f6ead0'); ring(0,53,'#b4573c'); ring(0,50,'#c96a48')
    for(const k of [-13,0,13]) ring(k,1.4,'#f6dcc0')
    for(let n=0;n<8;n++) for(let m=0;m<3;m++) rect(cx-4+m*4,cy-ry-24+n*6,4,6,(n+m)%2?'#fff':'#2c2233')
    // Boardwalk by the lake and the old maple bridge.
    for(let y=34;y<36;y++) for(let x=7;x<20;x++) for(let n=0;n<4;n++) {
      rect(x*TILE+n*6,y*TILE,6,TILE,noise(x*4+n,y)>.5?'#b98352':'#ab7647'); rect(x*TILE+n*6,y*TILE,1,TILE,'#7b5033')
    }
    rect(7*TILE,34*TILE,13*TILE,3,'#e2b982'); rect(7*TILE,36*TILE-4,13*TILE,4,'#7b5033')
    const bx=13*TILE, bw=5*TILE
    rect(bx,23*TILE-3,bw,3*TILE+8,'#5a2a26')
    for(let n=0;n<bw/5;n++) rect(bx+n*5,23*TILE,4,3*TILE,['#c2553c','#cf6446','#b64a36'][n%3])
    rect(bx,24*TILE+8,bw,8,'#e9b36a40')
    // The loop. Tiles on bridges get a deck of sleepers first.
    for(const y of [8,16,32]) {
      // Stone piers in the water under it, with a little foam.
      for(const x of [14*TILE+1,15.5*TILE-6,17*TILE-13]) { rect(x-1,y*TILE+22,14,17,'#4a4650'); rect(x,y*TILE+24,12,13,'#8f8a90'); rect(x,y*TILE+24,4,13,'#b4aeb0'); rect(x,y*TILE+30,12,1,'#6a6670'); rect(x-3,y*TILE+37,18,2,'#d8f4f8aa') }
      rect(14*TILE-6,y*TILE-3,3*TILE+12,30,'#5a3b2b'); rect(14*TILE-6,y*TILE-3,3*TILE+12,3,'#c58c55'); rect(14*TILE-6,y*TILE+24,3*TILE+12,4,'#8a5a3a') }
    g.strokeStyle='#a58f74'; g.lineWidth=28; g.beginPath()
    for(let d=0;d<=T.train.length;d+=8) { const [x,y]=lapAt(d); g.lineTo(x,y) } g.closePath()
    g.globalAlpha=.55; g.stroke(); g.globalAlpha=1
    rails(art,g,{length:T.train.length,at:lapAt},seen)
    // The long-distance railway and its two platforms.
    const ly=8*TILE+12
    g.globalAlpha=.55; rect(2*TILE+6,ly-14,62*TILE,28,'#a58f74'); g.globalAlpha=1
    rails(art,g,{length:62*TILE,at:d=>[2*TILE+d,ly,0]},seen)
    freight(art,g,seen)
    for(const [x0,x1] of [[27,38],[48,54]]) { rect(x0*TILE,10*TILE,(x1-x0)*TILE,TILE-2,'#8f7a6a'); rect(x0*TILE,10*TILE,(x1-x0)*TILE,TILE-6,'#dccbb0'); rect(x0*TILE,10*TILE,(x1-x0)*TILE,3,'#ffd36b') }
    // Platforms of the loop: yellow line and paw prints.
    for(const s of T.train.stops) { const u=s.x*TILE+12, v=s.y*TILE+12; oval(u,v,15,10,'#fff2cf'); oval(u,v,12.5,8,'#c8553a'); oval(u,v+1.5,3.6,2.8,'#fff2cf'); for(const k of [-4.5,0,4.5]) oval(u+k,v-3+Math.abs(k)*.25,1.5,1.7,'#fff2cf') }
  })
}
const T_WOOD_ROW=30
// Where rails and planks lie over water cells: the light on the water leaves these out.
export function decks(z) {
  if(isWood(z)) return [[0,T.train.wood[3]-13,64*TILE,27]]
  return isTown(z) ? [[14*TILE-6,16*TILE-3,3*TILE+12,31],[14*TILE-6,32*TILE-3,3*TILE+12,31],[14*TILE-6,8*TILE-2,3*TILE+12,28]] : []
}
export function ground(art,c,R,view) {
  if(!T || !(isTown(R.z)||isWood(R.z))) return
  const {tiles}=R.town||={tiles:new Map(),calm:0}, size=AREA*TILE
  let whole=true
  for(let j=Math.max(0,Math.floor(view.y/size));j*size<Math.min(R.height,view.y+view.h);j++)
    for(let i=Math.max(0,Math.floor(view.x/size));i*size<Math.min(R.width,view.x+view.w);i++) {
      const key=i+','+j
      if(!tiles.has(key)) {
        // On arrival the entry fade hides the blocks that come a few frames later.
        whole=false
        if(!art.mayBake()) continue
        tiles.set(key,groundTile(art,R,i,j))
      }
      c.drawImage(tiles.get(key),i*size,j*size)
    }
  // Once the view is complete and houses and people had their turn, bake the rest ahead, nearest
  // first, so that walking never waits for a block.
  R.town.calm=whole ? R.town.calm+1 : 0
  if(R.town.calm<30 || R.town.done) return
  const cx=(view.x+view.w/2)/size-.5, cy=(view.y+view.h/2)/size-.5
  let next=null, best=1e9
  for(let j=0;j*size<R.height;j++) for(let i=0;i*size<R.width;i++) {
    const far=Math.hypot(i-cx,j-cy)
    if(far<best && !tiles.has(i+','+j)) { best=far; next=[i,j] }
  }
  if(!next) R.town.done=true
  else if(art.mayBake()) tiles.set(next.join(),groundTile(art,R,...next))
}

// ---- People in the street ----
// No route crosses the rails: [polyline in tiles, number of people, speed, with creature]. Position
// depends only on time.
const WALKS=[
  [[[10,24],[54,24]],5,30],[[[54,23.2],[18,23.2]],3,26],[[[18,25],[43,25],[43,26.4],[54,26.4]],3,28],
  [[[28,18.2],[36.5,18.2],[36.5,22.3],[28,22.3],[28,18.2]],3,22],[[[18,14],[59,14]],4,30],[[[59,14.6],[38,14.6]],2,24],
  [[[3.5,14.6],[12.5,14.6]],1,20],[[[13,18],[13,31]],2,22],[[[9.6,18],[9.6,31]],1,20],[[[23.6,24],[23.6,30.5]],1,22],[[[17.4,22],[17.4,27]],1,18],
  [[[21,33.8],[54,33.8]],4,28],[[[20,36],[20,44],[31,44.2],[32.6,41],[32.6,35]],3,24],[[[8,35],[19,35]],2,18],
  [[[46.5,21.6],[53,21.6]],2,20],[[[57.4,22],[60,22]],1,12],[[[5.6,22],[5.6,40]],2,20],[[[58,33.6],[58.6,37.2],[55.4,37.2]],2,16],
]
const PETS=['sentret','eevee','marill','pichu','mapleling','vulpix','growlithe','togepi','psyduck','chikorita']
const CLOTHES=['trainer','fisher','rose_dress','explorer','blue_dress','','baker','green_dress','festival','','purple_dress','wizard']
let crowd=null
function people() {
  if(crowd) return crowd
  crowd=[]
  for(const [points,many,speed] of WALKS) {
    const path=points.map(([x,y])=>[x*TILE+12,y*TILE+12]), legs=[]
    let length=0
    for(let n=1;n<path.length;n++) { const d=Math.hypot(path[n][0]-path[n-1][0],path[n][1]-path[n-1][1]); legs.push([length,d,path[n-1],path[n]]); length+=d }
    for(let k=0;k<many;k++) {
      const n=crowd.length, pace=speed*(.8+noise(n,3)*.5)
      crowd.push({legs,length,pace,start:noise(n,7)*length*2,lane:(noise(n,11)-.5)*14,look:(n*5+Math.floor(n/12)*3)%8,outfit:CLOTHES[n%CLOTHES.length],
        pet:noise(n,17)>.55?PETS[n%PETS.length]:null,rest:noise(n,19)*50,bag:noise(n,23)>.75})
    }
  }
  return crowd
}
function walkerAt(p,now) {
  // Walk and rest: 2.4 of every 9 seconds are a stop to look around.
  const beat=9, u=now+p.rest, k=Math.floor(u/beat), r=u-k*beat, gone=(k*(beat-2.4)+Math.min(r,beat-2.4))*p.pace+p.start
  const w=mod(gone,p.length*2), back=w>p.length, d=back?p.length*2-w:w
  const leg=p.legs.find(([a,l])=>d<=a+l)||p.legs.at(-1), q=clamp((d-leg[0])/leg[1],0,1), [a,b]=[leg[2],leg[3]]
  const dx=(b[0]-a[0])/leg[1], dy=(b[1]-a[1])/leg[1], s=back?-1:1
  return {x:a[0]+(b[0]-a[0])*q-dy*p.lane,y:a[1]+(b[1]-a[1])*q+dx*p.lane,dx:dx*s,dy:dy*s,moving:r<beat-2.4}
}
// What somebody in the street says who stops beside a trainer, by day, in the evening and in the rain.
const REMARKS=()=>[[tr('今天的糖饼又多放了糖。'),tr('车来了！……不是这班。'),tr('你们也是来坐小火车的？'),tr('买完糖饼，再去看一眼喷泉。'),tr('哎，你的伙伴真精神。'),tr('借过借过，面包要凉了。')],
  [tr('灯一亮，就不想回家了。'),tr('再走一圈就回去。……再一圈。'),tr('晚上的风里有糖味。')],[tr('雨声真好听。'),tr('伞下面还有地方！')]]
const BROLLIES=['#c9553f','#3f7f8f','#e0a83c','#7a5aa0','#6a9a58','#e58fa8']
// People of the street who are near come to the stage of the contest, stand before it and then go on with their
// way. PLACES: pixels from the middle of the stage; rows: the map, for they only set out where the way is free.
const PLACES=[[-46,734],[46,734],[-72,728],[72,728],[-17,754],[17,754],[-60,756],[60,756]], COME=100, FROM=420
const crowdAt=new Map() // number in the crowd -> {place, x, y, dx, dy, moving, off}
let crowdSeen=0
function audience(on,now,share,rows) {
  const dt=clamp(now-crowdSeen,0,.1), u=37*TILE+12, free=(x,y)=>'.=+,'.includes(rows[Math.floor(y/TILE)]?.[Math.floor(x/TILE)]||'#')
  const clearWay=(a,b,c,d)=>{ const n=Math.ceil(Math.hypot(c-a,d-b)/8)||1; for(let k=0;k<=n;k++) if(!free(a+(c-a)*k/n,b+(d-b)*k/n)) return false; return true }
  if(Math.abs(now-crowdSeen)>5) crowdAt.clear()
  if(!dt && crowdAt.size) return
  crowdSeen=now
  if(on) PLACES.forEach(([a,b],place)=>{
    if([...crowdAt.values()].some(q=>q.place===place)) return
    const near=people().map((p,n)=>({n,w:walkerAt(p,now)})).filter(q=>q.n%10/10<share && !crowdAt.has(q.n) && Math.hypot(q.w.x-u-a,q.w.y-b)<FROM)
      .sort((p,q)=>Math.hypot(p.w.x-u-a,p.w.y-b)-Math.hypot(q.w.x-u-a,q.w.y-b)).find(q=>clearWay(q.w.x,q.w.y,u+a,b))
    if(near) crowdAt.set(near.n,{place,x:near.w.x,y:near.w.y,dx:0,dy:-1,moving:true,off:false})
  })
  for(const [n,q] of crowdAt) {
    const w=walkerAt(people()[n],now), [a,b]=PLACES[q.place]
    if(!on && !q.off && clearWay(q.x,q.y,w.x,w.y)) q.off=true
    if(on) q.off=false
    const [x,y]=q.off?[w.x,w.y]:[u+a,b], d=Math.hypot(x-q.x,y-q.y), step=COME*dt
    q.moving=d>step
    if(q.moving) Object.assign(q,{x:q.x+(x-q.x)*step/d,y:q.y+(y-q.y)*step/d,dx:x-q.x,dy:y-q.y})
    else if(q.off) crowdAt.delete(n)
    else Object.assign(q,{x,y,dx:0,dy:-1})
  }
}
function drawCrowd(art,g,objects,view,now,t,pos,posts,hour,ids,toot,wet,quiet,stage,rows) {
  // quiet: somebody else speaks already.
  const [ex,ey]=carAt(now,0)
  // Fewer people late at night, most in the evening.
  const share=hour>=22||hour<6 ? .3 : wet ? .5 : hour>=17 ? 1 : .8
  const show=stage && Object.values(stage.acts||{}).some(a=>a.step==='show' && a.votes<12)
  audience(!!stage,now,share,rows)
  people().forEach((p,n)=>{
    const guest=crowdAt.get(n)
    if(n%10/10>=share && !guest) return
    const w=guest?{...guest}:walkerAt(p,now)
    if(w.x<view.x-30||w.x>view.x+view.w+30||w.y<view.y-6||w.y>view.y+view.h+44) return
    // Step aside for a player who comes close, and walk behind those who can be spoken to.
    for(const [a,b] of pos) { const dx=w.x-a, dy=w.y-b, d=Math.hypot(dx,dy); if(d<17) { w.x+=(d>1?dx/d:1)*(17-d); w.y+=(d>1?dy/d:0)*(17-d)*.6 } }
    if(!guest) for(const [a,b] of posts) { const dx=w.x-a, dy=w.y-b, d=Math.hypot(dx,dy); if(d<26) { w.x+=(d>1?dx/d:1)*(26-d)*.5; w.y-=(26-d)*.9 } }
    const cheer=guest && show && !w.moving ? Math.abs(Math.sin(now*7+n))*4 : 0
    const face=w.moving||guest?face8(w.dx,w.dy):face8(Math.sin(n+Math.floor(now/9)),1)
    objects.push([w.y,()=>{
      art.hero(art.dressed(p.look,p.outfit),w.x,w.y-cheer,face,w.moving?now*p.pace/4.4:null,.95)
      if(wet) umbrella(art,w.x,w.y,BROLLIES[n%BROLLIES.length])
      if(p.bag) { art.rect(w.x+6,w.y-11,7,8,DARK); art.rect(w.x+7,w.y-10,5,6,n%2?'#e9b34f':'#7fb7a4') }
    }])
    if(!w.moving && !guest && !quiet && pos.some(([a,b])=>Math.hypot(w.x-a,w.y-b)<44)) {
      const list=REMARKS()[wet?2:hour>=17||hour<6?1:0], text=list[(n+Math.floor((now+p.rest)/9))%list.length]
      quiet=true; bubble(g,wrap(text),w.x,w.y-38,undefined,undefined,'crowd'+n)
    }
    if(p.pet && ids[p.pet]) {
      const q=guest||walkerAt(p,now-.7), side=guest?(guest.place%2?14:-14):w.moving?0:-12, x=q.x+side, y=q.y+3
      // When the whistle blows, creatures nearby call too.
      const cry=now-toot<1.8 && Math.hypot(x-ex,y-ey)<230, hop=cry?Math.abs(Math.sin(now*9+n))*7:0
      if(cry) objects.push([y+30,()=>{ g.fillStyle='#fff6dc'; g.strokeStyle='#5a2c26'; g.lineWidth=2.5; g.font='bold 11px system-ui'; g.textAlign='center'; g.strokeText('♪',x+8,y-20-hop); g.fillText('♪',x+8,y-20-hop) }])
      objects.push([y,()=>art.sprite(ids[p.pet],x,y-hop,w.moving?face8(q.dx,q.dy):face,w.moving?'Walk':'Idle',.6,now+n,false,true)])
    }
  })
}
// Those who sit still: on benches, at the fountain, at the tea house, fishing at the lake.
function drawSitters(art,g,objects,view,now,ids,cheer) {
  T.sitters.forEach(([x,y,look,outfit,pet],n)=>{
    const u=x*TILE+12, v=y*TILE+12
    if(u<view.x-40||u>view.x+view.w+40||v<view.y-10||v>view.y+view.h+40) return
    const hop=cheer && y>38 ? Math.abs(Math.sin(now*7+n))*4 : 0
    objects.push([v,()=>{
      art.hero(art.dressed(look,outfit),u,v-hop,[0,1,7][n%3],null,.95)
      if(pet && ids[pet]) art.sprite(ids[pet],u+15,v+2-hop,0,n%3===2&&!cheer?'Sleep':'Idle',.6,now+n,false,true)
    }])
  })
}

// ---- Street scenery ----
const LAMPS=[[10,22.6],[13.6,26.6],[18,22.6],[22.6,22.6],[26.4,17],[38,17],[26.4,22.6],[38,22.6],[43,22.6],[48,25.8],[53.4,25.8],[57.2,17.6],[18,13.6],[28.6,13.6],[36.4,13.6],[43,13.6],[55,13.6],
  [21.6,33],[27,33],[34.4,33],[44,33],[50,33],[54.6,35.8],[21.4,40],[34.4,41],[7.2,28],[7.2,38],[60.4,24.8]]
const BENCHES=[[29.2,19.6],[35.2,19.7],[24.6,23.9],[52.4,23.9],[36,34.6],[4,14.8]]
const PLANTERS=[[27.4,18],[37.2,18],[27.4,22.3],[37.2,22.3],[43.6,17.6],[53,17.4],[22.6,14.8],[44,14.8],[55.4,14.8],[34.4,36.6],[30.6,36.4]]
const near=(view,u,v,m=60)=>u>view.x-m&&u<view.x+view.w+m&&v>view.y-20&&v<view.y+view.h+90
function furniture(art,g,objects,view,now,night,town,ids,t) {
  const {rect,oval,line}=art, put=(x,y,fn,m)=>{ const u=x*TILE+12, v=y*TILE+12; if(near(view,u,v,m)) objects.push([v,()=>fn(u,v)]) }
  LAMPS.forEach(([x,y],n)=>put(x,y,(u,v)=>{
    const modern=district(x,y)==='new'
    if(modern) {
      // Lamps donated by Sprout Bio: a thin pole with a glowing leaf on top.
      oval(u+2,v,6,2,'#28373069'); rect(u-1.5,v-38,3,38,'#7d919b'); rect(u-1.5,v-38,1,38,'#dfe9ec')
      oval(u-6,v-41,8,4.4,'#57b79c'); oval(u-6,v-42,6,2.8,night?'#dffff0':'#a9ecd4'); oval(u+7,v-38,6,3.4,'#57b79c'); oval(u+7,v-39,4.4,2,night?'#dffff0':'#a9ecd4')
      if(night) art.glow(u,v-38,24,'#a6ffe088')
    } else { art.streetLight(u,v); if(night) art.glow(u,v-27,26,'#ffd98099') }
    if(n%3===1 && !modern) { rect(u+2,v-26,10,13,DARK); rect(u+3,v-25,8,11,['#c8553a','#2d7f86','#d8912c'][n%3]); oval(u+7,v-20,2.6,2.6,'#fff2cf') }
  }))
  BENCHES.forEach(([x,y])=>put(x,y,(u,v)=>{ rect(u-17,v-13,34,4,'#6b4131'); rect(u-17,v-12,34,2,'#c98a55'); rect(u-17,v-6,34,5,'#6b4131'); rect(u-17,v-6,34,3,'#dba066'); rect(u-14,v-1,3,5,DARK); rect(u+11,v-1,3,5,DARK) }))
  PLANTERS.forEach(([x,y],n)=>put(x,y,(u,v)=>{
    rect(u-12,v-9,24,11,DARK); rect(u-11,v-8,22,9,'#b8765a'); rect(u-11,v-8,22,3,'#d9977a')
    for(let k=0;k<7;k++) { const px=u-9+k*3, py=v-11-(k%3)*3+Math.sin(now*1.6+k+n)*.6; oval(px,py+2,3.4,2.8,'#4f8f56'); oval(px,py-1,2.1,2.1,['#ff8f9c','#ffd66b','#fff4e4','#f0734f'][(k+n)%4]) }
  }))
  // Fountain.
  const [fx,fy]=T.fountain
  put(fx,fy+.4,(u,v)=>{
    oval(u,v-10,38,25,DARK); oval(u,v-12,37,24,'#d6c2a4'); oval(u,v-14,31,19,'#8a7a70'); oval(u,v-13,30,18,'#4aa3c4'); oval(u-4,v-16,20,10,'#8ad3e4')
    for(let k=0;k<3;k++) { const r=mod(now*.7+k/3,1); g.globalAlpha=(1-r)*.6; g.strokeStyle='#eafcff'; g.lineWidth=1; g.beginPath(); g.ellipse(u,v-13,6+r*22,4+r*12,0,0,7); g.stroke() } g.globalAlpha=1
    rect(u-4,v-32,8,20,'#b7a489'); rect(u-3,v-32,3,20,'#e6d6ba'); oval(u,v-33,15,6,DARK); oval(u,v-34,14,5,'#d6c2a4'); oval(u,v-35,11,3,'#7fd0e4')
    // A small stone Magikarp on top, spouting water.
    if(ids.magikarp) art.sprite(ids.magikarp,u,v-35,0,'Idle',.5,0,false,true)
    for(let k=0;k<14;k++) { const r=mod(now*1.1+k/14,1), a=k*PI*2/7; rect(u+Math.cos(a)*r*24-1,v-52+r*r*44+Math.sin(a)*r*8-r*14,2,3,k%2?'#e8fbff':'#a7e4f2') }
  },70)
  // Stalls.
  for(const [x,y,kind] of T.stalls) put(x,y+.35,(u,v)=>stall(art,g,kind,u,v,now,ids,night))
  // Railings of the old maple bridge: the north one behind people, the south one in front.
  for(const [y,front] of [[22.5,0],[25.75,1]]) put(15,y,(u,v)=>{
    for(let k=-5;k<=5;k++) { const h=5*(1-(k/5.5)**2); rect(u+k*12-2,v-16-h,4,17,'#5a2222'); rect(u+k*12-1,v-16-h,2,16,'#d8493a') }
    for(const dy of [-15,-7]) { g.strokeStyle='#5a2222'; g.lineWidth=5; g.beginPath(); g.moveTo(u-64,v+dy); g.quadraticCurveTo(u,v+dy-10,u+64,v+dy); g.stroke(); g.strokeStyle=front?'#ef6a4f':'#d8493a'; g.lineWidth=3; g.stroke() }
    if(front) for(const k of [-60,0,60]) { oval(u+k,v-22-(k?0:5),5,6,'#5a2222'); oval(u+k,v-22-(k?0:5),4,5,night?'#ffd46a':'#f5a13c') }
  },120)
  // Signs of the loop stops.
  T.train.stops.forEach((s,n)=>put(...[[28.9,17.1],[57.5,21.6],[39.7,33.1],[6.5,25.4]][n],(u,v)=>{
    g.font='bold 8px system-ui'; const half=Math.max(24,Math.ceil(g.measureText(s.name).width/2)+5)
    rect(u-1.5,v-34,3,35,DARK); rect(u-half,v-47,half*2,16,DARK); rect(u-half+1,v-46,half*2-2,14,'#b8322f'); rect(u-half+1,v-46,half*2-2,2,GOLD)
    g.fillStyle='#fff6dc'; g.textAlign='center'; g.fillText(s.name,u,v-36)
    const w=town.wait
    if(w && w[0]===n) bubble(g,tr('还有 {n} 秒', { n: Math.max(1,Math.ceil(w[1])) }),u,v-52,'#b8322f',8)
  }))
  // The long-distance train stops at the northern platform now and then.
  const far=mod(now,70), k=far<8?1-far/8:far<46?0:far<56?(far-46)/10:9
  if(k<2) { const hx=36.4*TILE+(far<8?-1:1)*k*k*900
    for(let n=0;n<4;n++) { const x=hx-n*62, y=8*TILE+12; if(near(view,x,y,80)) objects.push([y+10,()=>longCar(art,g,x,y,n,night)]) } }
  // Bunting across the street, above people's heads.
  for(const [x0,x1,y] of [[27.4,37.2,18],[27.4,37.2,22.3],[22,33.6,33.4],[34.6,50,33.4]]) {
    const a=x0*TILE+12, b=x1*TILE+12, v=y*TILE-22
    if(b<view.x||a>view.x+view.w||v<view.y-30||v>view.y+view.h+30) continue
    objects.push([y*TILE+40,()=>{
      const at=q=>[a+(b-a)*q,v+Math.sin(q*PI)*13+Math.sin(now*1.3+q*8)*1.2], many=Math.round((b-a)/15)
      g.strokeStyle='#5b4a4a'; g.lineWidth=1; g.beginPath(); for(let q=0;q<=1.001;q+=.05) g.lineTo(...at(q)); g.stroke()
      for(let n=1;n<many;n++) { const [px,py]=at(n/many); poly(g,[[px-4,py],[px+4,py],[px+Math.sin(now*3+n),py+8]],['#e2563f','#f2c14e','#3f9a94','#fff2cf'][n%4]) }
    }])
  }
}
function longCar(art,g,x,y,n,night) {
  const {rect,oval}=art, body=n?'#2f5f86':'#274b6d'
  g.globalAlpha=.3; rect(x-29,y+7,60,6,'#132630'); g.globalAlpha=1
  for(const u of [-20,-8,8,20]) { oval(x+u,y+6,4,4,DARK); oval(x+u,y+6,2,2,'#aeb8c2') }
  rect(x-30,y-30,60,35,DARK); rect(x-29,y-29,58,33,body); rect(x-29,y-6,58,4,GOLD); rect(x-31,y-34,62,6,DARK); rect(x-30,y-33,60,4,'#dfe7ea')
  for(let k=0;k<4;k++) { rect(x-25+k*13,y-24,10,12,DARK); rect(x-24+k*13,y-23,8,10,night?'#ffe08a':'#bfe8ef') }
  if(!n) { rect(x+20,y-25,9,13,'#bfe8ef'); oval(x+28,y-2,3,3,'#fff0a0') }
}
function stall(art,g,kind,u,v,now,ids,night) {
  const {rect,oval}=art
  const look={koi:['#3b8fb0','#f4f7ef',tr('捞鱼')],ring:['#d9534a','#fff2cf',tr('套圈')],sugar:['#e59a3c','#fff2cf',tr('糖饼')],fruit:['#5b9a55','#fff2cf',tr('果子')],ice:['#e88fb0','#fffaf4',tr('冰淇淋')]}[kind]
  rect(u-37,v-22,74,23,DARK); rect(u-36,v-21,72,21,'#a56a45'); rect(u-36,v-21,72,6,'#dba066'); for(let k=0;k<6;k++) rect(u-36+k*12,v-14,1,14,'#6b4131')
  rect(u-35,v-58,3,38,'#6b4131'); rect(u+32,v-58,3,38,'#6b4131')
  if(kind==='koi') { rect(u-30,v-28,60,10,DARK); rect(u-29,v-27,58,8,'#4fb0cf'); for(let k=0;k<4;k++) { const x=u-24+mod(now*9+k*15,48); oval(x,v-23+Math.sin(now*3+k)*1.4,3.4,1.9,k?'#ef6b3c':'#ffd24f') } }
  if(kind==='ring') for(let k=0;k<6;k++) { rect(u-30+k*11,v-30-(k%2)*3,8,9+(k%2)*3,DARK); rect(u-29+k*11,v-29-(k%2)*3,6,7+(k%2)*3,['#f2c14e','#6bbf9a','#ef8f7a','#8aa9e0','#d79be0','#f7eee0'][k]) }
  if(kind==='sugar') { for(let k=0;k<5;k++) { oval(u-26+k*13,v-26,5.4,4,'#8a4a22'); oval(u-26+k*13,v-27,4.6,3.2,'#f0b45a'); oval(u-27+k*13,v-28,1.6,1,'#fff0c0') }
    for(let k=0;k<3;k++) { const r=mod(now*.5+k/3,1); g.globalAlpha=(1-r)*.5; oval(u-10+k*10+Math.sin(now+k)*2,v-32-r*14,3+r*3,2+r*3,'#fff') } g.globalAlpha=1 }
  if(kind==='fruit') for(let k=0;k<4;k++) for(let m=0;m<3;m++) oval(u-27+k*16+m*4,v-25-(m%2)*3,3.2,3.2,['#d9433a','#f0a13c','#7ab857','#8a5bb0'][k])
  if(kind==='ice') for(let k=0;k<4;k++) { poly(g,[[u-26+k*17,v-28],[u-18+k*17,v-28],[u-22+k*17,v-20]],'#d9a15c'); oval(u-22+k*17,v-31,5,4.6,['#ffb7cf','#fff3d8','#b7e6c8','#c8a07c'][k]) }
  // Striped awning.
  for(let k=0;k<8;k++) { rect(u-42+k*10.5,v-68,11,14,k%2?look[1]:look[0]); oval(u-36.7+k*10.5,v-54,5.3,4.4,k%2?look[1]:look[0]) }
  rect(u-42,v-70,84,3,DARK); rect(u-42,v-68,84,2,'#ffffff55')
  rect(u-17,v-83,34,14,DARK); rect(u-16,v-82,32,12,'#fff2cf'); g.fillStyle='#7a3328'; g.font='bold 9px system-ui'; g.textAlign='center'; g.fillText(look[2],u,v-73)
  for(const k of [-38,38]) { oval(u+k,v-46,5,6,DARK); oval(u+k,v-46,4,5,night?'#ffd46a':'#f08a3c'); if(night) art.glow(u+k,v-46,20,'#ffce6a88') }
}

// ---- Spots: activity entrances, leaf piles, delivery robot, evening shows ----
function keeper(art,look,outfit,u,v) { art.hero(art.dressed(look,outfit),u,v,faceNear(u,v,90)??0,null,.95) }
// landmarks passes the town's spots (s.town) on to this.
export function spot(art,g,objects,s,trip,me,t,ids) {
  const u=s.x*TILE+12, v=s.y*TILE+12, k=s.id, town=trip.town||{}, now=clock(trip,t)
  const put=(fn,dy=0)=>objects.push([v+dy,fn])
  if(k.startsWith('leaf')) return put(()=>leafPile(art,g,k,u,v,town,now))
  if(k==='town_granny') return put(()=>{
    keeper(art,s.trainer,s.outfit,u,v)
    art.rect(u-4,v-11,8,8,'#fff6e4'); art.rect(u-3,v-8,6,4,'#e8c9a0')
    // The little one in the pocket: only the tips of its ears until it has been mentioned.
    const f=(town.fx||[]).find(q=>q[1]==='pocket')
    if(town.granny && ids.pichu) { const jump=f?Math.max(0,1-(now-f[4])/1.2)*14*Math.abs(Math.sin((now-f[4])*6)):0; art.sprite(ids.pichu,u+13,v+2-jump,0,'Idle',.55,t,false,true) }
    else if(Math.sin(now*1.7)>.2) { art.rect(u-3,v-11,2,3,'#f4d65a'); art.rect(u+1,v-11,2,3,'#f4d65a'); art.rect(u-3,v-12,2,1,DARK); art.rect(u+1,v-12,2,1,DARK) }
  })
  if(k==='town_painter') return put(()=>{
    keeper(art,s.trainer,s.outfit,u,v)
    art.line(u+13,v+3,u+19,v-22,'#6b4131',2); art.line(u+27,v+3,u+21,v-22,'#6b4131',2)
    art.rect(u+10,v-25,20,18,DARK); art.rect(u+11,v-24,18,16,'#fffaf0')
    const d=town.drawings?.at(-1)
    if(d) doodle(art,g,u+20,v-10,d,.34)
    else { art.oval(u+17,v-15,2,2,'#e2563f'); art.oval(u+22,v-18,2,2,'#3f9a94'); art.line(u+15,v-12,u+25,v-13,'#f2b03c',1.4) }
  })
  if(k==='game_koi') return put(()=>keeper(art,1,'maple_koi',u-26,v-2))
  if(k==='game_ring') return put(()=>keeper(art,2,'maple_ring',u+26,v-2))
  if(k==='game_contest') return put(()=>keeper(art,3,'maple_judge',u-22,v+2))
  if(k==='game_ferris') return put(()=>keeper(art,4,'maple_wheel',u+26,v-2))
  if(k==='game_race') return put(()=>{ keeper(art,6,'maple_starter',u-20,v); art.line(u-10,v,u-10,v-30,DARK,2); for(let a=0;a<3;a++) for(let b=0;b<4;b++) art.rect(u-9+b*4,v-30+a*4+Math.sin(now*4+b*.6),4,4,(a+b)%2?'#fff':'#2c2233') })
  if(k==='game_drums') return put(()=>keeper(art,5,'maple_drummer',u+24,v))
  if(k==='game_photo') return put(()=>{ keeper(art,0,'maple_photo',u+24,v+2); for(const q of [-4,0,4]) art.line(u+42,v-16,u+42+q*1.4,v+3,DARK,2); art.rect(u+35,v-25,14,11,DARK); art.rect(u+36,v-24,12,9,'#55606c'); art.oval(u+38,v-19,3.4,3.4,'#9fd8ea') })
  if(k==='game_delivery') return put(()=>{ keeper(art,2,'maple_parcels',u-20,v-2); for(const [a,b,w] of [[16,0,15],[28,3,12],[20,-11,11]]) parcel(art,u+a,v+b,w) })
  if(k==='event_lantern') return put(()=>{ for(let n=0;n<3;n++) lantern(art,g,u-14+n*14,v-2,.8,n,now) })
  if(k==='event_fireworks') return put(()=>{ for(let n=0;n<3;n++) { art.rect(u-12+n*9,v-14+n%2*3,6,14,DARK); art.rect(u-11+n*9,v-13+n%2*3,4,12,['#e2563f','#f2c14e','#3f9a94'][n]) } })
  if(k==='event_concert') return put(()=>band(art,g,u,v,now,ids))
  if(k==='long_train'||k.startsWith('stop_')) return
  if(k==='sprout_desk'||k.startsWith('sprout_lift')||k==='sprout_photo'||k==='town_drawings'||k==='town_shelf'||k==='sprout_exam'||k==='sprout_sort') return
  if(s.px!=null) return person(art,objects,s,t,trip.sky?.includes('雨'))
  if(s.trainer!=null) return put(()=>{
    keeper(art,s.trainer,s.outfit,u,v)
    if(k==='sprout_lin') {
      const f=(town.fx||[]).filter(q=>q[1]==='crumbs').at(-1), age=f?now-f[4]:9
      art.oval(u+9,v-13,3,2.4,'#d99a4e')
      if(age<2.4) for(let n=0;n<9;n++) { const r=clamp(age*1.6-n*.12,0,1); if(r>0) art.rect(u+9+(me[0]-u-9)*r+Math.sin(n*7)*5,v-14+(me[1]-v+12)*r-Math.sin(r*PI)*12,2,2,'#e8b46a') }
    }
  })
}
function parcel(art,x,y,w=13) { art.rect(x-w/2-1,y-w*.8-1,w+2,w*.8+2,DARK); art.rect(x-w/2,y-w*.8,w,w*.8,'#d19a5e'); art.rect(x-1.5,y-w*.8,3,w*.8,'#e2563f'); art.rect(x-w/2,y-w*.8,w,2,'#eec28c') }
function lantern(art,g,x,y,k,n,now) {
  const color=['#ff9b4a','#ffc85a','#ff7f6b','#ffd98a','#f7a0b8','#9fe0c8'][n%6]
  art.glow(x,y-8*k,20*k,'#ffcf7a88'); art.rect(x-6*k,y-16*k,12*k,15*k,'#7a3a2c'); art.rect(x-5*k,y-15*k,10*k,13*k,color); art.rect(x-3*k,y-13*k,4*k,9*k,'#fff3c2')
}
function band(art,g,u,v,now,ids) {
  const beat=Math.abs(Math.sin(now*4))
  art.oval(u,v+3,46,9,'#7a3a2c55')
  art.hero(art.dressed(6,'festival'),u-20,v-beat*2,0,null,.95); art.hero(art.dressed(3,'purple_dress'),u+20,v-(1-beat)*2,0,null,.95)
  art.line(u-28,v-10,u-10,v-16,'#8a4a22',3); art.oval(u-24,v-9,6,4.4,'#c8763a'); art.oval(u+24,v-4,8,5,DARK); art.oval(u+24,v-6,7,4,'#f2d9a8')
  if(ids.jigglypuff) art.sprite(ids.jigglypuff,u,v+4-beat*4,0,'Idle',.7,now,false,true)
  for(let n=0;n<3;n++) { const r=mod(now*.4+n/3,1); g.globalAlpha=1-r; g.fillStyle=['#e2563f','#2d7f86','#d8912c'][n]; g.font='bold 11px system-ui'; g.fillText(n%2?'♪':'♫',u-24+n*24+Math.sin(now*2+n)*4,v-34-r*20) } g.globalAlpha=1
}
function leafPile(art,g,k,u,v,town,now) {
  const f=(town.fx||[]).filter(q=>q[1]===k).at(-1), age=f?now-f[4]:9, flat=clamp(age<1.5?.35:(age-1.5)/3+.35,0,1), big=f?.[6]===2
  const color=n=>['#d9532f','#e88a35','#c23a34','#f0b445'][n%4]
  art.oval(u,v+3,27,9,'#5a3b2b55')
  for(let n=0;n<54;n++) { const a=n*2.4, r=Math.sqrt(n/54); g.fillStyle=color(n); g.beginPath(); g.ellipse(u+Math.cos(a)*r*25,v+Math.sin(a)*r*7-(1-r)*17*flat,4,2.6,a,0,7); g.fill() }
  if(age<3) for(let n=0;n<(big?60:28);n++) {
    const a=n*2.4, up=(big?88:52)*(.5+noise(n,1)*.7), q=age/(1.6+noise(n,2)*1.2)
    if(q<1) { g.fillStyle=color(n); g.save(); g.translate(u+Math.cos(a)*(14+q*46*noise(n,4))+Math.sin(age*4+n)*5,v-6-up*4*q*(1-q)); g.rotate(age*5+n); g.fillRect(-3,-2,6,4); g.restore() }
  }
}
// The young painter's pictures: never quite alike, but hat and creature are always a little right.
export function doodle(art,g,x,y,d,k=1) {
  const r=n=>noise(d.seed+n,d.seed*.37), hue=n=>['#e2563f','#3f9a94','#f2b03c','#6b4f96','#4f8f56','#d977a0'][Math.floor(r(n)*6)]
  g.save(); g.translate(x,y); g.scale(k,k); g.lineCap='round'; g.lineWidth=2.4
  const blob=(cx,cy,w,h,color,fill)=>{ g.beginPath(); for(let n=0;n<=14;n++) { const a=n/14*PI*2, q=1+(r(n%14+cx)-.5)*.34; g.lineTo(cx+Math.cos(a)*w*q,cy+Math.sin(a)*h*q) } g.fillStyle=fill||color+'44'; g.fill(); g.strokeStyle=color; g.stroke() }
  const stroke=(color,...p)=>{ g.strokeStyle=color; g.beginPath(); p.forEach(([a,b],n)=>n?g.lineTo(a,b):g.moveTo(a,b)); g.stroke() }
  blob(-13,-28,9,10,hue(1),'#ffe2c4'); stroke(hue(2),[-22,-36],[-13,-44-r(3)*5],[-3,-35]); stroke(hue(4),[-13,-18],[-14,-4],[-20,6]); stroke(hue(4),[-14,-4],[-7,6]); stroke(hue(4),[-24,-10-r(5)*8],[-13,-13],[-3,-8-r(6)*9])
  for(const a of [-17,-10]) { g.fillStyle=DARK; g.fillRect(a,-31+r(a)*3,2.6,2.6) } stroke('#c23a34',[-17,-24],[-13,-21-r(8)*3],[-9,-24])
  blob(14,-9,11,10,hue(9)); blob(13,-23,8+r(10)*4,7,hue(9)); stroke(hue(9),[7,-28],[5,-37-r(11)*5],[11,-30]); stroke(hue(9),[17,-30],[22,-37-r(12)*5],[20,-27])
  for(const a of [9,16]) { g.fillStyle=DARK; g.fillRect(a,-25+r(a)*4,2.8,2.8) } stroke(hue(9),[25,-8],[32,-14-r(13)*9],[29,-3]); for(const a of [8,20]) stroke(hue(9),[a,0],[a,7])
  g.restore()
}
export function orangeTag(art,x,y,k=1) {
  // The orange triangle label, the same on crates and fishing nets. Drawn without any hint in text.
  const {line,rect}=art, n=Math.max(4,Math.round(9*k))
  line(x,y-3*k,x,y+1,'#54402f',1)
  for(let j=0;j<n;j++) rect(x-j*.62*k-1,y+j,j*1.24*k+2,1,'#4a2a18')
  for(let j=1;j<n-1;j++) rect(x-(j-1)*.62*k,y+j,(j-1)*1.24*k+1,1,'#f08a24')
  rect(x-.5,y+n*.45,1.2*k,n*.3,'#fff0c8')
}

function robotAt(art,g,x,y,face,now,done) {
  const {rect,oval}=art, dy=Math.sin(now*9)*.8
  oval(x,y+1,9,3,'#14263455'); rect(x-8,y-6,16,5,DARK); for(const u of [-5,5]) oval(x+u,y-1,3,3,DARK)
  parcel(art,x,y-15+dy,11)
  oval(x,y-11+dy,10,8,DARK); oval(x,y-11.5+dy,9,7,'#f4f8f7'); const look=face===6?3:face===2?-3:0
  if(face!==4) { rect(x-6+look,y-14+dy,12,6,'#25434f'); for(const u of [-3,3]) rect(x+u-1+look,y-12+dy,2,mod(now,3)<.12?1:3,'#7ff0d8') }
  if(done) { const k=Math.sin(now*10)*4; art.line(x+8,y-12,x+13,y-20+k*.4,'#cfd8da',2); oval(x+13,y-21+k*.4,2,2,'#7ff0d8') }
}
// Sprout Bio's truck at night, at the back door; its crates carry the small label.
function truck(art,g,u,v) {
  const {rect,oval}=art
  g.globalAlpha=.3; oval(u,v+3,40,7,'#132630'); g.globalAlpha=1
  rect(u-38,v-36,54,36,DARK); rect(u-37,v-35,52,34,'#e8eeec'); rect(u-37,v-35,52,4,'#fff'); rect(u-37,v-12,52,3,'#57b79c')
  rect(u+16,v-26,20,26,DARK); rect(u+17,v-25,18,24,'#57b79c'); rect(u+22,v-22,12,9,'#bfe8ef')
  for(const k of [-26,-8,24]) { oval(u+k,v+1,6,6,DARK); oval(u+k,v+1,3,3,'#aeb8c2') }
}
function crates(art,x,y) {
  const {rect}=art, u=x, v=y
  for(const [a,b,w] of [[-30,0,17],[-29,-13,13],[-11,2,15],[6,1,13]]) { rect(u+a-w/2-1,v+b-w-1,w+2,w+2,DARK); rect(u+a-w/2,v+b-w,w,w,'#7b8790'); rect(u+a-w/2,v+b-w,w,2,'#a7b2b9'); rect(u+a-w/2,v+b-w/2,w,1,'#59646c'); orangeTag(art,u+a+w/2-3,v+b-w+2,.75) }
}

function raceScene(art,g,objects,play,s,now,t,ids) {
  const race=T.race, cx=race.x*TILE+12, cy=race.y*TILE+12, rx=race.rx*TILE, ry=race.ry*TILE
  play.runners.forEach(([form,name,seat,shiny,d,fun,boost,done],n)=>{
    // The server sends progress every 0.05 s; run ahead a little to avoid jerks.
    const key='race'+n, was=smoothRace.get(key), k=was&&was.id===play.id?was.d+(d-was.d)*.25:d
    smoothRace.set(key,{id:play.id,d:k})
    const a=-PI/2+k*PI*2, lane=(n-(play.runners.length-1)/2)*13
    let x=cx+Math.cos(a)*(rx+lane), y=cy+Math.sin(a)*(ry+lane)
    const id=ids[form], box=art.imgs[id+'Idle']?.bounds, size=box?clamp(27/Math.max(box.width,box.height),.45,.9):.7
    const rest=fun||play.phase!=='play'||done!=null
    objects.push([y,()=>{
      let hop=rest?0:Math.abs(Math.sin(t*11+n))*3
      let face=face8(-Math.sin(a)*rx,Math.cos(a)*ry)
      if(fun==='dance') { face=Math.floor(t*6)%8; hop=Math.abs(Math.sin(t*8))*7 }
      if(done!=null) { face=0; hop=Math.abs(Math.sin(t*7+n))*6 }
      if(fun==='flower') { for(let m=0;m<4;m++) { art.line(x-14+m*3,y+3,x-14+m*3,y-5,'#4f8f56',1); art.oval(x-14+m*3,y-6,2,2,['#ff8f9c','#ffd66b'][m%2]) } face=2 }
      if(fun==='butterfly' && ids.butterfree) art.sprite(ids.butterfree,x+Math.cos(t*2)*14,y-22+Math.sin(t*3)*5,0,'Idle',.4,t,false,true)
      if(boost && !rest) for(let m=0;m<3;m++) art.oval(x+Math.sin(a)*(9+m*7),y-Math.cos(a)*(9+m*7)*.6,3-m*.6,2,'#fff2cf99')
      if(box) art.sprite(id,x,y-hop,face,fun==='nap'&&art.imgs[id+'Sleep']?'Sleep':rest?'Idle':'Walk',size,t+n,!!shiny,true)
      if(fun==='nap') { g.fillStyle='#fff8cc'; g.font='bold 9px system-ui'; g.textAlign='left'; g.fillText('Z z',x+13,y-12) }
      if(seat>=0) { onTop(g,()=>{ g.font='bold 8px system-ui'; g.textAlign='center'; g.lineWidth=2; g.strokeStyle='#132d37'; g.strokeText(name,x,y-28); g.fillStyle=seat?'#9beaff':'#ffe58a'; g.fillText(name,x,y-28) })
        if(fun) bubble(g,'！',x,y-38,'#c23a34',10) }
    }])
  })
}
const smoothRace=new Map()
function stageScene(art,g,objects,play,s,now,t,ids) {
  const u=37*TILE+12, v=28*TILE+11 // on the boards (stage in town_art.js)
  Object.entries(play.acts||{}).forEach(([seat,a],n,all)=>{
    if(a.step!=='show') return
    const x=u+(all.length>1?(n?26:-26):0), p=s.players[+seat], id=ids[a.form]
    objects.push([v+12,()=>{ poser(art,g,a,p,id,x,v,t); for(let k=0;k<a.votes;k++) { const q=mod(t*.6+k*.37,1); g.globalAlpha=1-q; heart(g,x-22+k*4,v-34-q*22,2.6,'#ff7f94') } g.globalAlpha=1 }])
  })
}
// The creature is on the platform, track, stage or drum stage, so none follows its player.
export const performing=(trip,i)=>[trip?.town?.play,trip?.town?.other].some(q=>q && ['checkup','race','contest','drums'].includes(q.kind) && q.phase!=='end' && q.seats?.includes(i))
export function heart(g,x,y,r,color) { g.fillStyle=color; g.beginPath(); g.moveTo(x,y+r*1.5); g.bezierCurveTo(x-r*2.2,y-r*.2,x-r,y-r*1.6,x,y-r*.4); g.bezierCurveTo(x+r,y-r*1.6,x+r*2.2,y-r*.2,x,y+r*1.5); g.fill() }
// A creature posing with a hat, used on the stage and in the contest panel.
export function poser(art,g,a,p,id,x,y,t,big=1) {
  const box=art.imgs[id+'Idle']?.bounds
  if(!box) return
  const k=clamp(34/Math.max(box.width,box.height),.6,1.2)*big, s=t*4, pose=a.pose
  const hop=pose==='jump'?Math.abs(Math.sin(s))*10*big:0, face=pose==='spin'?Math.floor(t*7)%8:pose==='sway'?[7,0,1,0][Math.floor(t*4)%4]:0
  g.save(); g.translate(x,y-hop)
  if(pose==='sway') g.rotate(Math.sin(s)*.14)
  if(pose==='proud') g.scale(1.06,1.1+Math.sin(s)*.03)
  art.sprite(id,0,0,face,pose==='nap'&&art.imgs[id+'Sleep']?'Sleep':'Idle',k,t,!!a.shiny,true)
  hat(art,g,a.hat,0,-box.height*k*(pose==='nap'?.62:.9),big)
  g.restore()
}
export function hat(art,g,kind,x,y,k=1) {
  const r=(a,b,w,h,c)=>{ g.fillStyle=c; g.fillRect(x+a*k,y+b*k,w*k,h*k) }
  if(kind==='leaf') { poly(g,[[-9,2],[-6,-5],[-2,-3],[0,-11],[2,-3],[6,-5],[9,2],[2,2],[0,5],[-2,2]].map(([a,b])=>[x+a*k,y+b*k]),'#e2563f','#7a2a22') }
  else if(kind==='straw') { r(-11,0,22,3,'#7a5a2c'); r(-10,0,20,2,'#f0cf7a'); r(-6,-6,12,6,'#7a5a2c'); r(-5,-5,10,5,'#f5dc92'); r(-5,-2,10,2,'#d9534a') }
  else if(kind==='party') { poly(g,[[-6,2],[6,2],[0,-14]].map(([a,b])=>[x+a*k,y+b*k]),'#3f9a94','#1f4a50'); r(-3,-3,3,2,'#ffd36b'); r(1,-7,2,2,'#ff8f9c'); r(-2,-16,4,4,'#fff2cf') }
  else if(kind==='crown') { r(-7,-3,14,6,'#8c6236'); r(-6,-2,12,4,'#ffd84f'); for(const a of [-7,-1.5,4]) r(a,-8,3,6,'#ffd84f'); r(-1,-1,2,2,'#e2563f') }
  else if(kind==='bow') { poly(g,[[0,-1],[-10,-7],[-10,5]].map(([a,b])=>[x+a*k,y+b*k]),'#ff7f94','#8a3046'); poly(g,[[0,-1],[10,-7],[10,5]].map(([a,b])=>[x+a*k,y+b*k]),'#ff7f94','#8a3046'); r(-2,-3,4,4,'#ffb7c6') }
  else if(kind==='pot') { r(-9,-7,18,9,'#2f3a44'); r(-8,-6,16,7,'#7d8c98'); r(-8,-6,16,2,'#b9c6cf'); r(8,-5,7,2,'#2f3a44') }
}
function dancers(art,objects,play,s,now,t,ids) {
  // Creatures dancing below the drum stage: the players' in front, the town's behind.
  const x=28*TILE+12, y=40*TILE+16, forms=[...play.seats.map(i=>[s.players[i].lead,s.players[i].shiny]),['pichu'],['marill'],['sentret'],['igglybuff'],['psyduck']]
  forms.forEach(([form,shiny],n)=>{
    const id=ids[form], box=art.imgs[id+'Idle']?.bounds
    if(!box) return
    const u=x-60+n*20, b=play.t/play.beat, v=y+(n%2)*9, hop=play.phase==='play'?Math.abs(Math.sin((b+n*.5)*PI))*8:0
    objects.push([v,()=>art.sprite(id,u,v-hop,play.phase==='play'?[7,0,1,0][Math.floor(b)%4]:0,'Idle',clamp(24/Math.max(box.width,box.height),.4,.8),t+n,!!shiny,true)])
  })
}

// ---- Per camera: put everything in town into objects ----
export function draw(art,c,objects,R,s,trip,view,pos,t,ids) {
  const town=trip?.town
  if(!town || !T) return
  const now=clock(trip,t)
  if(isWood(R.z)) return wood(art,c,objects,view,now,t)
  if(!isTown(R.z)) return
  prepare(art)
  const minutes=s.scene.minutes??720, hour=minutes/60, night=hour<6||hour>=17.6
  furniture(art,c,objects,view,now,night,town,ids,t)
  const play=town.play, other=town.other, race=[play,other].find(q=>q?.kind==='race'), stage=[play,other].find(q=>q?.kind==='contest'), drum=[play,other].find(q=>q?.kind==='drums')
  drawSitters(art,c,objects,view,now,ids,!!race)
  const posts=(trip.spots||[]).filter(q=>q.trainer!=null).map(q=>[q.px??q.x*TILE+12,q.py??q.y*TILE+12])
  drawCrowd(art,c,objects,view,now,t,pos,posts,hour,ids,town.toot,trip.sky?.includes('雨'),!!town.says?.length,[play,other].find(q=>q?.kind==='contest'),R.map.rows)
  drawTrain(art,c,objects,s,trip,view,now,t,ids,night)
  if(race) raceScene(art,c,objects,race,s,now,t,ids)
  if(stage) stageScene(art,c,objects,stage,s,now,t,ids)
  if(drum) dancers(art,objects,drum,s,now,t,ids)
  if(town.job) {
    const j=town.job, was=smoothRace.get('robot'), far=!was||Math.hypot(was.x-j.robot[0],was.y-j.robot[1])>60
    const q={x:far?j.robot[0]:was.x+(j.robot[0]-was.x)*.2,y:far?j.robot[1]:was.y+(j.robot[1]-was.y)*.2}
    smoothRace.set('robot',q)
    if(near(view,q.x,q.y)) objects.push([q.y,()=>robotAt(art,c,q.x,q.y,j.face,now,j.arrived)])
    const gx=j.x*TILE+12, gy=j.y*TILE+12
    if(j.mine && !j.done && near(view,gx,gy)) objects.push([gy-9,()=>{ art.oval(gx,gy+2,15,7,'#ffd36b88'); parcel(art,gx,gy-34-Math.abs(Math.sin(t*3))*6,12) }])
    if(!j.done) for(const i of j.seats) if(pos[i] && s.players[i].region===R.z && !town.rides?.[i]) { const [a,b]=pos[i]; objects.push([b+.5,()=>parcel(art,a,b-29+Math.sin(t*8)*(s.players[i].moving?1:0),11)]) }
  }
  // A delivery cart stands at the back door by day, the truck at night.
  const [dx,dy]=[54*TILE+12,20*TILE+16]
  if(near(view,dx,dy,90)) {
    const late=hour>=20||hour<5
    objects.push([dy+4,()=>late?truck(art,c,dx+6,dy):[0,1].forEach(n=>robotAt(art,c,dx-8+n*20,dy+n*3,0,now+n*1.3,false))])
    if(late) objects.push([dy+19,()=>crates(art,dx+2,dy+17)])
  }
}
function wood(art,g,objects,view,now,t) {
  const cars=woodCars(now)
  cars.forEach(([x,y,a],n)=>{
    if(!near(view,x,y,70)) return
    objects.push([y+10,()=>n?carriage(art,g,n,x,y,a,now*20,[{u:n%2?-6:6,draw:(u,v)=>art.hero(art.dressed((n*3)%8,CLOTHES[n]),u,v,0,null,.82)}],null,false):engine(art,g,x,y,a,now*20,[{u:-13,draw:(u,v)=>art.hero(art.dressed(0,'conductor'),u,v,0,null,.86)}],false)])
    // Leaves whirled up behind the train.
    if(n===cars.length-1) objects.push([y+30,()=>{ for(let k=0;k<26;k++) { const r=mod(now*1.3+k/26,1), s=Math.cos(a); g.globalAlpha=1-r; g.fillStyle=['#d9532f','#e88a35','#c23a34','#f0b445'][k%4]; g.save(); g.translate(x-s*(26+r*90),y-6-Math.sin(r*PI)*(16+noise(k,2)*34)+noise(k,5)*18); g.rotate(now*6+k); g.fillRect(-3,-2,6,4); g.restore() } g.globalAlpha=1 }])
  })
  if(cars.length && near(view,cars[0][0],cars[0][1],70)) objects.push([cars[0][1]+60,()=>steam(art,g,now,q=>woodCars(q)[0]||cars[0],false)])
}

// ---- After the night tint: bubbles, fireworks, released lanterns ----
export function above(art,g,R,s,trip,view,pos,t) {
  const town=trip?.town
  if(!town || !T) return
  const now=clock(trip,t)
  for(const [id,kind,x,y,at,seat,n] of town.fx||[]) {
    const age=now-at
    if(kind==='lantern') { const k=age/9; if(k<1) { g.globalAlpha=Math.min(1,(1-k)*3); lantern(art,g,x+Math.sin(age*.9+id)*10,y-22-age*17,1.1,n,now); const id2=s.players[seat]?.lead; if(id2!=null) heart(g,x+Math.sin(age*.9+id)*10,y-30-age*17,2,'#c8553a'); g.globalAlpha=1 } }
    if(kind==='fireworks') firework(art,g,x+((id*37)%80)-40,y,age,n,id)
    if(kind==='concert' && age<2) for(let k=0;k<6;k++) { g.globalAlpha=1-age/2; g.fillStyle=['#ffd36b','#ff8f9c','#8fe6d0'][k%3]; g.font='bold 12px system-ui'; g.textAlign='center'; g.fillText(k%2?'♪':'♫',x+Math.cos(k*1.05)*(10+age*24),y-26-age*22-Math.sin(k*1.05)*8) }
    if(kind==='stamp' && age<1.8) { const k=Math.min(1,age*5); g.save(); g.translate(x,y-50); g.scale(2-k,2-k); g.rotate(-.16); g.globalAlpha=Math.min(1,(1.8-age)*2); art.oval(0,0,15,15,'#c23a34'); art.oval(0,0,12.6,12.6,'#fff2cf'); art.oval(0,2,4.6,3.8,'#c23a34'); for(const q of [-5,0,5]) art.oval(q,-4+Math.abs(q)*.25,2,2.2,'#c23a34'); g.restore() }
    if(kind==='parcel' && age<2) for(let k=0;k<14;k++) { const a=k*PI/7; g.globalAlpha=1-age/2; art.rect(x+Math.cos(a)*age*40,y-20+Math.sin(a)*age*26+age*age*16,3,3,['#ffd36b','#e2563f','#3f9a94','#fff'][k%4]) }
    g.globalAlpha=1
  }
  // On firework nights the other shore sends up a few by itself; on lantern nights lights drift on
  // the river.
  if(town.eventOn && isTown(R.z)) {
    if(town.event==='fireworks') for(let n=0;n<2;n++) { const every=5.2, k=Math.floor(now/every+n*.5), age=mod(now+n*every*.5,every); firework(art,g,(9+noise(k,n)*14)*TILE,(41+noise(n,k)*3)*TILE,age,k,k+n) }
    if(town.event==='lantern') for(let n=0;n<14;n++) { const y=mod(now*7+n*88,48*TILE), x=15.5*TILE+Math.sin(now*.4+n*2)*22; if(near(view,x,y)&&!(y>22*TILE&&y<26.4*TILE)&&!(y>33.6*TILE&&y<36.4*TILE)) lantern(art,g,x,y,.7,n,now) }
  }
  if(rail[1]!=null && lampOn(trip)) starsOut(art,g,...carAt(now,0),now)
  const where={grandpa:()=>{ const [x,y]=carAt(now,2); return [x,y-36] },
    sprout_desk:()=>{ const lady=trip.spots.some(p=>p.id==='sprout_desk') && deskLady(town.offer,now); return lady && [lady.x,lady.y-35] }}
  for(const [k,text] of town.says||[]) {
    const q=trip.spots.find(p=>p.id===k), at=where[k]?.()||(q&&[q.px??q.x*TILE+12,(q.py??q.y*TILE+12)-38])
    if(at && at[0]>view.x-60 && at[0]<view.x+view.w+60 && mine('town'+k,at[0],at[1]+34)) bubble(g,wrap(text.replace(/^「|」$/g,'')),clamp(at[0],view.x+80,view.x+view.w-80),Math.max(view.y+48,at[1]),undefined,undefined,'town'+k)
  }
}
function firework(art,g,x,y,age,n,id) {
  if(age<.9) { const k=age/.9, v=y-20-k*78; g.globalAlpha=.9; art.line(x,v+14,x,v,'#ffe9a8',2); art.glow(x,v,8,'#fff2a4aa'); g.globalAlpha=1; return }
  const q=(age-.9)/1.9
  if(q>=1) return
  const palette=[['#ff8f6b','#ffd36b'],['#8fe6d0','#fff2cf'],['#f7a0c8','#ffd9f0'],['#ffd36b','#fff6d8'],['#9fb8ff','#e4ecff'],['#ff6f5c','#ffc2a0']][n%6]
  const cy=y-98, r=54*(1-(1-q)**3)
  g.globalAlpha=(1-q)*.35; art.glow(x,cy,r+22,palette[0]+'aa')
  for(let k=0;k<30;k++) {
    const a=k*PI*2/15+(k>14?.2:0), m=k>14?.58:1
    // Every third one has the shape of a maple leaf.
    const leaf=id%3===0 ? .72+.28*Math.abs(Math.sin(a*2.5)) : 1
    g.globalAlpha=(1-q)*(Math.sin(age*30+k)>-.4?1:.4)
    art.rect(x+Math.cos(a)*r*m*leaf-1,cy+Math.sin(a)*r*m*leaf+q*q*26-1,2.6,2.6,palette[k%2])
  }
  g.globalAlpha=1
}
// Lights at night, cut out of the dark by fx.lighting.
export function lights(R,trip,view,t) {
  if(!T || !trip?.town) return []
  const now=clock(trip,t), out=[]
  if(isTown(R.z)) {
    for(const [x,y] of LAMPS) out.push({post:true,x:x*TILE+12,y:y*TILE-14,r:52,color:district(x,y)==='new'?'#b6ffe6':'#ffd890'})
    for(const [x,y] of T.stalls) out.push({post:true,x:x*TILE+12,y:y*TILE-14,r:58,color:'#ffca78'})
    // Lights in the fountain and at the stops; evening shows bring their own warm glow.
    out.push({post:true,x:T.fountain[0]*TILE+12,y:T.fountain[1]*TILE,r:84,color:'#ffe2a8'})
    for(const s of T.train.stops) out.push({post:true,x:s.x*TILE+12,y:s.y*TILE,r:56,color:'#ffd890'})
    for(const s of trip.spots||[]) if(s.id.startsWith('event_')) out.push({x:s.x*TILE+12,y:s.y*TILE-6,r:s.id==='event_concert'?104:72,color:'#ffdb98'})
    for(const [i,j,k] of R.map.buildings) if(ours(k)&&!houses[k]) for(const l of buildingGlow(k,i*TILE+12,j*TILE+21)) out.push({...l,post:true})
    for(let n=0;n<trip.town.cars;n++) { const [x,y,a]=carAt(now,n); if(rail[1]==null || !n&&lampOn(trip)) out.push({x:x+(n?0:Math.cos(a)*24),y:y+(n?0:Math.sin(a)*24)-10,r:n?34:54,color:'#ffe2a0'}) }
  }
  for(const [id,kind,x,y,at] of trip.town.fx||[]) {
    const age=now-at
    if(kind==='lantern' && age<8) out.push({x,y:y-30-age*17,r:36,color:'#ffcf7a'})
    if(kind==='fireworks' && age>.9 && age<2.4) out.push({x,y:y-98,r:130*(1-(age-.9)/1.9),color:'#ffe0b0'})
  }
  return out
}
export {drawBuilding,wheelAt,carouselAt}
