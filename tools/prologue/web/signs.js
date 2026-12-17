// 路牌（快速旅行）、左上角小地图、大地图、故事目标标记和画面边缘箭头。
// 服务端在野外画面里给出 signs（已解锁路牌所在的区域）、goal（下一个故事目标）和 warped（传送次数）。
const clamp=(x,a,b)=>Math.max(a,Math.min(b,x))
const GOLD='#ffd76a', RED='#ff5a4a', CYAN='#8fe6ff', ME='#ffe576'

// ---- 野外：路牌石碑 ----
export function fieldSigns(art,objects,signs,region,unlocked,view,t) {
  const s=signs?.[region]
  if(!s) return
  const [,i,j]=s, u=i*24+12, v=j*24+18
  if(u<view.x-40||u>view.x+view.w+40||v<view.y-40||v>view.y+view.h+60) return
  const open=unlocked?.includes(region)
  objects.push([v,()=>stele(art,u,v,open,t)])
}
function stele(art,u,v,open,t) {
  const {rect,oval,glow}=art
  oval(u,v+1,11,4,'#14334255')
  rect(u-9,v-4,18,5,'#5d5a63')
  rect(u-8,v-5,16,2,'#8d8a93')
  rect(u-7,v-26,14,22,'#4c4b57')
  rect(u-6,v-27,12,22,open?'#9fa3ad':'#7d8089')
  rect(u-4,v-29,8,2,open?'#9fa3ad':'#7d8089')
  rect(u-6,v-27,2,22,'#c4c8cf')
  // 刻纹：解锁后描金，没解锁时是暗的。
  const ink=open?GOLD:'#565965'
  rect(u-3,v-23,6,1,ink); rect(u-3,v-19,6,1,ink); rect(u-3,v-15,4,1,ink); rect(u-3,v-11,6,1,ink)
  if(open){
    glow(u,v-18,12+Math.sin(t*2.4)*2,'#ffe07a55')
    rect(u-1,v-33-Math.sin(t*3)*1.5,2,2,'#fff6c4')
  } else {
    // 没查看过：头顶一闪一闪的小问号，提示可以去看看。
    const a=.5+.5*Math.sin(t*3)
    art.rect(u-1,v-38,3,1,'rgba(255,240,180,'+a+')')
    art.rect(u+1,v-37,1,2,'rgba(255,240,180,'+a+')')
    art.rect(u,v-35,1,1,'rgba(255,240,180,'+a+')')
    art.rect(u,v-33,1,1,'rgba(255,240,180,'+a+')')
  }
}

