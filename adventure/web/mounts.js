// Riding: mounts, riders, splashes and wakes, rapids and whirlpools, bridge arches, flotsam,
// shadows in the water. Server state is described in mounts.py (p.ride, p.moor, scene.trip.mount),
// static data in index.mounts (seas.py). step runs once per frame (world.frame) and cameras only
// draw; all animation uses the local clock.
import { tr } from './i18n.js'
import * as steeds from './steeds.js'
import { tinted, drawRim, DEEP } from './moon_rim.js'
const TILE=24
const SCALE=1.5            // mounts are drawn at 1.5x: Scale3x first, then halved, which keeps pixel edges clean
const UP=3

// One row per direction in the sheet: 0 S, 1 SE, 2 E, 3 NE, 4 N; 5-7 mirror 3-1, seats included.
// seats: front and back seat in sheet pixels; duo: their offsets with two riders; front: the part
// of the body drawn over the riders; far: the back seat is further away and drawn first; wade: the
// row of the waterline; cell: the frame size that all these numbers refer to.
const POSE={
  lapras:{cell:[48,56],wade:34,mid:24,shift:[[0,0],[-1,-1],[0,0],[0,1]],bow:[27,15],rows:[
    {seats:[[23.5,12],[23.5,9]],duo:[[4.5,1],[-6,-1]],front:[[0,0,48,56]],far:true},
    {seats:[[15,22],[8,20]],front:[[19,0,29,17],[22,17,26,24]],far:true},
    {seats:[[18.5,24],[10.5,25]],front:[[24,14,24,26]]},
    {seats:[[21,26],[14,29]],front:[]},
    {seats:[[23.5,25],[23.5,31]],duo:[[-3,-1],[3,0]],front:[]}]},
  gyarados:{cell:[88,128],wade:55,mid:44,shift:null,bow:[34,17],rows:[
    {seats:[[[44,23],[44,28],[44,20]],[[37,31],[37,36],[37,28]]],duo:[[5,5],[-1,0]],front:[[0,0,88,128]],far:true},
    {seats:[[[42,28],[50,34],[39,25]],[[33,38],[34,35],[32,45]]],front:[[[50,0,38,60]],[[57,0,31,64]],[[48,0,40,56]]],far:true},
    {seats:[[[44,26],[52,28],[40,23]],[[27,39],[29,37],[27,48]]],front:[[[52,0,36,60]],[[60,0,28,60]],[[49,0,39,60]]]},
    {seats:[[[46,30],[54,32],[43,30]],[[32,44],[34,42],[31,51]]],front:[]},
    {seats:[[[44.5,36],[44.5,37],[44.5,36]],[[44.5,48],[44.5,49],[44.5,48]]],front:[]}]},
}
// A form this page does not know yet is not drawn itself, but its riders sit and the picture goes on.
const poseFor=form=>POSE[form]||POSE.lapras
export const isMount=form=>!!POSE[form]||steeds.isLand(form)
export const onLand=p=>!!p?.ride && steeds.isLand(p.ride.form)
const frameOf=k=>k===3?2:k===1?1:0
// Seat position in sheet pixels, including this frame's bob: row 0-7, frame k, seat n, two riders
// or one.
export function seatAt(form,row,k,n,two=false) {
  const P=poseFor(form), flip=row>4, r=P.rows[flip?8-row:row]
  let [x,y]=form==='gyarados' ? (r.seats[n]||r.seats[0])[frameOf(k)] : r.seats[n]||r.seats[0]
  if(P.shift) { x+=P.shift[k][0]; y+=P.shift[k][1] }
  if(two && r.duo?.[n]) { x+=r.duo[n][0]; y+=r.duo[n][1] }
  return [flip?P.mid*2-x:x,y]
}
function fronts(form,row,k) {
  const P=poseFor(form), flip=row>4, r=P.rows[flip?8-row:row]
  let list=r.front
  if(list.length && Array.isArray(list[0][0])) list=list[frameOf(k)]
  return flip ? list.map(([x,y,w,h])=>[P.mid*2-x-w,y,w,h]) : list
}

// ---- Scaling ----
const sheets=new Map(), asked=new Set()
// Scale3x keeps diagonals as diagonals, without blocks or the blur of smooth scaling.
export function scale3x(src,w,h) {
  const out=new Uint32Array(w*3*h*3)
  const at=(x,y)=>x<0||y<0||x>=w||y>=h ? 0 : src[y*w+x]
  for(let y=0;y<h;y++) for(let x=0;x<w;x++) {
    const E=at(x,y), A=at(x-1,y-1), B=at(x,y-1), C=at(x+1,y-1), D=at(x-1,y), F=at(x+1,y), G=at(x-1,y+1), H=at(x,y+1), I=at(x+1,y+1)
    let q=[E,E,E,E,E,E,E,E,E]
    if(B!==H && D!==F) q=[
      D===B?D:E, (D===B&&E!==C)||(B===F&&E!==A)?B:E, B===F?F:E,
      (D===B&&E!==G)||(D===H&&E!==A)?D:E, E, (B===F&&E!==I)||(H===F&&E!==C)?F:E,
      D===H?D:E, (D===H&&E!==I)||(H===F&&E!==G)?H:E, H===F?F:E]
    for(let j=0;j<3;j++) for(let i=0;i<3;i++) out[(y*3+j)*w*3+x*3+i]=q[j*3+i]
  }
  return out
}
export function scale2x(src,w,h) {
  const out=new Uint32Array(w*2*h*2)
  const at=(x,y)=>x<0||y<0||x>=w||y>=h ? 0 : src[y*w+x]
  for(let y=0;y<h;y++) for(let x=0;x<w;x++) {
    const E=at(x,y), B=at(x,y-1), D=at(x-1,y), F=at(x+1,y), H=at(x,y+1), n=y*2*w*2+x*2, cross=B!==H&&D!==F
    out[n]=cross&&D===B?D:E; out[n+1]=cross&&B===F?F:E; out[n+w*2]=cross&&D===H?D:E; out[n+w*2+1]=cross&&H===F?F:E
  }
  return out
}
// A stand-in (sprites not installed) has smaller frames. Enlarge them to about the size of the mount
// and set them into its cells, so that the seats and the waterline fit.
function fitCells(im,[w,h],{cell:[cw,ch],mid,wade}) {
  const a=document.createElement('canvas'), n=4, zoom=Math.max(1,Math.floor(cw/w))
  a.width=cw*n; a.height=ch*8
  const g=a.getContext('2d')
  g.imageSmoothingEnabled=false
  for(let r=0;r<8;r++) for(let k=0;k<n;k++)
    g.drawImage(im,k*w,r*h,w,h,Math.round(k*cw+mid-im.bounds.mid*zoom),r*ch+wade+8-im.bounds.bottom*zoom,w*zoom,h*zoom)
  return a
}
function mountSheet(art,ids,form,shiny) {
  const key=form+(shiny?'*':''), had=sheets.get(key)
  if(had) return had
  if(!ids[form]) return null
  const id=ids[form]+'Walk'
  let im=art.imgs[id]
  if(!im?.bounds) {
    if(!asked.has(form)) { asked.add(form); art.loadWild([form]).catch(()=>asked.delete(form)) }
    return null
  }
  const size=art.sheets[id], [w,h]=poseFor(form).cell
  if(size[0]!==w||size[1]!==h) im=fitCells(im,size,poseFor(form))
  const W=im.width, H=im.height
  const a=document.createElement('canvas'); a.width=W; a.height=H
  const g=a.getContext('2d',{willReadFrequently:true})
  if(shiny) g.filter='hue-rotate(110deg) saturate(1.45)'
  g.drawImage(im,0,0)
  const px=new Uint32Array(g.getImageData(0,0,W,H).data.buffer)
  const b=document.createElement('canvas'); b.width=W*UP; b.height=H*UP
  const o=b.getContext('2d'), big=o.createImageData(W*UP,H*UP)
  new Uint32Array(big.data.buffer).set(scale3x(px,W,H))
  o.putImageData(big,0,0)
  const sheet={im:b,w,h}
  sheets.set(key,sheet)
  return sheet
}

