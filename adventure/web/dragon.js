// Ampharos under the lighthouse: greeting, reunion and head pats. The server decides when they
// start (dragon_photo.py) so both players see the same one; progress runs on the local clock, not
// per snapshot.
import {drawEmote, EMOTES} from './emotes.js'
import {OPEN, SHUT, UPRIGHT, petSheet} from './dragon_head.js'
const LONG={greet:1.8,welcome:2.8,pet:3.9}
const NEED={greet:'Shoot',welcome:'Shoot',pet:'Sleep'}
let started=null
export function dragonMoment(act,t) {
  if(!act)return null
  if(started?.at!==act.at||started.kind!==act.kind||t<started.t)started={at:act.at,kind:act.kind,t:t-act.age}
  const p=t-started.t
  // Petting goes on as long as the server says: the friend may still be walking up.
  return p>=0&&(p<LONG[act.kind]||act.pats?.length)?{kind:act.kind,p}:null
}
// ---- Petting ----
// The hand and the head move by the same clock: the hand goes up, the head comes down to meet it, both
// follow the strokes with its eyes shut. The hands go, it opens its eyes and looks at them, and only then
// the head comes up again. Seconds; LEAVE and RISE count back from the end.
const UP=.35, MEET=.6, STROKE=.95, LEAVE=1.2, RISE=.3
const petEnd=act=>act.end??Infinity
const strokes=p=>Math.sin(Math.max(0,p-MEET)*Math.PI*2/STROKE)
// The hand of a trainer from their feet, while they pet it: {side, hand}, or null.
export function pat(act,seat,t) {
  const now=dragonMoment(act,t), row=now?.kind==='pet'&&act.pats?.find(q=>q[0]===seat)
  if(!row)return null
  const [,at,side]=row, p=now.p-at, k=Math.min(1,Math.max(0,p/UP),Math.max(0,(petEnd(act)-LEAVE+.3-now.p)/.3))
  return {side,hand:k<=0?null:[-side*Math.round(8+5*k-(k===1&&p>MEET?1+strokes(now.p):0)),Math.round(-8-6*k+(k===1&&p>MEET?Math.max(0,strokes(now.p))*2:0))]}
}
// Returns true if drawn; false without an action or a loaded sheet, and the caller draws it as
// usual. face points to the player, warm means the photo has been taken.
export function drawDragon(art,c,act,x,y,t,face,scale,warm) {
  const now=dragonMoment(act,t)
  if(!now||!art.imgs['lamp'+(now.kind==='pet'&&act.pats?.length?'Idle':NEED[now.kind])])return false
  const {kind,p}=now
  if(kind==='pet'&&act.pats?.length){
    // It turns to the hand and bows, or bows straight ahead to one on each side.
    const [first,second]=act.pats, face=second?0:first[2]<0?2:6, end=petEnd(act), low=p>=UP&&p<end-RISE, held=p<end-LEAVE+.3
    const dip=low&&held?1+Math.round(strokes(p)):0
    const drop=y+(p>MEET?Math.max(0,dip):0)
    if(petSheet(art))art.sprite('lamp',x,drop,face,'Pet',scale,((!low?UPRIGHT:held?SHUT:OPEN)+.5)/10,false,true)
    else art.sprite('lamp',x,drop,face,'Idle',scale,(low?.5:1.5)/6,false,true)
    if(p>MEET)drawEmote(c,EMOTES.heart,x-(second?0:first[2]*16),y,t,60)
    for(let n=0;n<3;n++){
      const q=(p-.8-n*.7)
      if(q>0&&q<1.1)heart(art.rect,x+[-17,16,-10][n]+Math.sin(q*5+n)*2,y-30-q*20,q>.8)
    }
    return true
  }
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
