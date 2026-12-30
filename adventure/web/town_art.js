// The stages and rides of Maple Town, one baked picture each; the parts that turn are drawn every frame. The
// origin is the ground in the middle of the door (u = col*24+12, v = row*24+21), like prop in world/props.js.
// Its houses are in web/maps/maple_bridge_houses.js.
import { tr } from './i18n.js'
const PI=Math.PI, DARK='#2c2233', GOLD='#ffd36b', CREAM='#fff2cf'
const mod=(a,b)=>((a%b)+b)%b
const BUILT={town_stage:[160,130,stage],town_wheel:[190,60,wheelBase],town_drums:[150,90,drumStage],town_carousel:[150,60,carouselBase]}
export const TOWN_KINDS=new Set(Object.keys(BUILT))
export const TALL={town_wheel:[82,170]}

function stage(art,g) {
  const {rect,oval}=art
  oval(0,2,64,9,'#163b3a4d'); rect(-62,-94,124,80,DARK); rect(-60,-92,120,78,'#8a2f4a'); for(let k=0;k<12;k++) rect(-60+k*10,-92,5,78,'#a43c5a')
  for(const s of [-1,1]) { g.fillStyle='#c94a68'; g.beginPath(); g.moveTo(s*60,-92); g.quadraticCurveTo(s*30,-70,s*48,-14); g.lineTo(s*60,-14); g.fill(); rect(s*49-3,-52,6,3,GOLD) }
  for(let k=0;k<7;k++) { oval(-51+k*17,-88,9.5,9,DARK); oval(-51+k*17,-89,8.5,8,k%2?'#f2c14e':'#e2563f') }
  rect(-66,-18,132,20,DARK); rect(-64,-16,128,8,'#e0b27a'); rect(-64,-8,128,9,'#a56a45'); for(let k=0;k<11;k++) { oval(-58+k*11.6,-4,2.4,2.4,DARK); oval(-58+k*11.6,-4,1.7,1.7,'#fff3b0') }
  rect(-52,-114,104,20,DARK); rect(-50,-112,100,16,'#ffd36b'); g.fillStyle='#9b2f28'; g.font='bold 11px system-ui'; g.textAlign='center'; g.fillText(tr('最可爱伙伴大赛'),0,-100)
  for(const s of [-1,1]) { g.fillStyle='#ff7f94'; g.beginPath(); g.arc(s*58,-106,6,0,7); g.fill() }
}
function wheelBase(art) {
  const {rect,oval}=art
  oval(0,2,70,9,'#163b3a4d'); rect(-62,-8,124,10,DARK); rect(-60,-6,120,7,'#d9b98a'); rect(-60,-6,120,2,'#f4deb4')
}
export function wheelAt(now) { return now*.11 }
function wheel(art,g,now,night) {
  // The big wheel: twelve cars that always hang upright.
  const R=66, cy=-92, a0=wheelAt(now)
  for(const s of [-1,1]) { art.line(s*40,-4,0,cy,DARK,8); art.line(s*40,-4,0,cy,'#f2f4ee',5) }
  g.strokeStyle=DARK; g.lineWidth=6; g.beginPath(); g.arc(0,cy,R,0,7); g.stroke(); g.strokeStyle='#f2c14e'; g.lineWidth=3.4; g.stroke(); g.strokeStyle='#e2563f'; g.lineWidth=2.4; g.beginPath(); g.arc(0,cy,R-13,0,7); g.stroke()
  for(let k=0;k<12;k++) { const a=a0+k*PI/6, x=Math.cos(a)*R, y=cy+Math.sin(a)*R; art.line(0,cy,x,y,'#f2f4ee',1.6); if(night) { art.glow(x*.8,cy+(y-cy)*.8,9,['#ffd36bcc','#ff8f9ccc','#8fe6d0cc'][k%3]) } art.oval(x*.8,cy+(y-cy)*.8,1.8,1.8,['#ffd36b','#ff8f9c','#8fe6d0'][k%3]) }
  for(let k=0;k<12;k++) { const a=a0+k*PI/6, x=Math.cos(a)*R, y=cy+Math.sin(a)*R, color=['#e2563f','#3f9a94','#d8912c','#7a5a9a','#4fa3cf','#d977a0'][k%6]
    art.rect(x-8,y+2,16,14,DARK); art.rect(x-7,y+3,14,12,color); art.rect(x-6,y+4,12,5,night?'#ffe9a0':'#d8f2f4'); art.oval(x,y+2,9,4,DARK); art.oval(x,y+1.6,8,3,CREAM) }
  art.oval(0,cy,9,9,DARK); art.oval(0,cy,7.4,7.4,'#e2563f'); art.oval(0,cy,3.6,3.6,GOLD)
}
function drumStage(art,g) {
  const {rect,oval,line}=art
  oval(0,2,64,9,'#163b3a4d'); rect(-62,-16,124,18,DARK); rect(-60,-14,120,7,'#e0b27a'); rect(-60,-7,120,8,'#a56a45')
  for(const s of [-1,1]) { rect(s*56-2,-76,5,62,DARK); rect(s*56-1,-75,3,60,'#c23a34') } rect(-62,-82,124,11,DARK); rect(-60,-80,120,7,'#c23a34')
  for(let k=0;k<5;k++) { oval(-44+k*22,-64,6.4,7.4,DARK); oval(-44+k*22,-64,5.4,6.4,k%2?'#ffc85a':'#ff9b4a') }
  for(const s of [-1,1]) { oval(s*27,-30,22,21,DARK); oval(s*27,-30,20,19,'#b8322f'); oval(s*27,-32,16,14.6,DARK); oval(s*27,-32,15,13.6,'#fbeed0'); line(s*27-10,-14,s*27-14,-8,'#6b4131',4); line(s*27+10,-14,s*27+14,-8,'#6b4131',4)
    g.fillStyle='#c8553a'; g.beginPath(); for(let n=0;n<5;n++) { const a=-PI/2+n*PI*.4; g.lineTo(s*27+Math.cos(a)*7,-32+Math.sin(a)*6); g.lineTo(s*27+Math.cos(a+.63)*3,-32+Math.sin(a+.63)*2.6) } g.fill() }
}
function carouselBase(art) { const {oval}=art; oval(0,2,62,15,'#163b3a4d'); oval(0,-3,60,15,DARK); oval(0,-5,58,13,'#f2d9a8'); oval(0,-5,44,9,'#e2563f') }
export function carouselAt(now) { return now*.55 }
function carousel(art,g,now,ids,night) {
  const a0=carouselAt(now), riders=['growlithe','eevee','pichu','marill','vulpix','togepi']
  const each=front=>riders.map((k,n)=>({k,n,a:a0+n*PI/3})).filter(q=>Math.sin(q.a)>0===front).sort((p,q)=>Math.sin(p.a)-Math.sin(q.a)).forEach(({k,n,a})=>{
    const x=Math.cos(a)*42, y=-9+Math.sin(a)*8, up=Math.sin(now*2.4+n*1.4)*5-10
    art.rect(x-1,y-52,2,52,'#f6d77f'); if(ids[k]) art.sprite(ids[k],x,y+up+4,Math.sin(a)>0?2:6,'Idle',.62,now,false,true)
  })
  each(false); art.rect(-9,-58,18,50,DARK); art.rect(-7,-57,14,48,'#fff2cf'); for(let k=0;k<4;k++) art.rect(-7+mod(k*5+now*8,14),-57,2,48,'#f0a0b4'); each(true)
  const top=(y,w,h,c)=>{ g.fillStyle=c; g.beginPath(); g.moveTo(-w,y); g.lineTo(0,y-h); g.lineTo(w,y); g.fill() }
  art.oval(0,-57,62,11,DARK); top(-57,62,42,DARK); top(-58,58,37,'#fff2cf')
  for(let k=0;k<6;k++) { const p=-58+k*19.3; g.fillStyle='#e2563f'; g.beginPath(); g.moveTo(p,-58); g.lineTo(0,-95); g.lineTo(p+9.6,-58); g.fill() }
  art.oval(0,-57,58,8,'#d9493c'); for(let k=0;k<13;k++) { const x=-54+k*9; if(night) art.glow(x,-54,8,'#ffe9a099'); art.oval(x,-54+Math.sqrt(Math.max(0,1-(x/58)**2))*5,2,2,mod(now*3+k,2)<1?'#fff6c0':GOLD) }
  art.oval(0,-99,4,4,GOLD)
}
const cache=new Map()
function baked(art,kind) {
  if(cache.has(kind)) return cache.get(kind)
  if(art.mayBake && !art.mayBake()) return null    // one was already baked this frame; wait for the next
  const w=BUILT[kind][0]+20, h=BUILT[kind][1]+24, img=art.bake(w*2,h*2,g=>{ g.scale(2,2); g.translate(w/2,h-14); BUILT[kind][2](art,g) })
  const out={img,w,h}
  cache.set(kind,out)
  return out
}
// Draw one building; u, v is the ground at the door. ids provide the creatures on the carousel.
export function drawBuilding(art,g,kind,u,v,now,night,ids) {
  const b=baked(art,kind)
  if(!b) return
  g.drawImage(b.img,u-b.w/2,v-b.h+14,b.w,b.h)
  const moving={town_wheel:()=>wheel(art,g,now,night),town_carousel:()=>carousel(art,g,now,ids,night),
    town_stage:()=>{ for(const s of [-1,1]) { g.globalAlpha=.12+.05*Math.sin(now*2+s); g.fillStyle='#fff6c0'; g.beginPath(); g.moveTo(s*50,-90); g.lineTo(-s*26,-16); g.lineTo(s*18,-16); g.fill() } g.globalAlpha=1 }}[kind]
  if(!moving) return
  g.save(); g.translate(u,v); moving(); g.restore()
}
// What hides somebody behind a building, once it is painted. The parts that turn are drawn by code:
// they are added to a second picture as they stand at the start.
const TURNING={town_wheel:(art,g)=>wheel(art,g,0,false),town_carousel:(art,g)=>carousel(art,g,0,{},false)}
const whole=new Map()
export function townPicture(art,kind) {
  const b=cache.get(kind)
  if(!b) return null
  if(!TURNING[kind]) return [b.img,-b.w/2,14-b.h,b.w,b.h]
  if(!whole.has(kind)) whole.set(kind,art.bake(400,380,g=>{ g.scale(2,2); g.translate(100,176); g.drawImage(b.img,-b.w/2,14-b.h,b.w,b.h); TURNING[kind](art,g) }))
  return [whole.get(kind),-100,-176,200,190]
}
// world.js tells the hour to every kind of house; nothing here shows it.
export const setMinutes=()=>{}
export function buildingGlow(kind,x,y) {
  if(kind==='town_wheel') return [{x,y:y-92,r:92,color:'#ffe2a0'}]
  if(kind==='town_carousel') return [{x,y:y-40,r:84,color:'#ffe2a0'}]
  return [{x,y:y-46,r:78,color:'#ffd890'}]
}