// ---- Riders ----
// A walking character pasted on a mount would stand. Replace the legs by straddling ones, lean the
// body with the speed, put the hands in front, and bake the result.
const riders=new Map(), INK='#2a2537'
const DIRECTION=[3,2,2,2,1,0,0,0]
// pose: 0 sitting, 1 leaning forward, 2 low, -1 leaning back, 'pet0'/'pet1'
export function rider(art,look,face,pose) {
  const dir=DIRECTION[face], key=JSON.stringify(look)+dir+'/'+pose
  const had=riders.get(key)
  if(had) return had
  const W=96, H=80, base=66               // 1.5 canvas pixels per pixel, room for a wing on both sides; base is the seat line
  const raw=document.createElement('canvas'); raw.width=W; raw.height=H
  // Hands hold the mount, so sword and shield go on the back.
  art.previewTrainer(raw,art.stowed(look),null,face,2)
  const feet=H-4, cut=feet-8              // the feet, and the waistband (row 28 of 32)
  const {skin,shirt,pants}=art.wearColors(look)
  const out=document.createElement('canvas'); out.width=W; out.height=H
  const g=out.getContext('2d')
  g.imageSmoothingEnabled=false
  const side=dir===0?1:dir===2?-1:0
  const lean=pose===1?1:pose===2?2:pose===-1?-1:String(pose).startsWith('pet')?3:0
  const box=(x,y,w,h,col)=>{ g.fillStyle=col; g.fillRect(x,y,w,h) }
  const c=W/2
  if(!side && dir===1) {
    // From behind: legs to both sides, below the body.
    for(const s of [-1,1]) { box(c+s*13-5,base-5,10,11,INK); box(c+s*13-3,base-3,6,6,pants); box(c+s*13-3,base+2,6,2,'#4a3a35') }
  }
  // Shift the body row by row, more towards the top, which bends it instead of moving it.
  const top=feet-64, rows=cut-top      // all 32 rows, or tall hats lose their tips
  for(let y=0;y<rows;y+=2) {
    const up=(rows-y)/rows
    const dx=side ? Math.round(side*lean*up*3.2/2)*2 : 0
    const dy=side ? (lean>0?Math.round(lean*up*1.5/2)*2:0) : lean>0 ? (dir===1?-2*Math.round(up):Math.round(lean*up)*2) : lean<0 ? -2*Math.round(up) : 0
    // In front and back views repeat a few rows where the body rises, so no gap opens.
    const tall=!side && dy<0 ? Math.min(4,rows-y) : 2
    g.drawImage(raw,0,top+y,W,tall,dx,base-rows+y+dy,W,tall)
  }
  if(side) {
    // From the side: thigh forward, lower leg down along the mount.
    const s=side, X=x=>s>0?c+x:c-x
    const b=(x,y,w,h,col)=>box(s>0?X(x):X(x)-w,y,w,h,col)
    b(-7,base-6,18,9,INK); b(5,base-2,8,14,INK); b(5,base+9,11,5,INK)
    b(-5,base-4,14,5,pants); b(7,base-2,4,11,pants); b(7,base+10,7,2,'#4a3a35')
    // Hands: in front, or stretched forward to pat.
    const pet=String(pose).startsWith('pet')
    const low=pet?(pose==='pet1'?6:2):0, far=pet?6:0, m=lean*2
    b(3+m,base-17+low,11+far,6,INK); b(4+m,base-15+low,7+far,2,shirt); b(10+m+far,base-15+low,3,3,skin)
  }
  const made={im:out,base,h:rows/2}
  riders.set(key,made)
  if(riders.size>160) riders.delete(riders.keys().next().value)
  return made
}

