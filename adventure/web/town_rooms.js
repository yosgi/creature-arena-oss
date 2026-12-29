// Interiors of Maple Bridge: inn, bakery and Sprout Bio (its upper floors and signs are in
// rooms/sprout.js; the hall of the station is in rooms/maple_bridge.js). Walls,
// floors and furniture are baked into one picture; people, machines, screens and the lift are drawn
// every frame from the server time, so both halves of a screen agree. A few things at Sprout Bio
// are not quite right (the lift indicator, the queue of creatures, the innermost locker, a
// researcher who leaves on seeing Lapras). They are only drawn, never hinted at in text.
import { tr } from './i18n.js'
import {clock,heart} from './town.js'
import { TOWER, TOP, PANEL, stairs, drawSigns, drawUpper, paintUpper, shellOf } from './rooms/sprout.js'
const T=24, PI=Math.PI, DARK='#2c2233', GOLD='#ffd36b', CREAM='#fff2cf', TEAL='#57b79c', LINE='#4f7f86'
const mod=(a,b)=>((a%b)+b)%b, clamp=(v,a,b)=>Math.max(a,Math.min(b,v))
const noise=(x,y)=>{ const v=Math.sin(x*127.1+y*311.7)*43758.5; return v-Math.floor(v) }
const face8=(dx,dy)=>(8+Math.round(Math.atan2(-dx,dy)*4/PI))%8
const FLOOR=TOWER
const MINE=new Set(['room.homing_tent','room.maple_bakery',...FLOOR])

// The lady of the front desk: at her place, or round the desk to the door with the two wristbands (stories/maple_story.py).
const TO_DOOR=[[10*T+12,6*T-13],[7*T+12,5*T],[7*T+12,8*T],[6*T+18,10*T+14]], DESK_SPEED=150
export function deskLady(offer,now) {
  const [x0,y0]=TO_DOOR[0], still={x:x0,y:y0,face:0,home:true,walks:false}
  if(!offer) return still
  const lengths=TO_DOOR.slice(1).map(([x,y],n)=>Math.hypot(x-TO_DOOR[n][0],y-TO_DOOR[n][1])), all=lengths.reduce((a,b)=>a+b)
  const out=Math.min(all,((offer[1]??now)-offer[0])*DESK_SPEED), back=offer[1]==null?0:Math.max(0,now-offer[1]-1.5)*DESK_SPEED
  let d=Math.max(0,out-back)
  if(!d) return still
  const walks=back?true:offer[1]==null&&out<all
  let leg=0
  while(leg<lengths.length-1&&d>lengths[leg]) d-=lengths[leg++]
  const [ax,ay]=TO_DOOR[leg], [bx,by]=TO_DOOR[leg+1], k=d/lengths[leg]
  return {x:ax+(bx-ax)*k,y:ay+(by-ay)*k,home:false,walks,face:walks?face8((bx-ax)*(back?-1:1),(by-ay)*(back?-1:1)):6}
}

// The wristband on its cushion, for the page on which it is offered (field/dialogue.js).
export function bandPicture(canvas) {
  const W=canvas.width=88, H=canvas.height=60, g=canvas.getContext('2d')
  const dot=(x,y,c)=>{ g.fillStyle=c; g.fillRect(x,y,1,1) }, box=(x,y,w,h,c)=>{ g.fillStyle=c; g.fillRect(x,y,w,h) }
  box(0,0,W,H,'#d9ece7'); box(0,40,W,20,'#c3ddd6')
  for(let y=0;y<H;y++) for(let x=0;x<W;x++) {
    const soft=Math.hypot((x-43.5)/36,(y-46)/10), edge=Math.hypot((x-43.5)/37.5,(y-46)/11.4)
    if(edge<=1) dot(x,y,soft>1?DARK:y<43?'#f6d9cf':y<50?'#eebfb2':'#d99c90')
  }
  // The strap: an upright ring seen a little from above, dark inside, with the clasp behind.
  for(let y=0;y<H;y++) for(let x=0;x<W;x++) {
    const a=Math.hypot((x-43.5)/24.5,(y-29)/19.5), b=Math.hypot((x-43.5)/17.5,(y-25)/12)
    if(a>1) continue
    const rim=Math.hypot((x-43.5)/23,(y-29)/18)>1 || b<1&&Math.hypot((x-43.5)/16,(y-25)/10.6)>1
    if(b<1&&!rim) { dot(x,y,y<22?'#256a5a':'#2f7f6c'); continue }
    dot(x,y,rim?DARK:x+y<56?'#8fdcc4':x+y>92?'#3a8f7a':TEAL)
  }
  // The face with a heartbeat.
  box(29,31,30,18,DARK); box(28,33,32,14,DARK); box(30,32,28,16,'#f7fbff'); box(32,34,24,12,'#24485a')
  const beat=[0,0,0,0,0,-1,-4,3,1,0,0,0,0,0]
  beat.forEach((d,n)=>box(41+n,40+d,1,n===5||n===7?3:2,'#8ff0d2'))
  for(const [x,y,w] of [[34,37,2],[37,37,2],[34,38,5],[35,39,3],[36,40,1]]) box(x,y,w,1,'#ff8f9a')
}

