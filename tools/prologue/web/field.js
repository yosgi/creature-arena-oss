import * as life from './life.js'
import {drawEmote} from './emotes.js'
import {createFx,buildingLights} from './fx.js'
// 粒子、光照、雨、脚步尘土、走路的轻跳。画质按设备自动选，掉帧时自动降到 low。
export const fx=createFx({seed:1})
let lightsCache=[], stepAt=[0,0], shaken=new Set(), rewardTimer=0
import {interior,workshop,decorations,sign,details,station,tent,signal,elderTree,clocktower,cityFacade,gymSign,gymStands,gymPracticeAreas} from './places.js'
// 路牌、小地图、大地图、故事目标（signs.js）。
import {fieldSigns,edgeArrow,signCard,minimap,regionMap} from './signs.js'
let lastSigns=null, lastWarp=null, waitingSign=null
// 场景技能（居合斩、碎岩、怪力）：障碍绘制、动画和互动提示都在 skills.js。
import * as skills from './skills.js'
import * as actions from './actions.js'
import * as pad from './pad.js'
// 商店面板、背包（道具、选用的球、衣柜）、HUD 上的效果倒计时（shop.js）。
import * as shopUi from './shop.js'
// 浮漂、拉线小游戏和收获卡片（fishing.js）。
import * as fishing from './fishing.js'
// 地形像素管线（terrain.js：色阶底图 + 47 块自动拼接 + 水面动画图集）和树、石精灵（flora.js）。
import {buildModel,renderChunk,shimmerAtlas,foamAtlas,drawsBoulder,hash3,L as LAYER,FULL,VARIANTS,SHIMMER_FRAMES,FOAM_FRAMES} from './terrain.js'
import {treeSprite,pineSprite,rockSprite} from './flora.js'
// Shared pixel coordinates with wild.py. Only the camera and effects are local.
const $ = id => document.getElementById(id)
// 每片野外的外观由服务端按区域属性下发（index.looks），不再按区域下标写死。
const look = z => index?.looks?.[z] || {}
const landOf = z => look(z).land || '#9cc76e'
const clamp = (x, a, b) => Math.max(a, Math.min(b, x))
let map, art, tile, width, height, terrain, send, beep, toast, portrait, state, seat, selected, target
let storyPoint=null, storyLine=0
const ids = {}, frames = new Map(), companions = new Map(), chunks = new Map(), props = new Map()
let view, effects = [], marker, lastTime, notice, lastCode, pendingUntil = 0, lastGain = null
// 同屏双人的镜头。couch.js 每帧给出两人的位置（同一份插值），上层画面只画自己那一半。
let couch = null, couchPos = null
export function couchCamera(c) { couch = c }
let couchAct=''
export function couchPrompt(text) { couchAct=text }
export function couchInfo() {
  if (region < 0 || region !== state?.players[seat].region || !view) return null
  return { region, indoor: !!indoor, pos: couchPos, act: couchAct, focus: ownFocus() }
}
// 两人在镜头里各占一半：离得近时镜头都停在中点，画面完全重合；离远了，镜头各自偏向自己一侧。
export function splitCamera(a, b, w, h) {
  const dx = b[0] - a[0], dy = b[1] - a[1], d = Math.hypot(dx, dy)
  if (d < 1) return { cx: a[0], cy: a[1], ux: 1, uy: 0, apart: 0 }
  const ux = dx / d, uy = dy / d
  const reach = .25 * Math.min(Math.abs(ux) > 1e-3 ? w / Math.abs(ux) : 1e9, Math.abs(uy) > 1e-3 ? h / Math.abs(uy) : 1e9)
  const k = Math.min(d / 2, reach)
  return { cx: a[0] + ux * k, cy: a[1] + uy * k, ux, uy, apart: d / 2 - reach }
}
// 屏幕矩形里 (p - 中心)·u >= 0 的那一半。
function halfPlane(w, h, ux, uy) {
  const corners = [[0, 0], [w, 0], [w, h], [0, h]], out = []
  const side = ([x, y]) => (x - w / 2) * ux + (y - h / 2) * uy
  corners.forEach((p, i) => {
    const q = corners[(i + 1) % 4], sp = side(p), sq = side(q)
    if (sp >= 0) out.push(p)
    if ((sp >= 0) !== (sq >= 0)) {
      const k = sp / (sp - sq)
      out.push([p[0] + (q[0] - p[0]) * k, p[1] + (q[1] - p[1]) * k])
    }
  })
  return out
}
export function init(data, tools) {
  art = tools
  index = map = data.field
  life.configure(index)
  tile = map.tile
  for (const key of Object.keys(map.forms)) ids[key] = 'wild_' + key
  data.partners.forEach((p,i) => ids[p.id] = i)
  ids.marill = 'marill'
}
// 当前房间码。换房间时按房间记的序号（收获卡片 haulSeen、收服卡片 lastGain）要清掉（评审 C7）；
// 同一房间断线重连不清，重连时弹出的卡片照旧。
let roomCode = null
export function room(code) {
  if(code===roomCode) return
  roomCode=code
  lastGain=null
  fishing.forget()
}
export function reset() {
  roomCode=null
  lastGain=null
  fishing.forget()
  region=requested=-1
  $('ui').classList.remove('indoors','story-talking')
  storyPoint=null
  storyLine=0
  state = view = selected = target = marker = lastCode = null
  clearTimeout(notice)
  dismissReward()
  pendingUntil = 0
  lastSigns = lastWarp = waitingSign = null
  frames.clear()
  companions.clear()
  effects = []
}
// 小地图上每格的颜色：和地形用同一套色阶的中间级。
function ground(x,y) {
  const z = region, p = model?.pal
  if(!p) return landOf(z)
  switch(map.rows[y]?.[x]) {
    case '~': return p.swatch('shallow')
    case '+': return p.swatch('wood')
    case '=': return p.swatch(p.path)
    case 'T': return p.swatch('forest')
    case 'R': return p.swatch('cliff')
    case '#': return '#884837'
    default: return model.member[LAYER.SHORE][y*model.W+x] ? p.swatch('shore') : p.swatch('ground')
  }
}
// Small cached pieces keep the continuous world within phone canvas limits.
// 静态地形按 8×8 格一块预渲染成离屏画布：进区域时先画看得见的几块，其余在空闲时（requestIdleCallback）
// 由近到远补齐，整片 64×48 格一共 48 块，换区域才清掉重建。每帧只画水面闪光和浪花两层动画。
const side = 8
let model=null, waterFx=null, idleQueued=false, chunkCost=1.5
// 一块分四次（每次 4×4 格）画完：慢手机上画一整块要二三十毫秒，拆开后每帧只花几毫秒。
// partial 里是画到一半的块；chunkStep 每次画一小片，画完才放进 chunks（之前那块先铺底色）。
const partial=new Map()
function chunkStep(cx,cy) {
  const key = cx+','+cy
  const hit=chunks.get(key)
  if (hit) return hit
  const t0=performance.now()
  let p=partial.get(key)
  if(!p) partial.set(key,p={canvas:art.bake(side*tile,side*tile,()=>{}),step:0})
  const half=side/2, qx=p.step%2, qy=p.step>>1
  const px = renderChunk(model,cx*side+qx*half,cy*side+qy*half,half,half)
  p.canvas.getContext('2d').putImageData(new ImageData(px.data,px.w,px.h),qx*half*tile,qy*half*tile)
  chunkCost=chunkCost*.7+(performance.now()-t0)*.3
  if(++p.step<4) return null
  partial.delete(key)
  const {bake,rnd} = art
  // 各区域的地面小物件（蘑菇、落叶、麦穗、贝壳、睡莲……）照旧画在地形上面。
  const canvas=bake(side*tile,side*tile,c=>{
    c.drawImage(p.canvas,0,0)
    for (let j=0;j<side;j++) for (let i=0;i<side;i++) {
      const x = cx*side+i, y = cy*side+j, kind = map.rows[y]?.[x]
      if (kind===undefined) continue
      const seed = y*170+x
      details(art,look(region),kind,i*tile,j*tile,n => rnd(seed*137+n))
    }
  })
  chunks.set(key,canvas)
  return canvas
}
function chunk(cx,cy) {
  let img=null
  while(!(img=chunkStep(cx,cy)));
  return img
}
const idle=fn=>typeof requestIdleCallback==='function' ? requestIdleCallback(fn,{timeout:800}) : setTimeout(fn,40)
// 一小段空闲活儿（一片浪花图集、一张精灵）：这次空闲剩的时间不够就等下一次，最多让 8 次，
// 免得超时被强行塞进忙碌的一帧里。
const idleWork=(fn,tries=0)=>typeof requestIdleCallback==='function'
  ? requestIdleCallback(d=>d.timeRemaining()>=8 || tries>=8 ? fn() : idleWork(fn,tries+1),{timeout:400})
  : setTimeout(fn,40)
// 空闲时补齐还没画的块，离镜头近的先画；本帧剩余时间不够画一块就留到下次。
function prefetch(z) {
  if(idleQueued || indoor || !model || chunks.size>=Math.ceil(model.W/side)*Math.ceil(model.H/side)) return
  idleQueued=true
  const run=deadline=>{
    idleQueued=false
    if(region!==z || indoor || !model) return
    const cx=view?(view.x+view.w/2)/(side*tile):0, cy=view?(view.y+view.h/2)/(side*tile):0
    const todo=[]
    for(let j=0;j<Math.ceil(model.H/side);j++) for(let i=0;i<Math.ceil(model.W/side);i++)
      if(!chunks.has(i+','+j)) todo.push([Math.hypot(i+.5-cx,j+.5-cy),i,j])
    todo.sort((a,b)=>a[0]-b[0])
    let done=0
    for(const [,i,j] of todo){
      // 按小片画：剩余时间够一片就画一片，画不完的块下次接着画。
      let img=null
      while(!img && (deadline.timeRemaining()>=chunkCost+1 || (deadline.fake && !done))) { img=chunkStep(i,j); done++ }
      if(!img) break
    }
    prefetch(z)
  }
  if(typeof requestIdleCallback==='function') requestIdleCallback(run,{timeout:1500})
  // iOS Safari 没有 requestIdleCallback：每 20ms 给一段 6ms 的预算，模拟空闲回调（每次至少画一块）。
  else setTimeout(()=>{const t0=performance.now();run({timeRemaining:()=>Math.max(0,6-(performance.now()-t0)),fake:true})},20)
}
// 水面动画图集（闪光 8 帧 × 4 变体、浪花 47 种岸形 × 6 帧），每区域生成一次。
// 浪花图集分片生成：每次空闲回调做 8 种岸形，拼到同一张画布上（还没做到的岸形暂时没有浪花），
// 免得一次做完 47 种在慢手机上卡住一帧。
function buildWaterFx(z) {
  const toCanvas=({data,w,h})=>art.bake(w,h,c=>c.putImageData(new ImageData(data,w,h),0,0))
  waterFx={shimmer:toCanvas(shimmerAtlas(model)),foam:art.bake(47*tile,FOAM_FRAMES*tile,()=>{})}
  const step=from=>{
    if(region!==z || !model || !waterFx) return
    const part=foamAtlas(model,from,Math.min(47,from+8))
    waterFx.foam.getContext('2d').putImageData(new ImageData(part.data,part.w,part.h),from*tile,0)
    if(from+8<47) idleWork(()=>step(from+8))
  }
  idleWork(()=>step(0))
}

// Source rectangles follow each silhouette, including spires above the row boundary.
const houses = {
  lab:[8,0,402,397], tackle_shop:[413,23,414,374], bakery:[831,0,419,386],
  photo_studio:[0,404,415,405], herbalist:[416,413,420,397], hall:[837,386,417,423],
  dojo:[0,817,424,432], temple:[425,810,410,441], clock:[836,809,418,443]
}
const landscape = {
  oak:[0,0,418,388], ash:[424,0,408,386], maple:[833,0,421,389],
  fir:[53,389,314,388], rock:[419,410,397,347], cave:[830,394,424,379],
  light:[54,777,281,477], mill:[416,772,313,482], station:[755,775,499,479]
}
const architecture = {
  gym_wind:'hall',gym_maple:'dojo',gym_deepwood:'hall',gym_sandstone:'temple',
  city_gym:'clock',gym_gorge:'dojo',city_hall:'hall',city_exchange:'temple',
  city_market:'bakery',city_arcade:'photo_studio',city_row:'clock',
  red:'bakery',blue:'herbalist',clocktower:'clock'
}

function scenery(c,kind,z,n) {
  const zone=look(z)
  const room=index.regionIds?.[n]?.split('.')[1]
  let name=architecture[kind] || kind
  let width=110,height=98,offset=0
  if(kind==='T'){
    if(zone.fruit||zone.persimmon||zone.frost)return false
    const autumn=zone.maple==='all'||(zone.maple==='some'&&n===1)
    name=zone.pine?'fir':autumn?'maple':n%2?'ash':'oak'
    width=(zone.pine?32:39)+n*3
    height=(zone.pine?51:41)+n*4
  }else if(kind==='R'){
    if(zone.frost||zone.lava||zone.soil||zone.crystal||n===0)return false
    name='rock'
    width=32
    height=24
  }else if(kind==='red'||kind==='blue'){
    if(houses[room])name=room
    if(room==='herder_hut')name='herbalist'
    if(room==='shipwright')name='tackle_shop'
    if(name==='bakery')offset=-10
  }else if(kind==='light'||kind==='mill'){
    width=kind==='light'?69:79
    height=124
  }else if(kind==='cave'){
    height=80
  }else if(kind.startsWith('gym_')||['station','city_gym','city_exchange','city_hall'].includes(kind)){
    width=138
    height=124
  }
  const sheet=art.imgs[houses[name]?'world-houses':'world-landscape']
  const bounds=houses[name]||landscape[name]
  if(!sheet||!bounds)return false
  c.save()
  c.imageSmoothingEnabled=true
  c.imageSmoothingQuality='high'
  art.oval(4,0,width*.48,Math.min(10,width*.16),'#163b3a4d')
  art.oval(1,-1,width*.39,Math.min(6,width*.11),'#1a303949')
  if(kind==='gym_deepwood')c.filter='hue-rotate(-48deg)'
  if(kind==='gym_gorge')c.filter='hue-rotate(-65deg)'
  c.drawImage(sheet,...bounds,offset-width/2,4-height,width,height)
  c.restore()
  return true
}

function prop(kind,z,n) {
  const key = kind+'-'+z+'-'+n
  if (props.has(key)) return props.get(key)
  const {rect,oval,bake,tree,house,tower,line,streetLight} = art
  const img = bake(288,280,c => {
    c.scale(2,2)
    c.translate(72,128)
    const painted=scenery(c,kind,z,n)
    if(painted){
      if(kind==='red'||kind==='blue'){
        streetLight(-57,4)
        c.save()
        c.translate(-44,16)
        c.scale(.8,.8)
        life.facade(art,index.regionIds?.[n],true)
        c.restore()
      }
      return
    }
    const pal=model?.pal
    if ((kind==='T' || kind==='R') && pal) {
      const L=look(z)
      const spr=kind==='R' ? rockSprite(pal,{seed:L.seed??z,n,frost:!!L.frost,moss:!L.soil && !L.lava,crystal:!!L.crystal || n===0})
        : L.pine ? pineSprite(pal,{seed:L.seed??z,n,frost:!!L.frost})
        : treeSprite(pal,{seed:L.seed??z,n,maple:L.maple==='all' || (L.maple==='some' && n===1)})
      const sprite=art.bake(spr.w,spr.h,ctx=>ctx.putImageData(new ImageData(spr.data,spr.w,spr.h),0,0))
      c.drawImage(sprite,-spr.ax,-spr.ay)
      if (kind==='T' && !L.pine) {
        // 果子按树冠实际形状放：每个预设点从树冠中心往外，缩到四周 3 像素都还在树冠里为止（小树也不会挂在外面）。
        const inside=(x,y)=>{const u=spr.ax+x,v=spr.ay+y;return u>=0&&v>=0&&u<spr.w&&v<spr.h&&spr.data[(v*spr.w+u)*4+3]>0}
        let sx=0,sy=0,sn=0
        for(let v=0;v<spr.ay-22;v++) for(let u=0;u<spr.w;u++) if(spr.data[(v*spr.w+u)*4+3]){sx+=u-spr.ax;sy+=v-spr.ay;sn++}
        const cx=sn?sx/sn:0, cy=sn?sy/sn:-40
        const fit=([x,y])=>{
          for(let k=0;k<=12;k++){
            const f=1-k*.08, u=Math.round(cx+(x-cx)*f), v=Math.round(cy+(y-cy)*f)
            if(inside(u,v)&&inside(u-3,v)&&inside(u+3,v)&&inside(u,v-3)&&inside(u,v+3)) return [u,v]
          }
          return [Math.round(cx),Math.round(cy)]
        }
        // 果园：树冠上挂几颗果子。
        if (L.fruit) for (const [x,y] of [[-12,-40],[9,-48],[14,-32],[-4,-56],[-16,-28]].slice(0,2+n).map(fit))
          { oval(x,y,3,3,'#d9433a'); rect(x-1,y-2,1,1,'#ffd6c0') }
        // 柿子巷：每棵树都挂满橙红的柿子。
        if (L.persimmon) for (const [x,y] of [[-12,-40],[9,-48],[14,-32],[-4,-56],[-16,-28],[4,-36]].map(fit))
          { oval(x,y,3.5,3,'#e8742c'); rect(x-1,y-3,2,1,'#4f6b2a'); rect(x-2,y-1,1,1,'#ffd2a0') }
      }
    } else if (kind==='light'||kind==='mill') tower(0,0,.94,kind==='light')
    else if (kind.startsWith('city_') || kind.startsWith('gym_')) cityFacade(art,kind)
    else if (kind==='cave') {
      for(let i=5;i>0;i--) oval(0,-i*5,23+i*7,24+i*4,'#534864')
      oval(0,-13,23,31,'#242339')
      rect(-30,0,60,20,landOf(z))
      streetLight(-33,0)
    } else if (kind==='wreck') {
      c.rotate(-.23)
      rect(-4,-95,7,83,'#5f3731')
      rect(-31,-76,62,4,'#784036')
      for(let j=0;j<30;j++) rect(-28+j*.6,-72+j,50-j*.9,1,'#f3dea8')
      for(let j=0;j<24;j++) rect(-52+j,-26+j,106-2*j,1,j%6?'#905130':'#532f2e')
      for(let j=-2;j<=2;j++) oval(j*12,-18,3,3,'#412a2d')
    } else if (kind==='station') station(art)
    else if (kind==='signal') signal(art,0)
    else if (kind==='tent') tent(art)
    else if (kind==='elder_tree') { c.scale(.7,.7); elderTree(art) }
    else if (kind==='clocktower') { c.scale(.75,.75); clocktower(art,0) }
    else {
      house(0,0,kind==='red')
      streetLight(-54,4)
      life.facade(art,index.regionIds?.[n])
    }
  })
  props.set(key,img)
  return img
}

