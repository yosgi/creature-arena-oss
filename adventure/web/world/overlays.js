// Drawn over the field: outlines of action targets and thrown balls.
import * as actions from '../actions.js'
import * as mounts from '../mounts.js'
import { fx, art, tile, ids, clamp } from './catalog.js'
import { wildAt } from './motion.js'
import { shapeOf } from '../rooms/rooms.js'
import { faceNear } from './watcher.js'

// Merged view: the upper layer draws only its own half, so both layers must draw both players'
// outlines, as with key hints overhead. couch.js fetches the other seat's target from its layer
// (shared = couch.focus). Your own comes last, on top.
export function focusPlan(s,me,own,shared) {
  const plan=[]
  for(const [k,f] of Object.entries(shared||{}))
    if(+k!==me && f && s.players[+k]?.region===s.players[me].region) plan.push([+k,f])
  plan.push([me,own])
  return plan
}
// Rings lie on the ground, so they are drawn before everybody who walks there (ground: true);
// outlines come after the night tint, to be just as clear at night.
export function drawFocusFor(c,s,me,pos,t,{primary,pick,wild,difficulty},R,target,ground,thing) {
  const spec=actions.focusFor(primary,pick,difficulty)
  // Already seated: the button is "stand up", so the seat needs no outline.
  const tide=s.scene.trip?.tide // no outline over the scenes at the lighthouse
  if(!spec || !art.drawOn || tide && (tide.scene || s.scene.trip.point) || spec.shape==='ring' && s.scene.rest?.[me]) return
  if(pick?.id?.play && inUse(s.scene,pick.id.play)) return
  const col=spec.color, alpha=actions.pulse(t)
  const trace=(box,paint)=>ground || actions.traceOutline(c,art.drawOn,box,col,paint,alpha)
  const ring=(x,y,w,h)=>ground && actions.focusRing(c,x,y,w,h,col,alpha)
  if(spec.shape==='wild') {
    const m=wild==null ? null : wild===target?.[0] ? target : s.scene.wild.find(q=>q[0]===wild), pt=m && wildAt.get(m[0])
    if(!pt) return
    const [id,key,,,face,walk,,,down,,,,,size,shiny]=m, [u,v]=pt
    if(m[19] && !down) return ring(u,v+3,19,7)
    if(!ids[key] || ((key==='ditto'||key==='scyther') && !down && faceNear(u,v,90)===null)) return ring(u,v,14,5)
    return trace([u-44,v-72,u+44,v+18],g=>{
      g.save()
      if(down) {
        g.translate(u,v-4)
        g.rotate(Math.PI/2)
        art.sprite(ids[key],0,10,face,'Idle',.72*(size||1),0,!!shiny)
      } else {
        const bb=fx.bob(t,id,walk)
        g.translate(u,v+bb.dy)
        g.scale(bb.sx,bb.sy)
        art.sprite(ids[key],0,0,face,walk?'Walk':'Idle',.78*(size||1),t+id*.42,!!shiny)
      }
      g.restore()
    })
  }
  if(spec.shape==='partner') {
    const i=1-me, p=s.players[i], [a,b]=pos[i]||[]
    if(!p || a==null) return
    if(p.ride) return ring(a,b+(mounts.onLand(p)?3:5),mounts.onLand(p)?33:38,mounts.onLand(p)?11:13)
    // Same dressed picture as the player in the scene; hats and helmets are taller, hence 16 px
    // more room above.
    return trace([a-26,b-56,a+26,b+4],()=>art.hero(art.dressed(p.look,p.outfit,p.accessories),a,b,p.face,p.moving?t*(p.sneak?6:10):null,p.sneak?.92:1))
  }
  if(spec.shape==='desk') {
    const [x,y]=R.map.inspect||[5,2]
    return ring(x*tile+12,(y+1)*tile+7,27,7)
  }
  if(!pick) return
  const [i,j]=pick.at, u=i*24+12, v=j*24+12
  if(spec.shape==='person') {
    const who=s.scene.people.find(q=>q[0]===pick.id.talk)
    if(!who) return
    const [,,lookId,pi,pj,,direction,moving]=who, pu=pi*24+12, pv=pj*24+12
    // Same facing as in life.residents, so that the outline matches.
    const face=moving ? direction : faceNear(pu,pv,65) ?? 0
    return trace([pu-18,pv-40,pu+18,pv+4],()=>art.hero(lookId,pu,pv,face,moving?t*6:null,1))
  }
  if(spec.shape==='prop') return ring(u,j*24+21,16,6)
  if(spec.shape==='furniture' && pick.box) {
    const own=R.room && shapeOf(R.room,pick.id.prop)
    if(own) return trace(...own)
    const [fa,fb,fw,fh]=pick.box
    return ring((fa+fw/2)*24,(fb+fh)*24-3,Math.max(9,fw*10),6)
  }
  // Round the thing itself; people stand in the cell below it. With nothing painted there (the sea to throw
  // stones into) round the feet.
  if(thing?.x) return ring(thing.x,thing.y-2,clamp(thing.half*.9,13,36),clamp(thing.half*.32,5,11))
  if(pick.id?.play && pos[me]) return ring(pos[me][0],pos[me][1]+3,14,5)
  // At the lake some are on the water beside the cell where one talks to them.
  const spot=pick.id?.site && s.scene.trip?.spots?.find(o=>o.id===pick.id.site && o.lake)
  if(spot) return ring(spot.px,spot.py+3,18,7)
  ring(u,v+6,16,6)
}
// Somebody sits on it, or has just pressed the button.
export const inUse=(scene,id)=>!!scene.rest?.some(r=>r?.[5]===id) || (scene.play?.find(p=>p.id===id)?.ago ?? 99)<2.5
export function throwEffect(c,f,t) {
  const {sprite,oval,glow,rect,line}=art
  const [,result,key,x,y,u,v]=f.event, elapsed=t-f.start
  const caught=result==='caught', k=clamp(elapsed/.34,0,1)
  const a=x+(u-x)*k, b=y-15+(v-y+10)*k-Math.sin(k*Math.PI)*24
  if (k<1 && caught) sprite(ids[key],u,v,0,'Idle',.9)
  if (elapsed<.34) {
    for(let n=0;n<4;n++) oval(a-(u-x)*n*.024,b+1,2-n*.4,2-n*.4,'#fff2ad99')
  }
  if (elapsed>.88) {
    const r=(elapsed-.88)*62
    if (r<=30) for(let n=0;n<8;n++) {
      const q=n*Math.PI/4
      const px=u+Math.cos(q)*r,py=v-6+Math.sin(q)*r
      line(px-2,py,px+2,py,caught?'#fff2a4':'#e7faff',1)
      line(px,py-2,px,py+2,'white',1)
    }
    return
  }
  c.save()
  c.translate(a,b)
  c.rotate(k===1?Math.sin(elapsed*32)*.48:0)
  glow(0,0,11,'#ffeeac77')
  oval(0,0,5,5,'#312638')
  oval(0,0,4,4,'#fff6d9')
  {
    rect(-3,-4,6,4,'#e84735')
    rect(-4,-2,8,2,'#e84735')
    rect(-5,-1,10,2,'#302438')
    oval(0,0,2,2,'#302438')
    oval(0,0,1,1,'#fff9e2')
  }
  c.restore()
}
