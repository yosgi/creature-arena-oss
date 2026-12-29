// The old school in the pine wood (school_story.py): facade, playground bell and swing, the long
// corridor and rooms, the shadow's poses and small scenes, the scribbled journal cover. Drawing and
// a few sounds only; progress is in trip.school. world.js calls draw before characters and overlay
// after lighting; static parts are baked once. Scenes start on the local clock when their server id
// first appears, so they do not stutter, and both halves of a merged view read the same instant.
import { tr } from './i18n.js'
import {drawEmote,EMOTES} from './emotes.js'
export const ROOM='room.old_school'
const T=24, INK='#2b2033'
const at=(x,y)=>[x*T+12,y*T+12]
const clamp=(x,a=0,b=1)=>Math.max(a,Math.min(b,x))
const ease=x=>{x=clamp(x);return x*x*(3-2*x)}
const mix=(a,b,k)=>a+(b-a)*k
const between=(s,a,b)=>clamp((s-a)/(b-a))
// Same as school_story.py: desks, the line of the portraits, corridor windows, chair and blackboard
// in the last classroom.
const DESKS=[10,13].flatMap(y=>[12,15,18].map(x=>[x,y]))
const FRAME_X=[0,1,2,3,4].map(n=>28*T+14+35*n), FRAME_Y=6*T+27
const WINDOWS=[3,13,19,25,32,40], LAMPS=[7,23,35]
const CHAIR=[40*T+12,10*T+21], BOARD=[38*T+10,6*T+7]
const BELL=[36,18], SWING=[25,17], TREE=[25,14], DOOR=[32,16]

const clocks=new Map()
function since(key,age,t) {
  if(!clocks.has(key)) {
    if(clocks.size>40) clocks.clear()
    clocks.set(key,t-age)
  }
  return Math.max(0,t-clocks.get(key))
}
const sceneAge=(q,t)=>since('scene'+q.kind+q.id,q.t,t)
const markAge=(m,name,t)=>m?.[name] ? since(name+m[name][2],m[name][0],t) : 99

// ---- The shadow (Gengar) ----
// In its sheet, Idle sticks out the tongue, the second half of Pain is a laugh with closed eyes,
// HitGround curls up, Walk grins.
const POSES={
  grin:()=>['Walk',0,10], tongue:t=>['Idle',2+Math.floor(t*7)%4,6], laugh:t=>['Pain',5+Math.floor(t*12)%6,10],
  curl:t=>['HitGround',2+Math.floor(t*3)%3,10], walk:t=>['Walk',Math.floor(t*10)%4,10], shock:()=>['Walk',1,10], dizzy:()=>['Pain',2,10],
}
let asked=false
function ghost(A,c,ids,x,y,pose,t,{face=0,scale=1.05,alpha=1,tilt=0,sx=1,sy=1,lift=0,book=false}={}) {
  const id=ids.gengar
  let [anim,frame,rate]=POSES[pose](t)
  if(!A.imgs[id+anim]?.bounds) [anim,frame,rate]=['Walk',0,10]
  if(!A.imgs[id+anim]?.bounds) return
  A.oval(x,y,11*scale,3.2*scale,'#1a123055')
  c.save()
  c.globalAlpha*=alpha
  c.translate(x,y-lift)
  if(tilt) { c.translate(0,-12*scale);c.rotate(tilt);c.translate(0,12*scale) }
  c.scale(sx,sy)
  A.sprite(id,0,0,face,anim,scale,(frame+.5)/rate,false)
  if(book) notebook(A,0,-7*scale)
  c.restore()
}
function notebook({rect},x,y) {
  rect(x-6,y-5,12,11,INK);rect(x-5,y-4,10,9,'#d9573f');rect(x-5,y-4,2,9,'#8f2f34');rect(x-1,y-2,5,3,'#ffe9b8')
}
// A shadow gliding on the ground: a black blob, pointed ears, two red eyes.
function blob(A,c,x,y,t,k=1) {
  const {oval}=A
  c.save();c.translate(x,y);c.scale(k,k)
  oval(0,0,17+Math.sin(t*9)*2,6,'#1c1036d0');oval(-9,-1+Math.sin(t*11),9,4,'#1c1036a0')
  ear(c,-7,-4,-1,7,'#1c1036d0');ear(c,7,-4,1,7,'#1c1036d0')
  oval(-4,-1,2.2,1.2,'#ff5a4e');oval(4,-1,2.2,1.2,'#ff5a4e')
  c.restore()
}
function ear(c,x,y,side,h,color) {
  c.fillStyle=color;c.beginPath();c.moveTo(x-4,y+2);c.lineTo(x+side*3,y-h);c.lineTo(x+4,y+2);c.closePath();c.fill()
}
function label(c,text,x,y,size,color,alpha=1) {
  c.save();c.globalAlpha*=clamp(alpha)
  c.font='bold '+size+'px "PingFang SC","Microsoft YaHei",system-ui';c.textAlign='center';c.lineJoin='round'
  c.strokeStyle='#221736';c.lineWidth=Math.max(1.3,size/6);c.strokeText(text,x,y);c.fillStyle=color;c.fillText(text,x,y)
  c.restore()
}
const giggle=(c,x,y,s,n=3)=>{ for(let k=0;k<n;k++) { const a=(s*1.3+k/n)%1; label(c,tr('嘻'),x+Math.sin(k*4+a*3)*15,y-a*24,10,'#f0d8ff',Math.sin(a*Math.PI)) } }
function hearts(c,x,y,s,t) { for(let k=0;k<3;k++) { const a=(s*.55+k/3)%1;c.save();c.globalAlpha=Math.sin(a*Math.PI);c.translate(x+Math.sin(k*2.4+a*2)*17,y-a*20);c.scale(.8,.8);drawEmote(c,EMOTES.heart,0,0,t,0);c.restore() } }
function stars({rect},x,y,t) { for(let k=0;k<4;k++) { const a=t*4+k*1.57;rect(x+Math.cos(a)*13-1,y+Math.sin(a)*4-1,3,3,k%2?'#ffe27a':'#fff8d0') } }
function puff({oval},x,y,k,color='#d9cdbb') { for(let n=0;n<8;n++) { const a=n*.785+.3;oval(x+Math.cos(a)*(4+22*k),y-6+Math.sin(a)*(3+10*k)-k*8,(1-k)*6+.5,(1-k)*5+.5,color) } }
function rings(c,x,y,s,color) {
  c.save();c.strokeStyle=color;c.lineWidth=1.6
  for(let k=0;k<3;k++) { const a=(s*.8+k/3)%1;c.globalAlpha=(1-a)*.8;c.beginPath();c.ellipse(x,y,8+a*44,6+a*28,0,0,7);c.stroke() }
  c.restore()
}