const cache=new Map()
let index,region=-1,requested=-1,indoor,roomImage,lastNotice,interact,arrivalAt=0
const GYM_SPECTATORS={
  'room.wind_gym':['pidgey','spearow','butterfree','doduo','farfetchd'],
  'room.maple_gym':['oddish','bellsprout','pidgey','kakuna','venonat'],
  'room.sandstone_gym':['sandshrew','diglett','geodude','graveler','onix'],
  'room.deepwood_gym':['gloom','venonat','zubat','ekans','bellsprout'],
  'room.fog_gym':['krabby','shellder','marill','seel','slowpoke'],
  'room.gorge_gym':['voltorb','magnemite','pikachu','electabuzz','abra'],
}
// These figures are scenery only. They never enter the target or collision lists.
let gymAudience=[]
let gymPractice=[]
function loadGymScenery(id,gym,rows) {
  const forms=gym && GYM_SPECTATORS[id]
  gymAudience=[]
  gymPractice=[]
  if(!forms)return
  art.loadWild(forms,['Idle']).catch(error=>console.warn('Gym spectator art unavailable',error))
  const [stageCol,stageRow]=gym.stage
  const centerX=(stageCol+1.5)*tile,centerY=(stageRow+.5)*tile
  for(const {x,y,side,seats,tierHeight} of gymStands(id,gym)){
    for(const [tier,capacity] of seats.entries())for(let seat=0;seat<capacity;seat++){
      const n=tier*4+seat
      const u=x+(seat+.5-capacity/2)*65/capacity,v=y-47+(tier+1)*tierHeight
      const face=(Math.round(Math.atan2(u-centerX,centerY-v)*4/Math.PI)+8)%8
      gymAudience.push({x:u,y:v,face,
        look:(n+tier+(side<0?0:3)+stageCol)%8,form:tier===seats.length-1&&seat===1?forms[side<0?0:2]:null})
    }
  }
  gymPractice=gymPracticeAreas(id,rows,gym).map((court,i)=>({
    ...court,first:forms[i%forms.length],second:forms[(i+2)%forms.length],
    trainer:(i+stageCol)%8,phase:i*.63+stageRow*.1,
  }))
}
function loadArea(z) {
  if (!cache.has(z)) {
    if (cache.size>=4) cache.delete(cache.keys().next().value)
    const promise=fetch('./region-'+z+'.json').then(r=>{
      if(!r.ok) throw Error('Map unavailable')
      return r.json()
    })
    cache.set(z,promise)
    promise.catch(()=>cache.delete(z))
  }
  return cache.get(z)
}
function title(z) {
  return index.zones[z] || index.rooms[z-index.zones.length] || '远方'
}
function changeRegion(z) {
  requested=z
  waitingSign=null
  view=target=selected=marker=lastNotice=interact=null
  frames.clear()
  companions.clear()
  effects=[]
  clearTimeout(notice)
  dismissReward()
  $('atlas').lastChild.textContent=title(z)
  $('atlas').disabled=$('fieldMenu').disabled=$('journalQuick').disabled=true
  $('inspectPlace').hidden=true
  $('ui').classList.toggle('indoors',z>=index.zones.length)
  loadArea(z).then(data=>{
    if(requested!==z || !$('atlas')) return
    region=z
    map={...index,...data}
    indoor=!!map.item
    width=map.rows[0].length*tile
    height=map.rows.length*tile
    terrain=null
    loadGymScenery(index.regionIds?.[z],map.gym,map.rows)
    roomImage=indoor?interior(art,z-index.zones.length,map.furniture,index.regionIds?.[z],map.rows,map.gym):null
    chunks.clear(); partial.clear(); props.clear()
    model=indoor?null:buildModel(map.rows,look(z),look(z).seed??z)
    // 水面动画图集放到空闲时生成，进区域那一帧只画地形；图集好了动画层才出现。
    waterFx=null
    if(model) idle(()=>{ if(region===z && model && !waterFx) buildWaterFx(z) })
    // 树 / 石头精灵（各 4 种）也在空闲时一张张先做好，淡入结束后不会再一棵棵冒出来。
    if(model){
      const kinds=['T','R'].flatMap(k=>[0,1,2,3].map(n=>[k,n]))
      const next=()=>{ if(region!==z || !model || !kinds.length) return; const [k,n]=kinds.shift(); prop(k,z,n); idleWork(next) }
      idleWork(next)
    }
    if(map.gym) {
      const {entry,checkpoints,stage}=map.gym
      lightsCache=[[[5,entry-1],90],[stage,116],...checkpoints.map(p=>[p,84])]
        .map(([[x,y],r])=>({x:x*tile+12,y:y*tile+4,r,color:'#fff1bb'}))
    } else {
      lightsCache=indoor?[{x:132,y:49,r:60,color:'#ffe67c'}]:buildingLights(map.buildings,tile)
    }
    fx.clear()
    arrivalAt=performance.now()/1000
    $('atlas').disabled=$('fieldMenu').disabled=false
    update(state,seat)
  }).catch(()=>{
    if(requested!==z || !$('atlas')) return
    toast('地图载入中断，正在重试')
    setTimeout(()=>{if(requested===z && $('atlas')) changeRegion(z)},1800)
  })
}
function drawMap(canvas) {
  if(!terrain) terrain=art.bake(width/tile,height/tile,()=>{
    map.rows.forEach((row,y)=>{for(let x=0;x<row.length;x++)art.rect(x,y,1,1,ground(x,y))})
  })
  minimap(canvas,{terrain,rows:map.rows,gates:map.gates.filter((g,i)=>gateShown(i)),tile,region,indoor,players:state.players,seat,
    pos:couchPos,view,signs:index.signs,unlocked:state.scene.signs,solo:state.solo})
}
function travelButton(label,sub,value) {
  const b=document.createElement('button')
  b.className='localStop'
  b.innerHTML='<strong>'+label+'</strong><small>'+sub+'</small>'
  b.onclick=()=>{ $('fieldSheet').close(); send('interact',value) }
  $('exits').appendChild(b)
}
function stopKey(a) {
  return a.people.map(p=>p[0]).join(',')+'-'+a.routes.length
}
function localStops(a) {
  $('exits').dataset.stops=stopKey(a)
  if(a.counter) travelButton('自助柜台',a.shopName||'购物','counter')
  if($('inventory') && !a.counter && !a.people.some(p=>p[5])) {
    const door=map.gates.findIndex(g=>index.shops.includes(g.to))
    if(door>=0) travelButton(index.shopLabels?.[map.gates[door].to]||'商店',map.gates[door].name,door)
  }
  if(a.pier) travelButton('去钓鱼','水边抛竿','pier')
  for(const [n,name,,,,shop] of a.people) travelButton(name,shop?'商店':'聊聊',{talk:n})
  for(const [name,z,,,to,n] of a.routes) if(z===region) travelButton(title(to),name,{route:n})
}
function inventory(a) {
  shopUi.inventory(a,{send,index,art,look:state.players[seat].look,names:map.names})
}
function updateWardrobe(a) {
  const box=$('wardrobe')
  const remembered=pad.marked()
  const focused=box.contains(remembered)?remembered:box.contains(document.activeElement)?document.activeElement:null
  const wasPad=focused===remembered
  shopUi.wardrobe(a,{send,index,art,look:state.players[seat].look})
  if(focused?.dataset.slot || focused?.dataset.rotate){
    const next=focused.dataset.rotate ? $(focused.id) : [...box.querySelectorAll('[data-outfit]')].find(b=>b.dataset.slot===focused.dataset.slot && b.dataset.outfit===focused.dataset.outfit)
    if(next && wasPad)pad.mark(next)
    else if(next)next.focus({preventScroll:true})
  }
}
function openWardrobe() {
  $('sheetBody').innerHTML='<section id="wardrobe"></section>'
  updateWardrobe(state.scene)
}
function backpack() {
  const a=state.scene
  $('sheetBody').innerHTML=(a.bag?
    '<header class="wallet"><h3>道具背包</h3><strong>'+a.coins+' 金币</strong></header><section id="inventory"></section>':
    '<p class="wallet">金币 '+a.coins+'　香饵 '+a.bait+'</p>')+
    '<h3 class="areaTime">'+title(region)+'　<span id="bagTime">'+life.clockLabel(a.minutes,a.day)+'</span></h3>'+
    '<div id="exits"></div><section id="camp"><button id="morning">睡到早上</button><button id="evening">等到夜里</button></section>'+
    '<p id="invitation"></p>'
  if(a.bag) inventory(a)
  localStops(a)
  for(const [id,hour] of [['morning',8],['evening',20]]) $(id).onclick=()=>{
    $('fieldSheet').close()
    send('rest',hour)
  }
}
function shop(a,panel) {
  shopUi.shopPanel(a,panel,{send,beep,index})
}

// Narrative interactions use the same bottom-of-screen reading rhythm as
// chapter dialogue. All decisions appear after the last line has been read.
function storyDialogue(id, name, text, form, choices=[], {endLabel, optional=false}={}) {
  const sheet=$('fieldSheet')
  const seatWidth=document.body.dataset.half ? innerWidth/2 : innerWidth
  const limit=Math.max(32,Math.min(108,Math.floor((seatWidth-64)/17)*4))
  const pages=[]
  const speech=Array.isArray(text)?text:[[name,text]]
  for(const [speaker,line] of speech)for(const paragraph of String(line||'').split(/\n+/).filter(Boolean)){
    let rest=paragraph.trim()
    while(rest.length>limit){
      const head=rest.slice(0,limit)
      const cut=Math.max(head.lastIndexOf('。'),head.lastIndexOf('！'),head.lastIndexOf('？'),head.lastIndexOf('；'))+1
      const end=cut>=limit*.55?cut:limit
      pages.push([speaker,rest.slice(0,end)])
      rest=rest.slice(end)
    }
    if(rest)pages.push([speaker,rest])
  }
  if(!pages.length)pages.push([name,''])
  $('sheetBody').innerHTML='<section id="'+id+'" class="storyDialogue"><header>'+
    (form?imageTag(form):'')+'<h3></h3></header><p class="storyLine" aria-live="polite"></p>'+
    '<footer><small class="storyCount"></small><button id="storyNext" class="gold">继续　›</button>'+
    '<div class="storyChoices" hidden></div></footer></section>'
  const box=$(id), next=$('storyNext'), options=box.querySelector('.storyChoices')
  choices.forEach(button=>options.append(button))
  if(choices.length===1||optional){
    const later=document.createElement('button')
    later.textContent='稍后再说'
    later.onclick=()=>sheet.close()
    options.append(later)
  }
  let at=0
  const paint=()=>{
    box.querySelector('h3').textContent=pages[at][0]
    box.querySelector('.storyLine').textContent=pages[at][1]
    box.querySelector('.storyCount').textContent=pages.length>1?(at+1)+' / '+pages.length:''
    next.textContent=at<pages.length-1||choices.length?'继续　›':endLabel||'结束对话'
  }
  next.onclick=()=>{
    if(at<pages.length-1){at++;paint();return}
    if(choices.length){
      next.hidden=true
      options.hidden=false
      pad.clear()
    }else sheet.close()
  }
  paint()
  fillIcons()
  if(!sheet.open)sheet.showModal()
}

function gymGreeting(greeting) {
  const sheet=$('fieldSheet')
  if(!greeting){
    if(sheet.open&&$('gymGreeting'))sheet.close()
    delete sheet.dataset.greeting
    return
  }
  const key=greeting.id+':'+greeting.started
  if(sheet.dataset.greeting===key)return
  sheet.dataset.greeting=key
  storyDialogue('gymGreeting',greeting.name,greeting.text,'',[],{
    endLabel:'开始对战',
  })
}
function updateFieldWallet(a) {
  $('fieldMoney').lastElementChild.textContent=a.coins??0
  const ball=shopUi.ballInfo(a,index), button=$('quickBall')
  const key=ball.kind+'|'+ball.count
  if(button.dataset.ball!==key) {
    button.dataset.ball=key
    button.innerHTML=shopUi.itemIcon(ball.kind,index)+'<span>'+ball.name+' ×'+ball.count+'</span>'
    button.setAttribute('aria-label',ball.name+'，剩余 '+ball.count+' 个；切换球')
  }
  button.disabled=!!a.lines[seat]
}
function cycleBall() {
  const a=state.scene, kind=shopUi.nextBall(a)
  if(kind && kind!==a.ball) {
    send('use',['ball',kind])
    beep('notice')
  }
}
function updateLife(a) {
  const cast=a.lines[seat], sheet=$('fieldSheet'), panel=a.conversation
  if(a.bag) {
    shopUi.hud(a,$('ui'))
    updateFieldWallet(a)
  }
  $('counter').hidden=!a.counter
  if(a.counter) $('counter').textContent=a.shopName||'商店'
  $('fieldMenu').disabled=$('atlas').disabled=$('journalQuick').disabled=!!cast
  $('journalQuick').hidden=!a.trip
  $('ui').classList.toggle('fishing',!!cast)
  // 浮漂的轻点 / 猛沉、拉线小游戏和收获卡片都在 fishing.js。
  fishing.update(cast,a.haul)
  const reel=$('reel'), fight=cast?.phase==='fight'
  reel.hidden=!cast || fight
  $('cutLine').hidden=!fight
  if(cast) {
    reel.classList.toggle('gold',fishing.biting() || fight)
    reel.textContent=fishing.label(cast)
  } else { reel.classList.remove('gold'); delete reel.dataset.bob }
  if(sheet.open && $('bagTime')) {
    $('bagTime').textContent=life.clockLabel(a.minutes,a.day)
    if($('inventory')) {
      if($('inventory').dataset.items!==shopUi.inventoryKey(a)) inventory(a)
      shopUi.tickInventory(a)
    }
  }
  if(sheet.open && $('wardrobe') && $('wardrobe').dataset.items!==shopUi.wardrobeKey(a)) updateWardrobe(a)
  if($('invitation')) $('invitation').textContent=state.solo?'':a.invitation?'好友想休息到 '+a.invitation+' 点':'和好友选同一时间就能一起休息。'
  if(!panel) {
    if(sheet.dataset.talk) {
      delete sheet.dataset.talk
      if(sheet.open && $('conversation')) sheet.close()
    }
    return
  }
  if(sheet.dataset.talk===String(panel.id)) return
  const buyFocus=pad.marked()?.dataset.buy
  sheet.dataset.talk=panel.id
  if(!panel.offers && !panel.goods){
    storyDialogue('conversation',panel.name,panel.text,'')
    return
  }
  $('sheetBody').innerHTML='<section id="conversation"><h3>'+panel.name+'</h3><p>'+panel.text+'</p></section>'
  if(panel.offers){
    shop(a,panel)
    const focused=buyFocus!==undefined&&$('shop').querySelector('[data-buy="'+buyFocus+'"]:not(:disabled)')
    if(focused)pad.mark(focused)
  }
  else if(panel.goods) {
    const [name,cost,description]=panel.goods
    $('conversation').insertAdjacentHTML('beforeend','<div class="wares"><strong>'+name+'</strong><p>'+description+'</p>'+
      '<small>剩余 '+a.coins+' 金币　'+panel.message+'</small><button class="gold" id="purchase">'+(a.coins<cost?'零钱不足':'购买 · '+cost+' 金币')+'</button></div>')
    $('purchase').disabled=a.coins<cost
    $('purchase').onclick=()=>{ $('purchase').disabled=true; send('buy',panel.id) }
  }
  if(!sheet.open) sheet.showModal()
}

