// Riding on land (Rapidash): trot, gallop, rearing, jumping fences, fire in the mane, dirt from the
// hooves, rider and reins. The server side is steeds.py; mounts.js dispatches here by form. step
// runs once per frame and cameras only draw. Strides follow the distance covered, not time, so
// hooves do not slide.
import { rider, faceOf, hearts, ease, greeting, passing, scale2x } from './mounts.js'
import { addLamp } from './world/firelight.js'
import { joinedPicture } from './world/watcher.js'

const TILE=24, SCALE=2, UP=4, TOP=208
const FORMS=new Set(['rapidash'])
export const isLand=form=>FORMS.has(form)

// ---- Poses ----
// The sheet has only four walking frames; gallop, rearing and leap are borrowed from the attack
// animation, all aligned to the walking cell so the body does not jump. 0-3 walk, 4 and 5 rear, 6
// stand, 7 leap. Rows: S, SE, E, NE, N; the rest are mirrored.
const CELL=[44,48], ORIGIN=[2,6], MID=20, GROUND=34
const LUNGE=[[0,6],[5,5],[4,0],[5,-5],[0,-4]]
const REAR=4, STAND=6, LEAP=7
// Seats [front, back], where the riders sit. The bob of walk frames is added; rear and leap give
// the back's position in those poses; tilt is how far the rider leans back while rearing.
const ROWS=[
  {walk:[[20,7.5],[20,5]],rear:[[20,3],[20,0]],leap:[[20,9.5],[20,7]],bob:[[0,0],[0,-1],[0,0],[0,-1]],tilt:0,duo:[[3.5,.5],[-4,-.5]],far:true,front:()=>[[-2,-6,44,48]]},
  {walk:[[17.5,20],[12,19.5]],rear:[[13.5,17],[10,21]],leap:[[17,19],[11.5,18.5]],bob:[[0,0],[.5,0],[0,0],[.5,-.5]],tilt:-.4,far:true,front:k=>k===REAR||k===REAR+1?[[17.5,-6,26,20]]:[[21.5,-6,22,29]]},
  {walk:[[18.5,20.5],[12.5,20.5]],rear:[[14,18.5],[10,23]],leap:[[18.5,21.5],[12.5,22]],bob:[[0,0],[.5,1],[0,0],[.5,-.5]],tilt:-.5,front:k=>k===REAR||k===REAR+1?[[19,-6,24,24]]:[[23,-6,22,28]]},
  {walk:[[17,21.5],[12.5,25]],rear:[[14.5,20],[11,25.5]],leap:[[18,22.5],[13,25]],bob:[[0,0],[.5,-.5],[0,0],[.5,-1.5]],tilt:-.3,front:()=>[]},
  {walk:[[20,20.5],[20,26]],rear:[[20,20.5],[20,27]],leap:[[20,21],[20,26.5]],bob:[[0,0],[-1,0],[0,0],[1,0]],tilt:0,duo:[[-2,0],[2,0]],front:()=>[]}]
// Where fire comes out: mane and tail; and the mouth, where the reins are tied.
const FIRE=[[[17,6],[21,4],[24,7]],[[9,10],[14,7],[20,6],[9,17]],[[7,9],[13,7],[20,6],[5,18],[7,23]],[[8,10],[13,9],[19,6],[8,20],[9,25]],[[17,8],[22,8],[20,12],[14,27],[26,27]]]
const BIT=[[20,20],[28,18],[31.5,15],[27,12],[20,12]]
const FLAME=['#fff34a','#ffd21f','#ff9b45','#ee5a20','#b92a10']

const rowOf=face=>(8-face)%8
const flipped=row=>row>4
export function seatAt(row,k,n,two=false) {
  const flip=flipped(row), R=ROWS[flip?8-row:row]
  let [x,y]=(k===REAR||k===REAR+1?R.rear:k===LEAP?R.leap:R.walk)[n]
  if(k<4) { x+=R.bob[k][0]; y+=R.bob[k][1] }
  if(two && R.duo) { x+=R.duo[n][0]; y+=R.duo[n][1] }
  return [((flip?MID*2-x:x)-MID)*SCALE,(y-GROUND)*SCALE]
}

const sheets=new Map(), asked=new Set()
function bake(art,ids,form,shiny) {
  const key=form+(shiny?'*':''), had=sheets.get(key)
  if(had) return had
  const walk=art.imgs[ids[form]+'Walk'], act=art.imgs[ids[form]+'Attack']
  if(!walk?.bounds || !act?.bounds) {
    if(!asked.has(form)) { asked.add(form); art.loadWild([form],['Walk','Attack']).catch(()=>asked.delete(form)) }
    return null
  }
  const [w,h]=art.sheets[ids[form]+'Walk'], [W,H]=art.sheets[ids[form]+'Attack'], [cw,ch]=CELL, [ox,oy]=ORIGIN
  const a=document.createElement('canvas'); a.width=cw*8; a.height=ch*5
  const g=a.getContext('2d',{willReadFrequently:true})
  if(shiny) g.filter='hue-rotate(200deg) saturate(1.25)'
  for(let r=0;r<5;r++) for(let k=0;k<4;k++) {
    const [lx,ly]=k===3?LUNGE[r]:[0,0]
    const clip=(x,fn)=>{ g.save(); g.beginPath(); g.rect(x*cw,r*ch,cw,ch); g.clip(); fn(); g.restore() }
    clip(k,()=>g.drawImage(walk,k*w,r*h,w,h,k*cw+ox,r*ch+oy,w,h))
    clip(k+4,()=>g.drawImage(act,k*W,r*H,W,H,(k+4)*cw+ox-(W-w)/2-lx,r*ch+oy-(H-h)/2-ly,W,H))
  }
  const px=new Uint32Array(g.getImageData(0,0,a.width,a.height).data.buffer)
  const b=document.createElement('canvas'); b.width=a.width*UP; b.height=a.height*UP
  const o=b.getContext('2d'), big=o.createImageData(b.width,b.height)
  new Uint32Array(big.data.buffer).set(scale2x(scale2x(px,a.width,a.height),a.width*2,a.height*2))
  o.putImageData(big,0,0)
  sheets.set(key,b)
  return b
}