// ---- Facade ----
let front=null
function facade(A) {
  const {rect:r,oval:o,line:l,rnd}=A
  return A.bake(500,380,c=>{
    c.scale(2,2);c.translate(125,166)
    o(4,4,120,9,'#1a2c3345')
    // A two-storey wooden wall, faded, with some boards replaced.
    r(-108,-88,216,93,INK)
    for(let j=0;j<14;j++) for(let k=0;k<9;k++) {
      const n=rnd(j*31+k*7), x=-106+k*24-(j%2)*12, a=Math.max(-106,x), b=Math.min(106,x+23)
      if(b>a) { r(a,-86+j*6.5,b-a,6,n>.9?'#9d7c5c':['#a99a86','#a09079','#b1a38e'][Math.floor(n*3)]);r(a,-86+j*6.5,b-a,1,'#d8ccb255') }
    }
    r(-108,-45,216,5,INK);r(-107,-44,214,3,'#6d5348')
    for(const x of [-108,-37,33,103]) { r(x,-88,5,93,INK);r(x+1,-87,3,91,'#765b4d') }
    r(-108,0,216,5,'#5b5863');for(let x=-106;x<106;x+=13) r(x,1,11,3,'#807b86')
    const pane=(x,y,w,h,broken)=>{
      r(x-w/2-2,y-2,w+4,h+4,INK);r(x-w/2-1,y-1,w+2,h+2,'#77604f');r(x-w/2,y,w,h,'#2d3a52')
      r(x-w/2,y,w,h*.4,'#48617c');for(let q=0;q<5;q++) r(x-w/2+2+q,y+h-5-q*2,2,1,'#8fb3c4')
      if(broken) { c.fillStyle='#120d20';c.beginPath();for(const [i,[u,v]] of [[.2,.15],[.45,.4],[.7,.1],[.62,.5],[.95,.65],[.5,.7],[.35,.98],[.28,.6],[.02,.45]].entries()) c[i?'lineTo':'moveTo'](x-w/2+u*w,y+v*h);c.closePath();c.fill() }
      r(x-1,y,2,h,'#77604f');r(x-w/2,y+h/2-1,w,2,'#77604f');r(x-w/2-3,y+h+2,w+6,2,'#cbb999')
    }
    for(const [n,x] of [-90,-66,-47,47,66,90].entries()) pane(x,-78,15,25,n===1||n===4)
    for(const [n,x] of [-87,-58,58,87].entries()) pane(x,-33,20,23,n===2)
    for(const [x,y,a] of [[-47,-66,.25],[-47,-60,-.2]]) { c.save();c.translate(x,y);c.rotate(a);r(-11,-2,22,4,INK);r(-10,-1.5,20,3,'#b48a5d');c.restore() }
    // Roof: missing tiles, moss, a small gable whose clock has stopped at ten.
    for(let j=0;j<34;j++) { const w=92+j*.8;r(-w-1,-122+j,w*2+2,1,INK);r(-w,-122+j,w*2,1,j%7===0?'#2c3f50':'#48657a') }
    for(let j=0;j<5;j++) for(let k=0;k<20;k++) { const w=94+j*5.6,x=-w+k*w/10+(j%2)*5;if(x<w-6) r(x,-121+j*7,1,6,'#2c3f50') }
    for(const [x,y] of [[-70,-112],[-22,-98],[58,-105],[84,-96]]) { r(x,y,11,6,'#241a2c');r(x+2,y+2,7,1,'#6d5348') }
    for(let k=0;k<13;k++) o(-104+k*17.3,-90+Math.sin(k*3)*2,7,2.6,k%2?'#6f8d4c':'#587a43')
    r(-93,-125,186,4,INK);r(-92,-124,184,2,'#7f9cae')
    c.fillStyle=INK;c.beginPath();c.moveTo(-34,-82);c.lineTo(0,-126);c.lineTo(34,-82);c.closePath();c.fill()
    c.fillStyle='#b7a88f';c.beginPath();c.moveTo(-28,-84);c.lineTo(0,-120);c.lineTo(28,-84);c.closePath();c.fill()
    l(-36,-81,0,-128,'#48657a',5);l(36,-81,0,-128,'#48657a',5);l(-36,-83,0,-130,'#7f9cae',1.2);l(36,-83,0,-130,'#7f9cae',1.2)
    o(0,-96,11,11,INK);o(0,-96,9.5,9.5,'#f0e6c8');for(let k=0;k<12;k++) r(Math.sin(k*.5236)*7.6-.5,-96-Math.cos(k*.5236)*7.6-.5,1,1,INK)
    l(0,-96,-4.2,-98.6,INK,1.6);l(0,-96,0,-103,INK,1.1)
    // Porch and a peeling blue door.
    r(-19,-32,38,36,INK);r(-14,-31,28,33,'#2f6f93');r(-14,-31,28,2,'#7fb7cd')
    for(const [x,y,w,h] of [[-12,-26,5,7],[3,-14,7,5],[-9,-9,4,8],[8,-27,3,6],[-3,-20,4,3]]) r(x,y,w,h,'#9b7b5b')
    r(-1,-31,2,33,'#1c4a68');for(const x of [-11,4]) { r(x,-25,7,9,INK);r(x+1,-24,5,7,'#28374e') }
    o(-3.5,-11,1.4,1.4,'#f0cf77');o(3.5,-11,1.4,1.4,'#f0cf77')
    for(const x of [-26,22]) { r(x,-38,5,44,INK);r(x+1,-37,3,42,'#8c6d5a') }
    for(let j=0;j<9;j++) { r(-32-j*.6,-46+j,64+j*1.2,1,j>7?INK:j%3?'#48657a':'#7f9cae') }
    // The name hangs upright beside the door: over the door the marker of the goal would cover it.
    r(-43,-45,13,43,INK);r(-42,-44,11,41,'#d9bf8f');r(-42,-44,11,1,'#f0dcb0');r(-37,-42,1,1,INK);r(-37,-6,1,1,INK)
    c.save();c.fillStyle='#4a3340';c.font='bold 8px "PingFang SC",system-ui';c.textAlign='center';c.textBaseline='middle'
    const name=tr('松针小学')
    if(/^[\u4e00-\u9fff]+$/.test(name)) [...name].forEach((z,n)=>c.fillText(z,-36.5,-36+n*(29/(name.length-1))))
    else { c.translate(-36.5,-23);c.rotate(Math.PI/2);c.fillText(name,0,0,34) }
    c.restore()
    r(-22,4,44,5,'#8d8794');r(-22,4,44,1,'#c3bdc6')
    // Ivy and grass along the wall.
    for(let k=0;k<46;k++) { const y=2-rnd(k)*76, x=-105+rnd(k+90)*22*(1-(-y)/110);o(x,y,3.4,2.8,['#4d7a45','#639452','#3f6a42'][k%3]) }
    for(let k=0;k<30;k++) { const x=-106+k*7.3;if(Math.abs(x)>27) l(x,6,x+Math.sin(k*5)*3,-1-rnd(k+7)*5,k%2?'#6b9a4e':'#4f7f43',1.4) }
  })
}
// The building's map tile is drawn here rather than through the generic 144x140 sprite.
export const schoolPicture=()=>front && [front,-125,-166,250,190]
export function building(A,c,objects,i,j,trip,view,t) {
  const u=i*T+12, v=j*T+21
  if(u<view.x-130||u>view.x+view.w+130||v<view.y-10||v>view.y+view.h+170) return
  front||=facade(A)
  objects.push([v,()=>{
    const S=trip?.school||{}
    c.save()
    c.drawImage(front,u-125,v-166,250,190)
    // Each find lights another window upstairs.
    for(const [n,x] of [-90,-47,47].entries()) if(n<(S.lamps??0)) { A.rect(u+x-7,v-78,6,11,'#ffd98a');A.rect(u+x+1,v-78,6,11,'#ffd98a');A.rect(u+x-7,v-64,6,11,'#f0b565');A.rect(u+x+1,v-64,6,11,'#f0b565') }
    if(S.stage==='quiet'||S.scene?.kind==='theft') {
      // The door is ajar; someone looks out.
      A.rect(u-2,v-30,5,32,'#130c20')
      if(t%3.4>.18) for(const x of [-.5,1.7]) A.oval(u+x,v-17+Math.sin(t)*.8,1,1.5,'#ff6a58')
    }
    c.restore()
  }])
}