// ---- Walls and floors ----
function shell(art,g,map,{wall,low,trim,floor,skirting='#6b4131'}) {
  const {rect}=art, rows=map.rows, W=rows[0].length, exit=map.gates.find(q=>q.kind==='exit')||map.gates[0]
  const bottom=exit.y, w=W*T
  rect(0,0,w,rows.length*T,'#122631')
  rect(12,8,w-24,bottom*T+2,DARK)
  for(let y=3;y<bottom;y++) for(let x=0;x<W;x++) floor(x,y,x*T,y*T)
  rect(0,0,12,rows.length*T,'#122631'); rect(w-12,0,12,rows.length*T,'#122631')   // no floor beyond the walls
  rect(16,12,w-32,60,wall); rect(16,46,w-32,26,low); rect(16,44,w-32,3,trim); rect(16,69,w-32,4,skirting); rect(16,73,w-32,4,'#00000022')
  for(const x of [12,w-18]) { rect(x,8,6,bottom*T-4,DARK); rect(x+1,10,4,bottom*T-8,trim) }
  rect(12,bottom*T-2,w-24,6,DARK); rect(14,bottom*T-1,w-28,3,trim)
  const u=exit.x*T; rect(u-6,bottom*T-6,T+12,18,DARK); return {w,bottom,exit:u}
}
function door(art,u,y,mat,text,g) { const {rect}=art; rect(u-4,y-6,T+8,18,mat); rect(u-4,y-6,T+8,2,'#ffffff55'); g.fillStyle='#fffaf0'; g.font='bold 7px system-ui'; g.textAlign='center'; g.fillText(text,u+12,y+7) }
const plant=(art,u,v,k=1)=>{ art.oval(u,v+1,10*k,3*k,'#14263444'); art.rect(u-7*k,v-11*k,14*k,12*k,DARK); art.rect(u-6*k,v-10*k,12*k,10*k,'#f4f8f7'); for(let n=0;n<8;n++) { const a=-PI*.9+n*PI*.115; art.line(u,v-10*k,u+Math.cos(a)*13*k,v-14*k+Math.sin(a)*15*k,'#3f8a66',2.4*k); art.oval(u+Math.cos(a)*14*k,v-15*k+Math.sin(a)*16*k,4*k,3*k,n%2?'#5fae7c':'#7fd0a4') } }
function windowAt(art,x,y,w,h,frame,sky='#bfeaf2') { const {rect,oval}=art; rect(x-2,y-2,w+4,h+4,DARK); rect(x,y,w,h,sky); oval(x+w*.3,y+h*.35,w*.16,2.5,'#ffffffcc'); oval(x+w*.7,y+h*.55,w*.13,2,'#ffffffaa'); rect(x+w/2-1,y,2,h,frame); rect(x-3,y+h+1,w+6,3,frame) }