function gateShown(i) {
  return !state.scene.openGates || state.scene.openGates.includes(i)
}
function regionMapKey(a) {
  return JSON.stringify([a.revealedRegions,a.revealedLinks,a.signs,a.trip?.visited,region,a.canFly])
}
function drawRegionMap(container,travel=false,flying=false) {
  container.dataset.mapKey=regionMapKey(state.scene)
  regionMap(container,{index,region,unlocked:state.scene.signs||[],visited:state.scene.trip?.visited||[],revealed:state.scene.revealedRegions,links:state.scene.revealedLinks,
    travel,onSelect:z=>warpTo(z,flying)})
}
function journalHint(goal) {
  const gate=goal.via==null?null:map.gates[goal.via]
  const gym=index.spots?.[goal.id]?.kind==='gym'
  const destination=goal.z===region?'就在这一带。':'在'+title(goal.z)+'。'
  return (gym?'可以去挑战':'可以去看看')+goal.name+'。'+destination+(gate?'可以从「'+gate.name+'」过去。':'')
}
function openMap() {
  const flying=state.scene.canFly&&!indoor
  $('sheetBody').innerHTML='<section id="fullMap"><header class="mapHeading"><h3>区域地图</h3><small>当前位置 · '+title(region)+'</small></header>'+
    (flying?'<p class="mapFlyHint">白羽翅膀 · 选择已解锁地点飞行</p>':'')+'<div id="mapRegions"></div></section>'
  drawRegionMap($('mapRegions'),flying,flying)
}
// 快速旅行只由实际交互的石碑打开。
function warpTo(z,flying=false) {
  $('fieldSheet').close()
  send(flying?'fly':'warp',z)
}
function signposts() {
  drawRegionMap($('signposts'),true)
}
function openSignTravel() {
  const sheet=$('fieldSheet')
  if(!sheet || (sheet.open && !$('signUnlock'))) return
  pad.clear()
  $('sheetBody').innerHTML='<section id="signTravel"><header class="mapHeading"><h3>快速旅行</h3><small>当前位置 · '+title(region)+'</small></header><div id="signposts"></div></section>'
  signposts()
  $('sheetBody').scrollTop=0
  if(!sheet.open) sheet.showModal()
  $('signposts').querySelector('button')?.focus({preventScroll:true})
}
function openSignUnlock(z) {
  const sheet=$('fieldSheet')
  if(!sheet || sheet.open) return
  pad.clear()
  $('sheetBody').innerHTML='<section id="signUnlock"><h3>快速旅行已解锁</h3><strong></strong><p>此地点已加入快速旅行列表。</p><button class="gold" id="confirmSignUnlock">确认</button></section>'
  $('signUnlock').querySelector('strong').textContent=title(z)
  $('confirmSignUnlock').onclick=openSignTravel
  sheet.showModal()
}
function interactSign(z) {
  const post=index.signs?.[z], p=state.players[seat]
  if(!post || p.region!==z) return
  const close=withinInteraction(Math.hypot(post[1]*tile+tile/2-p.pos[0],post[2]*tile+tile/2-p.pos[1]),'sign')
  waitingSign=state.scene.signs?.includes(z)?null:z
  if(close) send('axis',[0,0])
  if(close && waitingSign===null) openSignTravel()
  else send('sign',z)
}
// 不能直投的目标仍然可以选中，用来对战。
function inReach(m) {
  return !!(m?.[7] || m?.[9])
}
// 自动动作提示只在贴近目标时出现；点地图/物体自动寻路仍使用原来的入口。
export const INTERACTION_REACH={outdoor:44, indoor:35, surface:34, furniture:33, wild:68}
export function withinInteraction(d, kind, inside=false) {
  const limit=INTERACTION_REACH[kind] ?? INTERACTION_REACH[inside?'indoor':'outdoor']
  return d<limit
}
function reachableWild(m,x,y) {
  return inReach(m) && withinInteraction(Math.hypot(m[2]-x,m[3]-y),'wild')
}
function catchLabel(m,p) {
  if (!m) return ''
  const [id,key,x,y,face,walking,level,rate,down,reason,quiet,rear,mine]=m
  const label=(m[14]?'✦ ':'')+map.names[key]+' Lv.'+level
  // 趴下的伙伴：自己打趴的可以投球，好友打趴的只能看。
  // 角落的信息条只放一行关键结论；规则讲解在新手故事里讲过了。
  if(down) return label+' · '+(mine?(rate?'投球 '+rate+'%':'靠近投球'):'好友的')+' · '+down+'秒'
  if(!inReach(m)) return (key==='ditto'||key==='scyther'?'？':label)+' · 靠近'
  if(reason) return label+' · '+(m[17]===1?'钓上岸 · ':'')+reason
  const bonus=[quiet?'潜行':'',rear?'背后':''].filter(Boolean).join('·')
  return label+' · 投球 '+rate+'%'+(bonus?' ('+bonus+')':'')
}
// 互动键挑目标：人、剧情地点、路牌算近一格（TALK_BONUS 像素），
// 站在人旁边时不会被身后的门、通路、亮光、树和石头抢走；正站在门口时门照样优先，门不会被路过的人堵住。
// prev 是上一次选中的目标（JSON 键）：它还在、也没比最好的那个差出 KEEP_INTERACT 像素，就继续选它，按钮不来回跳。
// 野生伙伴、好友不在这里比，和互动目标一起交给 actions.pickAction 排。
export const TALK_BONUS=24
export const KEEP_INTERACT=10
// 角色朝向：0 朝南、2 朝西、4 朝北、6 朝东。约 100° 的前方扇区优先。
export function facingTarget(face,dx,dy) {
  const distance=Math.hypot(dx,dy)
  const angle=face*Math.PI/4
  return distance>2 && (-Math.sin(angle)*dx+Math.cos(angle)*dy)/distance>=.64
}
export function pickInteract(offers, prev=null) {
  let best=null, score=Infinity
  const pool=offers.some(o=>o.front)?offers.filter(o=>o.front):offers
  const rank=o=>o.d-(o.talk?TALK_BONUS:0)
  for(const o of pool) {
    const s=rank(o)
    if(s<score) { score=s; best=o }
  }
  if(best && prev!=null) {
    const held=pool.find(o=>JSON.stringify(o.id)===prev)
    if(held && rank(held)<=score+KEEP_INTERACT) return held
  }
  return best
}
// 「对战」「投球」的自动目标：上一个目标还在范围里、也没比最近的那只远出 KEEP_TARGET 像素，就继续锁着它，
// 两只挨得近时目标不会随着它们走动来回跳。near 已按（好友打趴的排后，再按距离）排好。
export const KEEP_TARGET=12
export function pickWild(near, prev, dist, blocked=()=>false) {
  if(!near.length) return null
  const held=prev==null ? null : near.find(m=>m[0]===prev)
  return held && blocked(held)===blocked(near[0]) && dist(held)<=dist(near[0])+KEEP_TARGET ? held : near[0]
}
// 收集身边能互动的东西，选出一个放进 interactPick（按钮由 layoutActions 统一摆）。
// offer：d 距离、id 发给服务端的值、kind（见 actions.OFFER_KINDS）、detail 按钮上的小字、talk 是否算「说话」。
let interactPick=null, deskNear=false
function promptNear(x,y) {
  const reach=INTERACTION_REACH[indoor?'indoor':'outdoor']
  const offers=[]
  const face=state.players[seat].face
  const prevKey=interactPick?JSON.stringify(interactPick.id):null
  interact=interactPick=null
  deskNear=false
  const offer=(a,b,id,kind,detail,talk=false,limit=reach,extra)=>{
    const d=Math.hypot(a*24+12-x,b*24+12-y)
    if(d<limit) offers.push({d,id,kind,detail,talk,at:[a,b],front:facingTarget(face,a*tile+tile/2-x,b*tile+tile/2-y),...extra})
  }
  if(state.scene.lines[seat]) return
  for(const s of state.scene.trip?.spots||[])if(!s.roadMoving)offer(s.x,s.y,{site:s.id},'spot',s.label||s.name,true,reach,
    {difficulty:s.difficulty,battleKind:s.kind})
  const post=!indoor && index.signs?.[region]
  if(post) offer(post[1],post[2],{sign:region},'sign','快速旅行石碑',true,reach,{verb:state.scene.signs?.includes(region)?'快速旅行':'解锁'})
  for(const [n,name,,a,b] of state.scene.people) offer(a,b,{talk:n},'talk',name,true)
  if(indoor) offer(...(map.inspect||[5,2]),'inspect','inspect',map.item)
  map.gates.forEach((g,i)=>gateShown(i)&&offer(g.x,g.y,i,'door',g.kind==='gate'?title(g.to):g.kind==='door'?g.name:'',false,reach,
    {verb:g.kind==='gate'?'前往':g.kind==='door'?'进门':'出门'}))
  for(const [name,z,a,b,,n] of state.scene.routes) if(region===z) offer(a,b,{route:n},'route',name)
  for(const [a,b] of state.scene.glints) offer(a,b,[a,b],'glint','亮光')
  if(!indoor) for(const o of skills.offers(state.scene)) offer(o.x,o.y,{skill:o.id},'skill','',false,reach,{verb:skills.label(o),obstacle:o})
  if(indoor) {
    map.furniture.forEach(([name,a,b,w,h],prop)=>{
      const col=clamp(Math.floor(x/tile),a,a+w-1)
      const row=clamp(Math.floor(y/tile),b,b+h-1)
      offer(col,row,{prop},'furniture',name,false,INTERACTION_REACH.furniture,{box:[a,b,w,h]})
    })
  }
  // 身边一格多的范围内没有别的可做，才提示摇树、翻石头、钓鱼。
  if(!indoor) {
    const otherNear=offers.some(o=>o.d<=INTERACTION_REACH.surface)
    const otherFront=offers.some(o=>o.front)
    for(let j=Math.floor(y/tile)-1;j<=Math.floor(y/tile)+1;j++)
      for(let i=Math.floor(x/tile)-1;i<=Math.floor(x/tile)+1;i++){
        const kind=map.rows[j]?.[i]
        if((kind==='T'||kind==='R'||kind==='~') && (!otherNear || (!otherFront && facingTarget(face,i*tile+tile/2-x,j*tile+tile/2-y)))) offer(i,j,[i,j],kind==='T'?'tree':kind==='R'?'rock':look(region).lava?'lava':'fish',
          kind==='R'?'石块':kind==='~'&&look(region).lava?'熔岩':'',false,INTERACTION_REACH.surface)
      }
  }
  interactPick=pickInteract(offers,prevKey)
  // 商店的自助柜台就在里屋台子上（查看物品的那个位置）。
  deskNear=offers.some(o=>o.kind==='inspect')
  if(interactPick) interact=interactPick.id
}
// ---- 单一动作键 ----
// 互动目标、野生伙伴、好友、柜台交给 actions.decide 挑出主键和副键；这里把对应的按钮摆进右下角。
// 按钮 id 不变（#inspectPlace / #counter / #peerDuel / #challenge / #throwBall），键盘、手柄、测试都还认这些 id。
const ACTION_IDS={interact:'inspectPlace',counter:'counter',duel:'peerDuel',challenge:'challenge',throw:'throwBall'}
const DIFFICULTY_LABEL={weak:'弱',medium:'中',strong:'强'}
const BATTLE_LABEL={gym:'道馆对手',boss:'首领',elite:'精英',legend:'传说宝可梦'}
function battleLabel(button,kind,difficulty,detail='') {
  const label=DIFFICULTY_LABEL[difficulty]
  if(label) button.dataset.difficulty=difficulty
  else delete button.dataset.difficulty
  setLabel(button,'duel',kind+(label?' · '+label:''),detail)
}
let actionPrev=null, actionNow={primary:null,chip:null}
function setLabel(el,icon,verb,detail) {
  const key=icon+'|'+verb+'|'+detail
  // updateLife 每次会把柜台按钮重写成纯文字，所以还要看图标在不在。
  if(el.dataset.label===key && el.firstChild?.className==='actIcon') return
  el.dataset.label=key
  el.replaceChildren()
  const i=document.createElement('i')
  i.className='actIcon'
  i.dataset.icon=icon
  const b=document.createElement('span')
  b.textContent=verb
  el.append(i,b)
  if(detail) {
    const small=document.createElement('small')
    small.textContent=detail
    el.append(small)
  }
}
function layoutActions(s,me,x,y,dist,down,empty) {
  const a=s.scene, peer=s.players[1-me]
  const fishing=!!a.lines[me]
  const r=actions.decide({
    fishing,
    // 和野生伙伴比时只有人和路牌按「说话」档（近 24 像素）；剧情地点和门、道具一档（近 12 像素）——
    // 开场「芦苇中的小包」67 像素、身边的伙伴 48 像素，要让伙伴先上主键。
    interact:interactPick && {act:'interact',d:interactPick.d,front:interactPick.front,tier:interactPick.kind==='talk'||interactPick.kind==='sign'?0:1},
    // 好友钓上岸的伙伴（target[17]===2）只能看，服务端不收挑战：和好友打趴的一样当「做不了」的灰键。
    wild:target && {d:dist(target),front:facingTarget(s.players[me].face,target[2]-x,target[3]-y),reach:inReach(target)&&target[17]!==2,down,mine:target[12],rate:target[7],reason:target[9],empty},
    peer:peer && {couch:document.documentElement.hasAttribute('data-couch'),solo:s.solo,trip:a.trip,me:s.players[me],peer,region,
      busy:a.busy,fishing,d:Math.hypot(peer.pos[0]-x,peer.pos[1]-y)},
    counter:a.counter && deskNear && interactPick?.kind==='inspect' ? 'near' : false,
  },actionPrev)
  actionPrev=r.primary
  actionNow=r
  for(const [act,id] of Object.entries(ACTION_IDS)) {
    const el=$(id), slot=r.primary===act?'primary':r.chip===act?'chip':''
    if((el.dataset.slot||'')!==slot) {
      if(slot) el.dataset.slot=slot
      else delete el.dataset.slot
    }
    el.hidden=!slot
  }
  if(interactPick) {
    const k=actions.OFFER_KINDS[interactPick.kind]
    const button=$('inspectPlace')
    if(interactPick.difficulty) battleLabel(button,BATTLE_LABEL[interactPick.battleKind]||'对手',interactPick.difficulty,interactPick.detail)
    else {
      delete button.dataset.difficulty
      setLabel(button,k.icon,interactPick.verb||k.verb,interactPick.detail||'')
    }
  }
  if(target) battleLabel($('challenge'),'野生宝可梦',target[18])
  if(a.counter) setLabel($('counter'),'shop',r.primary==='counter'?(a.shopName||'商店'):'商店','')
  if(r.chip==='duel') setLabel($('peerDuel'),'duel','邀请对战',peer.name||'')
  // 野生伙伴的名字、等级、成功率只在它占着主键或副键时显示，贴在动作键上面。
  if(r.primary!=='challenge' && r.primary!=='throw' && r.chip!=='challenge' && r.chip!=='throw') $('wildFocus').textContent=''
}
// 主键的目标：人物和宝可梦描边，物体在脚下画圈。
// 这一层自己这个座位的动作目标（couch.js 每帧取走，交给另一层画，见 drawFocus）。
function ownFocus() {
  return { primary: actionNow.primary, pick: interactPick, wild: target?.[0] ?? null, difficulty: target?.[18] }
}
// 同屏合屏（评审 C5）：上层只画自己那一半，所以两层都要画两个人的轮廓，和头顶的按键提示一样。
// 另一个座位的目标由 couch.js 从那一层取来（shared = couch.focus），按同一套规则画；自己的最后画，压在上面。
export function focusPlan(s,me,own,shared) {
  const plan=[]
  for(const [k,f] of Object.entries(shared||{}))
    if(+k!==me && f && s.players[+k]?.region===s.players[me].region) plan.push([+k,f])
  plan.push([me,own])
  return plan
}
function drawFocus(c,s,me,pos,t) {
  for(const [k,f] of focusPlan(s,me,ownFocus(),couch?.focus)) drawFocusFor(c,s,k,pos,t,f)
}
function drawFocusFor(c,s,me,pos,t,{primary,pick,wild,difficulty}) {
  const spec=actions.focusFor(primary,pick,difficulty)
  if(!spec || !art.drawOn) return
  const col=spec.color, alpha=actions.pulse(t)
  const trace=(box,paint)=>actions.traceOutline(c,art.drawOn,box,col,paint,alpha)
  const ring=(x,y,w,h)=>actions.focusRing(c,x,y,w,h,col,alpha)
  if(spec.shape==='wild') {
    const m=wild==null ? null : wild===target?.[0] ? target : s.scene.wild.find(q=>q[0]===wild), pt=m && frames.get(m[0])
    if(!pt) return
    const [id,key,,,face,walk,,,down,,,,,size,shiny]=m, [u,v]=pt
    if(!ids[key] || ((key==='ditto'||key==='scyther') && !down && Math.hypot(u-pos[me][0],v-pos[me][1])>90)) return ring(u,v,14,5)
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
    // 和场景里画同伴用同一张换装后的图（评审 C4）：戴帽子、头盔时轮廓跟着高出一截（框上沿多留 16 像素）。
    return trace([a-26,b-56,a+26,b+4],()=>art.hero(art.dressed(p.look,p.outfit,p.accessories),a,b,p.face,p.moving?t*(p.sneak?6:10):null,p.sneak?.92:1))
  }
  if(spec.shape==='desk') {
    const [x,y]=map.inspect||[5,2]
    return ring(x*tile+12,(y+1)*tile+7,27,7)
  }
  if(!pick) return
  const [i,j]=pick.at, u=i*24+12, v=j*24+12
  if(spec.shape==='person') {
    const who=s.scene.people.find(q=>q[0]===pick.id.talk)
    if(!who) return
    const [,,lookId,pi,pj,,direction,moving]=who, pu=pi*24+12, pv=pj*24+12, me0=pos[me]
    // 朝向和 life.residents 一样算，轮廓才对得上。
    const face=moving ? direction : Math.hypot(me0[0]-pu,me0[1]-pv)<65 ? (8+Math.round(Math.atan2(pu-me0[0],me0[1]-pv)*4/Math.PI))%8 : 0
    return trace([pu-18,pv-40,pu+18,pv+4],()=>art.hero(lookId,pu,pv,face,moving?t*6:null,1))
  }
  if(spec.shape==='prop') return ring(u,j*24+21,16,6)
  if(spec.shape==='furniture' && pick.box) {
    const [fa,fb,fw,fh]=pick.box
    return ring((fa+fw/2)*24,(fb+fh)*24-3,Math.max(9,fw*10),6)
  }
  ring(u,v+6,16,6)
}
// 手柄、键盘找按钮用：'primary' 或 'chip'，看得见才返回。
export function actionButton(slot) {
  const el=document.querySelector('#actionDock [data-slot="'+slot+'"]')
  return el && !el.hidden ? el : null
}
function openBook() {
  if(state.scene.trip)return showCrew()
  const dialog=$('fieldSheet'), book=state.scene.book, slot=state.players[seat].slot
  $('sheetBody').innerHTML='<h3>同行伙伴　'+book.filter(m=>!m.released).length+'</h3><section id="wildList"></section>'
  const list=$('wildList')
  book.forEach(({form:key,level,area:z,xp,floor,next,released},i)=>{
    if(released)return
    const exp=next ? (xp-floor)+' / '+(next-floor)+' EXP' : '满级'
    const b = document.createElement('button')
    b.innerHTML='<canvas width="48" height="48"></canvas><span>'+map.forms[key]+'　Lv.'+level+typeBadges(key)+
      '<small>'+(i ? map.zones[z] : '初始伙伴')+' · '+exp+'</small>'+statRow({form:key,level})+
      '<progress max="'+(next ? next-floor : 1)+'" value="'+(next ? xp-floor : 1)+'"></progress></span><b>'+(slot===i?'随行中':'随行')+'</b>'
    if (art.imgs[ids[key]+'Idle']) portrait(b.firstChild,ids[key],true)
    b.disabled=slot===i
    b.onclick=()=>{send('lead',i); dialog.close()}
    list.appendChild(b)
  })
}
function settings() {
  $('sheetBody').innerHTML='<section id="prefs"></section>'
  dispatchEvent(new CustomEvent('prologue:prefs',{detail:$('prefs')}))
}