// ---- State per seat ----
const state=[null,null], prints=[], bits=[], flames=[], puffs=[]
export const steedState=i=>state[i]
export function resetSteeds() { state.fill(null); prints.length=bits.length=flames.length=puffs.length=0 }
export function dropSteed(i) { state[i]=null }

// What is under the hooves decides what flies up: dirt, grass, sand, snow, or nothing on planks.
export function groundAt(rows,look,x,y,sky='') {
  const ch=rows?.[Math.floor(y/TILE)]?.[Math.floor(x/TILE)]
  if(ch==='+') return 'wood'
  if(look?.detail==='snow' && ch!=='=') return 'snow'
  if(/雨/.test(sky)) return 'wet'
  if(look?.detail==='shells') return 'sand'
  if(ch==='=') return look?.soil?'soil':'dust'
  return look?.soil?'soil':ch===','?'tall':'grass'
}
const DUST={dust:['#e6d3a8','#cdb585'],soil:['#d9a878','#b9825a'],sand:['#f5e6b8','#e0c98c'],snow:['#ffffff','#dcebf7'],grass:['#cdbb86','#a9a064'],tall:['#cdbb86','#a9a064'],wood:['#d8c3a0','#b89a72'],wet:['#d6effa','#9cc7de']}
const MARK={dust:'#7a6238',soil:'#6b3a26',sand:'#a8894e',snow:'#8fa9c4',grass:'#3f6a35',tall:'#3f6a35',wet:'#33505c'}
const BLADE=['#5fa04c','#7cc25d','#3f7d3c','#a5d56b']
const rand=(a,b)=>a+Math.random()*(b-a)
function puff(z,x,y,kind,vx,vy,size,life) { if(puffs.length<90) puffs.push({z,x,y,vx,vy,size,life,age:0,col:DUST[kind]||DUST.dust,seed:Math.random()*9}) }
function bit(z,x,y,vx,vh,col,size,life=.6) { if(bits.length<120) bits.push({z,x,y,vx,vy:rand(-6,6),h:1,vh,col,size,life,age:0}) }
function ember(z,x,y,h,vx,vy,vh,size,life) { if(flames.length<170) flames.push({z,x,y,h,vx,vy,vh,size,life,age:0,seed:Math.random()*6}) }
// One hoofbeat: dirt flies backwards and a print stays.
function hoof(S,z,x,y,a,v,kind,t,side) {
  const c=Math.cos(a), s=Math.sin(a), px=x-s*side*5, py=y+c*side*3
  if(MARK[kind]) { prints.push({z,x:px,y:py,a,col:MARK[kind],t}); if(prints.length>70) prints.shift() }
  const fast=v/TOP
  if(kind==='wood') { if(fast>.5) puff(z,px,py,kind,-c*10,-s*6,1.5,.25); return }
  if(fast>.25) for(let n=0;n<(fast>.7?3:1);n++) puff(z,px-c*rand(2,9),py-s*rand(1,5),kind,-c*v*rand(.1,.28),-s*v*.12-rand(4,12),rand(2,3.4)+fast*2.4,rand(.35,.6))
  if((kind==='grass'||kind==='tall')&&fast>.3) for(let n=0;n<(kind==='tall'?4:2);n++) bit(z,px,py,-c*v*rand(.15,.45)+rand(-14,14),rand(36,76),BLADE[(Math.random()*4)|0],kind==='tall'?2:1.5)
  else if(fast>.4) for(let n=0;n<(kind==='wet'?4:2);n++) bit(z,px,py,-c*v*rand(.15,.4)+rand(-18,18),rand(34,70),DUST[kind][n%2],1.5,.45)
}
function burst(z,x,y,kind,n,power=1) {
  for(let k=0;k<n;k++) { const a=k/n*6.283; puff(z,x+Math.cos(a)*9,y+Math.sin(a)*4,kind,Math.cos(a)*32*power,Math.sin(a)*13*power-5,rand(3,4.6)*power,rand(.4,.65)) }
  if(kind==='grass'||kind==='tall') for(let k=0;k<n;k++) bit(z,x+rand(-8,8),y,rand(-46,46),rand(40,90)*power,BLADE[k%4],2)
}

// The body on screen: which frame, how high, pitched forward or back.
function gait(S,t) {
  const fast=S.v/TOP, q=S.phase%1
  if(S.air) {
    const k=S.air.k
    return {k:k<.16?REAR:k>.86?3:LEAP,h:Math.sin(Math.PI*k)*19,pitch:k<.5?-.26+k*.52:(k-.5)*.42}
  }
  const up=t-S.rearAt
  if(up<.62) {
    // Rears, paws the air twice, comes down.
    if(up<.09) return {k:1,h:0,pitch:-.12}
    if(up<.5) return {k:REAR+(Math.floor(up*9)%2),h:0,pitch:-.05-Math.sin((up-.09)/.41*Math.PI)*.13}
    return {k:3,h:0,pitch:.07}
  }
  if(S.v<5) {
    if(S.trick==='stamp' && t-S.trickAt<.9) return {k:Math.floor((t-S.trickAt)*6)%2?1:0,h:0,pitch:0}
    if(S.trick==='toss' && t-S.trickAt<.8) return {k:0,h:0,pitch:-Math.sin((t-S.trickAt)/.8*Math.PI)*.09}
    return {k:0,h:0,pitch:0,breathe:Math.sin(t*2.1)}
  }
  if(S.skid) return {k:1,h:0,pitch:-.13-.05*Math.sin(t*40)}
  if(fast<.46) { const k=Math.floor(q*4); return {k,h:k%2?1.6:0,pitch:0} }
  // Gallop: gather, push off, fly, land.
  const k=Math.floor(q*4), on=Math.min(1,(fast-.46)/.3)
  return {k:[3,0,LEAP,1][k],h:Math.max(0,Math.sin((q-.3)*6.283))*6.5*on,pitch:Math.sin((q-.12)*6.283)*.085*on}
}