// ---- Animation state per seat ----
const state=[null,null], wakes=[[],[]], drops=[], moors=[null,null], hits=[0,0]
const rowOf=face=>(8-face)%8
export const riding=p=>!!(p?.ride)
export const ease=k=>k*k*(3-2*k)
function flowAt(index,z,x,y) {
  const u=x/TILE, v=y/TILE
  for(const [a,b,w,h,dx,dy] of index.mounts?.rapids[z]||[]) if(u>=a&&u<a+w&&v>=b&&v<b+h) return [dx,dy]
  return (index.mounts?.whirls[z]||[]).some(([a,b,r])=>Math.hypot(u-a,v-b)<r) ? [0,0] : null
}
// While riding, the lead partner is in its ball; human companions wait on the shore and rejoin
// afterwards.
export function leftBehind(i,p,companions) {
  const e=companions.get('escort'+i)
  // On land companions run along and only the lead partner is put away.
  if(onLand(p)) { companions.delete('f'+i); return false }
  if(p.ride) {
    companions.delete('f'+i)
    if(e) { if(e.shore===undefined) { e.shore=p.region; e.moving=false } else if(e.shore!==p.region) companions.delete('escort'+i) }
    return true
  }
  if(e?.shore!==undefined) { if(e.shore!==p.region || Math.hypot(e.pos[0]-p.pos[0],e.pos[1]-p.pos[1])>140) companions.delete('escort'+i); else delete e.shore }
  return false
}
// When the lead partner itself waits at the shore, do not draw it a second time as a follower.
export const hidesFollower=(i,p)=>!!p.ride || !!p.moor && p.moor.form===p.lead
const wet=(rows,x,y)=>{ const k=rows?.[Math.floor(y/TILE)]?.[Math.floor(x/TILE)]; return k==='~'||k==='+' }
function drop(z,x,y,vx,vy,life,size=1.6,col='#e9fbff') {
  if(drops.length<220) drops.push({z,x,y,vx,vy,h:0,vh:Math.abs(vy),life,age:0,size,col})
}
function splash(z,x,y,n,power=1) {
  for(let k=0;k<n;k++) {
    const a=k/n*6.283+Math.random()*.5, v=(18+Math.random()*26)*power
    drop(z,x+Math.cos(a)*13,y+Math.sin(a)*5,Math.cos(a)*v,46*power+Math.random()*34,.55+Math.random()*.25,1.2+Math.random()*1.6)
  }
}
// Once per frame. who = [{ p, s }] by seat; placed holds interpolated positions; cue(name, options)
// plays a sound.
export function step(t,dt,who,placed,index,rowsOf) {
  steeds.tick(t,dt)
  who.forEach((q,i)=>{
    const p=q?.p, r=p?.ride
    const moor=p?.moor
    if(moor && p.region===moor.z) {
      if(!moors[i] || moors[i].gone!=null || Math.hypot(moors[i].at[0]-moor.at[0],moors[i].at[1]-moor.at[1])>4) moors[i]={...moor,since:t,pet:moor.pet,petAt:-9}
      if(moor.pet!==moors[i].pet) { moors[i].pet=moor.pet; moors[i].petAt=t; }
    } else if(moors[i] && moors[i].gone==null) {
      // Waited long enough or mounted again: when mounted, remove it at once; otherwise it sinks
      // and swims off.
      if(r || !p || p.region!==moors[i].z) moors[i]=null
      else moors[i].gone=t
    } else if(moors[i] && t-moors[i].gone>1.6) moors[i]=null
    if(!r || !steeds.isLand(r.form) || p.region<0) steeds.dropSteed(i)
    if(!r || p.region<0) { state[i]=null; wakes[i].length=0; return }
    if(steeds.isLand(r.form)) {
      state[i]=null; wakes[i].length=0
      return steeds.step(i,p,t,dt,placed[i],rowsOf(p.region),index.looks?.[p.region],q.s?.scene?.trip?.sky)
    }
    let q0=state[i]
    if(!q0 || q0.form!==r.form || q0.z!==p.region) {
      const kept=q0 && q0.form===r.form
      q0=state[i]={form:r.form,z:p.region,ph:r.ph,t0:t,phase:kept?q0.phase:0,v:r.v,land:-9,act:r.act?.[0]||0,actAt:-9,actKind:'',hit:r.hit||0,hitAt:-9,humAt:t+4+Math.random()*4,
        swimAt:0,look:0,still:t,lean:kept?q0.lean:0,wakeAt:0}
      wakes[i].length=0
    }
    const S=q0, driver=!r.seat
    if(S.seat!==r.seat) {
      // Changing places: the counters came over with the seat and are no news.
      if(S.seat!==undefined) { S.swapAt=t; S.act=r.act?.[0]||0; S.hit=r.hit||0 }
      S.seat=r.seat
    }
    if(S.ph!==r.ph) {
      if(r.ph==='ride') { S.land=t; if(driver) { splash(p.region,r.at[0],r.at[1]+4,9,.8) } }
      if(r.ph==='off') { S.t0=t; S.leapt=t }
      S.ph=r.ph
    }
    const len=r.ph==='on'?1.15:.6
    if(r.ph!=='ride') {
      // Follow the local clock and realign only when far from the server's progress.
      let k=(t-S.t0)/len
      if(Math.abs(k-r.k)>.18) { S.t0=t-r.k*len; k=r.k }
      S.k=Math.max(0,Math.min(1,k))
      if(r.ph==='on' && driver && r.swim && S.k<.45 && Math.random()<dt*26) drop(p.region,r.at[0]+(Math.random()-.5)*44,r.at[1]+4,0,30+Math.random()*24,.4,1.4)
    }
    // Acceleration decides whether the rider leans forward or back.
    const was=S.v
    S.v+=(r.v-S.v)*Math.min(1,dt*9)
    const push=dt>0?(S.v-was)/dt:0
    const top=r.form==='gyarados'?208:122
    const want=push<-55&&S.v>14 ? -1 : S.v>top*.72 ? 2 : S.v>top*.26||push>60 ? 1 : 0
    if(want!==S.want) { S.want=want; S.wantAt=t }
    if(t-S.wantAt>(want<0?.05:.12)) S.lean=want
    if(S.v>8) S.still=t
    // Paddling: faster with speed, slow treading when still.
    const beat=r.form==='gyarados' ? 1.5+S.v/26 : 1.3+S.v/24
    S.phase+=dt*beat
    if(r.act && r.act[0]!==S.act) {
      S.act=r.act[0]; S.actAt=t; S.actKind=r.act[1]
    }
    if((r.hit||0)!==S.hit) { S.hit=r.hit||0; S.hitAt=t; if(driver) { splash(p.region,r.at[0],r.at[1]+4,8,.8) } }
    if(!driver) return
    const [x,y]=placed[i], z=p.region
    const speed=S.v
    if(r.ph==='ride') {
      const a=r.a, fast=speed/top
      if(r.form==='lapras' && t>S.humAt) { S.humAt=t+11+Math.random()*10; if(speed>10) S.noteAt=t }
      // Wake: two diverging white lines while moving, rings when still.
      if(t-S.wakeAt>(speed>10?.055:.9)) {
        S.wakeAt=t
        wakes[i].push({x:x-Math.cos(a)*(speed>10?16:0),y:y+4-Math.sin(a)*(speed>10?7:0),a,v:speed,t,big:r.form==='gyarados'?1.45:1})
        if(wakes[i].length>46) wakes[i].shift()
      }
      const big=r.form==='gyarados'
      if(speed>(big?90:80) && Math.random()<dt*(big?46:14)*fast) {
        const s=Math.random()<.5?-1:1, reach=big?30:26
        drop(z,x+Math.cos(a)*reach*.7-Math.sin(a)*s*12,y+4+Math.sin(a)*reach*.35+Math.cos(a)*s*5,
          Math.cos(a)*speed*.25-Math.sin(a)*s*(big?58:34),(big?56:36)+Math.random()*30,.4+Math.random()*.2,big?2.2:1.5)
      }
      const here=flowAt(index,z,x,y)
      if(here && Math.random()<dt*26) drop(z,x+(Math.random()-.5)*50,y+2,here[0]*50,44+Math.random()*34,.4,2)
    }
  })
  for(let n=drops.length-1;n>=0;n--) {
    const d=drops[n]
    d.age+=dt
    if(d.age>d.life) { drops.splice(n,1); continue }
    d.x+=d.vx*dt; d.h+=d.vh*dt; d.vh-=190*dt
    if(d.h<0) { drops.splice(n,1); wakesRing(d) }
  }
  for(let n=rings.length-1;n>=0;n--) if((rings[n].age+=dt)>.5) rings.splice(n,1)
  for(const list of wakes) while(list.length && t-list[0].t>1.9) list.shift()
}
const rings=[]
function wakesRing(d) { if(rings.length<60) rings.push({z:d.z,x:d.x,y:d.y,age:0}) }
export function resetMounts() { state.fill(null); moors.fill(null); wakes.forEach(w=>w.length=0); drops.length=0; rings.length=0; steeds.resetSteeds() }

// How far to raise name tags and prompts.
export function lift(p,i) {
  const r=p.ride
  if(!r) return 0
  if(steeds.isLand(r.form)) return steeds.lift(p,i)
  const [,h]=seatOffset(r.form,rowOf(p.face),0,r.seat,false)
  const k=r.ph==='ride'?1:r.ph==='on'?Math.max(0,((state[i]?.k||0)-.52)/.48):1-(state[i]?.k||0)
  return (Math.max(0,-h)+(r.seat?12:0))*k
}
// Where the feet of rider i would be if it stood: its drawn body in this frame, for what it holds. at: the mount.
export function riderFeet(p,i,at,t) {
  const f=state[i]?.feet
  return p.ride.ph==='ride' && f?.[2]===t ? [f[0],f[1]] : [at[0],at[1]-lift(p,i)+4]
}
// On which side the name of a rider goes when two share a mount: that of their seat, -1 left. In line
// with each other (going up or down) the first one is on the left.
export function tagSide(players,i,t) {
  const x=n=>state[n]?.feet?.[2]===t && players[n]?.ride?.ph==='ride' ? state[n].feet[0] : 0
  const d=x(0) && x(1) ? x(i)-x(1-i) : 0
  return Math.abs(d)>2 ? Math.sign(d) : i ? 1 : -1
}
function seatOffset(form,row,k,n,two) {
  const P=poseFor(form), [x,y]=seatAt(form,row,k,n,two)
  return [(x-P.mid)*SCALE,(y-P.wade)*SCALE+4]
}