const tiles=art=>(x,y,u,v)=>{ art.rect(u,v,T,T,'#b9ccd0'); art.rect(u,v,23,23,(x+y)%2?'#e6f0f0':'#dbe8e9'); art.rect(u,v,23,1,'#ffffff'); if(noise(x,y)>.8) art.rect(u+4,v+5,9,1,'#ffffffaa') }
function lift(art,g) {
  // Lift centred on column 3; doors and indicator are drawn every frame.
  const {rect}=art; rect(56,16,56,58,LINE); rect(58,18,52,55,'#dfe9ea'); rect(61,32,46,41,DARK); rect(115,28,13,44,LINE); rect(116,29,11,42,'#f3faf8')
  g.font='bold 4px system-ui'; g.textAlign='center'
  ;PANEL.forEach((n,k)=>{ art.oval(121.5,32.4+k*5,2.3,2.3,'#b9ccd0'); g.fillStyle='#38565e'; g.fillText(n,121.5,33.9+k*5) })
}
function company(art,g,map,floor) {
  if(floor===TOP) return paintUpper(art,g,floor,map)  // the roof has no walls
  const {rect,oval}=art, q=shell(art,g,map,shellOf(art,g,floor)||{wall:'#f6fbfa',low:'#e3f1ee',trim:TEAL,floor:tiles(art),skirting:'#a9c4c6'})
  lift(art,g); stairs(art)
  if(floor>3) paintUpper(art,g,floor,map)
  else   if(floor===0) {
    // A faint guide line on the floor from the door to the desk and the lift.
    for(const [x,y,w,h] of [[5*T+8,7.5*T,8,5.5*T],[5*T+8,7.5*T,5*T,8],[3.5*T-4,3.2*T,8,4.4*T],[3.5*T-4,7.5*T,2*T,8]]) rect(x,y,w,h,'#a6e4d2aa')
    // Front desk.
    rect(8*T-4,6*T-14,5*T+8,42,LINE); rect(8*T-2,6*T-12,5*T+4,38,'#ffffff'); rect(8*T-2,6*T-12,5*T+4,8,'#cfe6e2'); rect(8*T-2,6*T+12,5*T+4,4,TEAL); g.fillStyle='#3f8a7a'; g.font='bold 10px system-ui'; g.textAlign='center'; g.fillText(tr('晨芽生物'),10.5*T,6*T+9)
    rect(8*T+6,6*T-22,12,10,'#7a5a3a'); oval(8*T+12,6*T-26,8,6,'#5fae7c'); rect(11.6*T,6*T-26,22,15,LINE); rect(11.6*T+2,6*T-24,18,11,'#bfeee6')
    // Photo frame: the young founder with a Chikorita wearing a ribbon.
    picture(art,g,10*T+12,36,1)
    // Visitor terminal at (12,2).
    rect(12*T,42,24,30,LINE); rect(12*T+2,44,20,28,'#fff'); rect(12*T+3,40,18,7,'#fffdf4'); rect(12*T+11.5,40,1,7,'#b9ccd0'); for(let k=0;k<2;k++) rect(12*T+5+k*9,43,5,1,'#8aa0a8')
    // Sofa, tea table, potted plant.
    rect(15*T-3,9*T-12,4*T+6,34,LINE); rect(15*T-1,9*T-10,4*T+2,14,'#7fd0b8'); rect(15*T-1,9*T+4,4*T+2,16,'#9fe0cb'); for(let k=1;k<4;k++) rect(15*T-1+k*24.5,9*T+4,1.4,15,LINE); rect(15*T-3,9*T-2,6,22,'#6bbfa6'); rect(19*T-3,9*T-2,6,22,'#6bbfa6')
  } else if(floor===1) {
    windowAt(art,14*T,18,52,26,'#c4d8da')
    // Lockers: four along the left wall; the innermost (top) one is not quite closed.
    for(let k=0;k<4;k++) { const y=4*T-14+k*T; rect(21,y,26,T+1,LINE); rect(22,y+1,24,T-2,'#f3faf8'); rect(40,y+10,2,5,'#8aa0a8'); rect(25,y+4,9,4,'#cfe0e2') }
    rect(24,4*T-13,22,22,'#5d7076'); rect(22,4*T-13,6,22,'#ffffff'); rect(27,4*T-13,1,22,LINE); g.fillStyle='#15131c'; g.beginPath(); g.moveTo(30,4*T-11); g.lineTo(43,4*T-11); g.lineTo(45,4*T+8); g.lineTo(38,4*T+13); g.lineTo(31,4*T+9); g.fill(); rect(34,4*T-8,1.4,17,'#2c2938')
    // Round platform.
    oval(9.5*T,5*T+4,40,20,LINE); oval(9.5*T,5*T,39,19,'#ffffff'); oval(9.5*T,5*T-2,31,14,'#cdeee6'); oval(9.5*T,5*T-3,22,9.5,'#ffffff')
    rect(11.6*T,58,30,34,LINE); rect(11.6*T+2,60,26,18,'#24485a')
    for(let k=0;k<5;k++) { const x=12*T+k*T; rect(x+1,8*T-8,22,26,LINE); rect(x+2,8*T-7,20,12,'#9fe0cb'); rect(x+2,8*T+5,20,11,'#7fd0b8'); oval(x+12,8*T+11,3,2.4,'#fff'); for(const d of [-3.4,0,3.4]) oval(x+12+d,8*T+7.6,1.2,1.3,'#fff') }
    // Height scale.
    rect(10*T+4,16,16,56,LINE); rect(10*T+5,17,14,54,'#fffaf0'); for(let k=0;k<11;k++) rect(10*T+5,20+k*4.6,k%2?5:9,1,'#8aa0a8'); oval(10*T+14,66,2.6,2.6,'#7ab857'); oval(10*T+14,24,3.4,3,'#9a98a6')
  } else if(floor===2) {
    windowAt(art,15*T,18,58,26,'#c4d8da')
    // Seedling racks.
    const S=10*T; rect(S-12,34,58,38,LINE); for(let j=0;j<2;j++) { rect(S-10,36+j*18,54,16,'#f3faf8'); for(let k=0;k<4;k++) { rect(S-6+k*13,46+j*18,8,6,'#c07a55'); art.line(S-2+k*13,46+j*18,S-2+k*13,41+j*18,'#4f8f56',1.4); oval(S-4+k*13,41+j*18,3,2,'#7fd0a4'); oval(S+k*13,40+j*18,3,2,'#5fae7c') } }
    // Reagent cabinet, bottling line, sorting table.
    rect(21,60,34,54,LINE); rect(23,62,30,50,'#f3faf8'); for(let j=0;j<3;j++) { rect(24,75+j*13,28,2,'#a9c4c6'); for(let k=0;k<4;k++) { rect(25+k*7,66+j*13,5,9,['#7fd0b8','#8fc4ea','#f6c0cf','#ffe1a0'][(j+k)%4]); rect(26+k*7,64+j*13,3,2,LINE) } }
    rect(7*T-3,5*T-10,7*T+6,60,LINE); rect(7*T-1,5*T-8,7*T+2,56,'#ffffff'); rect(7*T-1,5*T+2,7*T+2,20,'#38565e'); rect(7*T-1,5*T+4,7*T+2,16,'#5d7f88'); rect(7*T-1,5*T+38,7*T+2,4,TEAL)
    rect(15*T-3,8*T-12,4*T+6,38,LINE); rect(15*T-1,8*T-10,4*T+2,34,'#ffffff'); rect(15*T-1,8*T+16,4*T+2,4,TEAL)
    for(const [x,c,d] of [[15*T+14,'#e2563f','#ffd0c4'],[18*T+10,'#4a86d0','#cfe2ff']]) { oval(x,8*T+4,15,9,DARK); oval(x,8*T+3,14,8,d); for(let k=0;k<5;k++) oval(x-7+k*3.4,8*T+2+(k%2)*2,3,3,c) }
    // Viewing glass.
    g.globalAlpha=.24; rect(7*T-3,7*T+6,7*T+6,22,'#bfeee6'); g.globalAlpha=1; rect(7*T-3,7*T+4,7*T+6,2,'#ffffff'); rect(7*T-3,7*T+27,7*T+6,2,'#a9c4c6'); for(let k=0;k<=3;k++) rect(7*T-3+k*58,7*T+4,2,24,'#a9c4c6')
  } else {
    // Menu of the day, serving counter, long tables.
    rect(9*T-3,20,28,38,DARK); rect(9*T-1,22,24,34,'#2f4a42'); for(let k=0;k<5;k++) rect(9*T+2,26+k*6,k%2?12:17,1.8,'#e8f4ea')
    rect(11*T-3,52,6*T+6,48,LINE); rect(11*T-1,54,6*T+2,12,'#cfe6e2'); rect(11*T-1,66,6*T+2,32,'#ffffff'); rect(11*T-1,84,6*T+2,4,TEAL); for(let k=0;k<6;k++) { const x=11*T+12+k*23; rect(x-9,53,18,11,'#8aa0a8'); rect(x-8,54,16,8,['#e8743c','#d9b06a','#7ab857','#fff0b0','#f2d9a8','#fff0b0'][k]); }
    for(const x0 of [4,11]) { rect(x0*T-4,6*T-8,4*T+8,34,LINE); rect(x0*T-2,6*T-6,4*T+4,22,'#fffaf0'); rect(x0*T-2,6*T+14,4*T+4,8,'#e0b27a'); for(let k=0;k<3;k++) { const x=x0*T+14+k*32; oval(x,6*T+3,9,5.6,'#a9c4c6'); oval(x,6*T+2,8,4.8,'#fff'); oval(x,6*T+1,5,3,['#e8743c','#d9b06a','#f6d77f'][k]) } }
    rect(4*T+76,6*T-2,16,11,'#fffdf4'); for(let k=0;k<3;k++) rect(4*T+78,6*T+1+k*2.6,11,1,'#8aa0a8')
  }
  door(art,q.exit,q.bottom*T,floor?LINE:TEAL,'',g)
}
// The photo in the lobby. k is the scale: 1 on the wall, larger in the panel.
export function picture(art,g,x,y,k=1) {
  const r=(a,b,w,h,c)=>{ g.fillStyle=c; g.fillRect(x+a*k,y+b*k,w*k,h*k) }, o=(a,b,w,h,c)=>{ g.fillStyle=c; g.beginPath(); g.ellipse(x+a*k,y+b*k,w*k,h*k,0,0,7); g.fill() }
  r(-17,-17,34,32,DARK); r(-16,-16,32,30,'#c99a4e'); r(-15,-15,30,2,'#f2d08a'); r(-13,-13,26,24,'#bfe6e0'); o(-7,-9,5,2,'#ffffffcc'); r(-13,3,26,8,'#9fd49a'); r(-13,3,26,1.4,'#c4ecb4')
  // A young person with short hair and smiling eyes.
  r(-7,1,13,10,'#fffaf0'); r(-7,1,3,10,'#e6eeea'); o(-.5,-5,6.6,6.6,'#6b4630'); o(-.5,-3.6,5,5.2,'#ffdcc0'); r(-6,-9,11,3.4,'#7d5338'); r(-7.4,-7,2.6,13,'#6b4630'); r(3.8,-7,2.6,11,'#6b4630'); r(-7,-6,1,11,'#8d6242'); r(5.2,-6,.8,8,'#8d6242')
  for(const a of [-3.4,1.2]) { r(a,-4,2.2,.9,'#4a3040'); r(a-.3,-3.4,.8,.8,'#4a3040'); r(a+1.7,-3.4,.8,.8,'#4a3040') } r(-2,-1.4,3.4,1,'#d8604e'); r(-1.4,-.6,2.2,.8,'#d8604e'); o(-4.4,-2,1.1,.8,'#ffb3a4'); o(3.4,-2,1.1,.8,'#ffb3a4')
  // The Chikorita in their arms: large leaf, small ribbon.
  o(2,6.6,5.4,4.6,'#7f9a56'); o(2,6.2,4.8,4.1,'#c8e08a'); o(2,2.6,4,3.4,'#7f9a56'); o(2,2.4,3.5,3,'#d6ea9c'); g.save(); g.translate(x+3*k,y-.4*k); g.rotate(-.5); g.fillStyle='#4f8a3c'; g.beginPath(); g.ellipse(3.4*k,-2*k,5*k,2*k,-.3,0,7); g.fill(); g.fillStyle='#7cc25a'; g.beginPath(); g.ellipse(3.4*k,-2.2*k,4*k,1.3*k,-.3,0,7); g.fill(); g.restore()
  for(const a of [.2,3]) r(a,2,1,1.3,'#7a2f3a'); r(1.2,3.9,1.6,.7,'#7a4a3a'); for(const [a,b] of [[-1.4,5.2],[5.2,5.2]]) o(a,b,1.5,1.2,'#e24a5e'); r(-1.4,4.8,6.8,1.3,'#e24a5e'); o(2,5.6,1.2,1.2,'#ff8a94')
  r(-9,6,6,3,'#ffdcc0'); r(-13,-13,26,1,'#ffffff66'); g.fillStyle='#ffffff30'; g.beginPath(); g.moveTo(x-13*k,y+2*k); g.lineTo(x-2*k,y-13*k); g.lineTo(x+3*k,y-13*k); g.lineTo(x-13*k,y+8*k); g.fill()
}
export function townRoom(art,id,map) {
  if(!MINE.has(id)) return null
  // Text is not baked, since it blurs when enlarged; record it and write it every frame.
  const labels=[]
  LABELS.set(id,labels)
  return art.bake(map.rows[0].length*T,map.rows.length*T,g=>{
    g.fillText=(text,x,y)=>labels.push([text,x,y,g.font,g.fillStyle,g.textAlign])
    ;company(art,g,map,FLOOR.indexOf(id))
  })
}
const LABELS=new Map()