// ---- 野外：故事目标（红色感叹号）与边缘箭头 ----
export function goalBadge(c,u,v,t,quiet=false) {
  if(quiet) {
    // 低调版：小一号的暗黄圆点，不跳动、没有红色，只提醒「这里有事」。
    const y=v-40
    c.save()
    c.beginPath()
    c.arc(u,y,4.5,0,Math.PI*2)
    c.fillStyle='#d8b55acc'; c.strokeStyle='#2a1f0f99'; c.lineWidth=1
    c.stroke(); c.fill()
    c.fillStyle='#2b2210'
    c.fillRect(u-.5,y-2.5,1,3); c.fillRect(u-.5,y+1.5,1,1)
    c.restore()
    return
  }
  const bob=Math.sin(t*4)*2, y=v-44+bob
  c.save()
  c.beginPath()
  c.arc(u,y,8,0,Math.PI*2)
  c.fillStyle=RED; c.strokeStyle='#2a0f12'; c.lineWidth=2
  c.stroke(); c.fill()
  c.fillStyle='#fff6e8'
  c.fillRect(u-1,y-5,2,6); c.fillRect(u-1,y+2.5,2,2)
  c.restore()
}
// 目标在画面外时，在画面边缘画一个指向它的箭头和文字。返回是否画了。
// room（可选）：{safe:[x0,y0,x1,y1], avoid:[[x0,y0,x1,y1],...]}，都是世界坐标。
// 箭头和文字整体留在 safe 里（同屏合屏时是自己那半边），并且不压到 avoid（摇杆、右下角按钮、小地图等）。
// 做法：箭头仍在「safe 中心 → 目标」这条射线上，只沿射线往回收，直到整块标记不碰任何按钮，方向始终准确。
export function edgeArrow(c,view,a,b,color,text,t,big,room) {
  const {x,y,w,h}=view, m=16
  if(a>x+m/2 && a<x+w-m/2 && b>y+m && b<y+h-m/2) return false
  const [sx0,sy0,sx1,sy1]=room?.safe||[x,y,x+w,y+h]
  const cx=(sx0+sx1)/2, cy=(sy0+sy1)/2, dx=a-cx, dy=b-cy
  const len=Math.max(1e-3,Math.hypot(dx,dy)), ux=dx/len, uy=dy/len
  const ang=Math.atan2(dy,dx), pulse=1+Math.sin(t*5)*.08
  c.save()
  c.font='bold '+(big?12:9)+'px system-ui'
  const tx=-Math.cos(ang)*18, ty=-Math.sin(ang)*14
  const tw=c.measureText(text).width, th=big?14:11
  // 标记（箭头 ±10 加文字框）相对箭头尖的外框。
  const bx0=Math.min(-10,tx-tw/2-2), bx1=Math.max(10,tx+tw/2+2)
  const by0=Math.min(-10,ty-th/2-1), by1=Math.max(10,ty+th/2+1)
  const pad=6
  // 射线 cx+ux*s 在矩形 [lx,hx]×[ly,hy] 里的进入 / 离开参数（slab 法）。
  const slab=(lx,ly,hx,hy)=>{
    let near=-Infinity, far=Infinity
    for(const [o,u,lo,hi] of [[cx,ux,lx,hx],[cy,uy,ly,hy]]){
      if(Math.abs(u)<1e-9){ if(o<lo||o>hi) return null; continue }
      const s0=(lo-o)/u, s1=(hi-o)/u
      near=Math.max(near,Math.min(s0,s1)); far=Math.min(far,Math.max(s0,s1))
    }
    return near<=far?[near,far]:null
  }
  // 整块标记都在 safe 里时，箭头尖能走到的最远处。
  const inside=slab(sx0+pad-bx0,sy0+pad-by0,sx1-pad-bx1,sy1-pad-by1)
  let s=inside?Math.max(0,inside[1]):0
  // 碰到按钮就退到按钮（按标记外框扩大后）的入口前；退一次可能又碰到别的，所以多试几轮。
  const zones=(room?.avoid||[]).map(([ox0,oy0,ox1,oy1])=>[ox0-pad-bx1,oy0-pad-by1,ox1+pad-bx0,oy1+pad-by0])
    .filter(([lx,ly,hx,hy])=>!(cx>lx&&cx<hx&&cy>ly&&cy<hy))
  for(let round=0;round<8;round++){
    const px=cx+ux*s, py=cy+uy*s
    const hit=zones.find(([lx,ly,hx,hy])=>px>lx&&px<hx&&py>ly&&py<hy)
    if(!hit) break
    const span=slab(...hit)
    s=Math.max(0,span?Math.min(s,span[0])-.5:0)
  }
  const u=cx+ux*s, v=cy+uy*s
  c.translate(u,v)
  c.save()
  c.rotate(ang)
  c.scale(pulse,pulse)
  c.beginPath()
  c.moveTo(9,0); c.lineTo(-5,-7); c.lineTo(-2,0); c.lineTo(-5,7); c.closePath()
  c.fillStyle=color; c.strokeStyle='#0b1d23'; c.lineWidth=2
  c.stroke(); c.fill()
  c.restore()
  c.textAlign='center'; c.textBaseline='middle'
  c.lineWidth=3; c.strokeStyle='#0b1d23cc'; c.strokeText(text,tx,ty)
  c.fillStyle=color; c.fillText(text,tx,ty)
  c.restore()
  return true
}
// 故事目标在世界坐标里的位置：本区就是目标本身，别的区就是该走的出入口。
export function goalPoint(goal,region,gates) {
  if(!goal) return null
  if(goal.z===region) return {x:goal.x*24+12,y:goal.y*24+12,here:true}
  const g=goal.via!=null?gates?.[goal.via]:null
  return g?{x:g.x*24+12,y:g.y*24+12,here:false,to:g.to}:null
}