// Draw a mount in the water: dim and faint below the surface, foam along the waterline. dip is how
// far it sinks in world pixels.
function drawBody(art,c,ids,form,shiny,face,k,x,y,dip,alpha=1,only=null) {
  const sheet=mountSheet(art,ids,form,shiny)
  if(!sheet) return
  const P=poseFor(form), row=rowOf(face), {im,w,h}=sheet
  const left=Math.round((x-P.mid*SCALE)*2)/2, line=Math.round((y+4)*2)/2      // line: the water surface on screen
  const above=Math.max(0,P.wade-dip/SCALE)                                    // rows above the surface
  const paint=(sx,sy,sw,sh,a)=>{
    if(sw<=0||sh<=0) return
    c.globalAlpha=a
    c.drawImage(im,(k*w+sx)*UP,(row*h+sy)*UP,sw*UP,sh*UP,left+sx*SCALE,line-above*SCALE+sy*SCALE,sw*SCALE,sh*SCALE)
  }
  c.save()
  const smooth=c.imageSmoothingEnabled
  c.imageSmoothingEnabled=false
  const base=c.globalAlpha*alpha
  if(only) for(const [sx,sy,sw,sh] of only) paint(Math.max(0,sx),sy,Math.min(w,sx+sw)-Math.max(0,sx),Math.min(sh,above-sy),base)
  else {
    paint(0,above,w,Math.min(h-above,(P.wade-above)+16),base*.34)
    paint(0,0,w,above,base)
  }
  c.imageSmoothingEnabled=smooth
  c.restore()
}
// Rings and shadows only on water, never on the beach.
let land=null
function onWater(c,x,y,w=84,h=30) {
  if(!land) return
  const l=Math.floor((x-w)/TILE), r=Math.floor((x+w)/TILE), u=Math.floor((y-h)/TILE), d=Math.floor((y+h)/TILE)
  let all=true
  for(let j=u;j<=d&&all;j++) for(let i=l;i<=r;i++) if(!wet(land,i*TILE+1,j*TILE+1)) { all=false; break }
  if(all) return
  c.beginPath()
  for(let j=u;j<=d;j++) for(let i=l;i<=r;i++) if(wet(land,i*TILE+1,j*TILE+1)) c.rect(i*TILE,j*TILE,TILE,TILE)
  c.clip()
}
function waterline(c,x,y,form,face,t,speed,alpha=1) {
  const [rx]=poseFor(form).bow, side=[1.05,.95,1.1,.95,1.05,.95,1.1,.95][face]
  c.save()
  onWater(c,x,y)
  c.lineWidth=1
  for(let k=0;k<2;k++) {
    const grow=Math.sin(t*2.2+k*2)*1.2
    c.globalAlpha=alpha*(k?.35:.75)
    c.strokeStyle=k?'#bfeaff':'#f2fdff'
    c.beginPath()
    c.ellipse(x,y+5+k,(rx*side+grow+k*4),7+k*2.4+grow*.3,0,k?0:.12,k?6.283:3.02)
    c.stroke()
  }
  c.restore()
}
function drawRider(art,c,look,face,pose,x,y) {
  const R=rider(art,look,face,pose)
  const smooth=c.imageSmoothingEnabled
  c.imageSmoothingEnabled=false
  c.drawImage(R.im,Math.round((x-24)*2)/2,Math.round((y-R.base/2)*2)/2,48,40)
  c.imageSmoothingEnabled=smooth
}
// Riders of one mount, [{ i, look, seat }], front seat first.
function party(s,i,looks) {
  const r=s.players[i].ride, list=[{i,seat:0,look:looks[i]}]
  const o=s.players[1-i], q=o?.ride
  if(q && q.seat===1 && q.form===r.form && o.region===s.players[i].region) list.push({i:1-i,seat:1,look:looks[1-i]})
  return list
}
// Whoever says hello bounces in the saddle: how many pixels up.
export const greeting=(S,t)=>S.actKind==='wave' && t-S.actAt<1.7 ? Math.abs(Math.sin((t-S.actAt)*7.4))*4 : 0
const poseOf=(S,t)=>{
  const since=t-S.actAt
  if(S.actKind==='pet' && since<1.3) return 'pet'+(Math.floor(since*5)%2)
  return S.lean||0
}
// One mount with its riders. driver is the seat number in front.
export function drawRide(art,c,ids,s,driver,pos,t,looks) {
  if(onLand(s.players[driver])) return steeds.drawRide(art,c,ids,s,driver,pos,t,looks)
  const p=s.players[driver], r=p.ride, S=state[driver]
  if(!r || r.seat || !S) return
  const form=r.form, at=r.ph!=='ride'&&r.at||pos[driver]
  let [x,y]=at
  const moving=S.v>8, k=Math.floor(S.phase)%4
  // Bobbing: slow waves, a dip when someone jumps on or off, a shake after a hit or a fright.
  let dip=Math.sin(t*(moving?3.1:1.7)+driver)*(form==='gyarados'?1.6:1.2)
  const people=party(s,driver,looks)
  for(const q of people) {
    const Q=state[q.i]
    if(!Q) continue
    const since=t-Q.land
    if(since<1.4) dip+=6*Math.exp(-3.6*since)*Math.cos(since*9.5)
    const left=t-(Q.leapt||-9)
    if(left<1.2) dip-=5*Math.exp(-3.8*left)*Math.cos(left*9)
  }
  const shook=t-S.hitAt
  if(shook<.6) x+=Math.sin(shook*42)*3.5*(1-shook/.6)
  let face=p.face
  if(r.ph==='on') {
    // Rises from the bottom and comes to the shore.
    const q=ease(Math.min(1,S.k/.45))
    face=faceOf(r.a)
    if(r.glide) { x+=(r.glide[0]-x)*(1-q); y+=(r.glide[1]-y)*(1-q); dip+=(1-q)*(form==='gyarados'?26:4) }
    if(r.swim) { dip+=(1-q)*(form==='gyarados'?70:46); x-=Math.cos(r.a)*(1-q)*42; y-=Math.sin(r.a)*(1-q)*24 }
  }else if(r.ph==='off') face=faceOf(r.a)
  // After standing for a while it turns a little and looks back at its riders.
  const idle=t-S.still
  // Not while somebody fishes from its back: the rod points ahead.
  if(r.ph==='ride' && idle>3.2 && !people.some(q=>s.scene?.lines?.[q.i])) {
    const beat=(idle-3.2)%7
    if(beat<1.7) face=(face+(face===0||face>4?1:7))%8
  }
  if((S.actKind==='pet'||S.actKind==='look') && t-S.actAt<1.6) dip+=Math.sin(Math.min(1,(t-S.actAt)/.3)*Math.PI)*2
  const row=rowOf(face), two=people.length>1 && r.ph==='ride'
  c.save()
  const shade=Math.min(1,Math.max(.25,1-dip/60))
  c.globalAlpha=.2*shade
  onWater(c,x,y)
  art.oval(x,y+6,poseFor(form).bow[0]+3,11,'#0b2c48')
  c.restore()
  drawBody(art,c,ids,form,r.shiny,face,k,x,y,dip)
  waterline(c,x,y,form,face,t,S.v,shade)
  // Draw the riders by distance from the camera, then the neck and head that belong in front again.
  const order=[...people].sort((a,b)=>poseFor(form).rows[row>4?8-row:row].far ? b.seat-a.seat : a.seat-b.seat)
  for(const q of order) {
    const Q=state[q.i], ph=s.players[q.i].ride?.ph
    if(!Q || ph!=='ride') continue
    const [u,v]=passing(Q,t,two,n=>seatOffset(form,row,k,n,two),q.seat)
    const turn=q.seat && Q.actKind==='wave' && t-Q.actAt<1.7 ? 0 : face
    drawRider(art,c,q.look,turn,poseOf(Q,t),x+u,y+v+Math.min(dip,14)-greeting(Q,t))
    Q.feet=[x+u,y+v+Math.min(dip,14)+4,t]
  }
  const list=fronts(form,row,k)
  if(list.length) drawBody(art,c,ids,form,r.shiny,face,k,x,y,dip,1,list)
  // The jump on or off uses the standing character, drawn in front of everything.
  for(const q of people) {
    const Q=state[q.i], R=s.players[q.i].ride
    if(Q && R && R.ph!=='ride') hop(art,c,R,Q,q,face,x,y,dip,form,k,t)
  }
  if(S.noteAt && t-S.noteAt<2.2) notes(c,x+Math.cos(r.a)*22,y-44,t-S.noteAt)
  for(const q of people) if(state[q.i]?.actKind==='pet' && t-state[q.i].actAt<1.6) hearts(c,x+Math.cos(r.a)*18,y-46,t-state[q.i].actAt)
}
// Seat offset of a rider. Just after changing places both hop past each other.
export function passing(S,t,two,at,seat) {
  const to=at(seat), k=two&&S.swapAt ? (t-S.swapAt)/.45 : 1
  if(k>=1) return to
  const from=at(1-seat), e=ease(Math.max(0,k))
  return [from[0]+(to[0]-from[0])*e,from[1]+(to[1]-from[1])*e-Math.sin(Math.PI*e)*(seat?7:15)]
}
export const faceOf=a=>((Math.round(Math.atan2(-Math.cos(a),Math.sin(a))*4/Math.PI)%8)+8)%8
function hop(art,c,R,Q,q,face,x,y,dip,form,k,t) {
  const [u,v]=seatOffset(form,rowOf(face),k,q.seat,false)
  const seat=[x+u,y+v+Math.min(dip,14)]
  const on=R.ph==='on', K=on ? Math.max(0,(Q.k-.52)/.48) : Q.k
  const a=on?R.from:seat, b=on?seat:R.to
  if(!a||!b) return
  const e=on?ease(K):K, px=a[0]+(b[0]-a[0])*e, py=a[1]+(b[1]-a[1])*e
  const arc=Math.sin(Math.PI*K)*(on?20:15)
  const dir=faceOf(Math.atan2(b[1]-a[1],b[0]-a[0]))
  // Before jumping: crouch and wave it over.
  const crouch=on && Q.k>.4 && Q.k<.52
  const [w,h]=crouch?[1.1,.86]:K>0&&K<1?[.95,1.07]:[1,1]
  if(K>0) { c.save(); c.globalAlpha=.25; art.oval(px,a[1]+(b[1]-a[1])*e+ (on?0:0),6,2,'#0b2c48'); c.restore() }
  c.save()
  c.translate(px,py-arc)
  c.scale(w,h)
  art.hero(q.look,0,0,dir,K>0&&K<1?1:null,1)
  c.restore()
  if(on && Q.k<.4) {
    c.save(); c.globalAlpha=Math.min(1,Q.k*6)
    c.fillStyle='#ffe58a'; c.font='bold 11px system-ui'; c.textAlign='center'
    c.fillText('♪',a[0]+10,a[1]-26-Math.sin(t*9)*2); c.restore()
  }
}
export function hearts(c,x,y,k) {
  c.save(); c.textAlign='center'; c.fillStyle='#ff7f9d'
  for(let n=0;n<3;n++) {
    const q=k-n*.22
    if(q<0||q>1.1) continue
    c.globalAlpha=1-q/1.1; c.font='bold '+(9+n*2)+'px system-ui'
    c.fillText('♥',x+Math.sin(q*5+n*2)*7+(n-1)*7,y-q*22)
  }
  c.restore()
}
function notes(c,x,y,k) {
  c.save(); c.textAlign='center'; c.fillStyle='#d7f6ff'; c.font='bold 12px system-ui'
  for(let n=0;n<2;n++) { const q=k-n*.6; if(q>0&&q<1.5) { c.globalAlpha=Math.min(1,q*4)*(1-q/1.5); c.fillText(n?'♫':'♪',x+n*9+Math.sin(q*4)*4,y-q*18) } }
  c.restore()
}