// Once per frame, from mounts.step. p is this seat's player, xy the interpolated position.
export function step(i,p,t,dt,xy,rows,look,sky) {
  const r=p.ride, z=p.region
  let S=state[i]
  if(!S || S.z!==z || S.form!==r.form) {
    const old=S?.form===r.form?S:null
    S=state[i]={form:r.form,z,ph:r.ph,t0:t-(r.k||0)*(r.ph==='off'?.5:1.35),phase:old?.phase||0,v:r.v,rear:r.rear||0,rearAt:-9,hits:r.hit||0,hop:r.hop?.[0]||r.jumps||0,air:null,
      act:r.act?.[0]||0,actAt:-9,actKind:'',lean:old?.lean||0,want:0,wantAt:0,still:t,land:-9,leapt:-9,roll:0,a:r.a,foot:0,trick:'',trickAt:-9,trickNext:t+rand(4,8),x:xy[0],y:xy[1],fire:0,skid:false}
  }
  if(S.seat!==r.seat) {
    // Changing places: the counters came over with the seat and are no news.
    if(S.seat!==undefined) { S.swapAt=t; S.act=r.act?.[0]||0; S.hits=r.hit||0; S.rear=r.rear||0; S.hop=r.jumps||0; S.air=null; S.x=xy[0]; S.y=xy[1] }
    S.seat=r.seat
  }
  const driver=!r.seat, on=r.ph==='on', kind=S.kindNow=groundAt(rows,look,xy[0],xy[1],sky)
  if(S.ph!==r.ph) {
    if(r.ph==='ride') { S.land=t; S.v=r.v }
    if(r.ph==='off') { S.t0=t; S.leapt=t }
    if(on) S.t0=t
    S.ph=r.ph
  }
  if(r.ph!=='ride') {
    const len=on?1.35:.5
    let k=(t-S.t0)/len
    if(Math.abs(k-r.k)>.2) { S.t0=t-r.k*len; k=r.k }
    S.k=Math.max(0,Math.min(1,k))
  }
  const was=S.v
  // While it runs up from afar the animation sets the speed.
  let x=xy[0], y=xy[1], v=r.v
  if(on && driver) {
    [x,y]=arrive(r,S.k)
    v=dt>0 ? Math.min(TOP,Math.hypot(x-S.x,y-S.y)/dt) : 0
  }else if(r.ph==='off') [x,y]=r.at
  S.v+=(v-S.v)*Math.min(1,dt*(v<S.v?13:9))
  if(S.v<1) S.v=0
  const push=dt>0?(S.v-was)/dt:0
  const want=S.skid||push<-150&&S.v>30?-1:S.v>TOP*.68?2:S.v>TOP*.3||push>90?1:0
  if(want!==S.want) { S.want=want; S.wantAt=t }
  if(t-S.wantAt>.07) S.lean=want
  S.skid=r.ph==='ride' && v<S.v-14 && S.v>55 && push<-150
  if(S.v>6) S.still=t
  // Lean into turns.
  const turn=Math.atan2(Math.sin(r.a-S.a),Math.cos(r.a-S.a))
  S.a=r.a
  S.roll+=((dt>0?Math.max(-.13,Math.min(.13,turn/dt*S.v/TOP*.045)):0)-S.roll)*Math.min(1,dt*8)
  if(r.act && r.act[0]!==S.act) { S.act=r.act[0]; S.actAt=t; S.actKind=r.act[1] }
  if((r.hit||0)!==S.hits) { S.hits=r.hit||0; if(driver) burst(z,x+Math.cos(r.a)*16,y,kind,6,.8) }
  if((r.rear||0)!==S.rear) { S.rear=r.rear||0; S.rearAt=t; S.dropped=false; S.air=null }
  if(r.hop && r.hop[0]!==S.hop) { S.hop=r.hop[0]; S.air={t,len:r.hop[5],k:0}; if(driver) burst(z,x,y,kind,5,.7) }
  if(S.air) {
    S.air.k=(t-S.air.t)/S.air.len
    if(S.air.k>=1) { S.air=null; S.phase=.75; if(driver) { burst(z,x,y,kind,9,1.1); S.thud=t } }
  }
  if(!driver) { S.x=x; S.y=y; return }
  if(t-S.rearAt>.5 && !S.dropped && S.rearAt>0) { S.dropped=true; burst(z,x+Math.cos(r.a)*14,y+Math.sin(r.a)*7,kind,7) }
  // Strides follow distance: 46 px per trot cycle, 96 per gallop cycle.
  const gone=Math.min(20,Math.hypot(x-S.x,y-S.y)), fast=S.v/TOP
  S.x=x; S.y=y
  if(gone>.05 && !S.air) {
    const before=Math.floor(S.phase*4)
    S.phase+=gone/(fast<.46?46:96)
    const now=Math.floor(S.phase*4)
    if(now!==before && (fast<.46 ? now%2 : now%4===3||now%4===1)) { S.foot++; hoof(S,z,x-Math.cos(r.a)*8,y,r.a,S.v,kind,t,S.foot%2?1:-1) }
  }
  if(S.skid && kind!=='wood') for(let n=0;n<2;n++) puff(z,x+Math.cos(r.a)*rand(6,20),y+rand(-2,4),kind,Math.cos(r.a)*S.v*.5,Math.sin(r.a)*S.v*.3-9,rand(2.5,5),rand(.3,.5))
  // After standing for a while: looks back, paws the ground, tosses its mane.
  if(r.ph==='ride' && t-S.still>2.5 && t>S.trickNext) {
    S.trick=['look','stamp','toss'][(Math.random()*3)|0]; S.trickAt=t; S.trickNext=t+rand(5,10)
    if(S.trick==='stamp') { puff(z,x+Math.cos(r.a)*14,y,kind,-8,-8,2.4,.4); puff(z,x+Math.cos(r.a)*12,y+1,kind,8,-6,2,.4) }
  }
  // Fire grows with speed and trails behind.
  const hot=.22+fast*.9+(t-S.rearAt<.6?.8:0)+(S.trick==='toss'&&t-S.trickAt<.8?.6:0)+(S.air?.4:0)
  S.heat=(S.heat??.2)+(Math.min(1.35,hot)-(S.heat??.2))*Math.min(1,dt*5)
  S.fire+=dt*(3+S.heat*42)
  const row=rowOf(faceOf(r.a)), flip=flipped(row), roots=FIRE[flip?8-row:row], g=gait(S,t)
  while(S.fire>1) {
    S.fire--
    if(on && r.ball && S.k<.4) continue
    const [u,w]=roots[(Math.random()*roots.length)|0]
    const px=x+((flip?MID*2-u:u)-MID)*SCALE+rand(-3,3), h=(GROUND-w)*SCALE+g.h+rand(-2,3)
    ember(z,px,y,h,-Math.cos(r.a)*S.v*.12+rand(-7,7),-Math.sin(r.a)*S.v*.1,14+rand(0,22),rand(1.5,2.4)+S.heat*1.6,rand(.25,.4)+S.heat*.28)
  }
}
export function tick(t,dt) {
  const live=(list,fn)=>{ for(let n=list.length-1;n>=0;n--) { const q=list[n]; q.age+=dt; if(q.age>q.life||fn(q)===false) list.splice(n,1) } }
  live(puffs,q=>{ q.x+=q.vx*dt; q.y+=q.vy*dt; q.vx*=1-dt*3.5; q.vy*=1-dt*3.5 })
  live(bits,q=>{ q.x+=q.vx*dt; q.y+=q.vy*dt; q.h+=q.vh*dt; q.vh-=230*dt; return q.h>0 })
  live(flames,q=>{ q.x+=(q.vx+Math.sin(t*13+q.seed)*9)*dt; q.y+=q.vy*dt; q.h+=q.vh*dt })
  while(prints.length && t-prints[0].t>5) prints.shift()
}
// Running up: stops beside the player at k = .64.
function arrive(r,k) {
  if(!r.glide) return r.at
  const q=1-(1-Math.min(1,k/.64))**1.45
  return [r.glide[0]+(r.at[0]-r.glide[0])*q,r.glide[1]+(r.at[1]-r.glide[1])*q]
}
const JUMP=.66     // mounting: the jump starts at this k
const landed=(S,on)=>on?ease(Math.max(0,((S?.k||0)-JUMP)/(1-JUMP))):1-(S?.k||0)