// ---- Playground ----
function bell(A,c,u,v,swing) {
  const {rect,oval,line}=A
  for(const x of [-15,12]) { rect(u+x,v-46,4,48,INK);rect(u+x+1,v-45,2,46,'#8b6a4c') }
  rect(u-19,v-50,39,6,INK);rect(u-18,v-49,37,3,'#a98259');rect(u-15,v-1,31,3,'#5f5a55')
  c.save();c.translate(u,v-44);c.rotate(swing)
  oval(0,4,6,5,INK);rect(-7,4,14,9,INK);rect(-6,4,12,8,'#c79a45');oval(0,4,5,4,'#dfb75f');rect(-9,12,18,3,INK);rect(-8,12,16,2,'#e9ca7c');oval(0,16,2,2,INK)
  line(0,17,Math.sin(swing*2)*3,33,'#e0cfae',1.2)
  c.restore()
}
function swing(A,c,ids,u,v,a,rider,t) {
  const {rect,line}=A
  for(const x of [-21,18]) { line(u+x+1,v-44,u+x-5,v+2,INK,4);line(u+x+1,v-44,u+x+7,v+2,INK,4);line(u+x+1,v-44,u+x-5,v+2,'#8a7a72',2);line(u+x+1,v-44,u+x+7,v+2,'#8a7a72',2) }
  rect(u-24,v-47,49,4,INK);rect(u-23,v-46,47,2,'#b0a29a')
  // Swinging towards and away: height and size change together. The seat is crooked, one rope is
  // shorter.
  const y=v-9-Math.abs(a)*7+a*5, k=1+a*.1
  if(rider==='kid') ghost(A,c,ids,u+12,v-6,'grin',t,{scale:.75,alpha:.45,lift:4})
  line(u-8,v-44,u-9*k,y-1,'#d6c6a4',1.2);line(u+8,v-44,u+9*k,y+2,'#d6c6a4',1.2)
  if(rider==='ghost') ghost(A,c,ids,u,y+1,'laugh',t,{scale:.85*k})
  if(rider==='kid') A.hero(19,u,y+3,0,null,.8*k)
  c.save();c.translate(u,y);c.rotate(.13);rect(-11*k,-1,22*k,4,INK);rect(-10*k,-.5,20*k,2.4,'#b47c4c');c.restore()
}
function yard(A,c,objects,S,view,pos,t,ids) {
  const near=(u,v)=>u>view.x-70&&u<view.x+view.w+70&&v>view.y-20&&v<view.y+view.h+110
  const [bx,by]=at(...BELL),[sx,sy]=at(...SWING),[tx,ty]=at(...TREE),[kx,ky]=at(28,17)
  const scene=S.scene, s=scene?sceneAge(scene,t):0
  if(near(bx,by)) objects.push([by,()=>{
    const a=markAge(S.marks,'bell',t), own=scene?.kind==='ring'&&s>1.7?s-1.7:99, k=Math.min(a,own)
    bell(A,c,bx,by,k<4?Math.sin(k*8)*.42*Math.exp(-k*.7):0)
    if(k<3&&(own<99||S.marks?.bell?.[1])) rings(c,bx,by-36,k,'#ffe08a')
    else if(a<1.6) label(c,tr('……'),bx,by-58,9,'#dfe6ee',1.6-a)
  }])
  if(near(sx,sy)) objects.push([sy,()=>{
    const a=markAge(S.marks,'swing',t)
    // One push: it swings a few times, slows down, then goes higher once by itself.
    const alone=S.kids?Math.sin(t*2.6):a<7?Math.sin(a*3.4)*(Math.exp(-a*.75)+.75*Math.exp(-((a-3.6)**2))):Math.sin(t*.9)*.06
    swing(A,c,ids,sx,sy,alone,S.kids?'kid':a<7&&S.marks?.swing?.[1]?'ghost':'',t)
  }])
  // The old pine itself is a thing of the map (maps/mist_pines_things.js).
  if(S.kids && near(tx,ty)) objects.push([ty+7,()=>A.hero(18,tx,ty+7,4,null,.82)])
  if(S.stage==='stay'&&!S.busy&&near(kx,ky)) objects.push([ky,()=>{
    const pat=scene?.kind==='pat'
    if(pat) { ghost(A,c,ids,kx,ky,'laugh',t*.6,{sy:.9+Math.sin(s*9)*.05,sx:1.06});hearts(c,kx,ky-30,s,t) }
    else if(S.kids) {
      ghost(A,c,ids,kx,ky,t%5<3.6?'curl':'grin',t)
      for(let k=-3;k<4;k++) A.line(kx+k*5,ky+4,kx+k*5+Math.sin(t*2+k)*2,ky-9-(k*k)%5,k%2?'#5f9450':'#46773f',2.4)
    } else ghost(A,c,ids,kx,ky,t%6<1.6?'laugh':t%6<3.4?'tongue':'grin',t,{lift:2+Math.sin(t*2)*2})
  }])
}

// ---- Interior ----
// Walls follow the grid: corridor in rows 3-5, walls in 6-7, rooms in 8-14, and the hall runs from
// the corridor to the front door.
const SPACES=[[1,3,43,3,'wood'],[1,6,8,9,'hall'],[10,6,1,2,'wood'],[22,6,1,2,'wood'],[27,6,1,2,'wood'],[37,6,1,2,'wood'],
  [10,8,10,7,'class'],[21,8,3,7,'store'],[26,8,9,7,'music'],[37,8,7,7,'class'],[5,15,1,1,'hall']]