// A mount waiting at the shore watches whoever got off, bobs, enjoys pats, and swims away in the
// end.
function drawMoor(art,c,ids,M,t,target) {
  if(steeds.isLand(M.form)) return steeds.drawMoor(art,c,ids,M,t,target)
  // Back off to its waiting place. Gyarados is tall, so it lies low with only its upper body
  // showing.
  const back=ease(Math.min(1,(t-M.since)/1.5)), from=M.from||M.at
  let dip=Math.sin(t*1.8)*1.3+back*(M.form==='gyarados'?26:4), alpha=1
  const x=from[0]+(M.at[0]-from[0])*back, y=from[1]+(M.at[1]-from[1])*back
  const petted=t-M.petAt
  if(petted<1.6) dip+=Math.sin(petted*9)*3*(1-petted/1.6)
  if(M.gone!=null) { const q=(t-M.gone)/1.5; if(q>=1) return; dip+=ease(Math.min(1,q))*(M.form==='gyarados'?74:50); alpha=1-Math.max(0,q-.7)/.3 }
  const look=M.gone==null&&target ? faceOf(Math.atan2(target[1]-y,target[0]-x)) : M.look
  const k=Math.floor(t*1.4)%4
  c.save(); c.globalAlpha=.2*alpha; onWater(c,x,y); art.oval(x,y+6,poseFor(M.form).bow[0]+3,11,'#0b2c48'); c.restore()
  drawBody(art,c,ids,M.form,M.shiny,look,k,x,y,dip,alpha)
  waterline(c,x,y,M.form,look,t,0,alpha)
  if(petted<1.6) hearts(c,x+4,y-46+dip*.5,petted)
}

// ---- Water layer: after the ground, before anything standing ----
export function drawWater(art,c,index,z,rows,view,t,s) {
  steeds.drawGround(c,z,view,t)
  const M=index.mounts
  if(!M || !rows) return
  land=rows
  const seen=(x,y,m=60)=>x>view.x-m&&x<view.x+view.w+m&&y>view.y-m&&y<view.y+view.h+m
  c.save()
  for(const [a,b,w,h,dx,dy] of M.rapids[z]||[]) {
    if(!seen((a+w/2)*TILE,(b+h/2)*TILE,(w+h)*TILE)) continue
    c.lineCap='round'
    for(let k=0;k<w*h*1.7;k++) {
      // White streaks run with the current.
      const seed=Math.sin(k*71.7+a*3)*43758.5, r1=seed-Math.floor(seed), r2=(seed*7.13)%1, q=(t*(.55+Math.abs(r2)*.35)+r1)%1
      const len=12+r1*16
      const u=(a+(dx>0?q:1-q)*w)*TILE, v=(b+Math.abs(r2))*TILE+(h-1)*TILE*r1+dy*q*20+Math.sin(q*9+k)*2.5
      if(!wet(rows,u,v)) continue
      c.globalAlpha=Math.sin(q*Math.PI)*.85
      c.strokeStyle=k%3?'#f4fdff':'#a7e2fb'; c.lineWidth=k%3?2:3
      c.beginPath(); c.moveTo(u,v); c.quadraticCurveTo(u-Math.sign(dx)*len*.5,v-3,u-Math.sign(dx)*len,v+1); c.stroke()
    }
  }
  for(const [a,b,r] of M.whirls[z]||[]) {
    const x=a*TILE, y=b*TILE, R=r*TILE
    if(!seen(x,y,R)) continue
    c.globalAlpha=.3; c.fillStyle='#0c3557'; c.beginPath(); c.ellipse(x,y,R*.72,R*.52,0,0,7); c.fill()
    c.globalAlpha=.4; c.beginPath(); c.ellipse(x,y+2,R*.34,R*.23,0,0,7); c.fill()
    c.lineCap='round'
    for(let k=0;k<9;k++) {
      const q=((k/9)-t*.16%1+1)%1, d=.16+q*.82, spin=-t*(2.9-d*1.5)*1+k*2.4
      c.globalAlpha=(1-Math.abs(q-.5)*1.7)*.85; c.strokeStyle=k%2?'#eafaff':'#9cd9f2'; c.lineWidth=1.4+d*1.6
      c.beginPath(); c.ellipse(x,y,R*d,R*d*.74,0,-spin,-spin+1.5+d*.5); c.stroke()
    }
  }
  // wake
  c.lineCap='round'
  for(const [i,list] of wakes.entries()) {
    if(s.players[i]?.region!==z) continue
    for(const side of [-1,1]) {
      for(let n=1;n<list.length;n++) {
        const a=list[n-1], b=list[n]
        if(b.v<=10||a.v<=10||Math.cos(b.a-a.a)<.55) continue
        // Skip segments where the position was corrected, or the line would show a kink.
        const jx=b.x-a.x, jy=b.y-a.y
        if(jx*Math.cos(b.a)+jy*Math.sin(b.a)<0 || jx*jx+jy*jy>3600) continue
        const at=q=>{ const age=t-q.t, w=(11+26*(1-Math.exp(-age*1.5))*Math.min(1,q.v/110))*q.big; return [q.x-Math.sin(q.a)*side*w,q.y+Math.cos(q.a)*side*w*.62,age] }
        const [x1,y1,age]=at(a), [x2,y2]=at(b)
        if(!wet(rows,x1,y1)||!wet(rows,x2,y2)) continue
        c.globalAlpha=Math.max(0,1-age/1.5)**1.4*Math.min(1,b.v/70)*.8
        c.strokeStyle='#eefcff'; c.lineWidth=(b.big>1?2.6:1.8)*(1-age/2.6)
        c.beginPath(); c.moveTo(x1,y1); c.lineTo(x2,y2); c.stroke()
      }
    }
    for(const q of list) {
      const age=t-q.t
      if(q.v<=10) {
        c.globalAlpha=(1-age/1.9)*.5; c.strokeStyle='#d6f4ff'; c.lineWidth=1.2
        c.save(); onWater(c,q.x,q.y); c.beginPath(); c.ellipse(q.x,q.y+2,30+age*16,10+age*6.5,0,0,7); c.stroke(); c.restore()
      }else if(age<.9 && wet(rows,q.x,q.y)) {
        // Broken foam behind the mount.
        c.globalAlpha=(1-age/.9)*.34*Math.min(1,q.v/90); c.fillStyle='#f3fdff'
        c.beginPath(); c.ellipse(q.x,q.y,(7+age*9)*q.big,(3+age*3.5)*q.big,0,0,7); c.fill()
      }
    }
  }
  c.lineWidth=1
  for(const q of rings) if(q.z===z && wet(rows,q.x,q.y)) { c.globalAlpha=(1-q.age/.5)*.6; c.strokeStyle='#e4f9ff'; c.beginPath(); c.ellipse(q.x,q.y,2+q.age*12,1+q.age*5,0,0,7); c.stroke() }
  c.restore()
  // Arches: a dark edge along the planks and two posts show that you can pass below.
  for(const [a,b,w,h,way] of M.arches[z]||[]) {
    if(!seen((a+w/2)*TILE,(b+h/2)*TILE,160)) continue
    for(let i=a;i<a+w;i++) for(let j=b;j<b+h;j++) {
      if(rows[j][i]!=='+') continue
      const u=i*TILE, v=j*TILE
      if(rows[j+1]?.[i]==='~') { c.save(); c.globalAlpha=.42; art.rect(u,v+TILE,TILE,9,'#08243c'); c.globalAlpha=.2; art.rect(u,v+TILE+9,TILE,6,'#08243c'); c.restore() }
      if(way==='x') for(const d of [-1,1]) if(rows[j][i+d]==='~') { c.save(); c.globalAlpha=.4; art.rect(d>0?u+TILE:u-7,v,7,TILE,'#08243c'); c.restore() }
    }
    const post=(x,y)=>{ art.rect(x-3,y-15,6,20,'#4b3324'); art.rect(x-2,y-15,4,18,'#9a704a'); art.rect(x-3,y-17,6,3,'#c79a6a') }
    if(way==='y') { const j=lowest(rows,a,b,h), k=lowest(rows,a+w-1,b,h); if(j) post(a*TILE+1,j*TILE); if(k) post((a+w)*TILE-1,k*TILE) }
  }
}
const lowest=(rows,i,b,h)=>{ for(let j=b+h;j>b;j--) if(rows[j]?.[i]==='~' && rows[j-1][i]==='+') return j; return 0 }