// ---- Moving things ----
const PRIZE_AT=['doll','mask','cup','snow','boat','bell','kite','train','drum']
export function prize(art,g,kind,x,y,k=1) {
  const r=(a,b,w,h,c)=>{ g.fillStyle=c; g.fillRect(x+a*k,y+b*k,w*k,h*k) }, o=(a,b,w,h,c)=>{ g.fillStyle=c; g.beginPath(); g.ellipse(x+a*k,y+b*k,w*k,h*k,0,0,7); g.fill() }
  if(kind==='doll') { o(0,-5,5.4,5.4,DARK); o(0,-5,4.6,4.6,'#ffe066'); for(const s of [-1,1]) { r(s*3.6-1.2,-13,2.6,6,DARK); r(s*3.6-.6,-12,1.6,5,'#ffe066'); r(s*2-.6,-6,1.3,1.6,DARK); o(s*3,-3.6,1,.9,'#ff9aa0') } }
  else if(kind==='mask') { o(0,-6,6,5.6,DARK); o(0,-6,5.2,4.8,'#fffaf0'); for(const s of [-1,1]) { r(s*4-1.4,-13,3,5,'#e2563f'); r(s*2.4-1.2,-7,2.6,1,DARK) } o(0,-3.6,1,1,'#e2563f') }
  else if(kind==='cup') { r(-5,-10,9,10,DARK); r(-4,-9,7,8,'#fffaf0'); r(4,-8,3,5,DARK); r(-2,-7,3,4,'#e2563f') }
  else if(kind==='snow') { o(0,-6,6,6,DARK); o(0,-6,5.2,5.2,'#cdeef4'); r(-3,-6,4,4,'#c8553a'); r(-4,-3,8,1.4,'#fff'); r(-6,-2,12,3,'#6b4131'); for(const [a,b] of [[-2,-9],[2,-8],[0,-10]]) r(a,b,1,1,'#fff') }
  else if(kind==='boat') { r(-7,-4,14,4,DARK); r(-6,-4,12,3,'#c98a55'); r(-.6,-13,1.4,9,'#6b4131'); g.fillStyle='#fffaf0'; g.beginPath(); g.moveTo(x+1*k,y-13*k); g.lineTo(x+7*k,y-5*k); g.lineTo(x+1*k,y-5*k); g.fill() }
  else if(kind==='bell') { o(0,-9,5,4.4,DARK); o(0,-9,4.2,3.6,'#a9def0'); r(-5,-8,10,2,'#a9def0'); r(-.4,-6,1,3,DARK); r(-1.6,-3,3.4,4,'#ff8f9c') }
  else if(kind==='kite') { g.fillStyle='#e2563f'; g.beginPath(); g.moveTo(x,y-14*k); g.lineTo(x+6*k,y-8*k); g.lineTo(x,y-1*k); g.lineTo(x-6*k,y-8*k); g.fill(); g.fillStyle=GOLD; g.beginPath(); g.moveTo(x,y-14*k); g.lineTo(x+6*k,y-8*k); g.lineTo(x,y-8*k); g.fill() }
  else if(kind==='train') { r(-7,-8,14,7,DARK); r(-6,-7,8,5,'#e2563f'); r(2,-11,5,10,DARK); r(3,-10,3,8,'#c23a34'); r(-5,-11,3,4,DARK); for(const a of [-4,0,4]) o(a,-1,1.8,1.8,'#aeb8c2') }
  else { o(0,-6,6,5,DARK); o(0,-6,5.2,4.2,'#c23a34'); o(0,-6.6,3.8,2.8,CREAM); r(-.6,-2,1.4,3,'#6b4131'); o(-7,-5,1.4,1.4,GOLD); o(7,-5,1.4,1.4,GOLD) }
}
// The lift travels slowly and stops at each floor. Its lowest button is B1, but the indicator
// sometimes goes two floors further down.
function liftShows(now) {
  const list=['1','2','4','6','7','5','3','1','B1','1','2','5','2','1','B1','B3','B3','B1','1'], n=Math.floor(now/2.6)%list.length
  return list[n]
}
function drawLift(art,g,now,open) {
  const {rect}=art, k=clamp(open,0,1)*21
  rect(61,32,46,41,'#24323c'); rect(63,34,42,39,'#fff6d8')
  for(const s of [-1,1]) { const x=s<0?61-k*.9:84+k*.9, a=Math.max(61,x), b=Math.min(107,x+23); if(b>a) { rect(a,32,b-a,41,'#c4d4d8'); rect(s<0?b-2:a,32,2,41,'#8aa0a8'); if(b-a>8) rect(a+3,36,b-a-7,14,'#dbe8ea') } }
  const text=liftShows(now), down=text[0]==='B'
  rect(70,20,28,10,DARK); g.fillStyle=down?'#ffb35c':'#8ff0d2'; g.font='bold 8px monospace'; g.textAlign='center'; g.fillText((down?'▼':'▲')+text,84,28)
}
function worker(art,objects,look,x,y,face,walk,outfit='labcoat',extra) { objects.push([y,()=>{ art.hero(art.dressed(look,outfit),x,y,face,walk,.95); extra?.(x,y) }]) }
function shuttle(now,x0,x1,speed,shift) { const L=Math.abs(x1-x0), beat=L/speed+3, u=mod(now+shift,beat*2), back=u>beat, q=clamp((back?u-beat:u)/(L/speed),0,1); return {x:back?x1+(x0-x1)*q:x0+(x1-x0)*q,face:(x1>x0)!==back?6:2,moving:q<1} }