// How far to raise name tags and prompts.
export function lift(p,i) {
  const r=p.ride, S=state[i]
  const [,h]=seatAt(rowOf(p.face),0,r.seat)
  return (Math.max(0,-h)+(r.seat?19:4))*(r.ph==='ride'?1:landed(S,r.ph==='on'))
}

// ---- Drawing ----
function drawBody(c,im,row,k,list=null) {
  const flip=flipped(row), r=flip?8-row:row, [cw,ch]=CELL, [ox,oy]=ORIGIN
  c.save()
  if(flip) c.scale(-1,1)
  const smooth=c.imageSmoothingEnabled
  c.imageSmoothingEnabled=false
  const put=(x,y,w,h)=>{
    x=Math.max(-ox,x); y=Math.max(-oy,y); w=Math.min(w,cw-ox-x); h=Math.min(h,ch-oy-y)
    if(w>0&&h>0) c.drawImage(im,(k*cw+ox+x)*UP,(r*ch+oy+y)*UP,w*UP,h*UP,(x-MID)*SCALE,(y-GROUND)*SCALE,w*SCALE,h*SCALE)
  }
  if(list) for(const q of list) put(...q)
  else put(-ox,-oy,cw,ch)
  c.imageSmoothingEnabled=smooth
  c.restore()
}
// Tongues of fire on mane and tail move with the body and stretch backwards at speed.
function tongues(c,row,k,a,heat,fast,t) {
  const flip=flipped(row), roots=FIRE[flip?8-row:row]
  const dx=-Math.cos(a)*fast*1.25, dy=-Math.sin(a)*fast*(row===4?.35:.6)-.75+fast*.3
  const [sx,sy]=k===REAR||k===REAR+1?[-2,-4]:k===LEAP?[1,1]:[0,0]
  for(const [m,[u,w]] of roots.entries()) {
    const x=((flip?MID*2-u-sx:u+sx)-MID)*SCALE, y=(w+sy-GROUND)*SCALE
    // Flickering lengths, thin and bright at the root, red and swinging at the tip.
    const n=Math.round((2+heat*(row===0||row===4?3.5:8))*(.75+.35*Math.sin(t*7+m*2.3)+(m%2)*.2))
    for(let j=n;j>=0;j--) {
      const q=j/(n+.01), sway=Math.sin(t*(10+fast*7)+m*1.9+j*.55)*(.4+q*3.2)
      const size=Math.sin((.22+q*.78)*Math.PI)*(1.3+heat*1.5)+1
      c.fillStyle=FLAME[Math.min(4,Math.floor(q*4.2+(m%3)*.5))]
      c.globalAlpha=1-q*.35
      c.fillRect(Math.round((x+dx*j*1.9+sway*Math.abs(dy)-size/2)*2)/2,Math.round((y+dy*j*1.9+sway*Math.abs(dx)*.6-size/2)*2)/2,size,size)
    }
  }
  c.globalAlpha=1
}
function drawRider(art,c,look,face,pose,x,y,tilt) {
  const R=rider(art,look,face,pose)
  c.save()
  c.translate(Math.round(x*2)/2,Math.round(y*2)/2)
  if(tilt) c.rotate(tilt)
  const smooth=c.imageSmoothingEnabled
  c.imageSmoothingEnabled=false
  c.drawImage(R.im,-24,-R.base/2,48,40)
  c.imageSmoothingEnabled=smooth
  c.restore()
}
const poseOf=(S,t)=>{
  const since=t-S.actAt
  if(S.actKind==='pet' && since<1.3) return 'pet'+(Math.floor(since*5)%2)
  if(t-S.rearAt<.5) return 1            // the rider hugs its neck while it rears
  return S.air?2:S.lean||0
}
// Blanket and reins: under the riders, and from the mouth to the front rider's hands.
function blanket(c,row,k,rein) {
  const r=flipped(row)?8-row:row
  if(r===0) return
  const [x,y]=seatAt(row,k,0), wide=r===4?15:r===2?13:12, d=flipped(row)?-1:1
  const col=rein?'#c8453a':'#6f86b8', dark=rein?'#7e2430':'#3f4f7d'
  const X=Math.round(x-wide/2-(r===4?0:d*2)), Y=Math.round(y-1)
  c.fillStyle=dark; c.fillRect(X-1,Y-1,wide+2,r===4?7:13)
  c.fillStyle=col; c.fillRect(X,Y,wide,r===4?5:11)
  c.fillStyle='#ffe2a0'; c.fillRect(X,Y+(r===4?3:8),wide,1.5)
}
function reins(c,row,k,t) {
  const flip=flipped(row), r=flip?8-row:row
  let [u,w]=BIT[r]
  if(k===REAR||k===REAR+1) { u+=[0,-4,-4.5,-3,0][r]; w+=[-9,-9,-8,-3,0][r] }
  else if(k===LEAP) { u+=[0,2,2.5,2,0][r]; w+=[2,3,3,-1,0][r] }
  const x=((flip?MID*2-u:u)-MID)*SCALE, y=(w-GROUND)*SCALE, [sx,sy]=seatAt(row,k,0), d=flip?-1:1
  const slack=4+Math.sin(t*9)*1.2
  c.lineWidth=1.5; c.lineCap='round'
  const draw=(ax,ay,bx,by)=>{ for(const [col,o] of [['#3b2620',.7],['#c98a4e',0]]) { c.strokeStyle=col; c.beginPath(); c.moveTo(ax,ay+o); c.quadraticCurveTo((ax+bx)/2,(ay+by)/2+slack+o,bx,by+o); c.stroke() } }
  if(r===0) { draw(x-7,y-2,sx-7,sy-3); draw(x+7,y-2,sx+7,sy-3) }
  else if(r===4) { draw(-6,y+3,sx-6,sy-8); draw(6,y+3,sx+6,sy-8) }
  else draw(x-d*2,y,sx+d*7,sy-7)
}
function people(s,i,looks) {
  const list=[{i,seat:0,look:looks[i]}], o=s.players[1-i], q=o?.ride
  if(q && q.seat===1 && q.form===s.players[i].ride.form && o.region===s.players[i].region) list.push({i:1-i,seat:1,look:looks[1-i]})
  return list
}
// At night its fire is a lamp, brighter the faster it runs, and the riders sit in its light.
const shine=(c,x,y,heat,t)=>addLamp(c,x,y-34,58+heat*30+Math.sin(t*11)*3,'#ffb45c')
export function drawRide(art,c,ids,s,driver,pos,t,looks) {
  const p=s.players[driver], r=p.ride, S=state[driver]
  if(!r || r.seat || !S) return
  const im=bake(art,ids,r.form,r.shiny), riders=people(s,driver,looks)
  let [x,y]=r.ph==='ride'?pos[driver]:r.ph==='on'?arrive(r,S.k):r.at
  const g=gait(S,t)
  let face=r.ph==='ride'?p.face:faceOf(r.a), dip=0, alpha=1, flash=0, grow=1
  if(r.ph==='on') {
    if(r.ball) {
      // Too narrow around: it appears from its ball in a burst of fire.
      const k=S.k
      if(k<.2) { ball(c,r.from,[x,y],k/.2,t); alpha=0 }
      else { flash=Math.max(0,1-(k-.2)/.3); grow=ease(Math.min(1,(k-.2)/.2)); ring(c,x,y,(k-.2)/.3) }
    }else alpha=Math.min(1,S.k/.12)
  }
  if(alpha) shine(c,x,y,S.heat||0,t+driver)
  // Its back dips when someone jumps on or off.
  for(const q of riders) {
    const Q=state[q.i]
    if(!Q) continue
    const a=t-Q.land, b=t-Q.leapt
    if(a<.7) dip+=3.4*Math.exp(-6*a)*Math.cos(a*13)
    if(b<.6) dip-=2.2*Math.exp(-6*b)*Math.cos(b*12)
  }
  if(r.ph==='ride' && S.trick==='look' && t-S.trickAt<1.8 && S.v<5) face=(face+(face===0||face>4?1:7))%8
  const row=rowOf(face), R=ROWS[flipped(row)?8-row:row], dir=flipped(row)?-1:1, up=row===0||row===4
  const two=riders.length>1 && state[riders[1].i]?.ph==='ride'
  const wide=up?13:row===2||row===6?27:21
  c.save()
  c.globalAlpha=.3*alpha*(1-Math.min(.5,g.h/40))
  art.oval(x,y+2,wide*(1-g.h/70),up?9:7,'#14202e')
  c.restore()
  if(im && alpha>0) {
    c.save()
    c.globalAlpha*=alpha
    c.translate(Math.round(x*2)/2,Math.round((y+3-g.h)*2)/2)
    c.rotate(up?S.roll:g.pitch*dir)
    c.scale(grow*(1+dip*.006),grow*(1-dip*.011+(g.breathe||0)*.006))
    const k=g.k, order=[...riders].sort((a,b)=>R.far?b.seat-a.seat:a.seat-b.seat)
    const seated=()=>{
      for(const q of order) {
        const Q=state[q.i]
        if(!Q || s.players[q.i].ride?.ph!=='ride') continue
        const [u,v]=passing(Q,t,two,n=>seatAt(row,k,n,two),q.seat), turn=q.seat && Q.actKind==='wave' && t-Q.actAt<1.7 ? 0 : face
        // The rider lags half a beat behind, still up while the horse comes down.
        const lag=S.v>TOP*.46&&!S.air ? Math.sin((S.phase-.42)*6.283)*1.8 : S.air ? -Math.sin(Math.PI*S.air.k)*3 : S.v>8 ? -(k%2)*1.2 : 0
        drawRider(art,c,q.look,turn,poseOf(Q,t),u,v+lag+1-greeting(Q,t),(k===REAR||k===REAR+1)?R.tilt*dir:0)
      }
    }
    if(R.far) {
      // Running towards the camera: the rider is behind its head, so draw the rider first.
      if(row===0) { seated(); drawBody(c,im,row,k) }
      else { drawBody(c,im,row,k); blanket(c,row,k,r.rein); seated(); drawBody(c,im,row,k,R.front(k)) }
      tongues(c,row,k,r.a,S.heat||.2,S.v/TOP,t)
      if(r.rein) reins(c,row,k,t)
    }else {
      drawBody(c,im,row,k)
      tongues(c,row,k,r.a,S.heat||.2,S.v/TOP,t)
      blanket(c,row,k,r.rein)
      if(row===4) { if(r.rein) reins(c,row,k,t); seated() }
      else {
        seated()
        drawBody(c,im,row,k,R.front(k))
        if(r.rein) reins(c,row,k,t)
      }
    }
    if(flash>0) { c.globalCompositeOperation='lighter'; c.globalAlpha=flash; for(let n=0;n<3;n++) drawBody(c,im,row,k) }
    c.restore()
  }
  for(const q of riders) { const Q=state[q.i], P=s.players[q.i].ride; if(Q && P && P.ph!=='ride') hop(art,c,P,Q,q,row,x,y,t) }
  for(const q of riders) if(state[q.i]?.actKind==='pet' && t-state[q.i].actAt<1.6) hearts(c,x+Math.cos(r.a)*18,y-58,t-state[q.i].actAt)
}
function ball(c,a,b,k,t) {
  const x=a[0]+(b[0]-a[0])*k, y=a[1]-14+(b[1]-a[1]+8)*k-Math.sin(Math.PI*k)*18
  c.save(); c.translate(x,y); c.rotate(t*14)
  c.fillStyle='#1f2430'; c.beginPath(); c.arc(0,0,5,0,7); c.fill()
  c.fillStyle='#e2453c'; c.beginPath(); c.arc(0,0,4,Math.PI,0); c.fill()
  c.fillStyle='#fff'; c.beginPath(); c.arc(0,0,4,0,Math.PI); c.fill()
  c.fillStyle='#1f2430'; c.fillRect(-4,-.7,8,1.4)
  c.restore()
}
function ring(c,x,y,k) {
  if(k<0||k>1) return
  c.save(); c.globalAlpha=(1-k)*.9; c.strokeStyle='#ffe58a'; c.lineWidth=4*(1-k)+1
  c.beginPath(); c.ellipse(x,y,10+k*44,4+k*17,0,0,7); c.stroke()
  c.strokeStyle='#ff8a3d'; c.lineWidth=2; c.beginPath(); c.ellipse(x,y,5+k*32,2+k*12,0,0,7); c.stroke(); c.restore()
}
// Mounting: a step, a hand on its back, a swing. Dismounting: a jump to the side with bent knees.
function hop(art,c,P,Q,q,row,x,y,t) {
  const [u,v]=seatAt(row,0,q.seat), seat=[x+u,y+3+v], on=P.ph==='on'
  const K=on?Math.max(0,(Q.k-JUMP)/(1-JUMP)):Q.k, a=on?P.from:seat, b=on?seat:P.to
  if(!a||!b) return
  const e=on?ease(K):K, px=a[0]+(b[0]-a[0])*e, py=a[1]+(b[1]-a[1])*e, arc=Math.sin(Math.PI*K)*(on?21:12)
  const call=on && Q.k<.42 && !q.seat, crouch=on&&Q.k>JUMP-.1&&Q.k<JUMP||!on&&K>.88
  const dir=on&&K<.72 ? faceOf(Math.atan2(y-a[1],x-a[0])) : on ? (8-row)%8 : faceOf(Math.atan2(b[1]-a[1],b[0]-a[0]))
  const [w,h]=crouch?[1.1,.84]:K>0&&K<1?[.95,1.07]:[1,1]
  c.save(); c.globalAlpha=.26; art.oval(on?a[0]+(x-a[0])*e:x+(b[0]-x)*e,on?a[1]+(y-a[1])*e:y+(b[1]-y)*e,7,2.4,'#14202e'); c.restore()
  c.save()
  c.translate(px,py-arc)
  c.scale(w,h)
  art.hero(q.look,0,0,dir,K>0&&K<1?1:null,1)
  c.restore()
  if(call) {
    // A whistle to call it.
    c.save(); c.globalAlpha=Math.min(1,Q.k*8)*(1-Math.max(0,Q.k-.3)/.12); c.fillStyle='#ffe58a'; c.strokeStyle='#4b2b1c'; c.lineWidth=2.5; c.font='bold 12px system-ui'; c.textAlign='center'
    for(const [n,ch] of [[0,'♪'],[1,'♫']]) { const X=a[0]+9+n*9, Y=a[1]-32-Math.sin(t*9+n*2)*2-n*4; c.strokeText(ch,X,Y); c.fillText(ch,X,Y) }
    c.restore()
  }
}