const FLOOR={wood:['#8f6a4d','#9a7455','#86624a'],hall:['#75717c','#7f7b87','#6d6975'],class:['#a27c55','#ad8860','#98734f'],store:['#6f6157','#786a5f','#675950'],music:['#7d5a5f','#87646a','#745257']}
export function room(A) {
  const {rect:r,oval:o,line:l,rnd}=A
  return A.bake(45*T,16*T,c=>{
    r(0,0,45*T,16*T,'#211a2c')
    for(const [x,y,w,h,kind] of SPACES) {
      const colors=FLOOR[kind], stone=kind==='hall'
      if(stone) for(let j=0;j<h;j++) for(let i=0;i<w;i++) {
        // The hall has old tiles, polished near the entrance.
        const n=rnd((x+i)*31+(y+j)*57);r((x+i)*T,(y+j)*T,T,T,colors[(i+j)%2]);r((x+i)*T,(y+j)*T,T,1,'#ffffff14');r((x+i)*T,(y+j)*T,1,T,'#ffffff0c')
        if(n>.84) { l((x+i)*T+5,(y+j)*T+4,(x+i)*T+12,(y+j)*T+13,'#2a1f2b66',1);l((x+i)*T+12,(y+j)*T+13,(x+i)*T+10,(y+j)*T+20,'#2a1f2b66',1) }
      } else for(let j=0;j<h*2;j++) for(let k=0;k*96-(j*37)%96<w*T;k++) {
        // Long floorboards with thin gaps and the odd one sticking up.
        const a=Math.max(0,k*96-(j*37)%96), b=Math.min(w*T,k*96-(j*37)%96+96)
        if(b<=a) continue
        const n=rnd(x*91+j*17+k*5+y)
        r(x*T+a,y*T+j*12,b-a,12,colors[Math.floor(n*3)]);r(x*T+a,y*T+j*12+11,b-a,1,'#2a1f2b38');if(a) r(x*T+a,y*T+j*12,1,12,'#2a1f2b30')
        for(let q=0;q<3;q++) r(x*T+a+rnd(n*99+q)*(b-a)*.7,y*T+j*12+3+q*3,Math.min(18,(b-a)*.3),1,'#ffffff0e')
        if(n>.95&&b-a>40) { r(x*T+a+14,y*T+j*12+3,15,6,'#2a1f2b77');r(x*T+a+16,y*T+j*12+2,11,1,'#ffffff30') }
      }
      r(x*T,y*T,w*T,5,'#1a122455')
    }
    // South-facing walls: yellowed plaster above, wood panelling below.
    const wall=(x0,x1,y,h)=>{
      r(x0,y,x1-x0,h,'#c9bb9d')
      for(let k=x0;k<x1;k+=7) if(rnd(k+y)>.7) r(k,y+6+rnd(k)*h*.4,5+rnd(k+3)*9,3+rnd(k+5)*6,rnd(k+9)>.5?'#b5a688':'#d6cab0')
      r(x0,y+h-19,x1-x0,19,INK);for(let k=x0;k<x1;k+=6) r(k,y+h-18,Math.min(5,x1-k),16,['#6a7f77','#71877e','#62766f'][Math.floor(rnd(k)*3)])
      r(x0,y+h-20,x1-x0,2,'#d9c8a0');r(x0,y,x1-x0,7,INK);r(x0,y,x1-x0,5,'#4a3a4c')
    }
    wall(T,44*T,0,3*T)
    for(const [a,b] of [[9,10],[11,22],[23,27],[28,37],[38,45]]) wall(a*T,b*T,6*T,2*T)
    // Vertical and southern walls only show their top.
    const cap=(x,y,w,h)=>{ r(x,y,w,h,INK);r(x+2,y,w-4,h,'#4a3a4c');r(x+2,y,2,h,'#64506a') }
    cap(0,0,T,16*T);cap(44*T,0,T,16*T);cap(9*T,8*T,T,8*T);cap(20*T,8*T,T,8*T);cap(24*T,8*T,2*T,8*T);cap(35*T,8*T,2*T,8*T)
    r(0,15*T,5*T,T,INK);r(6*T,15*T,39*T,T,INK);r(0,15*T+2,5*T-2,5,'#4a3a4c');r(6*T+2,15*T+2,39*T,5,'#4a3a4c')
    r(5*T,15*T+17,T,7,'#d3a15f');r(5*T+2,15*T+4,T-4,12,'#b9553f')
    // North wall of the corridor: high windows, some cracked, light falling aslant on the floor.
    for(const [n,w] of WINDOWS.entries()) {
      const x=w*T-6
      r(x-3,8,42,42,INK);r(x-1,10,38,38,'#8a6a52');r(x+1,12,34,34,'#a9cfd8');r(x+1,12,34,12,'#dff1ec')
      // Straight trunks outside, and needles on the ground.
      r(x+1,38,34,8,'#cfa261');for(let k=0;k<4;k++) r(x+3+k*9,14+(k%2)*2,k%2?3:4,28,k%2?'#b87f5a':'#a06a4a');for(let k=0;k<4;k++) o(x+5+k*9,14,6,3.4,k%2?'#7f9f5a':'#6d8f50')
      if(n===1||n===4) { c.fillStyle='#24324a';c.beginPath();for(const [i,[u,v]] of [[20,13],[33,13],[34,30],[27,24],[24,33],[21,22],[15,19]].entries()) c[i?'lineTo':'moveTo'](x+u,v);c.closePath();c.fill();l(x+15,19,x+7,30,'#f4fbff',.8);l(x+24,33,x+20,43,'#f4fbff',.8) }
      r(x+17,12,2,34,'#8a6a52');r(x+1,28,34,2,'#8a6a52');r(x-5,48,46,3,'#e0c99a')
      c.fillStyle='#fff0b04d';c.beginPath();c.moveTo(x+2,72);c.lineTo(x+34,72);c.lineTo(x+10,144);c.lineTo(x-32,144);c.closePath();c.fill()
      c.fillStyle='#fff6cf40';c.beginPath();c.moveTo(x+7,72);c.lineTo(x+16,72);c.lineTo(x-10,144);c.lineTo(x-23,144);c.closePath();c.fill()
    }
    // On the corridor wall: a duty roster, drawings, hooks and a forgotten hat.
    r(68,20,31,30,INK) // the roster hangs right of the entrance, readable from the wall
    r(69,21,29,28,'#f1e4bf');for(let k=0;k<5;k++) { r(71,25+k*5,25,1,'#a08a6b');r(72+k*5,24,1,23,'#c9b48e') } r(72,43,20,3,'#b79ad6')
    for(const [x,a] of [[7.3,'#e88c5a'],[9,'#6fa6d6'],[16,'#8bbd6a'],[22.2,'#d98fb0'],[28.6,'#e6c05a'],[35.4,'#8bbd6a']]) {
      r(x*T,24,19,16,'#f6ecd0');o(x*T+9,33,4,4,a);r(x*T+4,37,11,1,'#6c5a4c');r(x*T+8,22,2,3,'#c9423a')
    }
    for(let k=0;k<6;k++) { r(36*T+k*8,34,2,5,'#7a5b45');if(k===3) { o(36*T+k*8+1,39,6,3,'#d9b24c');r(36*T+k*8-2,34,7,5,'#e7c766') } }
    // Door frames and class signs.
    for(const [x,name] of [[10,tr('一年级')],[22,tr('储物')],[27,tr('音乐')],[37,tr('最后')]]) {
      r(x*T-3,6*T,4,48,INK);r(x*T+23,6*T,4,48,INK);r(x*T-2,6*T,2,48,'#a77f55');r(x*T+24,6*T,2,48,'#a77f55')
      r(x*T-6,6*T-9,36,10,INK);r(x*T-5,6*T-8,34,8,'#e9d9ae');c.fillStyle='#4a3340';c.font='bold 7px "PingFang SC",system-ui';c.textAlign='center';c.fillText(name,x*T+12,6*T-1.5)
    }
    const board=(x,y,w,h)=>{ r(x-3,y-3,w+6,h+6,INK);r(x-2,y-2,w+4,h+4,'#a77f55');r(x,y,w,h,'#2f5a4c');for(let k=0;k<7;k++) r(x+rnd(k+x)*w*.8,y+rnd(k+x+3)*h*.8,w*.18,3,'#ffffff0c');r(x-2,y+h+2,w+4,2,'#dcc291') }
    board(13*T,6*T+8,4.6*T,24);board(BOARD[0],BOARD[1],101,26)
    c.fillStyle='#e9f1e4cc';c.font='7px "PingFang SC",system-ui';c.textAlign='left';c.fillText(tr('8 + 2 = ？'),13*T+7,6*T+19);o(13*T+88,6*T+18,5,5,'#e9f1e455');r(13*T+86,6*T+16,1,1,'#2f5a4c');r(13*T+90,6*T+16,1,1,'#2f5a4c')
    // Hall: shoe lockers, collapsed stairs, a fallen beam.
    r(T,8*T-6,T+4,5*T+8,INK);for(let j=0;j<7;j++) { r(T+2,8*T-4+j*18,T,16,'#9c7450');r(T+4,8*T-1+j*18,9,11,'#3b2a34');r(T+15,8*T-1+j*18,9,11,'#3b2a34') } r(T+15,12*T+10,9,4,'#d6a4ff')
    for(let j=0;j<8;j++) { r(7*T,8*T+j*9,2*T,8,INK);if(j>2) r(7*T+2,8*T+j*9,2*T-4,6,j%2?'#a77f55':'#b98d60') } l(7*T+1,8*T-4,7*T+1,11*T,'#e0b57c',3);l(7*T,8*T+18,9*T-2,8*T+6,'#7a5a42',5);l(7*T+6,8*T+22,8*T+16,8*T+27,'#8c6a4d',4)
    // Storeroom: shelves, mops, three paper lanterns, a hollow slept into the mat.
    r(21*T+3,6*T+10,20,26,INK);for(let j=0;j<3;j++) r(21*T+4,6*T+18+j*8,18,1,'#a77f55');for(const [x,y,a] of [[5,12,'#c96a4c'],[12,12,'#6a93b8'],[7,20,'#d6b65a'],[15,20,'#8c78a8'],[6,28,'#7fa46a']]) r(21*T+x,6*T+y,5,6,a)
    l(23*T+15,7*T,23*T+19,8*T+13,'#c9a676',2);o(23*T+19,8*T+15,5,3,'#d9d3c4')
    r(21*T,11*T,2*T,3*T,INK);r(21*T+2,11*T+2,2*T-4,3*T-5,'#5f8aa0');for(let j=0;j<3;j++) r(21*T+2,11*T+22+j*22,2*T-4,1,'#3f6678');o(22*T,12*T+14,17,19,'#4a7389');o(22*T,12*T+16,13,14,'#416a80')
    // Music room: staves on a chart, a piano with missing keys.
    r(26*T+3,6*T+9,16,0,INK)
    r(31*T,12*T-9,3*T,2*T+9,INK);r(31*T+2,12*T-7,3*T-4,17,'#3c2a3a');r(31*T+2,12*T+10,3*T-4,14,'#efe6d2');for(let k=0;k<11;k++) r(31*T+2+k*6.2,12*T+10,1,14,INK);for(const k of [1,2,4,5,6,8,9]) r(31*T+k*6.2,12*T+10,4,8,INK);r(31*T+27,12*T+10,6,14,'#241a2c');r(31*T+2,13*T+2,3*T-4,20,'#54394a');r(31*T+22,12*T-20,26,14,'#f3ead1');for(let k=0;k<4;k++) r(31*T+24,12*T-17+k*3,22,1,'#a08a6b')
    // The last room: the platform and the desk under the photo.
    r(42*T,8*T-3,2*T,T+4,INK);r(42*T+2,8*T-1,2*T-4,12,'#b98d60');r(42*T+2,8*T+11,2*T-4,11,'#8a6446');r(42*T+16,8*T+2,6,2,'#b79ad6')
    desk(A,43*T+12,10*T+20)
    r(43*T+3,10*T+1,13,10,'#f3ead1');r(43*T+4,10*T+2,11,7,'#8fa3a0');for(let k=0;k<4;k++) o(43*T+5+k*2.6,10*T+6,1.1,2,'#4a4052');c.fillStyle='#a27c55';c.beginPath();c.moveTo(43*T+12,10*T+1);c.lineTo(43*T+16,10*T+1);c.lineTo(43*T+16,10*T+5);c.fill()
    // Leaves, scraps and dust.
    for(let k=0;k<70;k++) { const x=T+rnd(k+400)*42*T, y=3*T+rnd(k+500)*70;o(x,y,2.4,1.4,['#b9793e55','#7a8c4a55','#e9dcb644'][k%3]) }
  })
}
function desk({rect:r},u,v) {
  r(u-9,v-10,3,11,INK);r(u+6,v-10,3,11,INK);r(u-8,v-9,1,9,'#8a6446');r(u+7,v-9,1,9,'#8a6446')
  r(u-12,v-19,24,11,INK);r(u-11,v-18,22,7,'#c79a63');r(u-11,v-18,22,1,'#ecca8f');r(u-11,v-11,22,2,'#8a6446');r(u-3,v-16,7,3,'#a87c4c')
}
function portrait(A,c,x,y,n,live,look,t) {
  const {rect:r,oval:o}=A
  r(x-11,y-15,22,29,INK);r(x-10,y-14,20,27,['#b08a4a','#a07a44'][n%2]);r(x-8,y-12,16,23,['#4b5a52','#584a5c','#46566b','#5d5046','#4c4a62'][n])
  if(n===9) return
  o(x,y+9,8,5,['#2d3440','#3b2a3a','#2f3b34','#40312b','#2b2c44'][n]);r(x-3,y+3,6,4,'#d9b18e')
  o(x,y-1,5.4,6.4,'#e6c29c');r(x-5.5,y-8,11,3.4,['#5b4a44','#d8d4cc','#3c332f','#8c5a3a','#e6e2d8'][n])
  if(n===1||n===4) o(x,y+4,4,2.6,'#e6e2d8');if(n===2) r(x-3,y+2,6,1.2,'#3c332f')
  if(live) { r(x-4,y-3,3.4,2.6,'#fff');r(x+.8,y-3,3.4,2.6,'#fff');r(x-3+look,y-2.6,1.6,1.8,'#d2342f');r(x+1.7+look,y-2.6,1.6,1.8,'#d2342f');if(t%4>3.2) r(x-3,y+3,6,1.5,'#6b2a4a') }
  else { r(x-3,y-2,1.6,1.2,INK);r(x+1.6,y-2,1.6,1.2,INK);r(x-4,y-4,2.6,.9,INK);r(x+1.2,y-4,2.6,.9,INK);r(x-1.6,y+2.4,3.4,.9,'#8f4d45') }
}
// Somebody with a pack, an arrow, a pointed mountain: k is how much of it is there.
function traveller(c,x,y,k) {
  const lines=[[[5,7],[5,15]],[[5,15],[2,22]],[[5,15],[8,22]],[[5,10],[9,13]],[[2,9],[1,14]],[[1,14],[4,14]],[[10,16],[15,16]],[[15,16],[13,14]],[[15,16],[13,18]],[[14,23],[21,4]],[[21,4],[28,23]],[[14,23],[28,23]],[[18.4,11],[20,13]],[[20,13],[21.5,10.5]],[[21.5,10.5],[23.6,12]]]
  c.save();c.lineWidth=1.2;c.lineCap='round';c.strokeStyle='#eef5e8'
  if(k>0) { c.beginPath();c.arc(x+5,y+5,2.4,0,6.3*clamp(k*8));c.stroke() }
  lines.forEach(([[a,b],[d,e]],n)=>{ const q=clamp(k*(lines.length+1)-1-n);if(q<=0) return;c.strokeStyle=n>8?'#a8dcf0':n>5?'#f3e7a8':'#eef5e8';c.beginPath();c.moveTo(x+a,y+b);c.lineTo(x+a+(d-a)*q,y+b+(e-b)*q);c.stroke() })
  c.restore()
}
function chalk(A,c,S,t,leaving,drawn) {
  const [x,y]=BOARD
  const text=(s,u,v,size=7,align='left',color='#eef5e8')=>{ c.fillStyle=color;c.font=size+'px "PingFang SC","Microsoft YaHei",system-ui';c.textAlign=align;c.fillText(s,u,v) }
  c.save();c.beginPath();c.rect(x,y,101,26);c.clip()
  // The traveller keeps the left end of the board, clear of the buttons at the edge of the screen; what is written
  // every day stays beside it.
  if(S.north&&['together','stay'].includes(S.stage)) traveller(c,x+3,y,drawn==null?1:clamp(drawn))
  if(S.stage==='stay') { c.translate(x+(S.north?33:0),y+4);c.scale(.68,.68);c.translate(-x,-y-1) }
  if(S.stage==='together') {
    // Two short lines, so that the drawing has room beside them.
    const full=tr('出去玩了，明天回来'), n=leaving==null?full.length:Math.floor(clamp((leaving-.5)/1.9)*full.length)
    const at=full.search(/[，,]/)+1, half=at>0&&at<full.length?at:Math.ceil(full.length/2), rows=[full.slice(0,half),full.slice(half).trim()]
    const size=Math.min(8,8*46/Math.max(...rows.map(row=>(c.font='8px "PingFang SC",system-ui',c.measureText(row).width))))
    text(rows[0].slice(0,n),x+35,y+11,size);text(rows[1].slice(0,Math.max(0,n-half)),x+35,y+22,size)
    if(n===full.length) { c.strokeStyle='#d6a4ff';c.lineWidth=1.2;c.beginPath();c.arc(x+88,y+13,5.5,0,7);c.stroke();A.rect(x+85,y+10,1.5,2,'#d6a4ff');A.rect(x+90,y+10,1.5,2,'#d6a4ff');A.rect(x+86,y+15,5,1,'#d6a4ff') }
  } else if(S.stage==='stay') {
    const n=S.doodle||0
    const kid=(u,k,color,legs=true)=>{ c.strokeStyle=color;c.lineWidth=1.1;c.beginPath();c.arc(u,y+9,3*k,0,7);c.moveTo(u,y+9+3*k);c.lineTo(u,y+17);if(legs) { c.moveTo(u-3,y+22);c.lineTo(u,y+17);c.lineTo(u+3,y+22) } c.moveTo(u-4,y+14);c.lineTo(u+4,y+13);c.stroke() }
    if(n===0) for(let k=0;k<6;k++) kid(x+12+k*15,1,['#f3e7a8','#a8dcf0','#f4b8c4','#c4eab0','#ffd0a0','#d6a4ff'][k],k!==5)
    else if(n===1) { kid(x+32,1.9,'#a8dcf0');kid(x+66,.9,'#f3e7a8') }
    else if(n===2) for(let k=0;k<6;k++) text(tr('十'),x+4+k*14,y+20-k*.6,7+k*1.6,'left',k%2?'#f3e7a8':'#eef5e8')
    else if(n===3) { c.strokeStyle='#d6a4ff';c.lineWidth=1.3;c.beginPath();c.ellipse(x+24,y+17,13,7,0,0,7);c.moveTo(x+14,y+12);c.lineTo(x+13,y+5);c.lineTo(x+19,y+10);c.stroke();text('Zz',x+38,y+10,7,'left','#a8dcf0');text(tr('别擦，它在装睡'),x+48,y+21,7) }
    else { text(tr('今天赢了'),x+8,y+17,8);text(tr('三'),x+48,y+20,15,'left','#f3e7a8');text(tr('局'),x+70,y+17,8) }
  } else {
    // The words left on graduation day, and the line it added itself.
    text(tr('阿影，我们毕业啦。'),x+4,y+8,6.4,'left','#eef5e8b0');text(tr('你藏得最好，我们认输。'),x+4,y+15,6.4,'left','#eef5e8b0')
    c.strokeStyle='#d6a4ffcc';c.lineWidth=.8;c.beginPath();for(let k=0;k<16;k++) { const u=x+4+(k%16)*6;for(let q=0;q<4;q++) { c.moveTo(u+q*1.1,y+18);c.lineTo(u+q*1.1,y+24) } c.moveTo(u-1,y+23);c.lineTo(u+4.4,y+19) } c.stroke()
  }
  c.restore()
}
// Light from the north windows draws long shadows. The one hiding the ghost has two pointed ears.
function longShadow(A,c,x,y,t,ears) {
  // The corridor is three tiles wide: shadows shorten towards the south so they never climb the
  // wall.
  const room=y<6*T&&y>3*T?clamp((6*T-y-3)/58,.42,1):1
  c.save();c.translate(x,y);c.transform(1,0,-.36*room,room,0,0)
  const k=ears?1.12+Math.sin(t*3)*.03:1, col=ears?'#1c1036b8':'#1a122466'
  c.scale(k,k)
  c.fillStyle=col;c.beginPath();c.moveTo(-5,0);c.lineTo(5,0);c.lineTo(8,24);c.lineTo(-8,24);c.closePath();c.fill()
  c.beginPath();c.ellipse(0,31,8.5,9,0,0,7);c.fill()
  if(ears) {
    const w=Math.sin(t*7)>.6?2:0
    for(const d of [-1,1]) { c.beginPath();c.moveTo(d*2,37);c.lineTo(d*(9+w),51);c.lineTo(d*8.5,33);c.closePath();c.fill() }
    if(t%2.6>.2) for(const d of [-3,3]) A.oval(d,32,1.8,1.3,'#ff5a4e')
  }
  c.restore()
}
function inside(A,c,objects,S,view,pos,t,ids) {
  const scene=S.scene, s=scene?sceneAge(scene,t):0, kind=scene?.kind
  const wild=S.desk
  for(const [n,[i,j]] of DESKS.entries()) {
    const u=i*T+12, v=j*T+20
    objects.push([v,()=>{
      const dust=S.marks?.dust?.[1]===n?markAge(S.marks,'dust',t):9
      const live=n===wild&&!scene
      const shake=live&&t%2.2<1.1?Math.sin(t*46)*1.1:dust<.25?Math.sin(dust*60)*1.4:0
      // Eyes under the desk, holding back laughter, visible only from close by.
      if(live) { A.oval(u+shake,v-4,7,5,'#1c1036c0');if(t%2.8>.2) for(const d of [-2.6,2.6]) A.oval(u+shake+d,v-5,1.5,1.2,'#ff5a4e') }
      desk(A,u+shake,v)
      if(live&&t%2.2<1.1) giggle(c,u,v-20,t,2)
      if(dust<.8) puff(A,u,v-14,dust/.8)
    }])
  }
  // Portraits: four stay stern, and the living one follows people with its eyes. Watched from both
  // sides, it does not know whom to look at.
  objects.push([8*T-2,()=>{
    const falling=kind==='fall'?scene.frame:-1
    for(const [n,x] of FRAME_X.entries()) {
      if(n===falling) { A.rect(x-10,FRAME_Y-14,20,27,'#8d7f66');continue }
      const live=n===S.frame&&!scene
      const who=pos.filter(p=>p[1]>8*T&&p[1]<11*T).sort((a,b)=>Math.abs(a[0]-x)-Math.abs(b[0]-x))[0]
      const look=S.gaze?Math.sin(t*(9+S.gaze*9))*1.5:who?clamp((who[0]-x)/30,-1.4,1.4):Math.sin(t*1.2)
      c.save();c.translate(x,FRAME_Y);if(live) c.rotate(S.gaze?Math.sin(t*22)*.05*(1+S.gaze):Math.sin(t*1.7)*.015)
      portrait(A,c,0,0,n,live,look,t);c.restore()
      if(live&&S.gaze) for(let k=0;k<2;k++) A.oval(x+(k?13:-13),FRAME_Y-10+((t*26+k*9)%16),1.4,2.2,'#bfe8ff')
    }
    if(S.stage==='together'||S.stage==='stay') {
      // One more by the door, in a bow tie, trying not to laugh.
      const x=26*T+12, y=FRAME_Y
      portrait(A,c,x,y,9,false,0,t);A.rect(x-8,y-12,16,23,'#d9c9f0')
      c.save();c.beginPath();c.rect(x-8,y-12,16,23);c.clip();A.sprite(ids.gengar,x,y+14,0,'Walk',.72,0);c.restore()
      A.rect(x-4,y+7,3,4,'#d2342f');A.rect(x+1,y+7,3,4,'#d2342f');A.rect(x-1,y+8,2,2,'#ffd36b')
    }
  }])
  objects.push([8*T-3,()=>chalk(A,c,S,t,kind==='leave'?s:null,kind==='leave'?(s-2.7)/2.2:kind==='sit'?(s-.8)/2.6:null)])
  // Sliding door of the last classroom.
  if(!S.open) objects.push([8*T,()=>{
    const x=37*T
    A.rect(x,6*T,T,48,INK);A.rect(x+1,6*T+1,T-2,45,'#8c6a4d');A.rect(x+3,6*T+5,T-6,15,'#2d3a52');A.rect(x+11,6*T+5,2,15,'#8c6a4d');A.rect(x+3,6*T+26,T-6,16,'#79583f');A.rect(x+18,6*T+22,2,6,'#e9ca7c')
    A.rect(x+2,8*T-3,T-4,2,'#ffd98a')
  }])
  else objects.push([6*T+1,()=>{ A.rect(38*T+2,6*T+7,5,40,INK);A.rect(38*T+3,6*T+8,3,38,'#8c6a4d') }])
  // The small chair and the shadow sitting on it.
  const [u,v]=CHAIR
  const away=kind==='hug'&&s>3.3||kind==='leave'||kind!=='sit'&&(S.stage==='together'||S.stage==='stay')
  objects.push([v,()=>{
    A.rect(u-8,v-19,16,3,INK);A.rect(u-7,v-18,14,1,'#e0b57c');for(const x of [-7,5]) A.rect(u+x,v-17,2,18,'#7a5a42');A.rect(u-9,v-8,18,5,INK);A.rect(u-8,v-7,16,3,'#c79a63')
    if(!S.open||away) return
    if(kind==='hug') return ghost(A,c,ids,u,v-6,s<1.2?'curl':'shock',t,{book:true,lift:s>1.3&&s<2.1?Math.abs(Math.sin((s-1.3)*7.8))*15:0,sy:s>1.3&&s<1.6?1.2:1})
    if(kind==='sit') { // it watches, laughs, and slips off into its own shadow
      const k=between(s,4.3,4.8)
      if(k>0) blob(A,c,u,v-2,t,(1-k)*1.1)
      return k<1&&ghost(A,c,ids,u,v-6,s<3.4?'grin':'laugh',t,{lift:s>3.4&&!k?Math.abs(Math.sin(s*7))*4:0,face:s<3.4?4:0,sy:1-k*.9,sx:1+k*.4})
    }
    if(S.stage==='last') ghost(A,c,ids,u,v-6,t%7<5?'grin':'tongue',t,{book:true})
    else if(S.stage==='play') ghost(A,c,ids,u,v-6,t%7<2.4?(S.won?'laugh':'tongue'):'curl',t,{book:true})
    else if(S.stage==='choice') ghost(A,c,ids,u,v-6,t%5<1.2?'laugh':'grin',t,{sy:1+Math.sin(t*3)*.02})
  }])
  void view
}