const MENU_PAGES = [
  ['bag','背包',backpack], ['wardrobe','衣柜',openWardrobe], ['team','队伍',openBook], ['journal','手记',guide],
  ['map','地图',openMap], ['settings','设置',settings],
]
export function menuPage() {
  const sheet=$('fieldSheet')
  if(!sheet?.open || !$('sheetBody').querySelector('#camp, #wardrobe, #wildList, #guide, #fullMap, #prefs')) return null
  return sheet.querySelector('#fieldMenuTabs [aria-current="true"]')?.dataset.menuPage
}
export function openMenu(page='bag') {
  if(!$('fieldMenu') || $('fieldMenu').disabled) return
  const entry=MENU_PAGES.find(([id])=>id===page)
  if(!entry || (page==='journal' && !state.scene.trip)) return
  const sheet=$('fieldSheet')
  if(!sheet.open) send('axis',[0,0])
  pad.clear()
  const pages=MENU_PAGES.filter(([id])=>id!=='journal' || state.scene.trip)
  const current=pages.findIndex(([id])=>id===page)
  const previous=pages[(current+pages.length-1)%pages.length][0]
  const next=pages[(current+1)%pages.length][0]
  for(const tab of $('fieldMenuTabs').children){
    if(tab.dataset.menuPage===previous) tab.dataset.shoulder='LB'
    else if(tab.dataset.menuPage===next) tab.dataset.shoulder='RB'
    else delete tab.dataset.shoulder
    tab.hidden=tab.dataset.menuPage==='journal' && !state.scene.trip
    const selected=tab.dataset.menuPage===page
    tab.setAttribute('aria-current',String(selected))
    tab.classList.toggle('gold',selected)
  }
  entry[2]()
  $('sheetBody').scrollTop=0
  if(!sheet.open)sheet.showModal()
  else if(document.activeElement.closest('#fieldMenuTabs')) sheet.querySelector('[aria-current="true"]')?.focus()
}
export function turnMenu(dir) {
  const current=menuPage()
  if(!current) return
  const pages=MENU_PAGES.filter(([id])=>id!=='journal' || state.scene.trip)
  const at=pages.findIndex(([id])=>id===current)
  openMenu(pages[(at+dir+pages.length)%pages.length][0])
}
export function mount(ui, transmit, message, sound, icon) {
  send=transmit
  toast=message
  beep=sound
  portrait=icon
  storyPoint=null
  storyLine=0
  ui.classList.remove('story-talking')
  ui.innerHTML='<div id="fieldNav"><button id="atlas"><canvas width="150" height="90"></canvas><span></span></button>'+
    '<button id="fieldMenu" aria-haspopup="dialog"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 6h16M4 12h16M4 18h16" stroke="currentColor" stroke-width="2.5" stroke-linecap="round"/></svg>菜单</button><button id="journalQuick" aria-haspopup="dialog" title="手记（J）" hidden><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 6C9 3 5 3 2 4v14c4-1 7 0 10 2 3-2 6-3 10-2V4c-3-1-7-1-10 2v14" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round"/></svg>手记</button><div id="fieldWallet"><div id="fieldMoney"><span>金币</span><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="10" fill="#e8b447" stroke="#ffe4a0" stroke-width="2"/><path d="M12 6l4 6-4 6-4-6Z" fill="#fff1b2"/></svg><strong></strong></div><button id="quickBall" aria-label="切换球"></button></div></div><section id="requestBar" hidden><span id="requestText"></span>'+
    '<button class="gold" id="acceptTrip">接受<small class="keyHint">Y</small></button><button id="declineTrip">婉拒</button></section>'+
    '<section id="wildJoinBar" hidden><button class="gold" id="joinWild">Y 加入战斗</button></section>'+
    '<button id="reel" hidden></button>'+
    '<button id="cutLine" hidden>剪线</button>'+
    '<div class="stick" id="stick"><div></div></div>'+
    // 右下角的动作区：一个主键（data-slot=primary）+ 最多一个小副键（data-slot=chip），由 layoutActions 摆。
    '<section class="catchControls" id="actionDock"><div id="wildFocus"></div><div class="actionGrid">'+
    '<button id="sneak">潜行</button>'+
    '<button id="inspectPlace" hidden></button><button id="counter" hidden></button><button id="peerDuel" hidden></button>'+
    '<button id="challenge" hidden><i></i><span>挑战</span></button>'+
    '<button id="throwBall" hidden><i></i><span>投球</span></button></div></section>'+
    '<section id="storyDialogue" role="region" aria-label="剧情对话" hidden></section>'+
    '<dialog id="fieldSheet"><nav id="fieldMenuTabs" aria-label="菜单分页">'+
    MENU_PAGES.map(([id,label])=>'<button data-menu-page="'+id+'">'+label+'</button>').join('')+
    '</nav><div id="sheetBody"></div><button id="closeSheet">返回</button></dialog>'
  $('counter').onclick=()=>send('interact','counter')
  $('fieldMenu').onclick=()=>openMenu()
  $('journalQuick').onclick=()=>openMenu('journal')
  $('quickBall').onclick=cycleBall
  for(const tab of $('fieldMenuTabs').children) tab.onclick=()=>openMenu(tab.dataset.menuPage)
  $('reel').onclick=()=>send('reel')
  $('cutLine').onclick=()=>send('reel','cut')
  fishing.mount(send,beep,new Proxy({},{get:(_,k)=>map?.forms?.[k]||map?.names?.[k]}))
  const dialog=$('fieldSheet')
  dialog.onclose=()=>{
    if(dialog.querySelector('#gymGreeting')&&state?.scene?.gymGreeting)send('gymReady',state.scene.gymGreeting.id)
    if(dialog.dataset.talk)send('bye')
    if(dialog.dataset.site){delete dialog.dataset.site;send('dismiss')}
  }
  $('atlas').onclick=()=>openMenu('map')
  $('inspectPlace').onclick=()=>{if(interact?.site)send('site',interact.site);else if(interact?.sign!==undefined)interactSign(interact.sign);else if(interact!==null) send('interact',interact)}
  $('closeSheet').onclick=()=>{ if(!crewBack()) dialog.close() }
  dialog.addEventListener('cancel',e=>{ if(crewBack())e.preventDefault() })
  dialog.addEventListener('click',e=>{
    if((!$('signTravel') && !$('signUnlock')) || e.target!==dialog) return
    const r=dialog.getBoundingClientRect()
    if(e.clientX<r.left || e.clientX>r.right || e.clientY<r.top || e.clientY>r.bottom) dialog.close()
  })
  $('sneak').onclick=()=>send('sneak')
  function attempt(action) {
    if (!inReach(target) || (action==='throw' && !target[7])) return
    selected=target[0]
    pendingUntil=performance.now()+450
    $('challenge').disabled=$('throwBall').disabled=true
    send(action,selected)
  }
  $('challenge').onclick=()=>attempt('challenge')
  $('throwBall').onclick=()=>attempt('throw')
  $('peerDuel').onclick=()=>send('duel')
}
export function dismissReward() {
  const box=$('catchReward')
  if(!box?.classList.contains('show')) return false
  clearTimeout(rewardTimer)
  box.classList.remove('show')
  return true
}
// 收服奖励：大号弹窗。第一次自己收服、伙伴册新物种、闪光、稀有更隆重；点一下或几秒后自动收起，不挡操作。
// 投球（events）、邀请同行和礼物（gain）都走这里。
const RARITY_LABELS={normal:'普通伙伴',rare:'稀有伙伴','very-rare':'非常稀有伙伴',legendary:'传说伙伴',mythical:'梦幻伙伴'}
function reward({key,coins=0,boxed,fresh,level,shiny,count,rare,source,rarity}){
  let box=document.getElementById('catchReward')
  if(!box){
    box=document.createElement('div')
    box.id='catchReward'
    box.innerHTML='<div class="cr-burst"></div><div class="cr-rays"></div><div class="cr-card"><p class="cr-kicker"></p>'+
      '<div class="cr-portrait"><canvas width="48" height="48"></canvas></div><h2></h2><p class="cr-line"></p><p class="cr-tags"></p><small class="cr-pointer">点击或回车继续</small><small class="cr-gamepad">A 继续</small></div>'
    // 只有卡片本身能点（点一下收起）；四周照常能摇杆、点按钮，不挡操作。
    box.querySelector('.cr-card').onclick=dismissReward
    document.body.appendChild(box)
  }
  const tier=Object.hasOwn(RARITY_LABELS,rarity)?rarity:rare?'very-rare':'normal'
  const first=count===2, big=first||fresh||shiny||tier!=='normal'
  const name=map.forms?.[key]||map.names[key]
  box.classList.toggle('big',!!big)
  box.classList.toggle('boxed',!!boxed)
  box.dataset.rarity=tier
  box.classList.toggle('rare',tier!=='normal'||!!shiny)
  box.querySelector('.cr-kicker').textContent=RARITY_LABELS[tier]
  box.querySelector('h2').textContent=(source&&source!=='throw'?'得到了 ':'收服了 ')+name+'！'
  box.querySelector('.cr-line').textContent='Lv.'+(level||'?')+' · '+(boxed?'队伍已满 · 已自动送入电脑箱':'加入了队伍')
  box.querySelector('.cr-tags').textContent=[shiny?'✦ 闪光伙伴 ✦':'',first?'你的第一只伙伴！':'',fresh?'伙伴册 +1':'',coins?'金币 +'+coins:''].filter(Boolean).join('　')
  const cv=box.querySelector('canvas')
  const id=ids[key]??'wild_'+key
  // A newly encountered species may still be loading. Never retain the last
  // reward's creature or let an earlier image overwrite this one.
  box.dataset.partner=key
  cv.getContext('2d').clearRect(0,0,cv.width,cv.height)
  delete box.dataset.portraitReady
  const drawPortrait=()=>{
    if(box.dataset.partner!==key||!art.imgs[id+'Idle'])return
    portrait(cv,id,true)
    box.dataset.portraitReady='true'
  }
  if(art.imgs[id+'Idle']) drawPortrait()
  else art.loadWild([key]).then(drawPortrait).catch(()=>{})
  cv.classList.toggle('shiny',!!shiny)
  box.classList.remove('show')
  void box.offsetWidth
  box.classList.add('show')
  if(big){ beep('evolveFanfare',0,.2); navigator.vibrate?.([80,40,80,40,160]) }
  else if(source) beep('caught')
  clearTimeout(rewardTimer)
  rewardTimer=setTimeout(dismissReward,tier==='legendary'||tier==='mythical'?7000:big?5600:3200)
}
export function update(s,me) {
  state=s
  seat=me
  const p=s.players[me], [x,y]=p.pos, a=s.scene
  if (p.region!==region) {
    if(requested!==p.region) changeRegion(p.region)
    return
  }
  $('ui').classList.toggle('indoors',indoor)
  // 新解锁的路牌弹一张小卡；传送（同区也算）淡入一下。
  const signKey=seat+':'+(a.signs||[]).join(',')
  if(lastSigns && lastSigns.split(':')[0]===String(seat)) {
    const before=lastSigns.split(':')[1].split(',')
    for(const z of a.signs||[]) if(!before.includes(String(z)) && z!==waitingSign) { signCard(index.signs[z][3]); beep('notice') }
  }
  lastSigns=signKey
  if(waitingSign!==null && a.signs?.includes(waitingSign)) {
    const z=waitingSign
    waitingSign=null
    openSignUnlock(z)
    beep('notice')
  }
  if(lastWarp!==null && a.warped!==lastWarp) arrivalAt=performance.now()/1000
  lastWarp=a.warped
  updateLife(a)
  skills.update(a,beep)
  if(a.trip)tripUpdate(a.trip)
  gymGreeting(a.gymGreeting)
  const nearbyBattle=a.joinWild
  $('wildJoinBar').hidden=!nearbyBattle
  if(nearbyBattle){
    $('joinWild').textContent='加入战斗 · '+nearbyBattle.name
    $('joinWild').onclick=()=>send('joinWild',nearbyBattle.id)
  }
  promptNear(x,y)
  if (a.notice && a.notice[0]!==lastNotice) {
    lastNotice=a.notice[0]
    toast(a.notice[1])
    beep(/扑了过来/.test(a.notice[1])?'signature':/跑进了草丛/.test(a.notice[1])?'getUp':/沙沙|什么也没/.test(a.notice[1])?'rustle':'notice')
  }
  const dist = m=>Math.hypot(m[2]-x,m[3]-y)
  // 好友打趴的目标排在最后：手柄没法切换目标，别让它挡住身边能对战的伙伴。
  const blocked=m=>!!(m[8] && !m[12] || m[17]===2)
  const front=m=>facingTarget(p.face,m[2]-x,m[3]-y)
  const near=a.wild.filter(m=>reachableWild(m,x,y)).sort((a,b)=>Number(blocked(a))-Number(blocked(b)) || Number(front(b))-Number(front(a)) || dist(a)-dist(b))
  const preferred=near.filter(m=>blocked(m)===blocked(near[0]) && front(m)===front(near[0]))
  const locked=near.find(m=>m[0]===selected)
  if(!a.wild.some(m=>m[0]===selected && dist(m)<260) || (target?.[0]===selected && !locked))selected=null
  target=preferred.includes(locked) ? locked : pickWild(preferred,target?.[0],dist,blocked)
  const can=!a.lines[me] && inReach(target) && !a.busy && performance.now()>=pendingUntil
  // 服务端自动切到下一种有库存的球，投球标签和库存显示同步。
  const balls=shopUi.ballInfo(a,index)
  const down=target?.[8], empty=balls.empty
  $('challenge').disabled=!can || !!down
  $('throwBall').disabled=!can || !target?.[7] || empty
  $('throwBall').lastChild.textContent=balls.label
  const throwIcon=$('throwBall').firstChild
  if(throwIcon.dataset.ball!==balls.kind) {
    throwIcon.dataset.ball=balls.kind
    throwIcon.innerHTML=shopUi.itemIcon(balls.kind,index)
  }
  $('sneak').setAttribute('aria-pressed',p.sneak)
  $('sneak').textContent=p.sneak?'潜行中':'潜行'
  $('wildFocus').textContent=empty && target && !down?map.names[target[1]]+' Lv.'+target[6]+' · 没球了':
    empty && down && target[12]?map.names[target[1]]+' · 趴下了\n精灵球用完了':catchLabel(target,p)
  layoutActions(s,me,x,y,dist,down,empty)
  $('atlas').lastChild.textContent=title(region)
  drawMap($('atlas').firstChild)
  const mapContainer=$('mapRegions')||$('signposts')
  if(mapContainer && $('fieldSheet').open && mapContainer.dataset.mapKey!==regionMapKey(a)) {
    const flying=mapContainer.id==='mapRegions' && a.canFly && !indoor
    drawRegionMap(mapContainer,mapContainer.id==='signposts'||flying,flying)
  }
  if ($('exits') && $('fieldSheet').open && $('exits').dataset.stops!==stopKey(a)) {
    for(const node of $('exits').querySelectorAll('.localStop')) node.remove()
    localStops(a)
  }
  // 不是投球得到的伙伴（邀请同行、礼物……）也弹同一个大号收服奖励。刚连上时看到的旧记录不再弹。
  if(a.gain && lastGain!==null && a.gain[0]!==lastGain) {
    const [,,key,level,shiny,fresh,boxed,count,source,rare,rarity]=a.gain
    reward({key,level,shiny,fresh,boxed,count,rare,source,rarity})
  }
  if(a.gain || lastGain===null) lastGain=a.gain?a.gain[0]:0
  a.events.forEach((event,i)=>{
    if (!event || effects.some(f=>f.seat===i && f.event[0]===event[0])) return
    const [,result,key]=event
    effects.push({seat:i,event,start:performance.now()/1000})
    if (i!==me) return
    const code=event[0]+'-'+event[7]
    if(code===lastCode) return
    lastCode=code
    beep('throw')
    ;[1,2,3].forEach(n=>beep('wobble',0,.34+n*.18,{index:n}))
    const stillDown=a.wild.some(m=>m[1]===key && m[8] && m[12])
    clearTimeout(notice)
    notice=setTimeout(()=>{
      if(result==='caught') {
        const [,,key,,,,,,coins,boxed,fresh,level,shiny,count,rare,rarity]=event
        reward({key,coins,boxed,fresh,level,shiny,count,rare,rarity})
        beep('caught')
      } else {
        toast(map.names[key]+(stillDown?' 挣脱了！再投一次':' 挣脱了！先对战'))
        beep('escaped')
      }
    },915)
  })
}