// ---- The one that waits ----
// A borrowed one trots back to its owner by itself; your own watches you and after a while returns
// to its ball in a burst of fire.
export function drawMoor(art,c,ids,M,t,target) {
  const im=bake(art,ids,M.form,M.shiny)
  if(!im) return
  let [x,y]=M.at, face, k=0, pitch=0, h=0, heat=.24, fast=0, a=M.a||0
  const since=t-M.since, petted=t-M.petAt
  if(M.way?.length) {
    let left=since*104
    let [u,v]=M.from
    x=M.way.at(-1)[0]; y=M.way.at(-1)[1]
    for(const [X,Y] of M.way) {
      const d=Math.hypot(X-u,Y-v)
      if(left<d) { x=u+(X-u)*left/d; y=v+(Y-v)*left/d; a=Math.atan2(Y-v,X-u); fast=.45; const q=since*104/46%1; k=Math.floor(q*4); h=k%2?1.6:0; break }
      left-=d; u=X; v=Y
    }
    face=fast?faceOf(a):6
  }else face=target?faceOf(Math.atan2(target[1]-y,target[0]-x)):M.look
  let alpha=1, flash=0, grow=1
  if(M.gone!=null) { const q=(t-M.gone)/.8; if(q>=1) return; flash=Math.min(1,q*2.4); grow=1-ease(Math.max(0,q-.25)/.75); ring(c,x,y,q) }
  if(M.gone==null) shine(c,x,y,0,t+x)
  if(petted<1.6) { pitch=-Math.sin(petted*7)*.06; heat=.6 }
  else if(!fast) { const q=(t+M.at[0])%7; if(q<.8) { pitch=-Math.sin(q/.8*Math.PI)*.08; heat=.5 } else if(q>4&&q<4.6) k=Math.floor(q*7)%2 }
  const row=rowOf(face), dir=flipped(row)?-1:1, up=row===0||row===4
  c.save(); c.globalAlpha=.3*grow; art.oval(x,y+2,(up?13:row===2||row===6?27:21)*grow,up?9:7,'#14202e'); c.restore()
  c.save()
  c.globalAlpha*=alpha
  c.translate(Math.round(x*2)/2,Math.round((y+3-h)*2)/2)
  c.rotate(up?0:pitch*dir)
  c.scale(grow,grow*(1+Math.sin(t*2.1)*.006))
  drawBody(c,im,row,k)
  tongues(c,row,k,a,heat,fast,t)
  blanket(c,row,k,M.rein)
  if(flash>0) { c.globalCompositeOperation='lighter'; c.globalAlpha=flash; for(let n=0;n<3;n++) drawBody(c,im,row,k) }
  c.restore()
  if(petted<1.6) hearts(c,x+4,y-56,petted)
}
// The one waiting beside the teacher (story spot farm_steed, called by life.js).
export function drawTeacher(art,c,ids,form,u,v,t) {
  drawMoor(art,c,ids,{at:[u,v],a:0,look:6,form,rein:1,since:0,petAt:-9},t,null)
}