export function drawTownRoom(art,g,objects,id,s,pos,t,ids) {
  if(!MINE.has(id)) return false
  const trip=s.scene.trip, town=trip?.town||{}, now=clock(trip,t), {rect,oval,glow,line}=art, here=s.players.map((p,i)=>pos[i])
  art.loadWild(['pichu','mapleling','sentret','eevee','marill','igglybuff','togepi','chikorita','growlithe','psyduck'].filter(k=>!art.imgs['wild_'+k+'Idle']),['Walk','Idle','Sleep'])
  for(const [text,x,y,font,color,align] of LABELS.get(id)||[]) { g.font=font; g.fillStyle=color; g.textAlign=align; g.fillText(text,x,y) }
  if(id==='room.homing_tent') {
    ;(town.prizes||[]).forEach(([,k])=>{ const n=PRIZE_AT.indexOf(k); if(n>=0) prize(art,g,k,202+(n%3)*13,50+Math.floor(n/3)*20,.9) })
    for(const x of [192,216]) for(let k=0;k<2;k++) { const r=mod(now*.5+k/2,1); g.globalAlpha=(1-r)*.5; oval(x+Math.sin(now*2+k)*2,144-r*12,2+r*2,2+r*2,'#fff') } g.globalAlpha=1
    if(ids.togepi) objects.push([146,()=>art.sprite(ids.togepi,112,152,0,'Idle',.7,now,false,true)])
    glow(114,28,44,'#ffdf9a55'); return true
  }
  if(id==='room.maple_bakery') {
    glow(59,104,30+4*Math.sin(now*9),'#ff8f2088'); for(let k=0;k<6;k++) { const r=mod(now*1.2+k/6,1); rect(48+k*4+Math.sin(now*4+k)*2,112-r*22,2,3,r<.5?'#ffe187':'#ff9a3c') }
    if(ids.mapleling) art.sprite(ids.mapleling,138,40,0,'Idle',.7,now,false,true)
    for(let k=0;k<3;k++) { const r=mod(now*.4+k/3,1); g.globalAlpha=(1-r)*.45; oval(114+k*22+Math.sin(now+k)*2,34-r*14,3+r*3,2+r*3,'#fff') } g.globalAlpha=1; return true
  }
  const floor=FLOOR.indexOf(id), at=here.filter((p,i)=>p&&s.players[i].region===s.players.find((q,k)=>pos[k]===p)?.region)
  let open=at.some(([x,y])=>Math.hypot(x-84,y-84)<44)?.9:0
  if(floor===0) {
    // A wall-sized screen: creatures rolling in the grass, over and over.
    const sx=15.4*T, sy=14, sw=3.6*T; rect(sx-3,sy-3,sw+6,64,LINE); rect(sx,sy,sw,58,'#8fd6ea'); rect(sx,sy+34,sw,24,'#8fd07a'); rect(sx,sy+34,sw,2,'#c4f0a0')
    g.save(); g.beginPath(); g.rect(sx,sy,sw,58); g.clip(); for(let k=0;k<4;k++) { const x=sx+mod(now*6+k*40,160)-20; oval(x,sy+10+k%2*7,11,4,'#ffffffcc') }
    ;['togepi','eevee','chikorita','pichu'].forEach((k,n)=>{ if(!ids[k]) return; const loop=mod(now/6+n*.25,1), x=sx-14+loop*150, y=sy+48+n%2*6; g.save(); g.translate(x,y-8); if(n%2) g.rotate(loop*PI*8); art.sprite(ids[k],0,8,6,n%2?'Idle':'Walk',.62,now+n,false,true); g.restore() }); g.restore()
    for(let k=1;k<4;k++) rect(sx+k*sw/4-.5,sy,1,58,'#ffffff30'); rect(sx,sy+29,sw,1,'#ffffff30')
    // The receptionist, the round guide robot, and staff walking about.
    const talk=town.says?.some(q=>q[0]==='sprout_desk'); const lady=deskLady(town.offer,now)
    objects.push([lady.home?6*T-15:lady.y,()=>{ const y=lady.y-(talk&&!lady.walks?Math.abs(Math.sin(t*8))*2:0)
      if(!lady.home) oval(lady.x,lady.y+1,8,2.6,'#14263433')
      art.hero(art.dressed(4,'blue_dress'),lady.x,y,lady.face,lady.walks?now*7:null,.95)
      if(!lady.home && lady.face!==4) { const v=y-6; rect(lady.x-10,v,20,3.6,DARK); rect(lady.x-9,v+.8,18,1.8,'#f4e6df'); for(const [n,d] of [[0,-4.6],[1,4.6]]) { oval(lady.x+d,v-1,4,3,DARK); oval(lady.x+d,v-1,3.2,2.3,TEAL); oval(lady.x+d,v-1.2,1.6,1,'#24485a'); if(mod(now+n*.7,1.6)<.8) glow(lady.x+d,v-1,7,'#8ff0d266') } }
    }])
    const r=shuttle(now,2.4*T,13*T,24,0), ry=8.7*T; objects.push([ry,()=>{ const hop=Math.sin(now*5)*1.4; oval(r.x,ry+1,9,3,'#14263444'); oval(r.x,ry-11+hop,12,11,LINE); oval(r.x,ry-11.5+hop,11,10,'#fff'); rect(r.x-8,ry-15+hop,16,7,'#24485a'); const e=r.moving?(r.face===6?2:-2):0; for(const d of [-3.5,3.5]) rect(r.x+d-1+e,ry-13+hop,2,mod(now,3.4)<.14?1:3,'#8ff0d2'); oval(r.x,ry-23+hop,3,2,TEAL); line(r.x,ry-21+hop,r.x,ry-23+hop,LINE,1) }])
    ;[[3,13.4,19.4,7.7,31,0],[6,19.2,13.4,10.9,27,9],[1,10.6,14.6,9.9,29,4],[7,14.4,10.4,11.6,25,13]].forEach(([look,a,b,y,v,shift],n)=>{ const w=shuttle(now,a*T,b*T,v,shift); worker(art,objects,look,w.x,y*T,w.moving?w.face:0,w.moving?now*7:null,n%2?'labcoat':'suit',(x,y)=>{ if(n%2) { rect(x+5,y-13,7,9,'#38565e'); rect(x+6,y-12,5,7,'#dff4f0') } }) })
    // The researcher reading at the lift: sees Lapras, freezes, turns and enters the lift.
    const from=[6.6*T,5*T], to=[84,78], age=town.shy!=null?now-town.shy:null
    if(age==null || age<4.2) { let [x,y]=from, face=1, walk=null; if(age!=null) { const q=clamp((age-1.3)/1.7,0,1); x+=(to[0]-x)*q; y+=(to[1]-y)*q; face=age<1.3?face8(5*T-x,11*T-y):q<1?2:4; walk=age>1.3&&q<1?now*9:null; if(age>2.4) open=clamp(age>3.7?(4.2-age)*2:(age-2.4)*2.4,0,1) }
      if(age==null || age<4) worker(art,objects,2,x,y,face,walk,'labcoat',(u,v)=>{ if(age==null||age<1.3) { rect(u-10,v-14,7,9,'#38565e'); rect(u-9,v-13,5,7,'#dff4f0') } }) }
    plantAt(art,objects,1.6*T,5.6*T); plantAt(art,objects,19.3*T,4.2*T); plantAt(art,objects,19.4*T,12.4*T); plantAt(art,objects,1.6*T,12.4*T)
    // Automatic doors slide open when someone is near.
    const near=at.some(([x,y])=>Math.hypot(x-5.5*T,y-12.6*T)<46), k=doorSlide(t,near)
    for(const s of [-1,1]) { rect(5.5*T+(s<0?-18-k*13:k*13),13*T-24,18,20,LINE); rect(5.5*T+(s<0?-17-k*13:1+k*13),13*T-23,16,18,'#bfeee6bb') }
  } else if(floor===1) {
    // The ring of light on the platform, and a heartbeat on the screen.
    const play=[town.play,town.other].find(q=>q?.kind==='checkup'), cx=9.5*T, cy=5*T-3, busy=play?.phase==='play'
    if(play && ids[play.form]!=null) { const b=art.imgs[ids[play.form]+'Idle']?.bounds; if(b) objects.push([cy+20,()=>{ const k=clamp(32/Math.max(b.width,b.height),.6,1.1); art.sprite(ids[play.form],cx,cy+3-(busy&&mod(now,1.4)<.3?2:0),0,'Idle',k,now,!!play.shiny,true); if(busy) { const y=cy-32*Math.abs(Math.sin(play.t*1.6)); g.strokeStyle='#7ff0d8'; g.lineWidth=2.4; g.beginPath(); g.ellipse(cx,y+2,24,8,0,0,7); g.stroke(); glow(cx,y,24,'#7ff0d855') } }]) }
    else { g.strokeStyle='#7fe0d0aa'; g.lineWidth=1.6; g.beginPath(); g.ellipse(cx,cy,14+Math.sin(now*2)*6,6+Math.sin(now*2)*2.6,0,0,7); g.stroke() }
    g.strokeStyle='#8ff0d2'; g.lineWidth=1.3; g.beginPath(); for(let k=0;k<=24;k++) { const p=mod(k/24*3-now*1.4,1); g.lineTo(11.6*T+3+k,69-(p>.44&&p<.56?7*Math.sin((p-.44)*52):0)) } g.stroke()
    // Creatures waiting for the check-up: one straight line, facing the same way, motionless.
    ;['eevee','pichu','growlithe','marill','sentret','psyduck','igglybuff','togepi'].forEach((k,n)=>{ if(ids[k]) objects.push([10.5*T,()=>art.sprite(ids[k],7*T+n*32,10.5*T,2,'Idle',.66,n===7&&now-(trip.homes?.acts.sprout_wave?.[1]??-9)<1.6?now:0,false,true)]) })
    worker(art,objects,1,6.2*T,10.5*T,6,null,'labcoat',(x,y)=>{ rect(x+5,y-13,7,9,'#38565e'); rect(x+6,y-12,5,7,'#dff4f0') }); worker(art,objects,5,12.6*T,6*T,2,null)
    const w=shuttle(now,3.4*T,17*T,30,3); worker(art,objects,3,w.x,7.3*T,w.moving?w.face:0,w.moving?now*7:null); plantAt(art,objects,17.3*T,4*T)
  } else if(floor===2) {
    // Bottling line: the arm picks up and puts down without spilling a drop.
    const x0=7*T, y0=5*T+17; for(let k=0;k<9;k++) { const x=x0+mod(k*20+now*16,7*T); if(x>x0+3&&x<x0+7*T-9) { const full=x>x0+70; rect(x-1,y0-11,8,12,DARK); rect(x,y0-10,6,10,full?'#7fd0b8':'#e9f6f4'); rect(x+1,y0-13,4,3,full?TEAL:'#c4d4d8') } }
    for(let k=0;k<3;k++) { const x=x0+36+k*46, dip=Math.max(0,Math.sin(now*2.5+k*1.2))*10, sway=Math.sin(now*1.25+k*.6)*7; line(x,5*T-8,x+sway*.5,5*T-20,LINE,5); line(x+sway*.5,5*T-20,x+sway,5*T-7+dip,'#ffffff',3.4); oval(x+sway*.5,5*T-20,3.4,3.4,TEAL); rect(x+sway-4,5*T-7+dip,8,2.4,LINE); rect(x+sway-4,5*T-5+dip,2,4,LINE); rect(x+sway+2,5*T-5+dip,2,4,LINE) }
    for(const [look,a,b,v,q] of [[5,7.6,10,14,0],[1,11,13.6,16,5]]) { const w=shuttle(now,a*T,b*T,v,q); worker(art,objects,look,w.x,4*T-1,w.moving?w.face:0,w.moving?now*5:null) }
    const w=shuttle(now,2*T,13*T,28,7); worker(art,objects,6,w.x,10.4*T,w.moving?w.face:0,w.moving?now*7:null,'labcoat',(x,y)=>{ rect(x-6,y-6,12,3,'#8aa0a8'); rect(x-5,y-6,10,1,'#eef5f4'); for(let k=0;k<3;k++) rect(x-4+k*3,y-10,2,4,'#5fc0a4') })
    for(let k=0;k<3;k++) { const r=mod(now*.6+k/3,1); oval(17*T+Math.sin(k*4)*4,8*T-26+r*28,3.4,3.4,k%2?'#4a86d0':'#e2563f') } plantAt(art,objects,19.3*T,4*T)
  } else if(floor===3) {
    objects.push([60,()=>art.hero(art.dressed(1,'baker'),14*T,53,0,null,.95)])
    // Staff eating with their creatures.
    ;[[4.6,5.5,7,'suit','marill'],[7.2,5.5,0,'labcoat',null],[11.7,5.5,4,'labcoat','pichu'],[14.2,5.5,6,'suit',null]].forEach(([x,y,look,outfit,pet],n)=>objects.push([y*T,()=>{ art.hero(art.dressed(look,outfit),x*T,y*T-Math.abs(Math.sin(now*2+n))*.8,0,null,.95); if(pet&&ids[pet]!=null) art.sprite(ids[pet],x*T+18,y*T+3,0,'Idle',.6,now+n,false,true) }]))
    for(let k=0;k<6;k++) { const r=mod(now*.5+k/6,1); g.globalAlpha=(1-r)*.5; oval(11*T+12+k*23+Math.sin(now+k)*2,52-r*14,3+r*3,2+r*3,'#fff') } g.globalAlpha=1
    const w=shuttle(now,2*T,16*T,28,2); worker(art,objects,3,w.x,10.4*T,w.moving?w.face:0,w.moving?now*7:null,'suit',(x,y)=>{ rect(x-7,y-6,14,2.4,'#c98a55'); oval(x,y-7,4,2,'#fff'); oval(x,y-7.6,2.6,1.1,'#e8743c') }); plantAt(art,objects,17.3*T,11.4*T); plantAt(art,objects,1.6*T,11.4*T)
  }
  drawUpper(art,g,objects,floor,s,now,ids)
  if(floor===TOP) objects.push([.7,()=>{ drawLift(art,g,now,open); drawSigns(art,g,objects,floor) }])
  else { drawLift(art,g,now,open); drawSigns(art,g,objects,floor) }
  return true
}
const plantAt=(art,objects,x,y)=>objects.push([y,()=>plant(art,x,y)])
let slide=0, slideAt=0
function doorSlide(t,near) { const dt=clamp(t-slideAt,0,.1); slideAt=t; slide=clamp(slide+(near?dt:-dt)*3.4,0,1); return slide }
export {heart}