// ---- Small scenes ----
function theft(A,c,objects,S,q,s,pos,t,ids) {
  const [dx,dy]=[DOOR[0]*T+12,DOOR[1]*T+26], p=pos[q.seat]||pos[0]
  // A shadow flows through the door gap and around behind you, rises with the journal in its mouth,
  // sticks out its tongue and slips back through the door.
  if(s<1.7) { const k=ease(s/1.6);objects.push([-1,()=>blob(A,c,mix(dx,p[0]+16,k)+Math.sin(k*9)*12*(1-k),mix(dy,p[1]+3,k),t,.6+k*.5)]) }
  else if(s<2.4) { const k=between(s,1.7,2.3);objects.push([p[1]+3,()=>{ blob(A,c,p[0]+20,p[1]+4,t,1.1-k*.8);ghost(A,c,ids,p[0]+20,p[1]+4,'grin',t,{sy:.1+k*.9,sx:1.5-k*.5,book:k>.6}) }]) }
  else if(s<4.4) objects.push([p[1]+3,()=>ghost(A,c,ids,p[0]+20,p[1]+4,s<3.6?'tongue':'laugh',t,{book:true,lift:Math.abs(Math.sin(s*7))*5,scale:1.12})])
  else if(s<5.6) { const k=ease(between(s,4.4,5.5)),x=mix(p[0]+20,dx,k),y=mix(p[1]+4,dy,k);objects.push([y+1,()=>{ for(let n=1;n<4;n++) A.oval(x+(p[0]+20-dx)*n*.05,y+(p[1]+4-dy)*n*.05,8-n*2,4-n*.8,'#5b3d8a44');ghost(A,c,ids,x,y,'walk',t,{face:4,book:true,alpha:1-between(s,5.2,5.6)}) }]) }
  objects.push([1e6,()=>{ if(s>2&&s<4.6) giggle(c,p[0]+20,p[1]-28,s);if(s>2.3&&s<3.6) for(const a of pos) label(c,'！',a[0],a[1]-36,13,'#ffda4a',3.6-s);if(s>5.4) label(c,tr('砰！'),dx,dy-30,12,'#ffe9b8',(6.2-s)*2) }])
}
function scenes(A,c,objects,S,pos,t,ids) {
  const q=S.scene
  if(!q) return
  const s=sceneAge(q,t), p=pos[q.seat]||pos[0]
  if(q.kind==='theft') return theft(A,c,objects,S,q,s,pos,t,ids)
  if(q.kind==='again') {
    const k=s/1.2,x=p[0]-150+300*k,y=p[1]-8-Math.sin(k*3.1)*10
    objects.push([p[1]+1,()=>{ if(k<1) { blob(A,c,x,p[1]+4,t,.9);if(k>.5) notebook(A,x,y) } if(k>.45) label(c,'！',p[0],p[1]-36,12,'#ffda4a',1.8-s) }])
  }
  if(q.kind==='pop') {
    // Jumps out from under the desk, laughs until it can hardly stand, and leaves through the wall.
    const [i,j]=DESKS[q.desk]||DESKS[0], u=i*T+12, v=j*T+20
    objects.push([v+1,()=>{
      if(s<.6) { puff(A,u,v-10,s/.6);ghost(A,c,ids,u,v-4,'tongue',t,{lift:Math.sin(clamp(s/.6)*Math.PI*.5)*30,sy:1.25-s*.4,sx:.85+s*.25}) }
      else if(s<2.5) ghost(A,c,ids,u,v-4,'laugh',t,{lift:Math.max(0,30-(s-.6)*90)+(s>1?Math.abs(Math.sin(s*9))*4:0),tilt:s>1.2?Math.sin(s*8)*.22:0,scale:1.15})
      else { const k=ease(between(s,2.5,3.5));ghost(A,c,ids,u+k*70,v-4-k*50,'walk',t,{face:5,alpha:1-k,lift:k*14}) }
      if(s<2.7) giggle(c,u,v-30,s,4)
    }])
  }
  if(q.kind==='fall') {
    const x=FRAME_X[q.frame]||FRAME_X[2], y=mix(FRAME_Y+14,9*T+14,Math.min(1,(s/.5)**2))
    objects.push([y+1,()=>{
      if(s<.5) { ghost(A,c,ids,x,y,'dizzy',t,{tilt:s*5});c.save();c.translate(x,y-16);c.rotate(s*3);portrait(A,c,0,0,9,false,0,t);c.restore() }
      else if(s<2.7) {
        const flip=Math.floor((s-.5)*3.5)%4;c.save();c.translate(x+22,y+3);c.rotate(1.35);portrait(A,c,0,0,9,false,0,t);c.restore()
        ghost(A,c,ids,x,y,'dizzy',t,{face:[0,2,0,6][flip],tilt:Math.sin(s*6)*.28});stars(A,x,y-30,t);if(s<.9) puff(A,x,y,(s-.5)/.4)
        if(s>1.6) giggle(c,x,y-30,s,2)
      } else { const k=ease(between(s,2.7,3.7));ghost(A,c,ids,x+k*50,y,'laugh',t,{alpha:1-k,lift:k*26}) }
    }])
  }
  if(q.kind==='peel') {
    // One foot in the light, and the shadow stands up.
    const k=between(s,.2,1), x=p[0]-13, y=p[1]+24
    objects.push([-1,()=>{ if(s<1.4) A.glow(p[0],p[1],20+s*50,'#fff3b8aa');if(k<1) longShadow(A,c,p[0],p[1],t,true) }],[y,()=>{
      if(s<2.6) ghost(A,c,ids,x,y,s<1.3?'shock':'laugh',t,{sy:.12+k*.88,sx:1.6-k*.6,tilt:s>1.3?Math.sin(s*8)*.2:0,scale:1.15})
      else { const e=ease(between(s,2.6,3.7));ghost(A,c,ids,mix(x,x+110,e),y-e*10,'walk',t,{face:6,alpha:1-e}) }
      if(s>1.1&&s<2.8) giggle(c,x,y-30,s,4)
    }])
  }
  if(q.kind==='hug') {
    // "Ten!", and the bell rings by itself. It jumps, freezes, then throws itself into your arms,
    // trembling.
    const [u,v]=CHAIR, tx=p[0]+(p[0]<u+8?13:-13)
    if(s>1) objects.push([-1,()=>A.glow(p[0],p[1]-4,80*ease((s-1)/3),'#ffdf9a88')])
    if(s>3.3) {
      const k=ease(between(s,3.3,3.9)), x=mix(u,tx,k)+(s>3.9&&s<7.4?Math.sin(t*38)*.7:0), y=mix(v,p[1]+2,k)
      objects.push([y+1,()=>{ ghost(A,c,ids,x,y,s<3.9?'walk':s<7.5?'curl':'laugh',t,{face:tx<p[0]?2:6,scale:1.12,lift:s<3.9?Math.sin(k*Math.PI)*16:0,sx:tx>p[0]&&s>=3.9&&s<7.5?-1:1})
        if(s>3.9&&s<6) for(let n=0;n<2;n++) A.oval(x-4+n*9,y-15+((t*18+n*7)%13),1.3,2,'#bfe8ff');if(s>4.3) hearts(c,mix(x,p[0],.5),y-34,s,t) }])
      if(s>3.6) objects.push([v+2,()=>notebook(A,u,v-10)])
    }
  }
  if(q.kind==='leave') {
    // Writes the line on the blackboard, runs back and slips into your partner's shadow.
    const bx=BOARD[0]+38, by=8*T+14
    if(s<2.6) objects.push([by,()=>ghost(A,c,ids,bx+clamp((s-.5)/1.9)*50,by,'walk',t*.7,{face:4,lift:Math.abs(Math.sin(s*9))*3})])
    else if(s<5) objects.push([by,()=>ghost(A,c,ids,bx+50,by,'grin',t,{face:4})])
    else { const k=ease(between(s,5,6)),e=between(s,6,6.7);objects.push([mix(by,p[1]+3,k),()=>{ if(e<1) ghost(A,c,ids,mix(bx+50,p[0]+4,k),mix(by,p[1]+4,k),'laugh',t,{sy:1-e*.9,sx:1+e*.4,alpha:1-e*.3});if(s>6) hearts(c,p[0],p[1]-34,s,t) }]) }
  }
  if(q.kind==='ring') {
    const [bx,by]=at(...BELL), k=s<1.5?ease(s/1.5):s<3?1:1-ease(between(s,3,4.8))
    const x=mix(p[0],bx-13,k), y=mix(p[1],by+6,k)
    objects.push([y,()=>ghost(A,c,ids,x,y,s>1.5&&s<3?'laugh':'walk',t,{face:s<1.5?(bx>p[0]?6:2):s<3?0:(bx>p[0]?2:6),lift:s>1.4&&s<2.1?Math.sin((s-1.4)/.7*Math.PI)*24:0})])
  }
}