// ---- On the ground ----
export function drawGround(c,z,view,t) {
  c.save()
  for(const q of prints) if(q.z===z && q.x>view.x-9&&q.x<view.x+view.w+9&&q.y>view.y-9&&q.y<view.y+view.h+9) {
    c.globalAlpha=.34*Math.min(1,(5-(t-q.t))/2.5); c.fillStyle=q.col
    c.beginPath(); c.ellipse(q.x,q.y,2.6,1.7,q.a,0,7); c.fill()
  }
  c.restore()
}
export function drawAir(c,z,t) {
  c.save()
  for(const q of puffs) if(q.z===z) {
    // A small cloud of square pieces, spreading and fading.
    const k=q.age/q.life, R=q.size*(1+k*1.7)
    c.globalAlpha=(1-k)**1.3*.72
    for(let n=0;n<4;n++) { const a=q.seed+n*1.7, d=R*.55, s=R*(1.15-n*.12); c.fillStyle=q.col[n<2?1:0]; c.fillRect(Math.round((q.x+Math.cos(a)*d-s/2)*2)/2,Math.round((q.y+Math.sin(a)*d*.6-k*5-s/2)*2)/2,s,s) }
  }
  for(const q of bits) if(q.z===z) { c.globalAlpha=Math.min(1,(1-q.age/q.life)*2); c.fillStyle=q.col; c.fillRect(Math.round((q.x-q.size/2)*2)/2,Math.round((q.y-q.h*.5)*2)/2,q.size,q.size) }
  for(const q of flames) if(q.z===z) {
    const k=q.age/q.life, s=q.size*(1-k*.75)
    c.globalAlpha=(1-k)**.6*.95; c.fillStyle=FLAME[Math.min(4,Math.floor(k*4.4))]
    c.fillRect(Math.round((q.x-s/2)*2)/2,Math.round((q.y-q.h-s/2)*2)/2,s,s)
  }
  c.restore()
}
// Where round the rider the arrow lies: towards the goal, or a little aside when somebody stands just
// there (bodies: feet and half the width). It stays on a side for as long as that is free, so that it does not jump about.
const sides=[0,0]
export function arrowSide(i,a,x,y,bodies) {
  const free=off=>{ const u=x+Math.cos(a+off)*56, v=y-24+Math.sin(a+off)*52
    return bodies.every(([p,q,r=26])=>Math.abs(p-u)>r || v<q-54 || v>q+12) }
  if(free(0)) sides[i]=0
  else if(!sides[i] || !free(sides[i])) sides[i]=[.6,-.6,.9,-.9,1.2,-1.2,1.5,-1.5].find(free) ?? 0
  return a+sides[i]
}
// The riding lesson: two flags, the next one waving, arrows at your feet.
export function lesson(art,c,index,s,region,me,pos,view,t) {
  const L=index.mounts?.lesson
  if(!L || L.z!==region) return []
  // Each sees their own course; whoever is not riding sees the friend's. A shared picture shows both:
  // the flags wave for the one who is further behind, and either has an arrow.
  const learns=p=>p.region===region && p.ride?.lent>0 && p.ride.lent<4
  const all=s.players.filter(learns), riders=joinedPicture() ? all : all.includes(s.players[me]) ? [s.players[me]] : all.slice(0,1)
  const step=Math.min(...riders.map(p=>p.ride.lent))
  if(!riders.length) return []
  return L.flags.map(([x,y],n)=>[y,()=>{
    const next=step===n+1, done=step>n+1, wave=t*(next?7:3)+n
    c.save()
    if(next) { c.globalAlpha=.5+Math.sin(t*5)*.2; c.strokeStyle='#ffe58a'; c.lineWidth=2; c.beginPath(); c.ellipse(x,y+2,17+Math.sin(t*5)*3,7,0,0,7); c.stroke(); c.globalAlpha=1 }
    art.oval(x,y+2,6,2.4,'#14263455')
    art.rect(x-2,y-46,4,48,'#4b3324'); art.rect(x-1,y-45,2,46,'#d5a56d'); art.rect(x-3,y-49,6,4,'#ffd65a')
    for(let j=0;j<20;j+=2) { const o=Math.sin(wave-j*.32)*(j*.13), h=15-j*.45; art.rect(x+2+j,y-44+o,2,h,done?'#3f7fd0':'#d8453a'); art.rect(x+2+j,y-44+o+h*.4,2,h*.22,'#fff2d0') }
    if(done) { c.strokeStyle='#fff'; c.lineWidth=2; c.beginPath(); c.moveTo(x-5,y-58); c.lineTo(x-1,y-54); c.lineTo(x+7,y-64); c.stroke() }
    c.restore()
  }]).concat(riders.map(who=>[1e6,()=>{
    const i=s.players.indexOf(who), lent=who.ride.lent, end=lent<3?L.flags[lent-1]:L.home, [x,y]=pos[i], d=Math.hypot(end[0]-x,end[1]-y)
    // Over the low rail and through the gap: never into the stone wall between.
    const goal=lent===1 && x>L.wall ? L.over : lent===2 && x<L.wall ? L.round : end
    if(who.ride.ph!=='ride' || d<70) return
    const a=Math.atan2(goal[1]-y,goal[0]-x), k=Math.sin(t*6)*4
    const q=arrowSide(i,a,x,y,[...pos.map((p,n)=>p && [...p.slice(0,2),s.players[n]?.ride?48:26]).filter((p,n)=>p && n!==i && s.players[n]?.region===region),
      ...(s.scene.trip?.spots||[]).filter(o=>!o.roadMoving).map(o=>[o.x*24+12,o.y*24+12])])
    // Round horse and rider together, so that it never lies on a face.
    c.save(); c.translate(x+Math.cos(q)*(56+k),y-24+Math.sin(q)*(52+k)); c.rotate(Math.atan2(Math.sin(a)*.72,Math.cos(a)))
    c.fillStyle='#3a2418'; c.beginPath(); c.moveTo(13,0); c.lineTo(-7,-10); c.lineTo(-3,0); c.lineTo(-7,10); c.fill()
    c.fillStyle='#ffd65a'; c.beginPath(); c.moveTo(10,0); c.lineTo(-4,-7); c.lineTo(-1,0); c.lineTo(-4,7); c.fill(); c.restore()
  }]))
}