export function tap(e) {
  if(!view || !state) return
  const x=Math.round(view.x+e.clientX*view.w/innerWidth), y=Math.round(view.y+e.clientY*view.h/innerHeight)
  const i=Math.floor(x/tile), j=Math.floor(y/tile)
  if(state.scene.lines[seat]) {
    const {x:a,y:b}=state.scene.lines[seat]
    if(fishing.active()) return
    if(Math.hypot(a*tile+12-x,b*tile+12-y)<32) send('reel')
    else if('.,=+'.includes(map.rows[j]?.[i])) send('move',[x,y])
    return
  }
  for(const s of state.scene.trip?.spots||[]){
    if(Math.hypot(x-s.x*24-12,y-s.y*24+2)<19)return send('site',s.id)
  }
  const post=!indoor && index.signs?.[region]
  if(post && Math.abs(x-post[1]*24-12)<13 && y>post[2]*24-16 && y<post[2]*24+22) return interactSign(region)
  for(const [n,,,u,v] of state.scene.people) {
    if(Math.abs(u*24+12-x)<14 && y>=v*24-27 && y<=v*24+16) return send('interact',{talk:n})
  }
  if(indoor) {
    const prop=map.furniture.findIndex(([,u,v,w,h])=>i>=u && i<u+w && j>=v && j<v+h)
    if(prop>=0) return send('interact',{prop})
  }
  const [inspectX,inspectY]=map.inspect||[5,2]
  if (indoor && j>=Math.max(0,inspectY-2) && j<=inspectY && Math.abs(i-inspectX)<3) return send('interact','inspect')
  const obstacle=!indoor && skills.at(state.scene,i,j)
  if(obstacle) return send('interact',{skill:obstacle.id})
  const door=map.gates.findIndex(g=>{
    const dx=x-(g.x*tile+12),dy=y-(g.y*tile+12)
    if(g.kind==='door') return Math.abs(dx)<49 && dy<=6 && dy>=-96
    return Math.abs(dx)<19 && dy>=-26 && dy<=14
  })
  if(door>=0) return send('interact',door)
  const distance = m=>Math.hypot(m[2]-x,m[3]-y-9)
  const m=state.scene.wild.filter(m=>distance(m)<17).sort((a,b)=>distance(a)-distance(b))[0]
  if(!indoor && !m) {
    const hit=map.rows[j]?.[i]
    if(hit && 'TR~'.includes(hit)) return send('interact',[i,j])
    if(map.rows[j+1]?.[i]==='T') return send('interact',[i,j+1])
  }
  selected=m?.[0]
  if (reachableWild(m,...state.players[seat].pos)) return send('axis',[0,0])
  const dest=m?[m[2],m[3]]:[x,y]
  if(!'.,=+'.includes(map.rows[Math.floor(dest[1]/tile)]?.[Math.floor(dest[0]/tile)])) return
  marker=[...dest,performance.now()/1000]
  if (m) send('approach',m[0])
  else send('move',dest)
}