// ---- Every frame ----
// shared: two people watch this picture (merged view). The owner of the shadow never sees the ears;
// they show only to the partner, in a merged view, or in solo play.
export function draw(A,c,objects,s,me,view,pos,t,ids,indoors,shared) {
  const S=s.scene.trip?.school
  if(!S?.stage) return
  if(!asked) { asked=true;A.loadWild(['gengar'],['Walk','Idle','Pain','HitGround']).catch(()=>{asked=false}) }
  const here=s.players[me].region, near=pos.filter((_,i)=>s.players[i].region===here)
  const seats=pos.map((p,i)=>s.players[i].region===here?p:null)
  const ears=S.scene?null:S.ears
  s.players.forEach((p,i)=>{
    if(p.region!==here||s.solo&&i) return
    const own=ears===i&&(shared||s.solo?true:i!==me)
    if(indoors&&pos[i][1]<6*T||own) objects.push([-2,()=>longShadow(A,c,...pos[i],t,own)])
  })
  if(indoors) inside(A,c,objects,S,view,near,t,ids)
  else yard(A,c,objects,S,view,near,t,ids)
  scenes(A,c,objects,S,seats.map(p=>p||near[0]),t,ids)
}
// After lighting: gloom and lamps, dust in the light, the counting voice.
const glooms=new Map()
function gloom(A,lamps) {
  if(glooms.has(lamps)) return glooms.get(lamps)
  const img=A.bake(45*T/2,16*T/2,c=>{
    c.scale(.5,.5);c.fillStyle='#191233';c.globalAlpha=.36-lamps*.08;c.fillRect(0,0,45*T,16*T);c.globalAlpha=1
    c.globalCompositeOperation='destination-out'
    const hole=(x,y,r,k)=>{ const g=c.createRadialGradient(x,y,0,x,y,r);g.addColorStop(0,'rgba(0,0,0,'+k+')');g.addColorStop(1,'rgba(0,0,0,0)');c.fillStyle=g;c.fillRect(x-r,y-r,r*2,r*2) }
    for(const x of WINDOWS) { hole(x*T+12,44,46,.8);hole(x*T,104,62,.75) }
    for(let k=0;k<lamps;k++) hole(LAMPS[k]*T,92,130,.9)
    if(lamps>2) hole(40.5*T,10*T,150,.95)
    hole(5.5*T,14.5*T,60,.6)
  })
  glooms.set(lamps,img)
  return img
}
const COUNT=[tr('七'),tr('八'),tr('九')]
export function overlay(A,c,s,me,view,pos,t,indoors,mate) {
  const S=s.scene.trip?.school
  if(!S?.stage) return
  const lamps=S.lamps||0
  if(indoors) {
    c.save();c.imageSmoothingEnabled=true;c.drawImage(gloom(A,lamps),0,0,45*T,16*T);c.restore()
    for(const [k,x] of LAMPS.entries()) {
      A.rect(x*T-1,8,2,10,INK);A.oval(x*T,20,8,4,INK);A.oval(x*T,22,4.5,3.5,k<lamps?'#fff0b8':'#5d5a66')
      if(k<lamps) A.glow(x*T,24,34+Math.sin(t*2+k)*2,'#ffdf8a80')
    }
    // Dust drifting through the light.
    for(let k=0;k<30;k++) { const w=WINDOWS[k%6]*T, a=(t*.05+k*.137)%1;A.rect(w-20+(k*13)%44-a*18+Math.sin(t+k)*3,62+a*76,1.2,1.2,'#fff7d0a0') }
  }
  const mark=S.marks?.bark
  if(mark&&markAge(S.marks,'bark',t)<4) {
    const p=mate(mark[1])
    if(p) { const a=markAge(S.marks,'bark',t);drawEmote(c,EMOTES.alert,p[0],p[1]-Math.abs(Math.sin(a*9))*4,t,26) }
  }
  const q=S.scene
  if(q?.kind==='hug') {
    const a=sceneAge(q,t), [u,v]=CHAIR
    // Three words, each larger, the last one shouted together.
    if(a<1.4) for(const [n,w] of [tr('八……'),tr('九……'),tr('十！')].entries()) if(a>n*.35) label(c,w,u-46+n*42,v-46-(n===2?10:0),n===2?26:13+n*3,n===2?'#ffe27a':'#fff',(1.7-a)*3)
    if(a>1.2&&a<3.4) { rings(c,u,v-40,a-1.2,'#ffe08a');label(c,tr('当……'),u+34,v-58,13,'#ffe9b8',(3.4-a)) }
    if(a>1.3&&a<2.6) label(c,'！',u,v-46,17,'#ffda4a',2.6-a)
    return
  }
  if(q||!S.count) return
  // The counting voice restarts at nine until it has been found, a little closer after each find;
  // with the children there it reaches ten.
  const beat=t%6.4, n=Math.floor(beat/1.15), ten=S.count===10
  const word=n<3?COUNT[n]:n===3&&ten?tr('十！'):''
  if(!word) return
  const fade=Math.sin(clamp((beat-n*1.15)/1.15)*Math.PI)*(n===3?1.6:1)
  const [x,y]=indoors?S.open?[CHAIR[0],CHAIR[1]-44]:[37.5*T,5*T]:ten?[TREE[0]*T+12,TREE[1]*T-26]:[DOOR[0]*T+12+(n-1)*22,DOOR[1]*T-96]
  if(!indoors||S.open||x<view.x+view.w-8) label(c,word+(n===3?'':tr('……')),x+(indoors?(n-1)*16:0),Math.max(y,view.y+30)-(beat%1.15)*5,n===3?18:10+lamps*1.4,n===3?'#ffe27a':'#efe6ff',fade)
  else label(c,word+tr('……'),view.x+view.w-22,clamp(y,view.y+30,view.y+view.h-30),8+lamps*1.6,'#efe6ff',fade*.8)
}
// While someone stares at the portrait, the lead partner helps from the other side; afterwards it
// walks back.
export function lure(old,[,x,y],owner,dt) {
  if(!old) return null
  const [a,b]=old.pos, d=Math.hypot(x-a,y-b), k=d<2?0:Math.min(1,130*dt/d), pos=[a+(x-a)*k,b+(y-b)*k]
  return {...old,pos,anchor:[...owner],trail:[[...owner]],length:Math.hypot(pos[0]-owner[0],pos[1]-owner[1]),face:k?(x>a?6:2):4,moving:k>0,
    motionTime:k?.22:0,headingAt:pos,walkPhase:old.walkPhase+(k?dt*1.6:0),idlePhase:old.idlePhase+(k?0:dt)}
}