// ---- Sound ----
// Each seat page plays its own, together with mounts.sounds.
const heard=[null,null]
export function sounds(p,me,beep,now,couch) {
  const r=p.ride, S=state[me], mine=r && isLand(r.form)
  const H=heard[me]||(heard[me]={ph:'',rear:0,hop:0,act:0,hit:0,beat:0,moor:false,pet:0})
  const moor=p.moor && isLand(p.moor.form)
  if(moor) { if(H.moor && p.moor.pet!==H.pet) beep('neigh',{soft:true}); H.pet=p.moor.pet }
  H.moor=moor
  if(!mine) { H.ph=''; return }
  if(r.ph!==H.ph) {
    if(r.ph==='on') { if(!r.seat) beep('whistle',{}); H.jump=now+.9; H.beat=-1 }
    if(r.ph==='off') beep('mountUp',{off:true})
    if(!H.ph) { H.rear=r.rear||0; H.hop=r.jumps||0; H.hit=r.hit||0; H.act=r.act?.[0]||0 }
    H.ph=r.ph
  }
  if(H.jump && now>H.jump) { H.jump=0; beep('mountUp',{}) }
  if(r.act && r.act[0]!==H.act) { H.act=r.act[0]; if(r.act[1]==='pet') beep('neigh',{soft:true}) }
  if(r.seat && couch) return          // in couch play the front seat's hoofbeats are enough
  const surface={wood:'wood',dust:'road',soil:'road',wet:'wet',snow:'soft',sand:'soft'}
  if((r.rear||0)!==H.rear) { H.rear=r.rear||0; beep('neigh',{}) }
  if((r.jumps||0)!==H.hop) { H.hop=r.jumps||0; beep('jump',{}); H.thud=now+(r.hop?.[5]||.4) }
  if(H.thud && now>H.thud) { H.thud=0; beep('hoof',{volume:1,heavy:true}) }
  if((r.hit||0)!==H.hit) { H.hit=r.hit||0; beep('bump',{}) }
  if(!S || r.seat || S.v<8 || S.air) return
  const n=Math.floor(S.phase*4)
  if(n!==H.beat) {
    const gallop=S.v>TOP*.46
    // Two beats for the trot, three and a rest for the gallop.
    if(gallop ? n%4!==2 : n%2) beep('hoof',{volume:.35+S.v/TOP*.55,ground:surface[S.kindNow]||'grass',accent:gallop&&n%4===1})
    H.beat=n
  }
}