// Under a bridge: draw the planks again over the mount.
const deck={im:null}
function underArch(index,z,x,y) {
  for(const [a,b,w,h,way] of index.mounts?.arches[z]||[]) {
    const l=a*TILE, r=(a+w)*TILE, u=b*TILE, d=(b+h)*TILE
    if(way==='x' && x>l-44 && x<r+44 && y>=u-2 && y<=d) return {box:[a-1,b-4,w+2,h+4],alpha:1,key:d}
    if(way==='y' && x>=l-8 && x<=r+8 && y>u && y<d+16) return {box:[a-2,b-1,w+4,h+1],alpha:Math.min(1,Math.max(0,(d+16-y)/18)),key:d}
  }
  return null
}
// Copy the deck right after the ground is drawn. Returns the pieces to put back, or an empty list.
export function deckCopies(c,index,z,rows,s,pos) {
  const out=[]
  s.players.forEach((p,i)=>{
    if(!p.ride||p.ride.seat||p.region!==z||onLand(p)) return
    const hit=underArch(index,z,...pos[i])
    if(!hit) return
    const m=c.getTransform(), [a,b,w,h]=hit.box
    const x=Math.floor(m.a*a*TILE+m.e), y=Math.floor(m.d*b*TILE+m.f), W=Math.ceil(m.a*w*TILE), H=Math.ceil(m.d*h*TILE)
    const im=deck[i]||=document.createElement('canvas')
    if(im.width<W||im.height<H) { im.width=Math.max(im.width,W); im.height=Math.max(im.height,H) }
    const g=im.getContext('2d')
    g.clearRect(0,0,W,H)
    g.drawImage(c.canvas,x,y,W,H,0,0,W,H)
    out.push({i,...hit,im,m,x,y})
  })
  return out
}
function drawDeck(c,rows,q) {
  const {m,box:[a,b,w,h]}=q, S=m.a*TILE
  c.save()
  c.globalAlpha=q.alpha*.76   // stay visible through the planks, so nobody gets lost under a wide pier
  for(let j=b;j<b+h;j++) for(let i=a;i<a+w;i++) if(rows[j]?.[i]==='+' || rows[j]?.[i]==='=') {
    const sx=Math.round(m.a*i*TILE+m.e)-q.x, sy=Math.round(m.d*j*TILE+m.f)-q.y
    c.drawImage(q.im,sx,sy,S,S,i*TILE,j*TILE,TILE,TILE)
  }
  c.restore()
}

// ---- Standing things: mounts, waiting mounts, flotsam, spray ----
export function addObjects(art,c,objects,ids,index,z,rows,s,me,pos,looks,view,t,decks) {
  s.players.forEach((p,i)=>{
    const M=moors[i]
    if(M && M.z===z && p.region===z) objects.push([M.at[1]+2,()=>drawMoor(art,c,ids,M,t,p.ride?null:pos[i])])
    if(!p.ride||p.ride.seat||p.region!==z) return
    const hit=decks.find(q=>q.i===i)
    const y=(p.ride.ph!=='ride'&&p.ride.at||pos[i])[1]
    if(hit) {
      objects.push([hit.box[1]*TILE-1,()=>drawRide(art,c,ids,s,i,pos,t,looks)])
      objects.push([hit.box[1]*TILE,()=>drawDeck(c,rows,hit)])
    }else objects.push([y+3,()=>drawRide(art,c,ids,s,i,pos,t,looks)])
  })
  objects.push(...steeds.lesson(art,c,index,s,z,me,pos,view,t))
  const left=s.scene.trip?.mount?.finds
  if(left) for(const id of left) {
    const [,i,j,look]=index.mounts.finds[id]||[]
    if(i===undefined) continue
    const x=i*TILE+12, y=j*TILE+14
    if(x<view.x-30||x>view.x+view.w+30||y<view.y-30||y>view.y+view.h+40) continue
    objects.push([y,()=>drawFind(art,c,look,x,y,rows[j][i]==='~',t)])
  }
}
export function drawDrops(c,z,t) {
  steeds.drawAir(c,z,t)
  c.save()
  for(const d of drops) if(d.z===z) {
    c.globalAlpha=Math.min(1,(1-d.age/d.life)*1.6); c.fillStyle=d.col
    c.fillRect(Math.round((d.x-d.size/2)*2)/2,Math.round((d.y-d.h*.5-d.size/2)*2)/2,d.size,d.size)
  }
  c.restore()
}
function drawFind(art,c,look,x,y,afloat,t) {
  const {rect,oval}=art
  const bob=afloat?Math.sin(t*2.1+x)*1.6:0
  c.save()
  if(afloat) {
    c.globalAlpha=.6; c.strokeStyle='#eafaff'; c.lineWidth=1
    c.beginPath(); c.ellipse(x,y+3,15+Math.sin(t*2)*2,5,0,0,7); c.stroke(); c.globalAlpha=1
  }else oval(x,y+2,11,3,'#14263440')
  c.translate(x,y+bob)
  if(look==='bottle') {
    c.rotate(-.5+Math.sin(t*1.7)*.08)
    rect(-4,-10,9,14,'#1d5a56'); rect(-3,-9,7,12,'#7fd6c4'); rect(-2,-8,2,9,'#c9fff0'); rect(-1,-14,4,5,'#1d5a56'); rect(0,-13,2,3,'#c98d58'); rect(-1,-5,4,6,'#fff3cf')
  }else if(look==='shell') {
    for(let k=-2;k<=2;k++) rect(k*4-2,-9+Math.abs(k)*2,4,9-Math.abs(k)*2,k%2?'#ffd9c7':'#f7a78f')
    rect(-10,-1,20,3,'#b8625a'); rect(-2,1,4,3,'#f7a78f'); rect(-14,-3,5,4,'#fff3e3'); rect(9,-2,5,4,'#d9b3e6')
  }else if(look==='drift') {
    rect(-17,-6,34,8,'#4b3426'); rect(-16,-5,32,5,'#a9804f'); rect(-16,-5,32,1,'#d5ad75'); rect(13,-5,4,6,'#e2c190'); rect(-8,-12,3,7,'#7d5a3a')
    rect(-3,-12,13,8,'#5a4a2e'); rect(-2,-11,11,6,'#e8d9a9'); rect(2,-12,2,8,'#c2574a')
  }else if(look==='crate'||look==='chest') {
    const [a,b]=look==='crate'?['#8b623d','#c9975e']:['#7a4a3a','#b8764f']
    rect(-12,-15,24,17,'#3a2720'); rect(-11,-14,22,15,a); rect(-11,-14,22,6,b); rect(-11,-8,22,1,'#3a2720'); rect(-9,-14,2,15,'#e0b16f'); rect(7,-14,2,15,'#e0b16f'); rect(-2,-10,5,5,'#ffe08a')
  }else {
    oval(0,-1,12,5,'#4a3524'); oval(0,-2,11,4,'#a67c4b'); oval(0,-3,8,2.6,'#5d4330')
    for(let k=0;k<7;k++) rect(-11+k*3.4,-2+(k%2)*2,4,1,'#d3a86d')
    rect(-5,-7,4,4,'#f3e6c4'); rect(0,-8,5,5,'#ffd27a')
  }
  c.restore()
  // A blink now and then attracts attention from afar.
  const g=(t*.55+x*.013)%1
  if(g<.3) { const q=Math.sin(g/.3*Math.PI); c.save(); c.globalAlpha=q; rect(x+7,y-18-3*q,1,7*q,'#fffbd6'); rect(x+7-3*q,y-18,7*q,1,'#fffbd6'); c.restore() }
}

