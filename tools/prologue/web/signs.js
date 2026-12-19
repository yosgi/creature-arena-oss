// 路牌（快速旅行）、左上角小地图、故事目标标记和画面边缘箭头。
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

// 剧情目标现身时，在精灵头顶画提示。
export function goalBadge(c,u,v,height,t) {
  const y=v-height-12+Math.sin(t*4)*1.5
  c.save()
  c.beginPath()
  c.arc(u,y,6,0,Math.PI*2)
  c.fillStyle=RED; c.strokeStyle='#2a0f12'; c.lineWidth=1.2
  c.stroke(); c.fill()
  c.fillStyle='#fff6e8'
  c.fillRect(u-.75,y-3.5,1.5,4); c.fillRect(u-.75,y+1.75,1.5,1.5)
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
// ---- 解锁卡片 ----
let cardTimer=0
export function signCard(name) {
  let box=document.getElementById('signCard')
  if(!box){
    box=document.createElement('div')
    box.id='signCard'
    box.innerHTML='<small>解锁了</small><strong></strong><span>靠近已解锁的石碑即可快速旅行</span>'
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
function edgeDot(W,H,x,y,pad) {
  return [clamp(x,pad,W-pad),clamp(y,pad,H-pad),x<pad||x>W-pad||y<pad||y>H-pad]
}
export function minimap(canvas,o) {
  const {terrain,rows,gates,tile,region,indoor,players,seat,pos,view,marker,full,signs,unlocked,solo}=o
  const g=canvas.getContext('2d'), W=canvas.width, H=canvas.height
  const mw=rows[0].length, mh=rows.length
  g.clearRect(0,0,W,H)
  g.fillStyle='#10262c'; g.fillRect(0,0,W,H)
  // 室内房间很小，整间画出来；野外取主角周围一块，靠边时不再跟随，免得画出地图外。
  let s,ox,oy,dx=0,dy=0
  const me=pos?.[seat]||players[seat].pos
  if(full || indoor || mw<=24){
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
    const [x,y,out]=edgeDot(W,H,X(q[0]),Y(q[1]),4)
    g.beginPath(); g.arc(x,y,out?2.6:3.2,0,Math.PI*2)
    g.fillStyle=CYAN; g.strokeStyle='#0b1d23'; g.lineWidth=1.5
    g.stroke(); g.fill()
  })
  // 自己：黄点。
  const x=X(me[0]), y=Y(me[1])
  g.beginPath(); g.arc(x,y,3.6,0,Math.PI*2)
  g.fillStyle=ME; g.strokeStyle='#152e34'; g.lineWidth=1.5
  g.stroke(); g.fill()
  if(marker){
    const [mx,my]=edgeDot(W,H,X((marker.x+.5)*tile),Y((marker.y+.5)*tile),8)
    g.beginPath()
    g.moveTo(mx,my-6); g.lineTo(mx+6,my); g.lineTo(mx,my+6); g.lineTo(mx-6,my); g.closePath()
    g.strokeStyle='#10262c'; g.lineWidth=2; g.fillStyle='#bcf7dd'
    g.stroke(); g.fill()
  }
}

// 同一张区域示意图可用于总菜单和石碑。只有石碑传送模式的已解锁地点可按 A 前往。
const LANDSCAPE_ICONS = {
  forest:'<path fill="#47694d" d="M1 35Q23 22 47 35V47H1Z"/><path fill="#30674c" d="M5 29 15 8 25 29Z"/><path fill="#76bd77" d="M5 24 15 4 25 24Z"/><path fill="#345d4a" d="M23 33 34 12 46 33Z"/><path fill="#68a868" d="M23 27 34 7 46 27Z"/><path stroke="#d3a66a" stroke-width="3" d="M15 24v10M34 27v9"/>',
  meadow:'<path fill="#5b9560" d="M2 37Q14 19 28 30Q39 22 46 32V46H2Z"/><path fill="#a5cc7e" d="M2 37Q14 27 28 36Q38 28 46 33V43H2Z"/><path stroke="#eddd99" stroke-width="2" d="M12 34v-9l-3-4m3 9 4-6m18 11v-9l-3-4m3 9 4-6"/><circle cx="24" cy="25" r="2.5" fill="#fbde88"/>',
  mountain:'<path fill="#647b88" d="M1 40 17 13 29 32 37 17 48 40Z"/><path fill="#a7bbc0" d="m10 25 7-12 8 13-8-4Z"/><path fill="#92a7ad" d="m30 28 7-11 7 13-7-4Z"/><path fill="#425d62" d="M1 40h47v5H1Z"/>',
  cave:'<path fill="#667b7d" d="M3 40 7 20 15 11 33 11 43 23 46 40Z"/><path fill="#40585d" d="M8 40 12 22 23 15 34 21 40 40Z"/><path fill="#152d38" d="M17 40V29l7-7 8 7v11Z"/><path fill="#a1b4ae" d="m7 20 8-9 8 4-11 7Z"/>',
  lava:'<path fill="#92584a" d="M2 41 17 10 33 10 46 41Z"/><path fill="#d27b65" d="m17 10 7 5 9-5-6 14 4 8-4 9H17l6-11-4-7Z"/><path fill="#ffc881" d="m23 16 3 8-3 6 4 5-3 6h-4l3-7-5-6Z"/><path fill="#f5b179" d="M1 42h46v3H1Z"/>',
  lake:'<ellipse cx="24" cy="34" rx="23" ry="12" fill="#648b62"/><ellipse cx="24" cy="34" rx="19" ry="9" fill="#4ba6c0"/><path stroke="#bfe7e7" stroke-width="2" d="M8 32h12m5 6h12m-8-9h9"/><path fill="#94b57b" d="M4 29 8 17 12 29ZM35 28 40 16 45 28Z"/>',
  beach:'<path fill="#519cba" d="M1 9h46v36H1Z"/><path fill="#e9ce96" d="M1 25Q16 15 28 28T47 32V45H1Z"/><path stroke="#d8f5eb" stroke-width="2" fill="none" d="M1 23Q16 13 28 26T47 30"/><path fill="#a68465" d="M32 36h6l-3 3Z"/><path stroke="#d6b87d" d="M7 37h9m0 4h6"/>',
  shore:'<path fill="#4d91af" d="M1 9h46v36H1Z"/><path fill="#ad9980" d="M1 26 9 19 20 29 29 23 47 34V45H1Z"/><path stroke="#d4efed" stroke-width="2" fill="none" d="m1 24 8-7 11 10 9-6 18 11"/><path fill="#746c64" d="m8 39 6-11 9 11Zm23 2 5-8 7 8Z"/>',
  ruins:'<path fill="#8e8a6e" d="M1 39 8 32h32l7 7v6H1Z"/><path fill="#c4ad82" d="M6 35 9 11 15 7 19 13v22Zm22 0 3-26 6-3 5 6v23Z"/><path stroke="#796b58" stroke-width="2" d="m11 17 5 4-4 5m23-10 4 4-4 6"/>',
  rails:'<path fill="#736c5b" d="M1 45 15 10h18l14 35Z"/><path stroke="#cab38e" stroke-width="4" d="M13 16h22M9 25h30M5 36h38"/><path stroke="#afb3ad" stroke-width="3" d="m16 10-10 35m26-35 10 35"/>',
  industrial:'<path fill="#52656d" d="M3 41V21l13-9v11l15-9v7h14v20Z"/><path fill="#9baaa9" d="M8 26h8v8H8Zm14 0h8v8h-8Zm14 0h6v8h-6Z"/><path fill="#324a53" d="M18 35h10v6H18Z"/><path fill="#c6ac78" d="M35 6h5v15h-5Z"/>',
  bay:'<path fill="#4da0b8" d="M1 9h46v36H1Z"/><path stroke="#bfe8e8" stroke-width="2" d="M4 35h10m21 3h10"/><path fill="#8e644b" d="m8 30 33 4-7 8-17-1Z"/><path stroke="#e2c38d" stroke-width="3" d="m23 10-3 23m0-9 11-7"/><path fill="#d3d2b9" d="m25 12-3 12 10-5Z"/>',
  town:'<path fill="#5b8a78" d="M1 37Q24 26 47 37V45H1Z"/><path fill="#ecd4a0" d="M8 24h20v17H8Z"/><path fill="#c67864" d="M4 25 18 12 32 25Z"/><path fill="#634a43" d="M16 32h6v9h-6Z"/><path fill="#d4c198" d="M31 19h11v22H31Z"/><path fill="#7ba4a0" d="m29 20 7-12 8 12Z"/>',
}
function landscapeKind(look) {
  const family=look.music?.family, variant=look.music?.variant
  if(variant==='ruins') return 'ruins'
  if(variant==='rails') return 'rails'
  if(variant==='industrial') return 'industrial'
  if(look.detail==='driftwood' && look.coast) return 'bay'
  if(look.lava) return 'lava'
  if(family==='town') return 'town'
  if(look.coast) return look.detail==='shells'?'beach':'shore'
  if(family==='sea') return 'lake'
  if(family==='forest') return 'forest'
  if(family==='mountain') return 'mountain'
  if(family==='cave') return 'cave'
  return 'meadow'
}

export function regionMapLayout(index) {
  const points=index.zones.map((name,z)=>{
    const [x,y]=index.looks?.[z]?.grid||[z%4,Math.floor(z/4)]
    return {z,name,x,y,kind:landscapeKind(index.looks?.[z]||{})}
  })
  const left=Math.min(...points.map(p=>p.x)), top=Math.min(...points.map(p=>p.y))
  return {
    cols:Math.max(...points.map(p=>p.x))-left+1,
    rows:Math.max(...points.map(p=>p.y))-top+1,
    points:points.map(p=>({...p,x:p.x-left,y:p.y-top})),
  }
}

export function regionMap(container,{index,region,unlocked,visited,goal,travel,onSelect}) {
  const {points,cols,rows}=regionMapLayout(index)
  const outdoors=z=>z<index.zones.length?z:index.parents[z-index.zones.length]
  const current=outdoors(region), goalRegion=goal?outdoors(goal.z):null
  const opened=new Set(unlocked), explored=new Set(visited)
  const frame=document.createElement('div')
  frame.className='regionMapFrame'
  const board=document.createElement('div')
  board.className='regionMap'
  board.style.setProperty('--map-cols',cols)
  board.style.setProperty('--map-rows',rows)
  const svg=document.createElementNS('http://www.w3.org/2000/svg','svg')
  svg.classList.add('regionLinks')
  svg.setAttribute('viewBox','0 0 '+cols+' '+rows)
  svg.setAttribute('preserveAspectRatio','none')
  svg.setAttribute('aria-hidden','true')
  for(const [a,b] of index.links){
    const from=points[a],to=points[b]
    if(!from||!to)continue
    const line=document.createElementNS(svg.namespaceURI,'line')
    line.setAttribute('x1',from.x+.5)
    line.setAttribute('y1',from.y+.5)
    line.setAttribute('x2',to.x+.5)
    line.setAttribute('y2',to.y+.5)
    if(opened.has(a)&&opened.has(b))line.classList.add('open')
    svg.append(line)
  }
  board.append(svg)
  for(const p of points) {
    const here=p.z===current, open=opened.has(p.z)
    const marked=p.z===goalRegion
    const selectable=travel&&open&&!here
    const tile=document.createElement(selectable?'button':'div')
    tile.className='regionTile'+(here?' current':open?' unlocked':' locked')+(marked?' goal':'')
    tile.dataset.region=p.z
    tile.dataset.terrain=p.kind
    tile.style.gridColumn=p.x+1
    tile.style.gridRow=p.y+1
    tile.setAttribute('aria-label',p.name+'，'+(here?'当前位置':open?'石碑已解锁':explored.has(p.z)?'已探索，石碑未解锁':'石碑未解锁')+(marked?'，剧情提示：'+goal.name:''))
    if(selectable) {
      tile.type='button'
      tile.onclick=()=>onSelect(p.z)
    } else if(!travel) tile.tabIndex=0
    const icon=document.createElementNS(svg.namespaceURI,'svg')
    icon.setAttribute('viewBox','0 0 48 48')
    icon.setAttribute('aria-hidden','true')
    icon.classList.add('regionIcon')
    icon.innerHTML=LANDSCAPE_ICONS[p.kind]
    const label=document.createElement('strong')
    label.textContent=p.name
    const status=document.createElement('small')
    status.textContent=here?'◆ 当前位置':open?'石碑已解锁':explored.has(p.z)?'已探索':'未解锁'
    tile.append(icon,label,status)
    if(marked) {
      const pin=document.createElement('span')
      pin.className='regionGoalPin'
      pin.textContent='◆'
      pin.setAttribute('aria-hidden','true')
      tile.append(pin)
    }
    board.append(tile)
  }
  frame.append(board)
  container.replaceChildren(frame)
}