// ---- 解锁卡片 ----
let cardTimer=0
export function signCard(name) {
  let box=document.getElementById('signCard')
  if(!box){
    box=document.createElement('div')
    box.id='signCard'
    box.innerHTML='<small>解锁了</small><strong></strong><span>在地图上点金色石碑就能快速旅行</span>'
    box.onclick=()=>box.classList.remove('show')
    document.body.appendChild(box)
  }
  box.querySelector('strong').textContent=name
  box.classList.remove('show')
  void box.offsetWidth
  box.classList.add('show')
  clearTimeout(cardTimer)
  cardTimer=setTimeout(()=>box.classList.remove('show'),3200)
}

// ---- 左上角小地图：只画当前区域，主角居中，跟随视野框 ----
function bang(g,x,y,r) {
  g.beginPath(); g.arc(x,y,r,0,Math.PI*2)
  g.fillStyle=RED; g.strokeStyle='#2a0f12'; g.lineWidth=1.5
  g.stroke(); g.fill()
  g.fillStyle='#fff'
  g.fillRect(x-.8,y-r*.6,1.6,r*.75); g.fillRect(x-.8,y+r*.3,1.6,1.6)
}
function edgeDot(g,W,H,x,y,pad) {
  return [clamp(x,pad,W-pad),clamp(y,pad,H-pad),x<pad||x>W-pad||y<pad||y>H-pad]
}
function pointer(g,x,y,ang,color) {
  g.save(); g.translate(x,y); g.rotate(ang)
  g.beginPath(); g.moveTo(6,0); g.lineTo(-4,-4.5); g.lineTo(-2,0); g.lineTo(-4,4.5); g.closePath()
  g.fillStyle=color; g.strokeStyle='#0b1d23'; g.lineWidth=1.5
  g.stroke(); g.fill(); g.restore()
}
export function minimap(canvas,o) {
  const {terrain,rows,gates,tile,region,indoor,players,seat,pos,view,signs,unlocked,goal,solo,t}=o
  const g=canvas.getContext('2d'), W=canvas.width, H=canvas.height
  const mw=rows[0].length, mh=rows.length
  g.clearRect(0,0,W,H)
  g.fillStyle='#10262c'; g.fillRect(0,0,W,H)
  // 室内房间很小，整间画出来；野外取主角周围一块，靠边时不再跟随，免得画出地图外。
  let s,ox,oy,dx=0,dy=0
  const me=pos?.[seat]||players[seat].pos
  if(indoor || mw<=24){
    s=Math.min(W/mw,H/mh); ox=0; oy=0; dx=(W-mw*s)/2; dy=(H-mh*s)/2
  } else {
    const ww=Math.min(mw,40), wh=Math.min(mh,ww*H/W)
    s=W/ww
    ox=clamp(me[0]/tile-ww/2,0,mw-ww); oy=clamp(me[1]/tile-wh/2,0,mh-wh)
  }
  const X=wx=>(wx/tile-ox)*s+dx, Y=wy=>(wy/tile-oy)*s+dy
  g.imageSmoothingEnabled=false
  g.drawImage(terrain,-ox*s+dx,-oy*s+dy,mw*s,mh*s)
  g.fillStyle='#0b1d2330'; g.fillRect(0,0,W,H)
  // 视野框：现在画面里能看到的范围。
  if(view && !indoor){
    g.strokeStyle='#fff7d8cc'; g.lineWidth=1
    g.strokeRect(Math.round(X(view.x))+.5,Math.round(Y(view.y))+.5,view.w/tile*s,view.h/tile*s)
  }
  // 出入口和门。
  for(const gate of gates){
    const x=X(gate.x*tile+12), y=Y(gate.y*tile+12)
    if(x<-4||y<-4||x>W+4||y>H+4) continue
    if(gate.kind==='door'){
      g.fillStyle='#2a1a16'; g.fillRect(x-3,y-4,6,6)
      g.fillStyle='#ffcf86'; g.fillRect(x-2,y-3,4,4)
    } else {
      g.fillStyle='#132b33'; g.fillRect(x-3.5,y-3.5,7,7)
      g.fillStyle='#fff3c4'; g.fillRect(x-2.5,y-2.5,5,5)
    }
  }
  // 本区的路牌：解锁的是金色，没解锁的是灰色。
  const sg=!indoor && signs?.[region]
  if(sg){
    const x=X(sg[1]*tile+12), y=Y(sg[2]*tile+12), open=unlocked?.includes(region)
    g.fillStyle='#1a1a22'; g.fillRect(x-3,y-5,6,8)
    g.fillStyle=open?GOLD:'#a5a8b0'; g.fillRect(x-2,y-4,4,6)
  }
  // 队友：青点，跑出小地图时贴在边上。
  players.forEach((p,k)=>{
    if(k===seat || p.region!==region || (p.offline && !solo)) return
    const q=pos?.[k]||p.pos
    const [x,y,out]=edgeDot(g,W,H,X(q[0]),Y(q[1]),4)
    g.beginPath(); g.arc(x,y,out?2.6:3.2,0,Math.PI*2)
    g.fillStyle=CYAN; g.strokeStyle='#0b1d23'; g.lineWidth=1.5
    g.stroke(); g.fill()
  })
  // 故事目标：本区画红色「!」，在别的区就在边上画朝向该走出口的箭头。
  const gp=goalPoint(goal,region,gates)
  if(gp){
    const x=X(gp.x), y=Y(gp.y), pad=7
    const inside=x>=pad&&x<=W-pad&&y>=pad&&y<=H-pad
    if(inside){
      if(!gp.here){ g.strokeStyle=RED; g.lineWidth=1.5; g.strokeRect(x-5,y-5,10,10) }
      bang(g,x,y-(gp.here?0:9),4.5+Math.sin((t||0)*4)*.4)
    } else {
      const cx=W/2, cy=H/2, ang=Math.atan2(y-cy,x-cx)
      const k=Math.min((W/2-pad)/Math.max(1e-3,Math.abs(x-cx)),(H/2-pad)/Math.max(1e-3,Math.abs(y-cy)))
      pointer(g,cx+(x-cx)*k,cy+(y-cy)*k,ang,RED)
    }
  }
  // 自己：黄点。
  const x=X(me[0]), y=Y(me[1])
  g.beginPath(); g.arc(x,y,3.6,0,Math.PI*2)
  g.fillStyle=ME; g.strokeStyle='#152e34'; g.lineWidth=1.5
  g.stroke(); g.fill()
}