// ---- Creatures in the water ----
const known=new Map()     // id -> how clearly it is seen, so it surfaces gradually
export const GLOW={chinchou:'#ffe98a88',lanturn:'#ffe98a88',staryu:'#ff9c9c55',starmie:'#c59cff55',tentacool:'#8fd8ff33'}
export function reveal(id,d,dt) {
  const want=Math.max(0,Math.min(1,(158-d)/52)), old=known.get(id)??want
  const now=old+(want-old)*Math.min(1,dt*6)
  known.set(id,now)
  if(known.size>80) known.delete(known.keys().next().value)
  return now
}
// A shadow under water from afar; it surfaces when you come close. True means it was drawn here.
// rim: how strong the moon draws its edge (moon_rim.js).
export function drawSwimmer(art,c,ids,row,u,v,t,near,night,dt,rim=0) {
  const [id,key,,,face,walk,,,,,,,,size,shiny,,emote]=row
  const k=reveal(id,near,dt), name=ids[key]+(walk?'Walk':'Idle'), im=tinted(art,name,DEEP)
  const bob=Math.sin(t*2.3+id)*1.2, up=.8*(size||1)
  const meta=art.sheets[name]
  if(!im||!meta) { art.oval(u,v,11,4,'#0d335077'); return k }
  const [w,h,n]=meta, bounds=art.imgs[name].bounds, f=Math.floor((t+id*.42)*(walk?8:5))%n, r=Math.min((8-face)%8,Math.floor(im.height/h)-1)
  const shine=GLOW[key]
  if(shine && night) art.glow(u,v-8,24+Math.sin(t*2+id)*3,shine)
  c.save()
  if(k<1) {
    // The shadow is flattened and sways with the water.
    c.globalAlpha=.5*(1-k)
    c.translate(u+Math.sin(t*2+id)*1.5,v+5)
    c.scale(1,.72)
    c.drawImage(im,f*w,r*h,w,h,-bounds.mid*up,-bounds.bottom*up,w*up,h*up)
  }
  c.restore()
  if(k>0) {
    // Surfaced: the lower 30 % stays under water.
    const depth=(1-k)*bounds.height*.8*up, line=v+2, base=v+5+bob+depth, src=shiny?null:art.imgs[name]
    // A shiny one is drawn by art.sprite, which has a pace of its own: ask it for this very frame.
    const draw=alpha=>{ c.globalAlpha*=alpha; if(src) c.drawImage(src,f*w,r*h,w,h,Math.round(u-bounds.mid*up),Math.round(base-bounds.bottom*up),Math.round(w*up),Math.round(h*up)); else art.sprite(ids[key],u,base,face,walk?'Walk':'Idle',up,(f+.5)/(walk?10:6),true) }
    c.save(); c.globalAlpha=k; c.beginPath(); c.rect(u-60,line,120,40); c.clip(); draw(.35); c.restore()
    c.save(); c.globalAlpha=k; c.beginPath(); c.rect(u-60,v-110,120,line-v+110); c.clip()
    drawRim(art,c,name,rim,f*w,r*h,w,h,Math.round(u-bounds.mid*up),Math.round(base-bounds.bottom*up),Math.round(w*up),Math.round(h*up))
    draw(1); c.restore()
    c.save(); c.globalAlpha=k*.8; c.strokeStyle='#effcff'; c.lineWidth=1; c.beginPath(); c.ellipse(u,line+1,Math.max(8,bounds.width*.42*up)+Math.sin(t*2.4+id),3.4,0,.1,3.04); c.stroke(); c.restore()
  }
  if(emote===5&&k>.6) notes(c,u+8,v-22,(t+id)%2)
  return k
}

