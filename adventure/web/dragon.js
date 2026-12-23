// Ampharos under the lighthouse: greeting, reunion and head pats. The server decides when they
// start (dragon_photo.py) so both players see the same one; progress runs on the local clock, not
// per snapshot.
import {drawEmote, EMOTES} from './emotes.js'
const LONG={greet:1.8,welcome:2.8,pet:2.8}
const NEED={greet:'Shoot',welcome:'Shoot',pet:'Sleep'}
let started=null
export function dragonMoment(act,t) {
  if(!act)return null
  if(started?.at!==act.at||started.kind!==act.kind||t<started.t)started={at:act.at,kind:act.kind,t:t-act.age}
  const p=t-started.t
  return p>=0&&p<LONG[act.kind]?{kind:act.kind,p}:null
}
// Returns true if drawn; false without an action or a loaded sheet, and the caller draws it as
// usual. face points to the player, warm means the photo has been taken.
export function drawDragon(art,c,act,x,y,t,face,scale,warm) {
  const now=dragonMoment(act,t)
  if(!now||!art.imgs['lamp'+NEED[now.kind]])return false
  const {kind,p}=now
  if(kind==='pet'){
    // Sits with eyes closed, swaying with the hand, hearts above.
    art.sprite('lamp',x+Math.round(Math.sin(p*4.5)*1.4),y,0,'Sleep',scale,p,false,true)
    if(p>.3)drawEmote(c,EMOTES.heart,x,y,t,52)
    for(let n=0;n<3;n++){
      const q=p-.5-n*.55
      if(q>0&&q<1.1)heart(art.rect,x+[-17,16,-10][n]+Math.sin(q*5+n)*2,y-24-q*20,q>.8)
    }
    return true
  }
  // A reunion starts with two hops before the tail swing.
  const hop=kind==='welcome'?Math.min(p,1)*2:2, up=hop<2?Math.abs(Math.sin(hop*Math.PI))*9:0, q=kind==='welcome'?p-1:p
  // The tail is hidden from front and back, so turn a little to the side.
  const turn=face===0?7:face===4?5:face, right=turn>4
  const frame=q<0?2:4+Math.floor(q*9)%7
  if(up)art.oval(x,y,10,3,'#18273950')
  art.sprite('lamp',x,y-Math.round(up),turn,'Shoot',scale,(frame+.5)/10,false,true)
  const beats=warm?[.3,.95]:[.45]
  for(const at of beats){
    const k=1-Math.abs(q-at-.17)/.17
    if(k>0)flash(art,c,x+(right?-9:9)*scale,y-14*scale,k)
  }
  if(kind==='welcome'&&p>1)drawEmote(c,EMOTES.heart,x,y,t,52)
  return true
}
function flash({glow,rect},c,x,y,k) {
  c.save()
  c.globalAlpha=k
  glow(x,y,36,'#ffe98a')
  glow(x,y,20,'#fffbe0')
  rect(x-2,y-2,4,4,'#ffffff')
  for(const [dx,dy] of [[1,0],[-1,0],[0,1],[0,-1]])rect(x+dx*9-(dx?2:0),y+dy*9-(dy?2:0),dx?4:1,dy?4:1,'#fff6c4')
  c.restore()
}
function heart(rect,x,y,fading) {
  x=Math.round(x);y=Math.round(y)
  const ink=fading?'#ef4d6b88':'#ef4d6b'
  rect(x-2,y,2,2,ink);rect(x+1,y,2,2,ink);rect(x-2,y+1,5,1,ink);rect(x-1,y+2,3,1,ink);rect(x,y+3,1,1,ink)
}