// ---- 大地图：只画去过的区域；相邻没去过的画灰色剪影加「？」，其余不画 ----
export function worldMap(canvas,o) {
  const {index,state,seat,region,visited,unlocked,goal,finds,title}=o
  const g=canvas.getContext('2d'), w=canvas.width, h=canvas.height
  const zones=index.zones.length
  const outside=z=>z<zones?z:index.parents[z-zones]
  const known=new Set([outside(region),...(visited||[]).map(outside)])
  const near=new Set()
  for(const [a,b] of index.links){
    if(known.has(a)&&!known.has(b)) near.add(b)
    if(known.has(b)&&!known.has(a)) near.add(a)
  }
  // 每片野外在大地图上的格子由服务端下发（look.grid）。画面范围 = 家乡 4 × 3 格，
  // 再扩到所有去过、相邻的区域；没走到第一章时和原来的布局完全一样。
  const grid=z=>index.looks?.[z]?.grid||[z%4,Math.floor(z/4)]
  let left=0,right=3,top=0,bottom=2
  for(const z of [...known,...near,...(goal?[outside(goal.z)]:[])]) if(z<zones){
    const [c,r]=grid(z)
    left=Math.min(left,c);right=Math.max(right,c);top=Math.min(top,r);bottom=Math.max(bottom,r)
  }
  const cw=w/(right-left+1), ch=h/(bottom-top+1)
  const point=z=>{const [c,r]=grid(z);return [(c-left+.5)*cw,(r-top+.5)*ch]}
  g.fillStyle='#102b32'
  g.fillRect(0,0,w,h)
  const routes=(state.scene.routes||[]).map(([,z,,,to])=>[z,to,true])
  for(const n of state.scene.trip?.roads||[]){
    const [,,a,b]=index.tracks[n]
    routes.push([a,b,true])
  }
  const bends=index.bends||[]
  for (const [n,[a,b,secret]] of [...index.links,...routes].entries()) {
    const shown=z=>known.has(z)||(!secret&&near.has(z))
    if(!shown(a)||!shown(b)||(!known.has(a)&&!known.has(b))) continue
    const dim=!known.has(a)||!known.has(b)
    const [u,v]=point(a), [x,y]=point(b)
    g.beginPath()
    g.moveTo(u,v)
    // 弯曲量按原来每行 160 像素写的，行高变了就等比缩放。
    const bend=!secret && n<index.links.length ? bends[n]||0 : 0, curved=bend!==0
    if(curved) g.quadraticCurveTo((x+u)/2,(y+v)/2+bend*ch/(h/3),x,y)
    else g.lineTo(x,y)
    g.lineWidth=4
    g.setLineDash(dim?[8,8]:[])
    g.strokeStyle=dim?'#4c6668':secret?'#ffdb6c':curved?'#73bfd8':'#a2bca7'
    g.stroke()
  }
  g.setLineDash([])
  g.textAlign='center'
  g.textBaseline='alphabetic'
  // 每个区域调查过几间屋子：区域格里的小勾。
  const checks={}
  for(const r of finds||[]) if(r>=zones){ const z=outside(r); checks[z]=(checks[z]||0)+1 }
  const hits=[]
  index.zones.forEach((name,z)=>{
    const [x,y]=point(z)
    if(known.has(z)){
      const here=z===outside(region)
      g.fillStyle=here?'#ffda8b':'#34525a'
      g.fillRect(x-76,y-33,152,66)
      g.fillStyle='#183539'
      g.fillRect(x-73,y-30,146,60)
      g.font='bold 27px system-ui'
      g.fillStyle=here?'#ffda8b':'#e5efe2'
      g.fillText(name,x,y+9)
      if(checks[z]){
        g.font='bold 15px system-ui'
        g.fillStyle='#8aebbd'
        g.textAlign='left'
        g.fillText('✓'.repeat(Math.min(3,checks[z])),x-68,y-14)
        g.textAlign='center'
      }
      if(unlocked?.includes(z) && z<zones){
        // 已解锁的路牌：金色石碑，点一下快速旅行。
        const sx=x+58, sy=y+12
        g.fillStyle='#2a2414'; g.fillRect(sx-9,sy-15,18,25)
        g.fillStyle=GOLD; g.fillRect(sx-7,sy-13,14,21)
        g.fillStyle='#8a6a22'
        for(const r of [-9,-5,-1,3]) g.fillRect(sx-4,sy+r,8,2)
        hits.push({z,x:sx,y:sy,r:22})
      }
    } else if(near.has(z)){
      g.fillStyle='#24393d'
      g.fillRect(x-76,y-33,152,66)
      g.fillStyle='#1a2d31'
      g.fillRect(x-73,y-30,146,60)
      g.font='bold 32px system-ui'
      g.fillStyle='#5b7477'
      g.fillText('？',x,y+11)
    }
  })
  for (const k of [1-seat,seat]) {
    const p=state.players[k]
    if(!p) continue
    const [x,y]=point(outside(p.region))
    g.beginPath()
    g.arc(x+(seat===k?-14:14),y+33,10,0,Math.PI*2)
    g.lineWidth=3
    g.strokeStyle='#152e34'
    g.fillStyle=k===seat?ME:CYAN
    g.stroke()
    g.fill()
  }
  for(const mark of state.scene.trip?.marks||[])if(mark){
    const [mx,my]=point(outside(mark[0]))
    g.fillStyle='#ff926d'
    g.fillRect(mx+55,my-43,17,18)
    g.fillRect(mx+55,my-43,4,32)
  }
  // 下一个故事目标：标在它所在的区域格上（没去过的区域也标，给出方向）。
  if(goal){
    const [x,y]=point(outside(goal.z))
    bang(g,x+70,y-33,14)
    g.font='bold 19px system-ui'
    g.lineWidth=5; g.strokeStyle='#102b32'
    g.strokeText('目标 · '+goal.name,x,y-42)
    g.fillStyle='#ffb4a8'
    g.fillText('目标 · '+goal.name,x,y-42)
  }
  return hits
}
// 大地图上点到了哪块路牌。
export function mapHit(canvas,hits,e) {
  const r=canvas.getBoundingClientRect()
  // object-fit:contain：画面按比例缩放后居中。
  const k=Math.min(r.width/canvas.width,r.height/canvas.height)
  const x=(e.clientX-r.left-(r.width-canvas.width*k)/2)/k
  const y=(e.clientY-r.top-(r.height-canvas.height*k)/2)/k
  return hits.find(s=>Math.hypot(s.x-x,s.y-y)<s.r)
}