// ---- Partner page and buttons ----
export function rideInfo(index,mon) {
  const M=index?.mounts, own=M?.rides[mon.form]
  if(own) return {ready:!!(mon.bond||(mon.walked||0)>=M.need),text:own.text,kind:own.kind}
  const next=M?.later[mon.form]
  return next ? {later:next} : null
}
const KIND={water:tr('水面'),land:tr('陆地')}
const badge=(kind,ready=true)=>'<i class="rideMark ' + kind + (ready?'':' wait') + '" title="' + tr('可骑乘 · {kind}', { kind: KIND[kind] }) + '"></i>'
// A small mark in the dex on the form that can be ridden, looked up by form name.
export function albumMark(index,name) {
  const M=index?.mounts
  const form=M && Object.keys(M.rides).find(k=>index.forms[k]===name)
  return form ? badge(M.rides[form].kind) : ''
}
// The journal's mounts page: those you have ridden, with the distance covered; the others only as
// silhouettes, without a name.
const STATUS=(q,mon,need)=>q.ready ? '' : tr('再一起走 {n} 步，它就肯让你骑了', { n: Math.max(1,need-(mon.walked||0)) })
export function ridesKey(index,book,trip) {
  const M=index?.mounts
  return M ? book.filter(m=>M.rides[m.form]).map(m=>m.form+(m.ridden||0)+(m.released?'r':'')+(rideInfo(index,m).ready?'':m.walked||0)).join()+(trip.reins||false) : ''
}
export function ridesPage(body,index,book,trip,picture) {
  const M=index.mounts
  const rows=Object.entries(M.rides).map(([form,ride])=>{
    const all=book.filter(m=>m.form===form), mine=all.filter(m=>!m.released), far=all.reduce((n,m)=>n+(m.ridden||0),0)
    const best=mine.find(m=>rideInfo(index,m).ready)||mine[0]
    if(!best && !far) return '<article class="rideCard unknown"><span class="ridePic">' + picture(form) + '</span><div><strong>？？？</strong><small>' + badge(ride.kind,false) + KIND[ride.kind] + '</small><p>' + tr('还没有骑过。') + '</p></div></article>'
    const ready=best && rideInfo(index,best).ready
    return '<article class="rideCard' + (far||ready?'':' unridden') + '"><span class="ridePic">' + picture(form,!!best?.shiny) + '</span><div><strong>' +
      index.forms[form] + (best?'<em>Lv.'+best.level+'</em>':'') + '</strong><small>' + badge(ride.kind,!!ready) +
      tr('可骑乘 · {kind}', { kind: KIND[ride.kind] }) + '</small><p>' + (best&&!ready?STATUS(rideInfo(index,best),best,M.need):ride.text) + '</p><b>' +
      (far?tr('一起跑过 {far} 步', { far }):ready?tr('还没有骑过，去试试吧'):'') + '</b></div></article>'
  }).join('')
  body.innerHTML='<div class="rideCards">' + rows + (trip.reins?'<p class="rideNote">' + (trip.reins==='own'?tr('铃野的缰绳挂在背包上，结是她自己打的。'):tr('铃野的缰绳挂在背包上，结是她爷爷打的。')) + '</p>':'') + '<p class="rideNote">' +
    tr('能骑的伙伴在队伍里时，空地上、水边的动作键会变成「骑上」。再按一次就下来。') + '</p></div>'
}
export function rideLine(index,mon) {
  const q=rideInfo(index,mon)
  if(!q) return ''
  if(q.later) return '<p class="rideLine later"><i class="rideMark ' + index.mounts.rides[q.later].kind + '"></i><span>' + tr('进化成{form}以后可以骑', { form: index.forms[q.later] }) + '</span></p>'
  const tag='<i class="rideMark ' + q.kind + '"></i><span><b>' + tr('可骑乘 · {kind}', { kind: KIND[q.kind] }) + '</b>'
  return q.ready ? '<p class="rideLine '+q.kind+'">'+tag+q.text+'</span></p>'
    : '<p class="rideLine later">' + tag + tr('再一起走一段路，它就肯让你骑了') + '</span></p>'
}
// Thumbnail badge, only for creatures already in a rideable form.
export const rideBadge=(index,mon)=>index?.mounts?.rides[mon.form] ? badge(index.mounts.rides[mon.form].kind,rideInfo(index,mon).ready) : ''
export function offers(index,scene) {
  const names=index.forms
  return (scene.trip?.mount?.do||[]).map(([what,id,form,course])=>{
    const name=names[form]||''
    const verb={on:tr('骑上{name}', { name }),off:form==='land'?tr('下马'):tr('上岸'),join:tr('坐到后面'),swap:tr('换位置'),find:tr('看看'),fish:tr('在这里钓鱼'),pet:tr('摸摸{name}', { name }),wave:tr('打招呼')}[what]
    const label=what==='find' ? ({bottle:tr('捞起瓶子'),drift:tr('翻翻浮木'),crate:tr('打开箱子'),chest:tr('打开箱子'),shell:tr('看看贝壳'),nest:tr('看看草窝')}[form]||verb) : verb
    // quiet: shown on the button only, not above the head. On land you can always mount or
    // dismount, and a permanent prompt would be a nuisance.
    return {what,id,form,course,label,value:id?{ride:what,id}:{ride:what},quiet:what==='fish'||what==='pet'||id==='land'||form==='land',steed:id==='land'||form==='land'||index.mounts?.rides[form]?.kind==='land'}
  })
}

const ICONS={on:'ride',off:'land',join:'ride',find:'pick',fish:'fish',pet:'heart',wave:'wave',swap:'swap'}, STEED_ICONS={on:'steed',join:'steed',off:'down'}
// Put riding actions on the primary button and the chip. r is the result of actions.decide and is
// modified in place; returns [[button id, action], ...]. Creatures, story and people keep the
// primary button; only fishing gives way to mounting, and riding fills empty places. Mounting on
// land is possible everywhere, so it holds back while something else is near or you are walking, or
// repeated presses would put you in the saddle. crowded: a thing or somebody is a step away (nearby.js).
// Who walks up to it means that and not the water behind, so getting on has the small key then.
let landAt=0
export function pickRide(r,list,kind,occupied=false,now=performance.now(),crowded=false) {
  const land=o=>o.what==='on' && o.id==='land'
  if(occupied || !list.some(land)) landAt=now
  if(!r.primary && now-landAt<450) list=list.filter(o=>!land(o))
  const out=[], left=list.map(o=>({...o,icon:o.steed&&STEED_ICONS[o.what]||ICONS[o.what]}))
  if(!left.length) return out
  // A round is lost by getting off, so on the course only the small key does it; the big one pats the horse.
  const down=left.find(o=>o.course), pat=down && left.find(o=>o.what==='pet')
  if(down) {
    r.primary=pat?'ride':null; r.chip='rideSide'
    return pat ? [['rideMain',pat],['rideSide',down]] : [['rideSide',down]]
  }
  const waitsAside=crowded && left[0].what==='on'
  if(!waitsAside && (!r.primary || r.primary==='interact' && kind==='fish' && left[0].what!=='pet' && !land(left[0]))) {
    const had=r.primary
    r.primary='ride'
    out.push(['rideMain',left.shift()])
    if(had && !r.chip) r.chip=had
  }
  // On horseback the chip is reserved for dismounting, or two things nearby would leave no way
  // down. Only throwing keeps its place, and then dismounting gets the third key.
  const off=left.findIndex(o=>o.what==='off' && o.form==='land')
  if(off>0 && r.primary!=='ride') left.unshift(...left.splice(off,1))
  const waits=r.primary==='throw' && r.chip // while a ball is thrown
  if(waits && off>=0) {
    r.extra='rideSide'
    out.push(['rideSide',left[0]])
  }
  if(left.length && !waits && (!r.chip || off>=0 && r.primary!=='ride' && r.chip!=='throw' || r.chip==='duel' && !land(left[0]) || left[0].what==='pet' && r.primary==='ride' && r.chip==='interact' || r.primary!=='ride' && r.chip==='interact' && kind==='fish')) {
    r.chip='rideSide'
    out.push(['rideSide',left[0]])
  }
  return out
}

// ---- Sound ----
// Each seat page plays its own from the state, like bay.sounds; the host page stays silent.
const heard=[null,null]
export function sounds(p,me,beep,now=performance.now()/1000) {
  const r=p.ride, H=heard[me]||(heard[me]={ph:'',hit:0,act:0,pet:0,swim:0,hum:now+6,surge:0,moor:false})
  const heavy=r?.form==='gyarados'
  steeds.sounds(p,me,beep,now,document.documentElement.hasAttribute('data-couch'))
  if(onLand(p) || p.moor&&steeds.isLand(p.moor.form)) { H.ph=''; H.moor=false; return }
  if(p.moor) { if(H.moor && p.moor.pet!==H.pet) beep('mountHum',{bright:true}); H.pet=p.moor.pet }
  else if(H.moor && !r) beep('swim',{volume:.7})
  H.moor=!!p.moor
  if(!r) { H.ph=''; return }
  if(r.ph!==H.ph) {
    if(r.ph==='on') { beep('swim',{volume:.8}); H.hop=now+.62 }
    if(r.ph==='off') beep('mountUp',{off:true})
    if(r.ph==='ride' && H.ph==='on') beep('splash',{volume:.7})
    H.hit=r.hit||0; H.act=r.act?.[0]||0
    H.ph=r.ph
    H.hum=now+5
  }
  if(H.hop && now>H.hop) { H.hop=0; beep('mountUp',{}) }
  if((r.hit||0)!==H.hit) { H.hit=r.hit||0; beep('bump',{}); beep('splash',{volume:.6}) }
  if(r.act && r.act[0]!==H.act) { H.act=r.act[0]; if(r.act[1]!=='wave') beep('mountHum',{bright:true,deep:heavy}) }
  if(r.seat && document.documentElement.hasAttribute('data-couch')) return   // in couch play the front seat's water sounds are enough
  if(r.ph==='ride' && r.v>14 && now>H.swim) {
    const fast=r.v/(heavy?208:122)
    H.swim=now+(heavy?.62:.95)-fast*.22
    beep('swim',{volume:.35+fast*.4,heavy})
  }
  if(heavy && r.v>150) { if(now>H.surge) beep('surge',{}); H.surge=Math.max(H.surge,now+4.5) }
  if(!heavy && r.v>10 && now>H.hum) { H.hum=now+13+Math.random()*9; beep('mountHum',{}) }
}