function smooth(key,x,y,blend,snapDistance=50) {
  const old = frames.get(key)
  const point = !old || Math.hypot(old[0]-x,old[1]-y)>snapDistance ? [x,y] :
    [old[0]+blend*(x-old[0]),old[1]+blend*(y-old[1])]
  frames.set(key,point)
  return point
}
// 随行沿主人实际走过的路线前进，保留一段路程距离，不追逐每帧变化的朝向。
export function companionStep(previous,x,y,face,side,spacing,dt,walkable) {
  const owner=[x,y], distance=(a,b)=>Math.hypot(a[0]-b[0],a[1]-b[1])
  const canReach=(a,b)=>{
    const n=Math.max(1,Math.ceil(distance(a,b)/4))
    for(let i=1;i<=n;i++)if(!walkable(a[0]+(b[0]-a[0])*i/n,a[1]+(b[1]-a[1])*i/n))return false
    return true
  }
  dt=Math.max(0,Math.min(dt,.1))
  if(!previous || distance(previous.anchor,owner)>140 || distance(previous.pos,owner)>155){
    const sin=Math.sin(face*Math.PI/4),cos=Math.cos(face*Math.PI/4)
    const offset=Math.min(Math.abs(side),spacing*.6)*Math.sign(side)
    const behind=Math.sqrt(spacing*spacing-offset*offset)
    const candidates=[[behind,offset],[behind,-offset],[spacing,0],[spacing/2,0],[0,offset],[0,-offset]]
    const points=candidates.map(([trail,lateral])=>[x+sin*trail+cos*lateral,y-cos*trail+sin*lateral])
    const pos=points.find(p=>walkable(...p)&&canReach(p,owner))||owner
    return {pos,anchor:owner,trail:[owner],length:distance(pos,owner),face,moving:false,
      motionTime:0,headingAt:pos,walkPhase:0,idlePhase:0}
  }

  let {pos,anchor,trail,length,headingAt,walkPhase,idlePhase,motionTime}=previous
  trail=trail.slice()
  // 只记录实际移动；走廊拐角沿两段可通行的路径转弯。
  if(distance(anchor,owner)>=.8 && walkable(...owner)){
    // 玩家折返时，删去尚未走过的重叠路线，伙伴无需绕一圈才跟上。
    let shortened=false
    for(let i=trail.length-2;i>=0;i--){
      if(distance(trail[i],owner)>1 || !canReach(trail[i],owner))continue
      trail=trail.slice(0,i+1)
      anchor=trail[i]
      length=distance(pos,trail[0])
      for(let n=1;n<trail.length;n++)length+=distance(trail[n-1],trail[n])
      shortened=true
      break
    }
    if(!shortened && distance(pos,owner)<=1){
      trail=[]
      anchor=pos
      length=0
    }
    const cornerX=[owner[0],anchor[1]],cornerY=[anchor[0],owner[1]]
    const route=canReach(anchor,owner)?[owner]:
      canReach(anchor,cornerX)&&canReach(cornerX,owner)?[cornerX,owner]:
      canReach(anchor,cornerY)&&canReach(cornerY,owner)?[cornerY,owner]:[]
    for(const point of route){
      const gap=distance(anchor,point)
      if(gap>.001){trail.push(point);length+=gap;anchor=point}
    }
  }
  // 按剩余路线长度追赶。主人停止后，仍然留出 spacing 的距离。
  let remaining=Math.min(150*dt,Math.max(0,length-spacing))
  let moved=0
  while(remaining>.001 && trail.length){
    const target=trail[0],gap=distance(pos,target)
    if(gap<.001){trail.shift();continue}
    const step=Math.min(gap,remaining)
    const next=[pos[0]+(target[0]-pos[0])*step/gap,pos[1]+(target[1]-pos[1])*step/gap]
    if(!canReach(pos,next))break
    pos=next
    moved+=step
    length=Math.max(0,length-step)
    remaining-=step
    if(step>=gap-.001)trail.shift()
  }
  let direction=previous.face
  if(distance(headingAt,pos)>=3){
    direction=(Math.round(Math.atan2(headingAt[0]-pos[0],pos[1]-headingAt[1])*4/Math.PI)+8)%8
    headingAt=pos
  }
  // 网络快照间的短暂停顿不切换动作。走路动画随实际位移推进，停止后只做缓慢待机。
  motionTime=moved>.08?.22:Math.max(0,motionTime-dt)
  const moving=motionTime>0
  walkPhase+=moved/90
  if(!moving)idlePhase+=dt*.5
  return {pos,anchor,trail,length,face:direction,moving,motionTime,headingAt,walkPhase,idlePhase}
}
function trailCompanion(key,x,y,face,side,dt,scene) {
  const walkable=(a,b)=>{
    const u=Math.floor(a/tile), v=Math.floor(b/tile)
    return '.,=+'.includes(map.rows[v]?.[u] || '#') &&
      !(scene.obstacles||[]).some(o=>!o.open && o.x===u && o.y===v)
  }
  const spacing=key.startsWith('escort')?(indoor?44:62):(indoor?30:44)
  const next=companionStep(companions.get(key),x,y,face,side,spacing,dt,walkable)
  companions.set(key,next)
  return next
}
function throwEffect(c,f,t) {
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

// 队友箭头要留在的区域和要躲开的 HUD：摇杆、右下角动作按钮、小地图、顶栏按钮。
// 直接量 DOM，桌面、手机、电视和同屏半屏的布局都不用另写。量 DOM 会强制重排，每 250 ms 才重新量一次。
// 区域取 #ui 的范围：平时是整个窗口，同屏合屏时是自己那半边。结果是 CSS 像素，画的时候再换成世界坐标。
let hudEdges=null, hudEdgesAt=-1e9
function hudLayout() {
  const at=performance.now()
  if(at-hudEdgesAt<250 && hudEdges) return hudEdges
  hudEdgesAt=at
  const box=r=>[r.left,r.top,r.right,r.bottom]
  const area=$('ui')?.getBoundingClientRect()
  const avoid=[]
  for(const el of document.querySelectorAll('#ui button, #ui .stick, #wildFocus, #requestBar, #nav button')){
    if(el.closest('dialog') || el.hidden || el.closest('[hidden]') || getComputedStyle(el).visibility==='hidden') continue
    const r=el.getBoundingClientRect()
    if(r.width && r.height) avoid.push(box(r))
  }
  return hudEdges={safe:area?.width && area?.height?box(area):[0,0,innerWidth,innerHeight],avoid}
}
function edgeRoom(view) {
  const {safe,avoid}=hudLayout(), k=view.w/innerWidth
  const world=([l,t,r,b])=>[view.x+l*k,view.y+t*k,view.x+r*k,view.y+b*k]
  return {safe:world(safe),avoid:avoid.map(world)}
}
export function draw(c,s,me,w,h,t) {
  const {sprite,hero,oval,line,rect,rnd} = art
  if(region!==s.players[me].region) {
    if(couch?.top)c.clearRect(0,0,w,h)
    else rect(0,0,w,h,'#132b33')
    return
  }
  const dt=Math.min(.1,Math.max(0,t-(lastTime || t)))
  const blend=1-Math.exp(-Math.min(.2,t-(lastTime || t-.03))*19)
  lastTime=t
  const rides=s.scene.trip?.lakeRides||[]
  const pos=s.players.map((p,i)=>{
    const ride=rides[i]
    const at=ride?[ride[0]+(ride[2]-ride[0])*ride[4],ride[1]+(ride[3]-ride[1])*ride[4]]:p.pos
    return smooth('p'+i,...at,blend)
  })
  couchPos=pos.map(p=>[...p])
  let cx=pos[me][0], cy=pos[me][1]+h*.02, cut=null
  if(couch?.pts && !indoor){
    const cam=splitCamera(couch.pts[me],couch.pts[1-me],w,h)
    cx=cam.cx; cy=cam.cy
    if(couch.top)cut=cam
  }
  // 画布是每个世界像素 2 个像素，镜头取整到半像素，滚动步长减半更顺。
  const snap=v=>Math.round(v*2)/2
  const x=indoor && (width<=264 || width<=w)?snap((width-w)/2):snap(clamp(cx-w/2,0,width-w))
  const y=indoor && (height<=240 || height<=h)?snap((height-h)/2):snap(clamp(cy-h/2,0,height-h))
  view={x,y,w,h}
  const pixels=side*tile
  if(cut){
    c.clearRect(0,0,w,h)
    c.save()
    c.beginPath()
    // u 从自己指向对方，自己在屏幕上落在 -u 那一侧。
    halfPlane(w,h,-cut.ux,-cut.uy).forEach(([u,v],i)=>i?c.lineTo(u,v):c.moveTo(u,v))
    c.closePath()
    c.clip()
  }
  c.save()
  if(indoor) rect(0,0,w,h,'#122631')
  c.translate(-x,-y)
  // 本帧现画地形（每次一小片）/ 精灵的预算：先保证画一个，之后只要本帧已花的时间不到 6ms 就继续，最多 6 个。
  const frameStart=performance.now()
  let built=0
  const budget=()=>built===0 || (built<6 && performance.now()-frameStart<6) ? (built++,true) : false
  if(indoor) c.drawImage(roomImage,0,0)
  else for (let j=Math.floor(y/pixels);j<Math.min(height,y+h)/pixels;j++)
    for (let i=Math.floor(x/pixels);i<Math.min(width,x+w)/pixels;i++) {
      // 每帧只现画预算内的几块，其余先铺底色、由空闲预取补上（离镜头近的先画）。进区域淡入的暗幕下
      // 正好把看得见的几块摊到十几帧里画完；淡入结束后也不会一帧里把剩下的全画掉造成卡顿。
      const img=chunks.get(i+','+j) || (budget() ? chunkStep(i,j) : null)
      if(img) c.drawImage(img,i*pixels,j*pixels)
      else rect(i*pixels,j*pixels,pixels,pixels,landOf(region))
    }
  if(!indoor) prefetch(region)
  const objects=[]
  for(const {x:u,y:v,face,look:trainer,form} of gymAudience){
    if(u<x-28||u>x+w+28||v<y-12||v>y+h+36)continue
    objects.push([v,()=>{
      if(form)sprite('wild_'+form,u,v,face,'Idle',.63,t*.55+u*.01,false,true)
      else hero(trainer,u,v,face,null,.73)
    }])
  }
  for(const {x:u,y:v,target,direction,first,second,trainer,phase} of gymPractice){
    if(u<x-48||u>x+w+48||v<y-12||v>y+h+36)continue
    const beat=(t*.68+phase)%1
    const lunge=(start)=>Math.max(0,1-Math.abs(beat-start)/.12)
    objects.push([v,()=>{
      const step=lunge(.35), reply=lunge(.77)
      const face=direction>0?6:2
      const trainee=(form,x,y,facing,time)=>{
        const id='wild_'+form, bounds=art.imgs[id+'Idle']?.bounds
        if(bounds)sprite(id,x,y,facing,'Idle',Math.min(.74,23/Math.max(bounds.width,bounds.height)),time,false,true)
      }
      if(target)hero(trainer,u-26*direction,v+3,face,null,.72)
      trainee(first,u+direction*((target?-5:-18)+(target?20:14)*step),v+3-4*step,face,t*.7+phase)
      if(!target)trainee(second,u+18-14*reply,v+3-4*reply,2,t*.7+phase+.5)
      if(step>.86||(!target&&reply>.86)){
        const hit=u+(target?23*direction:0), high=v-(target?12:7)
        line(hit-4,high,hit+4,high,'#ffe7a6',1)
        line(hit,high-4,hit,high+4,'#ffe7a6',1)
      }
    }])
  }
  for(const npc of s.scene.gymStaff||[]){
    const [u,v]=npc.pos
    const [px,py]=pos[me]
    const face=(Math.round(Math.atan2(u-px,py-v)*4/Math.PI)+8)%8
    objects.push([v,()=>{
      hero(npc.look,u,v,face,npc.approach?t*8:null,.95)
      if(npc.approach) {
        c.save()
        c.fillStyle='#ffe99c'
        c.font='bold 12px system-ui'
        c.textAlign='center'
        c.fillText('挑战！',u,v-33)
        c.restore()
      }
    }])
  }
  const add=(i,j,kind)=>{
    const u=i*tile+12,v=j*tile+21
    const z=region, n=kind.length>1 ? map.gates.find(g=>g.x===i && g.y===j+1)?.to : Math.floor(rnd(i*99+j)*4)
    objects.push([v,()=>{
      const fade=pos.some(([a,b],k)=>s.players[k].region===region && Math.abs(a-u)<(kind.length>1?64:21) && b<v && v-b<(kind.length>1?123:55)) || (target && Math.abs(target[2]-u)<22 && target[3]<v && v-target[3]<46)
      if(fade) c.globalAlpha=.45
      const shake=s.scene.shakes.some(([a,b])=>a===i&&b===j)
      // 新的树 / 石头精灵和地形块共用本帧预算，没轮到的这一帧先不画（多半还在淡入暗幕下）。
      const key=kind+'-'+z+'-'+n
      if(props.has(key) || budget()) c.drawImage(prop(kind,z,n),u-72+(shake?Math.sin(t*48)*3:0),v-128,144,140)
      if(kind==='city_gym'||kind.startsWith('gym_')) gymSign(c,u-48,v-28)
      const leafKey=i+','+j
      if(shake && !shaken.has(leafKey)){shaken.add(leafKey);fx.leaves(u,v-40,8)}
      if(!shake)shaken.delete(leafKey)
      if(shake) for(let k=0;k<5;k++) oval(u+Math.sin(k*73+t*4)*17,v-32+((t*46+k*19)%32),2,1,'#fff095')
      if (kind==='mill') {
        c.save()
        c.translate(u,v-57)
        c.rotate(t*.58)
        for (let k=0;k<4;k++) {
          c.rotate(Math.PI/2)
          rect(-1,0,3,42,'#553736')
          rect(1,10,8,31,'#ffe6ae')
          for(let r=10;r<43;r+=6) rect(1,r,8,1,'#ae743c')
        }
        c.restore()
      }
      c.globalAlpha=1
    }])
  }
  const lava=!indoor && look(region).lava
  if(!indoor) for (let j=Math.max(0,Math.floor(y/tile)-1);j<Math.min(map.rows.length,(y+h+56)/tile);j++)
    for (let i=Math.max(0,Math.floor(x/tile)-1);i<Math.min(map.rows[0].length,(x+w+24)/tile);i++) {
      const kind=map.rows[j][i]
      // 被岩块围死、已经画成岩崖地形的格子不再叠立石；其余岩块（能翻找的、零散挡路的）都画石头。
      if(kind==='T'||(kind==='R' && model && drawsBoulder(model,i,j))) add(i,j,kind)
      if(kind==='~' && waterFx) {
        // 动画层：每格一张闪光小图（各格错开相位），岸边再叠一张对应岸形的浪花。
        const h=hash3(i,j,77), u=i*tile, v=j*tile
        const f=(Math.floor(t*5+h*SHIMMER_FRAMES))%SHIMMER_FRAMES
        c.drawImage(waterFx.shimmer,(h*VARIANTS|0)*tile,f*tile,tile,tile,u,v,tile,tile)
        const b=model.blobAt(LAYER.WATER,i,j)
        if(b>=0 && b!==FULL){
          const g=(Math.floor(t*3.2+(i+j)*.35))%FOAM_FRAMES
          c.drawImage(waterFx.foam,b*tile,g*tile,tile,tile,u,v,tile,tile)
        }
        if(lava && h<.12 && Math.sin(t*1.8+i*5+j*3)>.6) art.glow(u+12,v+12,14,'#ffac3d66')
      }
    }
  for (const [i,j,k] of map.buildings) if(Math.abs(i*tile-x-w/2)<w/2+90 && Math.abs(j*tile-y-h/2)<h/2+140) add(i,j,k)
  if (indoor) {
    workshop(art,map.furniture,t)
    if(!map.gym) {
      art.glow(132,49,14+Math.sin(t*4)*4,'#ffe67c95')
    }
  } else {
    decorations(art,look(region),t,x,y,w,h,map.fences)
    for(const [i,g] of map.gates.entries()) if(g.kind==='gate'&&gateShown(i)) sign(art,g,t)
  }
  if(marker && t-marker[2]<.5) oval(marker[0],marker[1],6,3,'#fff1abbb')
  if (frames.size>90) {
    const present=new Set(s.scene.wild.map(m=>m[0]))
    for (const id of frames.keys()) if (typeof id==='number' && !present.has(id)) frames.delete(id)
  }
  // 屋里也有调查点（第一章的帐篷和枫桥道馆），所以室内也画。
  if(s.scene.trip)life.landmarks(art,c,objects,s.scene.trip,view,pos[me],t,ids)
  if(!indoor)fieldSigns(art,objects,index.signs,region,s.scene.signs,view,t)
  if(!indoor) skills.draw(art,c,objects,s.scene,view,t,ids,pos[me])
  for (const [id,key,a,b,face,walk,,rate,down,reason,,,mine,size,shiny,,emote,hooked] of s.scene.wild) {
    if(a<x-30||a>x+w+30||b<y-12||b>y+h+36) continue
    const [u,v]=smooth(id,a,b,blend)
    objects.push([v,()=>{
      const hidden=(key==='ditto'||key==='scyther') && !down && Math.hypot(u-pos[me][0],v-pos[me][1])>90
      if(hidden){
        if(key==='ditto'){oval(u,v-5,9,8,'#817f85');oval(u-3,v-9,4,3,'#b7b0b5');rect(u+2,v-6,2,2,'#321d3c')}
        else for(let i=-2;i<=2;i++)line(u+i*3,v,u+i*4+Math.sin(t*8)*2,v-11,'#45884d',2)
      }else if(down){
        // 被打趴：侧躺在地上，头顶转着小星星，脚下一圈倒计时（自己打趴的是绿色，好友的灰色）。
        c.save()
        c.translate(u,v-4)
        c.rotate(Math.PI/2)
        sprite(ids[key],0,10,face,'Idle',.72*(size||1),0,!!shiny)
        c.restore()
        for(let k=0;k<3;k++){
          const a=t*2.6+k*2.09
          rect(u+Math.cos(a)*9-1,v-20+Math.sin(a)*3-1,3,3,'#ffe27a')
        }
        c.strokeStyle=mine?'#94ffbf':'#c9d3d6'
        c.lineWidth=2
        c.beginPath()
        c.arc(u,v+1,13,-Math.PI/2,-Math.PI/2+Math.PI*2*Math.min(1,down/20))
        c.stroke()
      }else{
        // 走路时轻轻一跳、站着时微微呼吸（fx.bob）。
        const bb=fx.bob(t,id,walk)
        c.save()
        c.translate(u,v+bb.dy)
        c.scale(bb.sx,bb.sy)
        // 野外的伙伴略缩小（原 .93），地图更清爽，也和随行伙伴拉开主次。
        sprite(ids[key],0,0,face,walk?'Walk':'Idle',.78*(size||1),t+id*.42,!!shiny)
        c.restore()
        if(shiny){art.glow(u,v-20,11,'#ffe07699');rect(u-3,v-21,7,1,'#fff8b1');rect(u,v-24,1,7,'#fff8b1')}
        // 刚钓上岸：身上滴水、脚下一圈水渍。
        if(hooked){
          c.beginPath();c.ellipse(u,v+3,13,4,0,0,7);c.fillStyle='#5fc7e655';c.fill()
          for(let k=0;k<3;k++){ const d=(t*1.6+k/3)%1; rect(u-8+k*8,v-22+d*20,2,3,'#d6f6ff') }
        }
        // 性格表情：♥ 亲人、? 好奇、! 好斗要扑过来、Zz 在睡、♪ 爱玩。
        if(emote && !hidden) drawEmote(c,emote,u,v,t,25*(size||1)+4)
      }
    }])
  }
  s.players.forEach((p,i)=>{
    if(p.region!==region) { companions.delete('f'+i); companions.delete('escort'+i); return }
    const [a,b]=pos[i], angle=p.face*Math.PI/4
    const id=ids[p.lead]
    // Size from the idle frame so changing gait never rescales a companion.
    const bounds=art.imgs[id+'Idle']?.bounds
    // 随行伙伴按正常体型画（最长边约 34 像素），和野外的伙伴差不多大，不再像挂件。
    const size=bounds ? clamp(34/Math.max(bounds.width,bounds.height),.72,.95) : .9
    const follower=trailCompanion('f'+i,a,b,p.face,i?18:-18,dt,s.scene)
    const [px,py]=follower.pos
    const behind=pos.some(([u,v],k)=>s.players[k].region===region && Math.abs(u-px)<16 && Math.abs(v-py)<20)
    objects.push([behind ? -1 : py,()=>{
      c.save()
      if(behind)c.globalAlpha*=.5
      actions.focusRing(c,px,py+2,13,4,'#929a9a',.82)
      sprite(id,px,py,follower.face,follower.moving?'Walk':'Idle',size*(p.scale||1),follower.moving?follower.walkPhase:follower.idlePhase,!!p.shiny,true)
      c.restore()
    }])
    // 第一章走失的小枫、第二章同行的栗子：跟在带它的人身后另一侧（每人身边最多一位）。
    const trip=s.scene.trip
    const escort=(trip?.escorts || (trip?.escort ? [trip.escort] : [])).find(e=>e && e[1]===i)
    if(escort && ids[escort[0]]){
      const companion=trailCompanion('escort'+i,a,b,p.face,i?-25:25,dt,s.scene)
      const [ex,ey]=companion.pos
      const overlap=pos.some(([u,v],k)=>s.players[k].region===region && Math.abs(u-ex)<16 && Math.abs(v-ey)<20)
      objects.push([overlap ? -1 : ey,()=>{
        c.save()
        if(overlap)c.globalAlpha*=.5
        actions.focusRing(c,ex,ey+2,12,4,'#929a9a',.82)
        sprite(ids[escort[0]],ex,ey,companion.face,companion.moving?'Walk':'Idle',.62,companion.moving?companion.walkPhase:companion.idlePhase,false,true)
        c.restore()
      }])
    } else companions.delete('escort'+i)
    if(p.moving && !indoor && !p.sneak && t-stepAt[i]>.26){
      stepAt[i]=t
      fx.dust(a,b,{dir:Math.sin(angle)<0?0:Math.PI})
    }
    objects.push([b,()=>{
      const tag=couch?.tags?.[i]
      if (i===me || tag) oval(a,b,9,3,p.sneak?'#8ffae4aa':tag==='2P'?'#8fe6ffbb':'#fff5a5bb')
      if(rides[i]){
        const [start,,end]=rides[i], facing=end>start?6:2
        if(i===me || !s.solo)sprite(ids.lapras,a,b+8,facing,'Walk',1.05,t)
        hero(art.dressed(p.look,p.outfit,p.accessories),a,b-14-(s.solo&&i!==me?11:0),facing,null,.88)
      }else hero(art.dressed(p.look,p.outfit,p.accessories),a,b,p.face,p.moving?t*(p.sneak?6:10):null,p.sneak?.92:1)
      // 手柄的 A 键提示浮在各自头顶，1P 金色、2P 蓝色。合屏时两层画面都画两人的提示，接缝处不会被切掉。
      const act=couch?.prompts ? couch.prompts[i] : i===me && couch ? couchAct : ''
      if (act) {
        c.font='bold '+(document.documentElement.classList.contains('tv')?12:9)+'px system-ui'
        c.textAlign='center'
        // 两人挨着时 2P 的提示往上错开一行，免得叠在一起。
        const other=pos[1-i], close=tag==='2P' && couch?.prompts?.[1-i] && other && Math.abs(other[0]-a)<80 && Math.abs(other[1]-b)<30
        const bw=c.measureText(act).width+12, y=b-(tag?50:38)-(close?17:0)
        c.fillStyle='#122b41e8'
        c.beginPath()
        c.roundRect(a-bw/2,y-9,bw,14,7)
        c.fill()
        c.fillStyle=tag==='2P'?'#9beaff':'#ffe58a'
        c.fillText(act,a,y+1.5)
      }
      if (tag) {
        c.font='bold '+(document.documentElement.classList.contains('tv')?12:9)+'px system-ui'
        c.textAlign='center'
        c.strokeStyle='#132d37'
        c.lineWidth=2
        const label=p.battling?tag+' · 对战中':tag
        c.strokeText(label,a,b-28)
        c.fillStyle=tag==='2P'?'#9beaff':'#ffe58a'
        c.fillText(label,a,b-28)
      } else if (i!==me && !s.solo) {
        c.font='bold '+(document.documentElement.classList.contains('tv')?12:9)+'px system-ui'
        c.textAlign='center'
        c.strokeStyle='#132d37'
        c.lineWidth=2
        const label=p.battling?p.name+' · 对战中':p.name
        c.strokeText(label,a,b-28)
        c.fillStyle='#c3fff2'
        c.fillText(label,a,b-28)
      }
    }])
  })
  life.residents(art,objects,s.scene.people,pos[me],t)
  objects.sort((a,b)=>a[0]-b[0]).forEach(o=>o[1]())
  effects=effects.filter(f=>t-f.start<2)
  for (const f of effects) throwEffect(c,f,t)
  fx.update(dt)
  fx.draw(c,view)
  // 暮色、夜色和暖光（窗户、路灯、灯塔、主角提灯）由 fx.lighting 画；life.light 只留灯塔光束和萤火虫。
  const lamps=(couch?pos.filter((_,i)=>s.players[i].region===region):[pos[me]]).map(([a,b])=>({x:a,y:b-8,r:46,color:'#fff8a3'}))
  const sky=s.scene.trip?.sky, wet=sky==='雷雨'?1:sky && sky!=='晴' && sky!=='薄雾'?.55:0
  fx.lighting(c,view,{minutes:s.scene.minutes,rain:wet,indoor,t,
    lights:[...lightsCache,...lamps]})
  life.light(art,c,s.scene,region,map,view,[],t,{tint:false})
  life.details(art,c,s.scene,region,pos,t)
  if(!indoor && s.scene.trip)life.weather(art,c,s.scene.trip,region,view,t,ids,{rain:false})
  if(!indoor && wet)fx.rain(c,view,dt,wet)
  if(s.scene.trip)life.trackedFootprints(art,c,s.scene.trip,pos[me],pos.filter((_,i)=>s.players[i].region===region))
  // 动作目标画在夜色之后，晚上也一样清楚。
  drawFocus(c,s,me,pos,t)
  const tv=document.documentElement.classList.contains('tv')
  const room=edgeRoom(view)
  // 联机时同区域的队友跑出画面，在画面边缘画一个指向他的箭头、名字和距离。
  s.players.forEach((p,k)=>{
    // 同屏双人时两人总在屏幕上（合屏或分屏），不需要箭头。
    // 单人模式的 AI 同伴、掉线的好友不画。
    if(couch || s.solo || k===me || !p || p.offline || p.region!==region || !pos[k]) return
    const [a,b]=pos[k]
    const meters=Math.round(Math.hypot(a-x-w/2,b-y-h/2)/16)
    edgeArrow(c,view,a,b,'#8fe6ff',(p.name||'队友')+' '+meters+'m',t,tv,room)
  })
  if(t-arrivalAt<.32) {
    c.globalAlpha=clamp(1-(t-arrivalAt)/.32,0,1)
    rect(x,y,w,h,'#132b33')
  }
  c.restore()
  if(cut){
    c.restore()
    // 下层（1P）的按钮必须露出来，在自己的画面上挖掉那些位置。
    const ratio=w/innerWidth
    for(const [u,v,bw,bh] of couch.holes||[])c.clearRect(u*ratio-1,v*ratio-1,bw*ratio+2,bh*ratio+2)
  }
}

export function formName(key) {
  return map.forms[key]
}
export function showPortrait(canvas,key,paint) {
  if (!art.imgs[ids[key]+'Idle']) return false
  paint(canvas,ids[key],true)
  return true
}
export function battleUI(ui,a,transmit) {
  if(a.trial){
    const control=a.canRetreat===false?'<small class="gymMatchRule">馆主战 · 无法撤退</small>':
      '<button id="retreat" data-pad="Start" aria-label="撤退（手柄 Start）">撤退</button>'
    ui.insertAdjacentHTML('beforeend','<section id="encounterBar"><div><strong>'+a.trial+'</strong><small id="trialPhase"></small><small id="battleMoney"></small></div>'+control+'</section>')
    if($('retreat')) $('retreat').onclick=()=>{ $('retreat').disabled=true; transmit('retreat') }
    return
  }
  ui.insertAdjacentHTML('beforeend',
    '<section id="encounterBar"><div><strong>'+map.forms[a.key]+'　Lv.'+a.level+'</strong>'+
    '<small id="wildHp"></small><small id="battleMoney"></small></div><button id="retreat" data-pad="Start" aria-label="撤退（手柄 Start）">撤退</button></section>')
  $('retreat').onclick=()=>{ $('retreat').disabled=true; transmit('retreat') }
}
export function updateBattle(a) {
  if($('battleMoney') && a.wallet!=null) $('battleMoney').textContent=a.wallet+' 金币'
  if(a.trial && $('trialPhase')){
    $('trialPhase').textContent=a.phase?'第二阶段 · 护盾与绝招':a.duel?'劲敌对战':a.coop?'双人协作':'独自挑战'
    $('encounterBar').classList.toggle('opening',!!a.phase)
    return
  }
  if (!$('wildHp')) return
  $('wildHp').textContent='体力 '+a.hp+'%'+(a.coop?' · 双人协作':'')
  $('retreat').disabled=!!a.ending
}

// The same sheet hosts the party, the regional guide and the trainer's private album.
const elements={water:'水',fire:'火',electric:'电',rock:'岩石',ground:'地面',grass:'草',ice:'冰',steel:'钢',
  ghost:'幽灵',dark:'恶',psychic:'超能',poison:'毒',fighting:'格斗',normal:'一般',dragon:'龙',flying:'飞行',bug:'虫',fairy:'妖精'}
function typeBadges(form) {
  const row=index.catalog[form]
  const types=[row[0],row[6]].filter(Boolean)
  return '<span class="monTypes" aria-label="属性">'+types.map(t=>
    '<span class="monType" data-type="'+t+'">'+(elements[t]||t)+'</span>').join('')+'</span>'
}
const tags={gym:'道馆',boss:'霸主',elite:'精英',legend:'传说',clue:'调查',story:'往事',hook:'车站'}
// 队伍面板：点一只伙伴弹出小菜单（查看 / 换位 / 设为随行 / 寄存或入队）。
// group 是当前分页；menu 是开着菜单的那只；crewView 是展开详情的那只；
// pick 是「换位」「换下谁」时等着选第二只的状态：{kind:'swap'|'replace', from}。
let group='team', menu=-1, crewView=-1, pick=null, crewBusy=0, crewFocus='', crewPad=false, crewShown=''
// 放生：bulk 是电脑箱「批量放生」时选中的编号（Set，不在批量模式时为 null）；
// ask 是确认框 {ids, step}，step 2 是异色 / 高等级伙伴的第二次确认。经验由服务端报价（trip.quote），确认框只负责显示。
// askNonce 从随机数起（评审 N3）：页面重载后不会又从 1 数，撞上服务端还留着的上一份报价。
let bulk=null, ask=null, askNonce=Math.floor(Math.random()*2147483646)
// 报价是不是这一次确认框要的：编号（nonce）和伙伴编号列表都要对上（评审 N3）。服务端原样带回发去的编号列表。
export function quoteMatches(q,want){
  return !!q && !!want && q.nonce===want.nonce && Array.isArray(q.ids) && q.ids.length===want.ids.length &&
    q.ids.every((n,k)=>n===want.ids[k])
}
// 测试用：当前的报价编号。
export function askNonceNow(){ return askNonce }
function imageTag(k,shiny=false){
  return '<canvas class="monIcon'+(shiny?' shiny':'')+'" data-form="'+k+'" width="48" height="48"></canvas>'
}
function fillIcons(){
  for(const canvas of $('sheetBody').querySelectorAll('[data-form]'))showPortrait(canvas,canvas.dataset.form,portrait)
}
// 已按当前形态、等级计算的实战基础属性，使用战斗引擎导出的未取整数值。
export function memberStats(m,data) {
  const g=data.statGrowth||{step:.02,until:10,late_step:.015,max_bonus:.48}
  const boost=1+Math.min(g.max_bonus,g.step*(Math.min(m.level,g.until)-1)+g.late_step*Math.max(0,m.level-g.until))
  const base=data.formStats?.[m.form]||data.catalog[m.form].slice(3,6)
  return base.map(value=>Math.max(1,Math.round(value*boost)))
}
const STAT_ICONS=[
  ['体力','#ff8d9d','<path d="M12 21 3.6 12.8C-1 7.8 5.8 1.9 12 8c6.2-6.1 13-.2 8.4 4.8Z"/>'],
  ['攻击','#f8d58b','<path d="M19 2 22 5 11 16 8 16 8 13Z"/><path d="m6 12 6 6-2 2-2-2-4 4-2-2 4-4-2-2Z"/>'],
  ['防御','#88d5f4','<path d="M12 2 21 6v6c0 5-5 8-9 10-4-2-9-5-9-10V6Z"/><path d="m12 6 5 2v4c0 3-2 5-5 7" fill="none" stroke="#30586b" stroke-width="1.6"/>']
]
function statRow(m) {
  return '<span class="monStats">'+memberStats(m,index).map((value,i)=>{
    const [label,color,path]=STAT_ICONS[i]
    return '<span class="monStat" title="'+label+'" aria-label="'+label+' '+value+'"><svg viewBox="0 0 24 24" aria-hidden="true" fill="'+color+'">'+path+'</svg>'+value+'</span>'
  }).join('')+'</span>'
}
function memberInfo(n){
  const m=state.scene.book[n], k=m.form
  const [type,moves,ult,,,,secondary]=index.catalog[k]
  const status=[type,secondary].filter(Boolean).map(v=>elements[v]||v).join(' / ')
  const list=moves.join('　·　')
  return '<section class="memberDetail"><strong>'+map.forms[k]+'　'+status+'</strong><small>'+
    [n===0?'最初的伙伴':title(m.area),m.nature,m.size?Math.round(m.size*100)+'% 体型':'',index.skills[k]].filter(Boolean).join(' · ')+
    '</small>'+statRow(m)+'<p>'+list+'</p><b>'+(ult?'绝招　'+ult:'最终进化后解锁绝招')+'</b></section>'
}
// 队伍面板的签名：队伍顺序和每只伙伴的样子（进化、升级、新收服进电脑箱）变了才重画。
function crewKey(trip,book){
  return trip.party.join(',')+'|'+book.map(m=>m.form+':'+m.level+':'+m.xp+':'+(m.shiny?1:0)+(m.released?':r':'')).join(',')+
    '|'+JSON.stringify(trip.quote||null)+'|'+Object.keys(trip.locked||{}).join(',')
}
// 发一条整理操作。末尾带上发出时看到的队伍：服务端只在队伍没变时执行，连点、重发都只生效一次。
// 回包之前按钮先锁住；1.5 秒没变化（被服务端拒绝）就解锁重画。
function crewAct(op,...ids){
  if(performance.now()<crewBusy)return
  send('team',[op,...ids,state.scene.trip.party.slice()])
  crewBusy=performance.now()+1500
  menu=-1
  pick=null
  partyPage()
  setTimeout(()=>{ if($('fieldSheet').open && $('crew') && crewBusy && performance.now()>=crewBusy){crewBusy=0;partyPage()} },1550)
}
// 放生：先要一份报价（不改服务端状态），确认后再发 release。都带上发出时看到的队伍。
function askRelease(ids){
  // 每次报价带一个新编号，确认框只认回来的同一个编号（评审 L6）。
  askNonce=(askNonce+1)%2147483647
  ask={ids:ids.slice(),step:1,nonce:askNonce}
  menu=-1
  send('team',['quote',ask.ids,state.scene.trip.party.slice(),ask.nonce])
  crewFocus='askCancel'
  partyPage()
}
function releaseGo(){
  if(!ask||performance.now()<crewBusy)return
  send('team',['release',ask.ids,state.scene.trip.party.slice()])
  crewBusy=performance.now()+1500
  ask=null
  bulk=null
  partyPage()
  // 放生成功时画面会切到结算，野外的对话框已经不在了。
  setTimeout(()=>{ if($('fieldSheet')?.open && $('crew') && crewBusy && performance.now()>=crewBusy){crewBusy=0;partyPage()} },1550)
}
function precious(m,rules){
  return !!m.shiny||m.level>=(rules.confirmLevel||15)
}
function releasePage(a,busy){
  const book=a.book, rules=a.trip.releaseRules||{}, q=a.trip.quote
  const ready=quoteMatches(q,ask)
  const mons=ask.ids.map(n=>book[n])
  const rare=mons.filter(m=>precious(m,rules))
  let gain='<p class="askWait">正在估算队伍能拿到的经验…</p>'
  if(ready&&q.error)gain='<p class="askWarn">'+esc(q.error)+'</p>'
  else if(ready)gain='<p>留在队伍里的伙伴会获得经验：</p><ul class="askGain">'+q.growth.map(r=>'<li>'+map.forms[r.old]+
      '<span>'+(r.levelled?'Lv.'+r.prior+' → <b>Lv.'+r.level+'</b>':'Lv.'+r.level)+'</span><b>'+(r.gained>0?'+'+r.gained+' EXP':r.capped?'已到上限':'+0 EXP')+
      '</b>'+(r.evolved?'<em>要进化了！</em>':'')+'</li>').join('')+'</ul>'+
      (q.coins?'<small class="wallet">金币 +'+q.coins+'</small>':'')+(q.capHint?'<p class="capHint">'+q.capHint+'</p>':'')
  $('wildList').innerHTML='<section id="releaseAsk"><h4>放生'+(mons.length>1?' '+mons.length+' 只伙伴':' '+map.forms[mons[0].form])+'？</h4>'+
    '<div class="askMons">'+mons.map(m=>'<span>'+imageTag(m.form,m.shiny)+'<small>'+(m.shiny?'✦ ':'')+map.forms[m.form]+' Lv.'+m.level+'</small></span>').join('')+'</div>'+
    '<p>放生后它们会回到原野，不能再找回来。图鉴里的收服记录会留着。</p>'+gain+
    (ask.step===2?'<p class="askWarn">其中有'+[rare.some(m=>m.shiny)?'异色伙伴':'',rare.some(m=>m.level>=(rules.confirmLevel||15))?'Lv.'+(rules.confirmLevel||15)+' 以上的伙伴':''].filter(Boolean).join('和')+
      '。真的要放生吗？再按一次「确定放生」。</p>':'')+
    '<div class="crewKeys"><button id="askGo" data-key="askGo" class="gold">'+(ask.step===2?'确定放生':'放生')+'</button>'+
    '<button id="askCancel" data-key="askCancel">取消</button></div></section>'
  $('askGo').disabled=busy||!ready||!!q.error
  $('askGo').onclick=()=>{
    if(ask.step===1&&rare.length){ask.step=2;crewFocus='askCancel';return partyPage()}
    releaseGo()
  }
  $('askCancel').onclick=()=>{
    const first=ask.ids[0]
    ask=null
    crewFocus=bulk?'bulkGo':'mon'+first
    partyPage()
  }
}
function crewName(n){
  const m=state.scene.book[n]
  return map.forms[m.form]
}
function partyPage(){
  const a=state.scene,team=a.trip.party,book=a.book
  const busy=performance.now()<crewBusy
  // 服务端状态变了，菜单和「选第二只」里引用的伙伴可能已经不在原来的分页里：对不上就收起。
  if(pick && (pick.kind==='swap'?!team.includes(pick.from)||team.length<2:team.includes(pick.from)||book[pick.from]===undefined))pick=null
  const shown=pick?'team':group
  // 放生了的伙伴还在伙伴册里（编号不动），但不在任何列表里出现。
  const box=book.map((m,i)=>i).filter(i=>!team.includes(i)&&!book[i].released)
  const locked=a.trip.locked||{}, rules=a.trip.releaseRules||{max:12}
  if(ask && ask.ids.some(n=>!book[n]||book[n].released))ask=null
  if(bulk && (shown!=='box'||pick)){bulk=null}
  if(bulk)for(const n of [...bulk])if(!box.includes(n)||locked[n])bulk.delete(n)
  const list=shown==='team'?team:box
  if(!list.includes(menu))menu=-1
  if(crewView>=0 && !book[crewView])crewView=-1
  // 记下焦点（键盘的 activeElement 或手柄的高亮框），重画后放回同一个控件上。
  const sheet=$('fieldSheet'), old=sheet.querySelector('.pad-focus[data-key]')||(sheet.contains(document.activeElement)?document.activeElement:null)
  const focusKey=crewFocus||old?.dataset?.key||''
  const usePad=crewPad||!!sheet.querySelector('.pad-focus')
  // 换了分页（含「换下谁」切到队伍）就从顶上看起；同一页重画保持滚动位置。
  const scroll=crewShown===shown?$('wildList')?.scrollTop||0:0
  crewShown=shown
  const gone=book.filter(m=>m.released).length
  $('sheetBody').innerHTML='<section id="crew"><header class="wallet"><h3>同行伙伴</h3><strong>收服 '+(book.length-1)+(gone?' · 放生 '+gone:'')+'</strong></header>'+
    '<div class="tripTabs"><button id="teamTab" data-key="teamTab">队伍 '+team.length+'/6</button><button id="boxTab" data-key="boxTab">电脑箱 '+box.length+
    '</button><button id="sortTeam" data-key="sortTeam">自动编队</button></div><div id="pickHint"></div><div id="wildList"></div><div id="profile"></div></section>'
  $(shown==='team'?'teamTab':'boxTab').classList.add('gold')
  $('teamTab').onclick=()=>{group='team';menu=-1;pick=null;bulk=ask=null;partyPage()}
  $('boxTab').onclick=()=>{group='box';menu=-1;pick=null;bulk=ask=null;partyPage()}
  $('sortTeam').onclick=()=>{group='team';bulk=ask=null;crewAct('auto')}
  $('sortTeam').disabled=busy||book.filter(m=>!m.released).length<2
  if(pick){
    $('pickHint').innerHTML='<p>'+(pick.kind==='swap'?'和<b>'+crewName(pick.from)+'</b>换位：选另一只伙伴':
      '队伍满了，让<b>'+crewName(pick.from)+'</b>换下谁？被换下的会回到电脑箱')+'</p><button id="cancelPick" data-key="cancelPick">取消</button>'
    $('cancelPick').onclick=()=>{
      crewFocus='mon'+pick.from
      if(pick.kind==='replace')group='box'
      menu=pick.from
      pick=null
      partyPage()
    }
  }
  if(ask){
    releasePage(a,busy)
    return crewFinish(a,book,busy,focusKey,usePad)
  }
  // 电脑箱的「批量放生」：点伙伴勾选，一次确认。
  if(shown==='box'&&!pick&&box.length){
    const free=box.filter(n=>!locked[n])
    if(bulk){
      $('pickHint').innerHTML='<p>选要放生的伙伴　已选 <b>'+bulk.size+'</b> / '+Math.min(rules.max||12,free.length)+'</p>'+
        '<button id="bulkGo" data-key="bulkGo" class="gold">放生所选</button><button id="bulkCancel" data-key="bulkCancel">取消</button>'
      $('bulkGo').disabled=busy||!bulk.size
      $('bulkGo').onclick=()=>askRelease([...bulk].sort((x,y)=>x-y))
      $('bulkCancel').onclick=()=>{bulk=null;crewFocus='bulkRelease';partyPage()}
    }else{
      $('pickHint').innerHTML='<button id="bulkRelease" data-key="bulkRelease" class="bulkRelease">批量放生</button>'
      $('bulkRelease').disabled=busy||!free.length
      $('bulkRelease').onclick=()=>{bulk=new Set();menu=-1;crewFocus='mon'+(free[0]??'');partyPage()}
    }
  }
  if(!list.length)$('wildList').innerHTML='<p class="emptyBox">队伍满员后，新伙伴会来到这里。</p>'
  list.forEach(n=>{
    const m=book[n], at=team.indexOf(n), btn=document.createElement('button')
    const chosen=!!bulk?.has(n)
    btn.className='monRow'+(menu===n||crewView===n?' viewed':'')+(pick?.from===n?' picking':'')+(chosen?' chosen':'')
    btn.dataset.key='mon'+n
    btn.dataset.mon=n
    if(bulk)btn.setAttribute('aria-pressed',chosen)
    const marks=(bulk?'<em class="tick">'+(locked[n]?'—':chosen?'✓':'')+'</em>':'')+
      (at===0?'<em class="fighter lead">随行</em>':'')+(at>=0&&at<3?'<em class="fighter">出战</em>':'')
    btn.innerHTML=imageTag(m.form,m.shiny)+'<span>'+marks+(m.shiny?'✦ ':'')+map.forms[m.form]+'　Lv.'+m.level+typeBadges(m.form)+
      '<small>'+(bulk&&locked[n]?locked[n]:(n===0?'初始伙伴':title(m.area))+' · '+index.skills[m.form])+'</small>'+
      '<progress value="'+(m.next?m.xp-m.floor:1)+'" max="'+(m.next?m.next-m.floor:1)+'"></progress></span>'+statRow(m)
    btn.disabled=busy||pick?.kind==='swap'&&pick.from===n||!!bulk&&!!locked[n]
    btn.onclick=()=>{
      if(bulk){
        if(chosen)bulk.delete(n)
        else if(bulk.size<(rules.max||12))bulk.add(n)
        else return toast('一次最多放生 '+(rules.max||12)+' 只')
        crewFocus='mon'+n
        return partyPage()
      }
      if(pick){
        const {kind,from}=pick
        crewFocus='mon'+from
        if(kind==='replace')group='team'
        return crewAct(kind,from,n)
      }
      menu=menu===n?-1:n
      crewFocus=menu===n?'menu0':'mon'+n
      partyPage()
    }
    const row=document.createElement('div')
    row.className='partyLine'
    row.append(btn)
    $('wildList').append(row)
    if(menu!==n)return
    // 小菜单就在这一行下面，手柄按下就能走进去。
    const items=at>=0?[
      ['view','招式'],
      ['swap','换位',team.length<2],
      ['lead',at===0?'随行中':'设为随行',at===0],
      ['box','寄存',team.length<=1],
      ['release','放生',team.length<=1||!!locked[n]],
    ]:[
      ['view','招式'],
      ['in',team.length>=6?'入队 · 换下谁':'入队'],
      ['release','放生',!!locked[n]],
    ]
    items.push(['close','取消'])
    const pop=document.createElement('div')
    pop.className='monMenu'
    items.forEach(([act,label,off],k)=>{
      const b=document.createElement('button')
      b.textContent=label
      b.dataset.act=act
      b.dataset.key=k?'act-'+act:'menu0'
      b.disabled=busy||!!off
      if(act==='box'&&off)b.title='队伍里至少要留一只'
      if(act==='release'&&off)b.title=locked[n]||'队伍里至少要留一只'
      b.onclick=()=>{
        if(act==='close'){menu=-1;crewFocus='mon'+n;return partyPage()}
        if(act==='view'){crewView=crewView===n?-1:n;menu=-1;crewFocus='mon'+n;return partyPage()}
        if(act==='swap'){pick={kind:'swap',from:n};menu=-1;crewFocus='mon'+team.find(x=>x!==n);return partyPage()}
        if(act==='in'&&team.length>=6){pick={kind:'replace',from:n};menu=-1;crewFocus='mon'+team[0];return partyPage()}
        if(act==='release')return askRelease([n])
        crewFocus='mon'+n
        // 寄存 / 入队后这只换到另一页去了，焦点落到同一页的邻居上。
        if(act==='box'||act==='in')crewFocus='mon'+(list[list.indexOf(n)+1]??list[list.indexOf(n)-1]??n)
        if(act==='lead')return crewAct('swap',n,team[0])
        if(act==='box')return crewAct('box',n)
        if(act==='in')return crewAct('in',n)
      }
      pop.append(b)
    })
    row.after(pop)
  })
  if(shown==='team'&&team.length>3&&!pick)$('wildList').insertAdjacentHTML('beforeend','<p class="emptyBox">对战时前三只出场。点一只伙伴，用「换位」调整顺序。</p>')
  $('wildList').scrollTop=scroll
  if(crewView>=0 && !pick){
    const at=team.indexOf(crewView)
    $('profile').innerHTML=memberInfo(crewView)+'<div class="crewKeys">'+(at>=0?'<button id="earlier" data-key="earlier">上移</button><button id="later" data-key="later">下移</button>':'')+
      '<button id="hideInfo" data-key="hideInfo">关闭</button></div>'
    if(at>=0){
      $('earlier').disabled=busy||at===0
      $('later').disabled=busy||at===team.length-1
      $('earlier').onclick=()=>{crewFocus='earlier';crewAct('up',crewView)}
      $('later').onclick=()=>{crewFocus='later';crewAct('down',crewView)}
    }
    $('hideInfo').onclick=()=>{crewFocus='mon'+crewView;crewView=-1;partyPage()}
  }
  crewFinish(a,book,busy,focusKey,usePad)
}
function crewFinish(a,book,busy,focusKey,usePad){
  $('crew').dataset.key=crewKey(a.trip,book)
  $('crew').dataset.busy=busy?'1':''
  fillIcons()
  const target=focusKey&&$('sheetBody').querySelector('[data-key="'+focusKey+'"]')
  if(target && !target.disabled){
    if(usePad)pad.mark(target)
    else target.focus({preventScroll:true})
    target.scrollIntoView({block:'nearest'})
    crewFocus=''
    crewPad=false
  }else if(busy && focusKey){
    // 等回包时按钮是灰的，焦点先记着，回包重画时再放回去。
    crewFocus=focusKey
    crewPad=usePad
  }else{
    crewFocus=''
    crewPad=false
  }
}
// Esc / 手柄 B 先一层层退：选第二只 → 菜单 → 详情，最后才关面板。
function crewBack(){
  if(!$('crew'))return false
  if(ask){$('askCancel').click();return true}
  if(pick){$('cancelPick').click();return true}
  if(bulk){$('bulkCancel').click();return true}
  if(menu>=0){crewFocus='mon'+menu;menu=-1;partyPage();return true}
  if(crewView>=0){$('hideInfo').click();return true}
  return false
}
function showCrew(){
  group='team'
  crewShown=''
  menu=crewView=-1
  pick=null
  bulk=ask=null
  partyPage()
}
function sheetAction(id,action,value){
  if($(id))$(id).onclick=()=>{ $('fieldSheet').close();send(action,value) }
}
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
function guide(tab='next'){
  const a=state.scene.trip,stats=a.stats
  $('sheetBody').innerHTML='<section id="guide"><header class="wallet"><h3>'+title(region)+'</h3><strong>'+a.sky+' · '+(a.low?'退潮':'涨潮')+
    '</strong></header><div class="tripTabs"><button id="nextPage">下一步</button><button id="localPage">附近</button><button id="friendsPage">同行</button><button id="memoryPage">纪念册</button></div><div id="guideBody"></div></section>'
  for(const page of ['next','local','friends','memory'])$(page+'Page').onclick=()=>guide(page)
  $(tab+'Page').classList.add('gold')
  $('guide').dataset.tab=tab
  $('guide').dataset.signature=guideKey(a)
  const body=$('guideBody')
  if(tab==='next'){
    const goal=state.scene.goal
    body.innerHTML='<section class="journalHint">'+(goal?
      '<h4>'+esc(goal.name)+'</h4><p>'+esc(journalHint(goal))+'</p>':
      '<p>暂时没有新的剧情线索，可以继续自由探索。</p>')+'</section>'
  }else if(tab==='local'){
    const p=state.players[seat].pos
    const entries=a.spots.filter(s=>!s.hidden).sort((l,r)=>Number(l.done)-Number(r.done))
    const trails=a.spots.filter(s=>s.hidden && s.stage>0)
    body.innerHTML='<div class="paths"></div><div id="discoveries"></div>'
    for(const n of a.roads){
      const [,name,z,to]=index.tracks[n]
      if(z!==region&&to!==region)continue
      const b=document.createElement('button')
      b.textContent=name+' → '+title(z===region?to:z)
      b.onclick=()=>{ $('fieldSheet').close();send('shortcut',n) }
      body.querySelector('.paths').append(b)
    }
    for(const s of entries){
      const b=document.createElement('button')
      b.dataset.site=s.id
      const d=Math.hypot(p[0]-s.x*24-12,p[1]-s.y*24-12)
      b.innerHTML='<i class="'+s.kind+'">'+(s.done?'✓':s.kind==='elite'?'？':tags[s.kind])+'</i><span>'+s.name+
        (s.level && s.kind!=='elite'?'<small>Lv.'+s.level+'</small>':'')+'</span><b>'+(d<43?'查看':Math.ceil(d/24)+' 步')+' ›</b>'
      b.onclick=()=>{ $('fieldSheet').close();send('site',s.id) }
      $('discoveries').append(b)
    }
    for(const s of trails){
      const b=document.createElement('button')
      b.dataset.site=s.id
      b.className='trail'
      b.innerHTML='<i class="elite">？</i><span>追踪中 · '+s.name+'<small>'+(s.trace||'就在这附近')+'</small></span><b>自己找 ›</b>'
      b.onclick=()=>{ $('fieldSheet').close();send('site',s.id) }
      $('discoveries').append(b)
    }
    if(!entries.length&&!trails.length)$('discoveries').innerHTML='<p>'+(region<index.zones.length?'这一带没看到明显的动静。留意地上的足迹。':'看看屋内的陈设，或出门继续探索。')+'</p>'
    body.insertAdjacentHTML('beforeend','<button id="searchPoint">四处找找有没有痕迹</button>')
    $('searchPoint').disabled=!a.spots.length
    sheetAction('searchPoint','search')
  }else if(tab==='friends'){
    const mark=a.marks[1-seat]
    body.innerHTML='<div class="friendCard"><strong id="peerName"></strong><small>'+title(state.players[1-seat].region)+
      (a.bot?' · AI 同行':' · 在线')+'</small></div><button class="gold" id="duel">发起劲敌对战</button>'+
      '<p>劲敌战 '+stats.duels+' 场　'+stats.wins+' 胜　'+stats.losses+' 负</p>'+
      (state.solo?'':'<div class="tripTabs"><button id="markHere">标记这里</button><button id="shareEvidence">分享线索</button></div>'+
        (mark?'<button id="goMark">好友标记 · '+title(mark[0])+' ('+mark[1]+', '+mark[2]+')</button>':''))+
      '<p>'+(a.clue||'')+'</p><p>'+(a.observer?'好友发现　'+a.observer:'')+'</p>'
    $('peerName').textContent=state.players[1-seat].name
    $('duel').disabled=(!state.solo&&a.bot)||!!a.invited
    sheetAction('duel','duel')
    sheetAction('markHere','mark')
    if($('shareEvidence'))$('shareEvidence').disabled=!a.clue
    sheetAction('shareEvidence','share')
    if($('goMark'))$('goMark').disabled=mark[0]!==region
  }else{
    body.innerHTML='<div class="tripPhoto"><canvas id="pairPhoto" width="320" height="174"></canvas><strong>出发那天 · 潮汐镇</strong></div>'+
      '<p>'+a.visited.filter(z=>z<index.zones.length).length+' / '+index.zones.length+' 区域　'+stats.battles+' 场战斗　'+stats.coops+' 次合作　'+stats.rescues+' 次救援</p>'+
      '<div class="medals">'+['浪花徽章','风铃徽章','枫叶徽章'].map(v=>'<span class="'+(a.badges.includes(v)?'won':'')+'">'+(a.badges.includes(v)?'◆ ':'◇ ')+v+'</span>').join('')+'</div>'+
      (a.keepsakes||[]).map(k=>'<div class="keepsake"><strong>'+esc(k.title)+'</strong><p>'+esc(k.text)+'</p></div>').join('')+
      '<div class="travelNotes">'+[a.first,a.evolution,...Object.values(a.story),...a.log.slice().reverse()].filter(Boolean).map(line=>'<p>'+line+'</p>').join('')+'</div>'+
      '<small>'+(state.saved?'自动存档 · 原设备可继续':'存档暂不可用')+'</small>'
    art.photo($('pairPhoto'),state.players,[0,0],false)
  }
}
function guideKey(a){
  return [JSON.stringify(state.scene.goal),a.sky,a.low,a.roads.length,a.bot,a.invited?.ticket,a.marks[1-seat],a.observer,(a.keepsakes||[]).length,a.spots.map(s=>s.id+Number(s.done)+(s.stage??'')).join()].join('|')
}
export function storyActive() {
  return !!$('storyDialogue') && !$('storyDialogue').hidden
}
function closeStory() {
  storyPoint=null
  storyLine=0
  const box=$('storyDialogue')
  if(box) box.hidden=true
  $('ui').classList.remove('story-talking')
}
function chooseStory(point, command) {
  closeStory()
  send(command==='dismiss'?'dismiss':'resolve',command==='dismiss'?undefined:[point.ticket,command])
}
function advanceStory() {
  if(!storyPoint || storyLine>=storyPoint.dialogue.length-1)return
  storyLine++
  paintStory()
}
function paintStory() {
  const box=$('storyDialogue'), point=storyPoint
  if(!box || !point)return
  const row=point.dialogue[storyLine], last=storyLine===point.dialogue.length-1
  const who=state.players.find(p=>p.name===row.speaker)
  box.innerHTML='<header class="storySpeaker"><canvas width="56" height="56" hidden></canvas><strong></strong><small></small></header>'+
    '<p class="storyText" aria-live="polite"></p><div class="storyChoices"></div>'
  const cv=box.querySelector('canvas')
  const residentLook={'乔叔':10,'海音':6,'麦子':11,'阿牧':12,'阿响':8,'小芒':9,'路过的旅人':9,'黑衣人':14}[row.speaker]
  if(who || residentLook!==undefined){cv.hidden=false;portrait(cv,who?who.look:residentLook,false)}
  else if(['电龙','水君','拉普拉斯'].includes(row.speaker)){
    const form={'电龙':'ampharos','水君':'suicune','拉普拉斯':'lapras'}[row.speaker]
    if(art.imgs[ids[form]+'Idle']){cv.hidden=false;portrait(cv,ids[form],true)}
  }
  box.querySelector('strong').textContent=row.speaker||point.title
  box.querySelector('small').textContent=(storyLine+1)+' / '+point.dialogue.length
  box.querySelector('p').textContent=row.text
  box.querySelector('p').onclick=last?null:advanceStory
  const choices=box.querySelector('.storyChoices')
  if(!last){
    const next=document.createElement('button')
    next.id='storyNext';next.className='gold';next.textContent='继续 ›';next.onclick=advanceStory
    choices.append(next)
  }else{
    for(const [cmd,label] of point.buttons){
      const button=document.createElement('button')
      button.textContent=label;button.dataset.resolve=cmd
      if(!choices.childElementCount)button.className='gold'
      button.onclick=()=>chooseStory(point,cmd)
      choices.append(button)
    }
    if(!choices.childElementCount){
      const button=document.createElement('button')
      button.className='gold';button.textContent='继续';button.onclick=()=>chooseStory(point,'dismiss')
      choices.append(button)
    }
  }
  const back=document.createElement('button')
  back.id='storyBack';back.className='storyBack';back.textContent='返回';back.onclick=()=>chooseStory(point,'dismiss')
  choices.append(back)
}
function updateStory(point) {
  const box=$('storyDialogue')
  if(!box)return
  if(!point?.dialogue?.length){if(storyPoint)closeStory();return}
  if(storyPoint?.ticket===point.ticket && JSON.stringify(storyPoint)===JSON.stringify(point))return
  if(storyPoint?.ticket!==point.ticket)storyLine=0
  storyPoint=point
  storyLine=Math.min(storyLine,point.dialogue.length-1)
  box.hidden=false
  $('ui').classList.add('story-talking')
  paintStory()
}
export function storyKey(key) {
  if(!storyActive())return false
  const box=$('storyDialogue'), buttons=[...box.querySelectorAll('button')]
  if(key==='escape')$('storyBack').click()
  else if(key==='enter'||key===' '||key==='e'){
    const current=box.contains(document.activeElement)?document.activeElement:null
    if($('storyNext'))$('storyNext').click()
    else if(current?.tagName==='BUTTON')current.click()
    else if(buttons.length===2)buttons[0].click()
    else buttons[0]?.focus()
  }else if(['arrowleft','arrowright','arrowup','arrowdown'].includes(key)){
    const current=buttons.indexOf(document.activeElement)
    const offset=key==='arrowleft'||key==='arrowup'?-1:1
    buttons[(current<0?0:(current+offset+buttons.length)%buttons.length)]?.focus()
  }
  return true
}

function tripUpdate(a){
  const sheet=$('fieldSheet'), point=a.point, v=a.invited
  if(sheet.open && $('crew') && $('crew').dataset.key!==crewKey(a,state.scene.book)){
    crewBusy=0
    partyPage()
  }
  if(sheet.open && $('guide') && $('guide').dataset.signature!==guideKey(a))guide($('guide').dataset.tab)
  updateStory(point)
  if(point?.dialogue){
    if(sheet.dataset.site){delete sheet.dataset.site;if(sheet.open)sheet.close()}
  }else if(point){
    const key=JSON.stringify(point)
    if(sheet.dataset.site!==key){
      sheet.dataset.site=key
      const kind=index.spots[point.id].kind
      const site=a.spots.find(s=>s.id===point.id)
      const buttons=point.buttons.map(([cmd,label])=>{
        const b=document.createElement('button')
        const grade=cmd==='coop'?site?.coopDifficulty:cmd==='fight'?site?.difficulty:null
        b.textContent=label+(DIFFICULTY_LABEL[grade]?' · '+DIFFICULTY_LABEL[grade]:'')
        if(grade)b.dataset.difficulty=grade
        b.dataset.resolve=cmd
        if(cmd==='help'||cmd==='fight')b.className='gold'
        b.onclick=()=>{delete sheet.dataset.site;sheet.close();send('resolve',[point.ticket,cmd])}
        return b
      })
      if(point.speech){
        const advice=point.text.split('\n').find(line=>line.startsWith('首发'))
        const terms=[advice,point.id==='afeng'?'':'馆主战无法撤退。落败会扣除一半金币。'].filter(Boolean).join('\n')
        const speech=terms?[...point.speech,['对战信息',terms]]:point.speech
        storyDialogue('point',point.title,speech,point.form,buttons,{optional:true})
      }else if(kind==='story'||kind==='hook'){
        storyDialogue('point',point.title,point.text,point.form,buttons)
      }else{
        $('sheetBody').innerHTML='<section id="point"><small>'+tags[index.spots[point.id].kind]+'　·　'+title(region)+'</small>'+
          (point.form?imageTag(point.form):'')+'<h3>'+point.title+'</h3>'+
          (point.level?'<strong>'+map.forms[point.form]+'　Lv.'+point.level+'</strong>':'')+
          '<p style="white-space:pre-line">'+esc(point.text)+'</p>'+
          (index.spots[point.id].kind==='gym' && point.id!=='afeng' && point.buttons.some(([cmd])=>cmd==='fight'||cmd==='coop')?'<p class="gymMatchRule">馆主战无法撤退。落败会扣除一半金币。</p>':'')+
          '<div class="pointButtons"></div></section>'
        $('point').lastChild.append(...buttons)
        fillIcons()
        if(!sheet.open)sheet.showModal()
      }
      beep(570,.14)
    }
  }else if(sheet.dataset.site){
    delete sheet.dataset.site
    if(sheet.open && $('point'))sheet.close()
  }
  const bar=$('requestBar')
  bar.hidden=!v
  if(v){
    const incoming=v.host!==seat
    $('acceptTrip').hidden=!incoming
    $('declineTrip').textContent=incoming?'婉拒':'取消'
    $('requestText').textContent=(incoming?'邀请 · ':'等待回应 · ')+v.name+' '+v.left+'s'
    $('acceptTrip').onclick=()=>send('reply',[v.ticket,true])
    $('declineTrip').onclick=()=>send('reply',[v.ticket,false])
  }
}

// 手柄和键盘的收线按键与触屏按钮共用同一入口。
export function reelActive() { return fishing.active() }
export function reelTap(key) { fishing.tap(key) }