// ---- Sounds (seat page) ----
const SOUNDS={
  theft:[['rustle',0],['wobble',1.7],['itemGet',2.1],['jump',2.6],['jump',3.2],['door',5.4]], again:[['rustle',0],['wobble',.7]],
  pop:[['jump',0],['wobble',.8],['wobble',1.3],['rustle',2.6]], fall:[['bump',.45],['wobble',.9],['wobble',1.5]],
  peel:[['rustle',.1],['jump',.9],['wobble',1.5]], hug:[['ui',0],['ui',.35],['questComplete',.7],['shopBell',1.3],['shopBell',2],['heal',4]],
  leave:[['pageTurn',.5],['pageTurn',1.4],['pageTurn',2.8],['heal',6.1]], sit:[['pageTurn',.8],['pageTurn',2],['jump',3.5]], pat:[['heal',0]], ring:[['jump',1.4],['shopBell',1.8],['shopBell',2.4]],
}
let heard=null
export function sfx(S,beep) {
  const now=new Set()
  if(S?.scene) now.add('scene '+S.scene.kind+' '+S.scene.id+' '+S.scene.t)
  for(const [k,m] of Object.entries(S?.marks||{})) now.add('mark '+k+' '+m[2]+' '+(m[1]===true?1:0))
  const keys=new Set([...now].map(k=>k.split(' ').slice(0,3).join(' ')))
  if(heard) for(const row of now) {
    const [type,k,id,x]=row.split(' ')
    if(heard.has([type,k,id].join(' '))) continue
    if(type==='scene') { for(const [cue,at] of SOUNDS[k]||[]) if(at>=x-.3) beep(cue,0,Math.max(0,at-x)) }
    else beep(k==='dust'?'bump':k==='swing'?'treeShake':k==='bark'?'talk':x==='1'?'shopBell':'ui')
  }
  heard=keys
}

