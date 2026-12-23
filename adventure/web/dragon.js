// 灯塔下电龙的招呼（greet）、久别重逢（welcome）和摸摸头（pet）。
// 什么时候开始由服务端定（dragon_photo.py），两边画面看到的是同一次；进度按本地时钟走，不靠快照一格一格挪。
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
// 画了返回 true；没有动作（或图没载入）返回 false，由外面照常画。face 是朝着玩家的方向，warm 是拍过合照。
export function drawDragon(art,c,act,x,y,t,face,scale,warm) {
  const now=dragonMoment(act,t)
  if(!now||!art.imgs['lamp'+NEED[now.kind]])return false
  const {kind,p}=now
  if(kind==='pet'){
    // 坐下来闭着眼，跟着手轻轻晃；头上冒心。
    art.sprite('lamp',x+Math.round(Math.sin(p*4.5)*1.4),y,0,'Sleep',scale,p,false,true)
    if(p>.3)drawEmote(c,EMOTES.heart,x,y,t,52)
    for(let n=0;n<3;n++){
      const q=p-.5-n*.55
      if(q>0&&q<1.1)heart(art.rect,x+[-17,16,-10][n]+Math.sin(q*5+n)*2,y-24-q*20,q>.8)
    }
    return true
  }
  // 久别重逢先原地跳两下，再甩尾巴。
  const hop=kind==='welcome'?Math.min(p,1)*2:2, up=hop<2?Math.abs(Math.sin(hop*Math.PI))*9:0, q=kind==='welcome'?p-1:p
  // 正面和背面看不见尾巴，侧过一点身子。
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