// ---- Journal ----
// The cover once the journal has been stolen: a face and "come and find me". Goal and surroundings
// stay visible.
export const COVER='<div class="schoolCover"><canvas width="220" height="120"></canvas></div>'
// four: after the evening on which it met somebody of its own kind (stories/pines_seek.py).
export const page=four=>'<div class="keepsake schoolPage"><canvas width="220" height="120"'+(four?' data-four':'')+'></canvas><strong>' + tr('阿影画的一页') + '</strong><p>' + (four?tr('四个歪歪扭扭的小人，手拉着手。'):tr('三个歪歪扭扭的小人，手拉着手。')) + '</p></div>'
export function paintPages(root) {
  for(const cv of root.querySelectorAll('.schoolCover canvas')) crayon(cv,g=>{
    g.fillStyle='#d9573f';g.fillRect(0,0,220,120);g.fillStyle='#8f2f34';g.fillRect(0,0,14,120)
    g.strokeStyle='#2b1a4a';g.beginPath();g.moveTo(66,48);g.lineTo(56,18);g.lineTo(86,34);g.quadraticCurveTo(108,26,130,34);g.lineTo(160,18);g.lineTo(150,48);g.quadraticCurveTo(162,92,108,96);g.quadraticCurveTo(54,92,66,48);g.fillStyle='#8a63c9';g.fill();g.stroke()
    g.fillStyle='#fff3c9';for(const x of [88,128]) { g.beginPath();g.ellipse(x,54,9,6,x<100?.3:-.3,0,7);g.fill();g.stroke() }
    g.beginPath();g.moveTo(80,72);g.quadraticCurveTo(108,88,138,70);g.stroke();g.fillStyle='#ff7f96';g.beginPath();g.ellipse(116,88,8,13,.2,0,7);g.fill();g.stroke()
    g.fillStyle='#fff3c9';g.font='bold 17px "Kaiti SC",KaiTi,"PingFang SC",cursive';g.save();g.translate(150,108);g.rotate(-.06);g.fillText(tr('来找我呀'),0,0);g.restore()
  })
  for(const cv of root.querySelectorAll('.schoolPage canvas')) crayon(cv,g=>{
    g.fillStyle='#fff6df';g.fillRect(0,0,220,120)
    const kid=(x,k,color,head)=>{ g.strokeStyle=color;g.beginPath();g.arc(x,42,13*k,0,7);g.moveTo(x,42+13*k);g.lineTo(x+2,82);g.moveTo(x-10,104);g.lineTo(x+2,82);g.lineTo(x+13,103);g.moveTo(x-4,40);g.lineTo(x-4,42);g.moveTo(x+5,40);g.lineTo(x+5,42);g.moveTo(x-5,48);g.quadraticCurveTo(x+1,54,x+7,47);g.stroke();head?.(x) }
    const own=()=>{ g.strokeStyle='#7d52bf';g.beginPath();g.moveTo(94,40);g.lineTo(86,14);g.lineTo(104,28);g.lineTo(120,27);g.lineTo(137,13);g.lineTo(130,42);g.quadraticCurveTo(140,90,111,92);g.quadraticCurveTo(82,90,94,40);g.moveTo(102,46);g.lineTo(103,50);g.moveTo(121,46);g.lineTo(120,50);g.moveTo(98,62);g.quadraticCurveTo(111,76,126,60);g.stroke() }
    const four='four' in cv.dataset
    g.save();if(four) g.scale(.76,1)
    kid(46,1,'#e2653f');kid(174,1.1,'#3f86cf');own()
    g.strokeStyle='#4a3340';g.beginPath();g.moveTo(48,68);g.lineTo(68,74);g.lineTo(89,68);g.moveTo(133,68);g.lineTo(153,75);g.lineTo(174,69);g.stroke()
    g.restore()
    if(four) { g.strokeStyle='#4a3340';g.beginPath();g.moveTo(133,69);g.lineTo(146,76);g.lineTo(156,72);g.stroke();g.save();g.translate(88,28);g.scale(.8,.8);own();g.restore() }
    g.strokeStyle='#f0b53f';g.beginPath();g.arc(200,18,8,0,7);for(let k=0;k<7;k++) { const a=k*.9;g.moveTo(200+Math.cos(a)*11,18+Math.sin(a)*11);g.lineTo(200+Math.cos(a)*16,18+Math.sin(a)*16) } g.stroke()
    g.strokeStyle='#7fae54';g.beginPath();for(let x=6;x<214;x+=9) { g.moveTo(x,112);g.lineTo(x+3,105) } g.stroke()
  })
}
function crayon(cv,paint) { const g=cv.getContext('2d');g.lineWidth=3;g.lineCap=g.lineJoin='round';paint(g) }
