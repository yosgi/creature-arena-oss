// 野外画面（world.js）：地形块缓存、水面动画、树石和建筑精灵、道馆观众、室内房间图、位置插值、随行伙伴、
// 投球特效、光照，以及同屏双人的镜头。只管画，不碰界面 DOM（按钮、对话框、提示、音效）；交互和界面在 field.js。
// 区域、地图、镜头这些 field.js 也要读的状态归这里（export let，field.js 只读），改动都走下面几个小函数。
// 画面要用到的交互状态（目标、动作描边、开着的门、HUD 留白）归 field.js，由它用 bindField 交过来，这里不 import field.js。
// 每片区域的数据是一个 Region（makeRegion / show），按区域下标缓存，能同时留几片；只画画面的部分第一次画到才建。
// 多镜头：每帧先 frame(t, 各座位状态) 推进一次插值、随行、尘土落叶、特效和粒子，再对每个镜头 drawView 只读地画；
// 单座位的 draw(c,s,me,w,h,t) 就是这两步各调一次。
import * as life from './life.js'
import * as north from './north.js'
import {drawEmote} from './emotes.js'
import {createFx,buildingLights} from './fx.js'
import * as actions from './actions.js'
import {roadworks} from './roadworks.js'
// 场景技能的障碍画在 skills.js。
import * as skills from './skills.js'
import * as swimmers from './swimmers.js'
import * as school from './school.js'
import * as bay from './bay.js'
import * as mounts from './mounts.js'
// 赤岩谷的旧村子（房子、村民、傍晚和散去的过程）。
import * as valley from './valley.js'
import {watchCast,speakerMarks} from './talk.js'
// 重做过的道馆：外观、房间、机关和馆主（gyms.js）。
import * as gyms from './gyms.js'
import {hop as speakerHop} from './speakers.js'
// 路牌和队友箭头（signs.js）。
import {fieldSigns,edgeArrow} from './signs.js'
import {scenery as fixtures,followFox,heel,asideCamera,asidePartner,asideMist} from './fog_art.js'
// 每片野外自己的地标、地上花纹、住在那儿的伙伴和坐下的人（map_detail.js）。
import * as detail from './map_detail.js'
import {interior,windowPanes,workshop,decorations,sign,details,station,signal,elderTree,clocktower,cityFacade,gymSign,gymStands,gymPracticeAreas} from './places.js'
// 天气：雨雪、雷电、彩虹、云影、飞虫、窗外（weather.js）。
import * as weather from './weather.js'
// 枫桥镇和枫树林：小火车、街景、人群（town.js），镇上的屋子（town_rooms.js）。
import * as town from './town.js'
import {TALL,setMinutes} from './town_art.js'
import {townRoom,drawTownRoom} from './town_rooms.js'
// 地形像素管线（terrain.js：色阶底图 + 47 块自动拼接 + 水面动画图集）和树、石精灵（flora.js）。
import {buildModel,renderChunk,shimmerAtlas,foamAtlas,drawsBoulder,hash3,L as LAYER,FULL,VARIANTS,SHIMMER_FRAMES,FOAM_FRAMES} from './terrain.js'
import {treeSprite,pineSprite,rockSprite} from './flora.js'
// 粒子、光照、雨、脚步尘土、走路的轻跳。画质按设备自动选，掉帧时自动降到 low。
export const fx=createFx({seed:1})
let stepAt=[0,0]
// field.js 也要读的状态（只读；要改走 initWorld / requestRegion / enterRegion / resetWorld / setMarker / addEffect）。
// region / map / indoor / width / height / model 是当前座位所在那片（cur，见下面的 Region）的镜像。
// view 是最后画的那个镜头（单座位页面就是自己的）；views[座位] / viewOf(座位) 是每个座位最近一次的镜头。
export let index, map, art, tile, width, height, model=null, region=-1, requested=-1, indoor, view, marker, effects = []
export const ids = {}, views = {}
export const viewOf = me => views[me] || null
// frames：插值后的位置，玩家按 'p'+座位、野生按 id，各镜头共用；companions：随行伙伴 'f'+座位 / 'escort'+座位。
const frames = new Map(), companions = new Map()
let lastTime
// 本帧（frame 设好，drawView 只读）：帧号、dt、各座位插值后的位置和所在区域、现画地形 / 精灵的预算。
let frameNo=0, dt=0, placed=[], placedIn=[], eyes=[], built=0, frameStart=0
// field.js 的钩子：target() 当前野生目标、focus() 自己座位的动作目标、gateShown(i) 门是否开放、edgeRoom(view) 队友箭头的留白。
// field.js 绑定前（或单独引入本模块时）用的默认值：没有选中目标、没有动作轮廓、路牌都显示、不留边。
let hooks={target:()=>null,focus:()=>({primary:null,pick:null,wild:null}),gateShown:()=>true,
  edgeRoom:v=>({safe:[v.x,v.y,v.x+v.w,v.y+v.h],avoid:[]})}
export function bindField(h) { hooks=h }
// 每片野外的外观由服务端按区域属性下发（index.looks），不再按区域下标写死。
export const look = z => index?.looks?.[z] || {}
export const landOf = z => look(z).land || '#9cc76e'
const clamp = (x, a, b) => Math.max(a, Math.min(b, x))
// 同屏双人的镜头。couch.js 每帧给出两人的位置（同一份插值），上层画面只画自己那一半。
let couch = null
export let couchPos = null
export function couchCamera(c) { couch = c }
export let couchAct=''
export function couchPrompt(text) { couchAct=text }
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
export function initWorld(data, tools) {
  art = tools
  index = map = data.field
  life.configure(index)
  town.configure(index)
  tile = map.tile
  for (const key of Object.keys(map.forms)) ids[key] = 'wild_' + key
  data.partners.forEach((p,i) => ids[p.id] = i)
  ids.marill = 'marill'
}

// 一片区域（Region）：地图、室内与否、宽高、地形模型进区域时就建好（field.js 的逻辑和小地图要读，不画也要有）；
// 地形块、树石和建筑精灵、水面动画、室内房间图、道馆观众、灯光只有画面用，第一次画这片时才建（show），
// 不画画面的页面不付这笔钱。按区域下标缓存，按最近用到的顺序排，淘汰规则见 trim。
// 多座位（主机一页画两个人）时各座位进好的那片记在 seatRegion，进场淡入记在 arrivals；单座位页面只用 cur / arrivalAt。
const regions=new Map(), seatRegion=new Map(), arrivals=new Map()
let cur=null
function makeRegion(z,data) {
  const m={...index,...data}, indoor=!!m.item
  return {z,data,map:m,indoor,width:m.rows[0].length*tile,height:m.rows.length*tile,
    model:indoor?null:buildModel(m.rows,look(z),look(z).seed??z),shown:false,seen:-1}
}
// 在用的区域：当前座位那片、某个座位进好的那片、本帧有镜头画的那片。空闲时的预烘焙和预取只给在用的区域做：
// 不用就停，回来从停下的地方接着做（warm 每帧检查一次）。
const live=R=>R===cur || R.seen===frameNo || [...seatRegion.values()].includes(R)
// 缓存上限：在用的一片都不丢，不在用的只留最近用过的一片（进出门回到大区不用重画）。一片室外约 10–15 MB（评审 N3）。
function trim() {
  let spare=0
  for(const [k,R] of [...regions].reverse()) if(!live(R) && spare++) regions.delete(k)
}
// 各片画过没有、建了多少地形块和精灵（同屏座位页应该一块都没建），调试和测试用。
export const regionStats=()=>[...regions.values()].map(R=>({z:R.z,shown:R.shown,chunks:R.chunks?.size||0,props:R.props?.size||0}))
// 这个座位能画这片吗：单座位页面要等 enterRegion 换好 cur（换区域等数据的那几帧先铺底色），多座位看 seatRegion。
const ready=(R,me)=>!!R && (R===cur || seatRegion.get(me)===R)
// 第一次画这片：建好只给画面用的数据，开始空闲预烘焙。
function show(R) {
  const {z,map,indoor,model}=R
  R.shown=true
  R.chunks=new Map(); R.partial=new Map(); R.props=new Map(); R.asked=new Map()
  R.waterFx=null; R.foamAt=0; R.water=false; R.baking=false; R.idleQueued=false; R.view=null; R.shaken=new Set()
  loadGymScenery(R,index.regionIds?.[z],map.gym,map.rows)
  R.roomImage=gyms.interior(art,index.regionIds?.[z],map,R) || (indoor?townRoom(art,index.regionIds?.[z],map)||interior(art,z-index.zones.length,map.furniture,index.regionIds?.[z],map.rows,map.gym):null)
  // 树 / 石头精灵（各 4 种）也在空闲时一张张先做好，淡入结束后不会再一棵棵冒出来。
  R.kinds=model?['T','R'].flatMap(k=>[0,1,2,3].map(n=>[k,n])):[]
  if(R.gym) R.lights=gyms.lights(map)
  else if(map.gym) {
    const {entry,checkpoints,stage}=map.gym
    R.lights=[[[5,entry-1],90],[stage,116],...checkpoints.map(p=>[p,84])]
      .map(([[x,y],r])=>({x:x*tile+12,y:y*tile+4,r,color:'#fff1bb'}))
  } else {
    R.lights=map.plan?[]:indoor?[{x:132,y:49,r:60,color:'#ffe67c'}]:[...buildingLights(map.buildings,tile),...detail.lights(look(z))]
    if(!indoor) detail.prepare(look(z),bakery())
    const live=indoor?[]:detail.forms(index.regionIds?.[z])
    if(live.length) art.loadWild(live).catch(()=>{})
  }
}
function warm(R) {
  if(!R.model) return
  // 水面动画图集放到空闲时生成，进区域那一帧只画地形；图集好了动画层才出现。
  if(!R.water && R.foamAt<47) {
    R.water=true
    if(R.waterFx) idleWork(()=>foamStep(R))
    else idle(()=>{ if(!live(R)) return R.water=false; buildWaterFx(R) })
  }
  if(!R.baking && R.kinds.length) {
    R.baking=true
    const next=()=>{ if(!live(R) || !R.kinds.length) return R.baking=false; const [k,n]=R.kinds.shift(); prop(R,k,n); idleWork(next) }
    idleWork(next)
  }
}

// Small cached pieces keep the continuous world within phone canvas limits.
// 静态地形按 8×8 格一块预渲染成离屏画布：进区域时先画看得见的几块，其余在空闲时（requestIdleCallback）
// 由近到远补齐，整片 64×48 格一共 48 块，跟着这片区域缓存（R.chunks）。每帧只画水面闪光和浪花两层动画。
const side = 8
// 每块的耗时量的是这台设备，所有区域共用。
let chunkCost=1.5
// 一块分四次（每次 4×4 格）画完：慢手机上画一整块要二三十毫秒，拆开后每帧只花几毫秒。
// partial 里是画到一半的块；chunkStep 每次画一小片，画完才放进 chunks（之前那块先铺底色）。
function chunkStep(R,cx,cy) {
  const {chunks,partial,model}=R, key = cx+','+cy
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
  return finishChunk(R,cx,cy,p.canvas)
}
function finishChunk(R,cx,cy,ground) {
  const {map}=R
  const {bake,rnd} = art
  // 各区域的地面小物件（蘑菇、落叶、麦穗、贝壳、睡莲……）照旧画在地形上面。
  const canvas=bake(side*tile,side*tile,c=>{
    c.drawImage(ground,0,0)
    for (let j=0;j<side;j++) for (let i=0;i<side;i++) {
      const x = cx*side+i, y = cy*side+j, kind = map.rows[y]?.[x]
      if (kind===undefined) continue
      const seed = y*170+x
      details(art,look(R.z),kind,i*tile,j*tile,n => rnd(seed*137+n))
      detail.ground(art,look(R.z),map.rows,x,y,i*tile,j*tile,n => rnd(seed*137+n))
    }
    if(index.regionIds?.[R.z]==='north_wind')north.ground(art,c,cx*side*tile,cy*side*tile,side*tile)
  })
  R.chunks.set(cx+','+cy,canvas)
  return canvas
}
// 有后台线程就让它算地形（terrain_worker.js），主线程只贴图；Mac 应用没有 requestIdleCallback，
// 在主线程上算会让进区域后的头几秒一卡一卡。起不来或出错就退回上面的 chunkStep。
let baker, bakeId=0
function bakery() {
  if(baker!==undefined) return baker
  baker=null
  if(typeof Worker==='undefined') return baker
  try {
    baker=new Worker(new URL('./terrain_worker.js',import.meta.url),{type:'module'})
    baker.onmessage=({data:{prop,id,x,y,data,w,h,ax,ay}})=>{
      if(prop) return detail.baked(prop,{data,w,h,ax,ay})
      const R=[...regions.values()].find(R=>R.bakeId===id), key=x/side+','+y/side
      if(!R?.asked.delete(key) || R.chunks.has(key)) return
      finishChunk(R,x/side,y/side,art.bake(w,h,c=>c.putImageData(new ImageData(data,w,h),0,0)))
    }
    baker.onerror=e=>quitBakery(e.message)
  } catch { baker=null }
  return baker
}
function quitBakery(why) {
  console.warn('Terrain worker unavailable',why)
  baker?.terminate()
  baker=null
  detail.forget()
  for(const R of regions.values()) R.asked?.clear()
}
function askChunk(R,i,j) {
  const key=i+','+j, at=R.asked.get(key)
  // 线程没报错但迟迟不回：不再等它，剩下的回主线程画，别让地面一直缺着。
  if(at) { if(performance.now()-at>5000) quitBakery('no answer'); return }
  R.asked.set(key,performance.now())
  baker.postMessage({id:R.bakeId??=++bakeId,rows:R.map.rows,look:look(R.z),seed:look(R.z).seed??R.z,x:i*side,y:j*side,side})
}
const idle=fn=>typeof requestIdleCallback==='function' ? requestIdleCallback(fn,{timeout:800}) : setTimeout(fn,40)
// 一小段空闲活儿（一片浪花图集、一张精灵）：这次空闲剩的时间不够就等下一次，最多让 8 次，
// 免得超时被强行塞进忙碌的一帧里。
const idleWork=(fn,tries=0)=>typeof requestIdleCallback==='function'
  ? requestIdleCallback(d=>d.timeRemaining()>=8 || tries>=8 ? fn() : idleWork(fn,tries+1),{timeout:400})
  : setTimeout(fn,40)
// 空闲时补齐还没画的块，离这片镜头（R.view）近的先画；本帧剩余时间不够画一块就留到下次。
function prefetch(R) {
  const {model,chunks}=R
  if(R.idleQueued || !model || chunks.size>=Math.ceil(model.W/side)*Math.ceil(model.H/side)) return
  // 后台线程一次只排两块，镜头移动时看得见的块不用排在远处的后面。
  if(bakery() && R.asked.size>=2) return
  R.idleQueued=!baker
  const run=deadline=>{
    R.idleQueued=false
    if(!live(R)) return
    const view=R.view, cx=view?(view.x+view.w/2)/(side*tile):0, cy=view?(view.y+view.h/2)/(side*tile):0
    const todo=[]
    for(let j=0;j<Math.ceil(model.H/side);j++) for(let i=0;i<Math.ceil(model.W/side);i++)
      if(!chunks.has(i+','+j)) todo.push([Math.hypot(i+.5-cx,j+.5-cy),i,j])
    todo.sort((a,b)=>a[0]-b[0])
    if(baker) return todo.filter(([,i,j])=>!R.asked.has(i+','+j)).slice(0,2).forEach(([,i,j])=>askChunk(R,i,j))
    let done=0
    for(const [,i,j] of todo){
      // 按小片画：剩余时间够一片就画一片，画不完的块下次接着画。
      let img=null
      while(!img && (deadline.timeRemaining()>=chunkCost+1 || (deadline.fake && !done))) { img=chunkStep(R,i,j); done++ }
      if(!img) break
    }
    prefetch(R)
  }
  if(baker) return run()
  if(typeof requestIdleCallback==='function') requestIdleCallback(run,{timeout:1500})
  // iOS Safari 没有 requestIdleCallback：每 20ms 给一段 6ms 的预算，模拟空闲回调（每次至少画一块）。
  else setTimeout(()=>{const t0=performance.now();run({timeRemaining:()=>Math.max(0,6-(performance.now()-t0)),fake:true})},20)
}
// 水面动画图集（闪光 8 帧 × 4 变体、浪花 47 种岸形 × 6 帧），每区域生成一次。
// 浪花图集分片生成：每次空闲回调做 8 种岸形，拼到同一张画布上（还没做到的岸形暂时没有浪花），
// 免得一次做完 47 种在慢手机上卡住一帧。做到哪一片记在 R.foamAt，离开这片就停，回来接着做。
function buildWaterFx(R) {
  const toCanvas=({data,w,h})=>art.bake(w,h,c=>c.putImageData(new ImageData(data,w,h),0,0))
  R.waterFx={shimmer:toCanvas(shimmerAtlas(R.model)),foam:art.bake(47*tile,FOAM_FRAMES*tile,()=>{})}
  idleWork(()=>foamStep(R))
}
function foamStep(R) {
  if(!live(R)) return R.water=false
  const from=R.foamAt, part=foamAtlas(R.model,from,Math.min(47,from+8))
  R.waterFx.foam.getContext('2d').putImageData(new ImageData(part.data,part.w,part.h),from*tile,0)
  R.foamAt=from+8
  if(R.foamAt<47) idleWork(()=>foamStep(R))
  else R.water=false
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
  gym_deepwood:'hall',gym_sandstone:'temple',
  city_gym:'clock',gym_gorge:'dojo',city_hall:'hall',city_exchange:'temple',
  city_market:'bakery',city_arcade:'photo_studio',city_row:'clock',
  red:'bakery',blue:'herbalist',clocktower:'clock'
}

// 牧场的三间小屋都是茅草房，屋顶染上各自的颜色（Safari 旧版没有 canvas filter，所以用叠色）。
const thatch={wool_shed:'#8a5fb8',dog_house:'#b8562e',cheese_house:'#e8b21e'}
function dyed(sheet,bounds,w,h,color) {
  return art.bake(w*2,h*2,g=>{
    g.imageSmoothingEnabled=true;g.imageSmoothingQuality='high'
    g.drawImage(sheet,...bounds,0,0,w*2,h*2)
    const fade=g.createLinearGradient(0,h*.9,0,h*1.35)
    fade.addColorStop(0,color+'70');fade.addColorStop(1,color+'00')
    g.globalCompositeOperation='source-atop';g.fillStyle=fade;g.fillRect(0,0,w*2,h*2)
  })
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
    if(room==='herder_hut'||thatch[room])name='herbalist'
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
  c.drawImage(thatch[room]?dyed(sheet,bounds,width,height,thatch[room]):sheet,...(thatch[room]?[0,0,width*2,height*2]:bounds),offset-width/2,4-height,width,height)
  c.restore()
  return true
}

function prop(R,kind,n) {
  const {z,props}=R, key = kind+'-'+z+'-'+n
  if (props.has(key)) return props.get(key)
  const {rect,oval,bake,tree,house,tower,line,streetLight} = art
  const img = bake(288,280,c => {
    c.scale(2,2)
    c.translate(72,128)
    if(gyms.facade(art,c,kind)) return
    if(north.house(art,c,kind))return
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
    const pal=R.model?.pal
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
let arrivalAt=0
const GYM_SPECTATORS={
  'room.sandstone_gym':['sandshrew','diglett','geodude','graveler','onix'],
  'room.deepwood_gym':['gloom','venonat','zubat','ekans','bellsprout'],
  'room.fog_gym':['krabby','shellder','marill','seel','slowpoke'],
  'room.gorge_gym':['voltorb','magnemite','pikachu','electabuzz','abra'],
}
// These figures are scenery only. They never enter the target or collision lists.
// 观众和练习场记在这片区域上（R.gymAudience / R.gymPractice）。
function loadGymScenery(R,id,gym,rows) {
  const forms=gym && GYM_SPECTATORS[id]
  const gymAudience=R.gymAudience=[]
  R.gymPractice=[]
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
  R.gymPractice=gymPracticeAreas(id,rows,gym).map((court,i)=>({
    ...court,first:forms[i%forms.length],second:forms[(i+2)%forms.length],
    trainer:(i+stageCol)%8,phase:i*.63+stageRow*.1,
  }))
}
// 区域地图（region-z.json），最多缓存 4 片。
export function loadArea(z) {
  // 命中时挪到最后，按最近使用淘汰：常回的大区（如潮汐镇）不会因为先取过就先被丢掉。
  const hit=cache.get(z)
  if (hit) { cache.delete(z); cache.set(z,hit) }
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
// 换区域、回大厅时丢掉上一片的镜头、插值、随行和特效。
function forget() {
  view=marker=null
  marks.clear()
  for(const k of Object.keys(views)) delete views[k]
  frames.clear()
  companions.clear()
  effects=[]
}
// 不给 seat：单座位页面（和以前一样，全部丢掉）。给 seat：多座位里只有这个座位换区域，只丢它自己的。
export function requestRegion(z,seat) {
  if(seat!=null) {
    seatRegion.delete(seat)
    delete views[seat]
    marks.delete(seat)
    frames.delete('p'+seat); companions.delete('f'+seat); companions.delete('escort'+seat)
    effects=effects.filter(f=>f.seat!==seat)
    return
  }
  requested=z
  forget()
}
// 回大厅：没有当前区域，各片的画面缓存也一起放掉（下次进区域重建，和以前一样）。
export function resetWorld() {
  region=-1
  cur=null
  regions.clear()
  seatRegion.clear()
  arrivals.clear()
  requestRegion(-1)
}
// 同屏主机画面（couch.html 的 core.js）：座位页（iframe）不画野外，下面几样画面上的事照常记在本页，
// 同时经 forward 交给主机按座位画（主机用自己的时钟重新盖时间）。fn 返回假（没有主机）就只记本页，和以前一样。
let fwd=null
export function forward(fn) { fwd=fn }
// 点地图走路时脚下的落点圈。给 seat（主机）：记成这个座位的，只在它的镜头、z 那片里画。
const marks=new Map()
export function setMarker(m,seat,z) {
  if(seat!=null) return marks.set(seat,[m[0],m[1],m[2],z])
  marker=m
  fwd?.('marker',m)
}
// 传送（同区也算）淡入一下；给 seat 时只淡入这个座位的镜头。
export function markArrival(seat) {
  if(seat!=null) arrivals.set(seat,performance.now()/1000)
  else { arrivalAt=performance.now()/1000; fwd?.('arrival') }
}
// 投球动画：seat 是投球的座位，event 是服务端的投球记录。给 z（投球那片区域）时只在看这片的镜头里画，不给就都画。
// 剧情地点和跟着人的小家伙要用的伙伴精灵（座位页和同屏主机页载图时共用）。
export function storyForms(trip) {
  const out=[]
  for(const s of trip?.spots||[]) {
    if(s.form)out.push(s.form)
    if(s.pet)out.push(s.pet)
    if(s.young)out.push('koffing')
  }
  for(const e of trip?.escorts||[]) if(e && e[0][0]!=='@')out.push(e[0])
  return out
}
export function addEffect(seat,event,z) {
  effects.push({seat,event,start:performance.now()/1000,z})
  fwd?.('effect',seat,event)
}
// 座位页由主机画野外时，主机每帧交来这个座位的镜头（z 是镜头所在区域）和插值后的位置：
// field.js 的点地图、小地图视野框、couchInfo 照旧读 view / couchPos。本页不跑 frame，投球特效的寿命在这里推进。
export function hostView(v,pos,z) {
  view=v && z===region ? v : null
  couchPos=pos || null
  const t=performance.now()/1000
  if(effects.some(f=>t-f.start>=2)) effects=effects.filter(f=>t-f.start<2)
}
// 区域数据到了：换成这片的 Region（缓存里有同一份数据的就沿用，地形块和精灵都还在）。
// 不给 seat：单座位页面，当前座位那几个 export 跟着指过去。给 seat：多座位，只记成这个座位进好的那片。
// 只给画面用的数据等第一次画这片时再建（show）。
export function enterRegion(z,data,seat) {
  const old=regions.get(z)
  let R=old
  if(R?.data!==data) R=makeRegion(z,data)
  // 最近进的排在最后；同一片换了新数据，指着旧那份的座位也换过去。
  regions.delete(z)
  regions.set(z,R)
  for(const [k,S] of seatRegion) if(old && S===old) seatRegion.set(k,R)
  // 本页座位所在的那片被别的座位换了新数据：本页也跟过去，否则 cur 指着已不在缓存里的旧对象，画面一直空着（评审 B2）。
  if(old && old!==R && cur===old) {
    cur=R
    map=R.map; indoor=R.indoor; width=R.width; height=R.height; model=R.model
  }
  if(seat!=null) {
    seatRegion.set(seat,R)
    trim()
    arrivals.set(seat,performance.now()/1000)
    return
  }
  cur=R
  region=z; map=R.map; indoor=R.indoor; width=R.width; height=R.height; model=R.model
  trim()
  fx.clear()
  arrivalAt=performance.now()/1000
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
// co：同屏信息（多镜头的 cam，或两层 iframe 的 couch）；cam 给了 focus 时自己座位的也从 cam 取（主机页没有 field.js）。
function drawFocus(c,s,me,pos,t,R,co,target) {
  // 给了 cam（多镜头）就只认 cam 里的，不给 focus 当作没有；不借本页座位的（评审 N4）。
  const own=co && co!==couch ? co.focus?.[me]||{} : hooks.focus()
  for(const [k,f] of focusPlan(s,me,own,co?.focus)) drawFocusFor(c,s,k,pos,t,f,R,target)
}
function drawFocusFor(c,s,me,pos,t,{primary,pick,wild,difficulty},R,target) {
  const spec=actions.focusFor(primary,pick,difficulty)
  // 已经坐下了：按钮是「起身」，不用再圈出座位。
  if(!spec || !art.drawOn || spec.shape==='ring' && s.scene.rest?.[me]) return
  const col=spec.color, alpha=actions.pulse(t)
  const trace=(box,paint)=>actions.traceOutline(c,art.drawOn,box,col,paint,alpha)
  const ring=(x,y,w,h)=>actions.focusRing(c,x,y,w,h,col,alpha)
  if(spec.shape==='wild') {
    const m=wild==null ? null : wild===target?.[0] ? target : s.scene.wild.find(q=>q[0]===wild), pt=m && frames.get(m[0])
    if(!pt) return
    const [id,key,,,face,walk,,,down,,,,,size,shiny]=m, [u,v]=pt
    if(m[19] && !down) return ring(u,v+3,19,7)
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
    if(p.ride) return ring(a,b+(mounts.onLand(p)?3:5),mounts.onLand(p)?33:38,mounts.onLand(p)?11:13)
    // 和场景里画同伴用同一张换装后的图（评审 C4）：戴帽子、头盔时轮廓跟着高出一截（框上沿多留 16 像素）。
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
// 随行的多半是伙伴（形态名）；'@12' 这种写法是人，数字是外观号（牧场的阿牧）。
const escortLook=key=>key[0]==='@'?Number(key.slice(1)):null
const escortDrawn=e=>!!e && (escortLook(e[0])!==null || !!ids[e[0]])
function trailCompanion(R,key,x,y,face,side,dt,scene) {
  const {map,indoor}=R
  const walkable=(a,b)=>{
    const u=Math.floor(a/tile), v=Math.floor(b/tile)
    return '.,=+'.includes(map.rows[v]?.[u] || '#') && !north.shut(scene.trip,u,v) &&
      !(scene.obstacles||[]).some(o=>!o.open && o.x===u && o.y===v) && !valley.blocked(map,scene.trip,u,v)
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

// 单座位：推进一帧，再画自己这个座位的镜头（两层 iframe 的同屏也走这里，镜头和裁切看 couchCamera）。
export function draw(c,s,me,w,h,t) {
  frame(t,[{s,me}])
  drawView(c,s,me,w,h,t)
}
// 每帧一次，不管画几个镜头：推进插值、随行伙伴、脚步尘土、摇树落叶、投球特效的寿命和粒子；drawView 只读这些。
// list = [{s, me}, ...]：各座位最新的状态（服务端按座位裁剪，比如野生只发那个座位附近的）。
// 同一个东西（玩家按座位、野生按 id）出现在几份状态里时，以 list 里排在后面的那份为准——调用方把最新收到的状态放最后。
// 没有一个座位的区域进好（都在换区域等数据）就什么都不推进，和以前单座位时一样。
// 电脑睡了一觉或应用被挂起：这段时间不算后台线程没回应，重新计时。
let frameAt=0
function wakeBakery() {
  const now=performance.now()
  if(now-frameAt>1000) for(const R of regions.values()) for(const key of R.asked?.keys()||[]) R.asked.set(key,now)
  frameAt=now
}
export function frame(t,list) {
  wakeBakery()
  const used=new Set()
  for(const {s,me} of list) {
    const R=regions.get(s.players[me].region)
    if(ready(R,me)) used.add(R)
  }
  if(!used.size) return
  frameNo++
  for(const R of used) {
    R.seen=frameNo
    regions.delete(R.z); regions.set(R.z,R)
    if(!R.shown) show(R)
    warm(R)
  }
  trim()
  dt=Math.min(.1,Math.max(0,t-(lastTime || t)))
  const blend=1-Math.exp(-Math.min(.2,t-(lastTime || t-.03))*19)
  lastTime=t
  // 玩家：每个座位取最后一份带它的状态；骑拉普拉斯过湖时按那份状态的进度算位置。
  // 城外雾林走散时，每份状态里的同伴都是遮住的（apart，没有位置）：有他自己那份就用他自己的，遮住的不顶掉它。
  const who=[]
  for(const {s} of list) town.sync(s.scene.trip,t)
  for(const {s} of list) s.players.forEach((p,i)=>{ if(p && !(p.apart && who[i] && !who[i].p.apart)) who[i]={p,s} })
  placed=who.map(({p,s},i)=>{
    const ride=s.scene.trip?.lakeRides?.[i]
    const at=ride?[ride[0]+(ride[2]-ride[0])*ride[4],ride[1]+(ride[3]-ride[1])*ride[4]]:p.pos
    // 坐在枫桥镇小火车上：位置按时刻表算，不等服务端一格一格地报。
    const seat=town.rider(s.scene.trip,i,t)
    if(seat) { const q=[seat[0],seat[1]]; frames.set('p'+i,q); return q }
    return smooth('p'+i,...at,blend)
  })
  placedIn=who.map(({p})=>p.region)
  // 镜头看着哪里：平时就是人的位置；赤岩谷的村子散去时，镜头自己走（valley.eye）。合屏、分屏都按它定中心。
  eyes=who.map(({p,s},i)=>valley.eye(regions.get(p.region)?.map,(list.find(q=>q.me===i)?.s||s).scene.trip,placed[i],t))
  couchPos=eyes.map(p=>[...p])
  // 野生：所有状态里的都插值（不只镜头里的），哪个镜头看见都在同一个位置。
  const wild=new Map()
  for(const {s} of list) for(const m of s.scene.wild) wild.set(m[0],m)
  for(const [id,m] of wild) smooth(id,m[2],m[3],blend)
  if (frames.size>90) for (const id of frames.keys()) if (typeof id==='number' && !wild.has(id)) frames.delete(id)
  mounts.step(t,dt,who,placed,index,z=>regions.get(z)?.map?.rows)
  // 随行伙伴和脚步尘土：只算在画的区域里的玩家；场景（障碍、同行的小家伙）取和他同区域的座位的状态。
  who.forEach(({p,s},i)=>{
    const R=regions.get(p.region)
    if(!used.has(R)) { companions.delete('f'+i); companions.delete('escort'+i); return }
    const scene=(list.findLast(q=>q.s.players[q.me].region===p.region)?.s || s).scene
    const [a,b]=placed[i]
    // 骑着的时候随行伙伴收起来，同行的人留在岸上等。
    if(mounts.leftBehind(i,p,companions)) return
    const lure=scene.trip?.school?.lure, led=lure?.[0]===i && school.lure(companions.get('f'+i),lure,placed[i],dt)
    if(led) companions.set('f'+i,led)
    else trailCompanion(R,'f'+i,a,b,p.face,i?18:-18,dt,scene)
    // 同行的栗子：跟在带它的人身后另一侧（每人身边最多一位）。
    const trip=scene.trip
    const escort=(trip?.escorts || (trip?.escort ? [trip.escort] : [])).find(e=>e && e[1]===i)
    if(escortDrawn(escort)) trailCompanion(R,'escort'+i,a,b,p.face,i?-25:25,dt,scene)
    else companions.delete('escort'+i)
    // 走散时不扬尘土：两个镜头共用一批粒子，别让同伴的脚步露出来。
    if(p.moving && !R.indoor && !p.ride && !p.sneak && !trip?.apart && t-stepAt[i]>.26){
      stepAt[i]=t
      fx.tag(R.z)
      fx.dust(a,b,{dir:Math.sin(p.face*Math.PI/4)<0?0:Math.PI})
    }
  })
  // 摇树：每片区域每棵树开始摇时撒一次落叶（几个镜头看同一棵树也只撒一次），停了再摇再撒。
  for(const R of used) {
    const now=new Set()
    for(const {s,me} of list) if(regions.get(s.players[me].region)===R) for(const [i,j] of s.scene.shakes) now.add(i+','+j)
    for(const k of now) if(!R.shaken.has(k)) {
      const [i,j]=k.split(',').map(Number), kind=R.map.rows[j]?.[i]
      // 只有画出来的树和立石才撒落叶（和画立体物件的条件一致）：熔岩格、画成岩崖的岩块也会进 shakes，但不撒（评审 B1）。
      if(R.indoor || !(kind==='T' || (kind==='R' && R.model && drawsBoulder(R.model,i,j)))) continue
      fx.tag(R.z)
      fx.leaves(i*tile+12,j*tile+21-40,8)
    }
    R.shaken=now
  }
  effects=effects.filter(f=>t-f.start<2)
  fx.update(dt)
  // 本帧现画地形（每次一小片）/ 精灵的预算，几个镜头共用：先保证画一个，之后只要本帧已花的时间不到 6ms 就继续，最多 6 个。
  frameStart=performance.now()
  built=0
}
// 多镜头时裁出这个镜头的那一块：clip 是镜头里的多边形（世界像素，原点在镜头左上角）。
export function clipTo(c,poly) {
  c.beginPath()
  poly.forEach(([u,v],i)=>i?c.lineTo(u,v):c.moveTo(u,v))
  c.closePath()
  c.clip()
}
// 进好的室内有多大（世界像素），不是室内或还没进好是 [0,0]；wholeRoom：一眼看得全的小屋子（店铺、民宅）。
export function roomSize(z) { const R=regions.get(z); return R?.indoor && R.map ? [R.width,R.height] : [0,0] }
export function wholeRoom(z) { const [w,h]=roomSize(z); return w>0 && w<=264 && h<=240 }
// 画一个镜头（先调过本帧的 frame）。c 已经缩放好、原点在镜头左上角，w×h 是镜头的世界像素大小。
// cam 不给：单座位 / 两层 iframe 的同屏（看 couchCamera 设的 couch）。cam 给了就是一页画几个镜头的同屏，couch 不看：
//   center [x,y]：镜头中心（世界像素），不给就跟着自己；
//   split：合屏，按两人插值后的位置（或 cam.pts，按座位）用 splitCamera 定中心，室内不分；
//   clip：true 只画自己那一半（合屏的半平面），或给一个多边形；
//   defer：true 时不在这里裁，把裁切多边形（或 null）返回，由调用方整张贴图时裁一次；
//   tags / prompts / focus：两人的 1P/2P 标签、头顶的按键提示、动作目标轮廓（按座位），和 couchCamera 的一样；
//   target：这个座位选中的野生（不给用 field.js 的）。
export function drawView(c,s,me,w,h,t,cam) {
  const {sprite,hero,oval,line,rect,rnd} = art
  const co=cam||couch, target=cam ? cam.target??null : hooks.target()
  // 画这个座位所在的那片；那片还没进好（换区域等数据的那几帧）就先铺底色。
  const R=regions.get(s.players[me].region)
  if(!ready(R,me)) {
    if(!cam && couch?.top) return c.clearRect(0,0,w,h)
    c.save()
    let poly=null
    if(Array.isArray(cam?.clip)) poly=cam.clip
    else if(cam?.clip && placed[me] && placed[1-me]) {
      const k=splitCamera((cam.pts||eyes)[me],(cam.pts||eyes)[1-me],w,h)
      poly=halfPlane(w,h,-k.ux,-k.uy)
    }
    if(poly && !cam.defer) clipTo(c,poly)
    rect(0,0,w,h,'#132b33')
    c.restore()
    return poly
  }
  if(!R.shown) show(R)
  R.seen=Math.max(R.seen,frameNo)
  // 下面的 region / map / indoor / width / height / model 都是这片的（遮住模块里当前座位那份）。
  const {z:region,map,indoor,width,height,model}=R
  const rides=s.scene.trip?.lakeRides||[]
  // 位置都是 frame 里插值好的（各镜头共用）。这份状态里的区域和 frame 采用的那份不一样（较旧的状态，人刚过门）
  // 或者 frame 里没有这个人，就按这份状态原样画，不把另一片的坐标搬过来；随行伙伴也只在区域对得上时画。
  const fresh=s.players.map((p,i)=>!!placed[i] && placedIn[i]===p.region)
  const pos=s.players.map((p,i)=>fresh[i] ? placed[i] : rides[i]?[rides[i][0]+(rides[i][2]-rides[i][0])*rides[i][4],rides[i][1]+(rides[i][3]-rides[i][1])*rides[i][4]]:p.pos)
  const looks=pos.map((p,i)=>fresh[i] ? eyes[i] : p)
  let cx=looks[me][0], cy=looks[me][1]+h*.02, cut=null, clip=null
  if(cam) {
    if(cam.center) [cx,cy]=cam.center
    else if(cam.split && !indoor && pos[1-me]) {
      const P=cam.pts||looks, k=splitCamera(P[me],P[1-me],w,h)
      cx=k.cx; cy=k.cy
      if(cam.clip===true) clip=halfPlane(w,h,-k.ux,-k.uy)
    }
    if(Array.isArray(cam.clip)) clip=cam.clip
  } else if(couch?.pts && !indoor){
    const k=splitCamera(couch.pts[me],couch.pts[1-me],w,h)
    cx=k.cx; cy=k.cy
    if(couch.top)cut=k
  }
  if(!indoor)[cx,cy]=bay.camera(s.scene.trip,me,cx,cy,t,!!(cut||clip))
  if(!indoor)[cx,cy]=north.camera(s.scene.trip,me,co?[me,1-me].filter(i=>pos[i]&&s.players[i].region===region).map(i=>pos[i]):[pos[me]],cx,cy,w,h,t)
  if(!indoor && !cut && !clip)[cx,cy]=asideCamera(s.scene.trip,me,cx,cy,t)
  // 画布是每个世界像素 2 个像素，镜头取整到半像素，滚动步长减半更顺。
  const snap=v=>Math.round(v*2)/2
  const x=indoor && (width<=264 || width<=w)?snap((width-w)/2):snap(clamp(cx-w/2,0,width-w))
  const y=indoor && (height<=240 || height<=h)?snap((height-h)/2):snap(clamp(cy-h/2,0,height-h))
  view=R.view=views[me]={x,y,w,h}
  const pixels=side*tile
  if(cut){
    c.clearRect(0,0,w,h)
    c.save()
    // u 从自己指向对方，自己在屏幕上落在 -u 那一侧。
    clipTo(c,halfPlane(w,h,-cut.ux,-cut.uy))
  }
  if(clip && !cam.defer){
    c.save()
    clipTo(c,clip)
  }
  c.save()
  if(indoor) rect(0,0,w,h,'#122631')
  c.translate(-x,-y)
  const budget=()=>built===0 || (built<6 && performance.now()-frameStart<6) ? (built++,true) : false
  if(indoor) { c.drawImage(R.roomImage,0,0); gyms.ground(art,c,R,s.scene,view,t) }
  else for (let j=Math.floor(y/pixels);j<Math.min(height,y+h)/pixels;j++)
    for (let i=Math.floor(x/pixels);i<Math.min(width,x+w)/pixels;i++) {
      // 每帧只现画预算内的几块，其余先铺底色、由空闲预取补上（离镜头近的先画）。进区域淡入的暗幕下
      // 正好把看得见的几块摊到十几帧里画完；淡入结束后也不会一帧里把剩下的全画掉造成卡顿。
      const img=R.chunks.get(i+','+j) || (bakery() ? askChunk(R,i,j) : budget() ? chunkStep(R,i,j) : null)
      if(img) c.drawImage(img,i*pixels,j*pixels)
      else rect(i*pixels,j*pixels,pixels,pixels,landOf(region))
    }
  if(!indoor) prefetch(R)
  const objects=[], tour=s.scene.trip?.town
  for(const {x:u,y:v,face,look:trainer,form} of R.gymAudience){
    if(u<x-28||u>x+w+28||v<y-12||v>y+h+36)continue
    objects.push([v,()=>{
      if(form)sprite('wild_'+form,u,v,face,'Idle',.63,t*.55+u*.01,false,true)
      else hero(trainer,u,v,face,null,.73)
    }])
  }
  for(const {x:u,y:v,target,direction,first,second,trainer,phase} of R.gymPractice){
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
    const [wide,high]=TALL[kind]||[kind.length>1?64:21,kind.length>1?123:55]
    objects.push([v,()=>{
      const fade=pos.some(([a,b],k)=>s.players[k].region===region && !tour?.rides?.[k] && Math.abs(a-u)<wide && b<v && v-b<high) || (target && Math.abs(target[2]-u)<22 && target[3]<v && v-target[3]<46)
      if(fade) c.globalAlpha=.45
      const shake=s.scene.shakes.some(([a,b])=>a===i&&b===j)
      // 新的树 / 石头精灵和地形块共用本帧预算，没轮到的这一帧先不画（多半还在淡入暗幕下）。
      const key=kind+'-'+z+'-'+n
      if(town.ours(kind)) town.drawBuilding(art,c,kind,u,v,town.clock(s.scene.trip,t),lateHour,ids)
      else if(R.props.has(key) || budget()) c.drawImage(prop(R,kind,n),u-72+(shake?Math.sin(t*48)*3:0),v-128,144,140)
      if(kind==='city_gym'||kind.startsWith('gym_')) { gyms.breathe(art,c,kind,u,v,t); if(!gyms.drawsSpot(kind.slice(4))) gymSign(c,u-48,v-28) } // 新道馆有自己的招牌，不再挡窗户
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
  // 这个镜头现在的天气（慢慢来、慢慢停）。走散时的雾、对战场地这些自己管天色的地方不加戏。
  const trip=s.scene.trip
  // 赤岩谷的旧村子里总是傍晚：镜头离它越近，天色越偏向傍晚，雨和雾越淡。
  const dusk=valley.mood(map,trip,[x+w/2,y+h/2],s.scene.minutes)
  const env=weather.sense(me,{sky:trip?.sky||'',brief:!!trip?.lakeRain,look:look(region),indoor,minutes:s.scene.minutes,quiet:trip?.fog===2,strength:1-dusk.k,
    near:!!trip?.spots?.some(q=>q.id==='raikou')},t)
  const clockNow=s.scene.minutes??720, lateHour=clockNow<360 || clockNow>=1056
  setMinutes(clockNow)
  if(!indoor) for (let j=Math.max(0,Math.floor(y/tile)-1);j<Math.min(map.rows.length,(y+h+56)/tile);j++)
    for (let i=Math.max(0,Math.floor(x/tile)-1);i<Math.min(map.rows[0].length,(x+w+24)/tile);i++) {
      const kind=map.rows[j][i]
      // 被岩块围死、已经画成岩崖地形的格子不再叠立石；其余岩块（能翻找的、零散挡路的）都画石头。
      if(kind==='T'||(kind==='R' && model && drawsBoulder(model,i,j))) add(i,j,kind)
      if(kind==='~' && R.waterFx) {
        // 动画层：每格一张闪光小图（各格错开相位），岸边再叠一张对应岸形的浪花。
        const h=hash3(i,j,77), u=i*tile, v=j*tile
        const f=(Math.floor(t*5+h*SHIMMER_FRAMES))%SHIMMER_FRAMES
        c.drawImage(R.waterFx.shimmer,(h*VARIANTS|0)*tile,f*tile,tile,tile,u,v,tile,tile)
        const b=model.blobAt(LAYER.WATER,i,j)
        if(b>=0 && b!==FULL){
          const g=(Math.floor(t*3.2+(i+j)*.35))%FOAM_FRAMES
          c.drawImage(R.waterFx.foam,b*tile,g*tile,tile,tile,u,v,tile,tile)
        }
        if(lava && h<.12 && Math.sin(t*1.8+i*5+j*3)>.6) art.glow(u+12,v+12,14,'#ffac3d66')
      }
    }
  // 枫桥镇的铺装、铁轨、桥面：盖在地形和水面上。
  if(!indoor) town.ground(art,c,R,view)
  for (const [i,j,k] of map.buildings) if(k==='school') school.building(art,c,objects,i,j,s.scene.trip,view,pos,t)
    else if(k!=='bay_hut' && Math.abs(i*tile-x-w/2)<w/2+110 && Math.abs(j*tile-y-h/2)<h/2+(TALL[k]?210:140)) add(i,j,k)
  if (indoor) {
    const townHouse=drawTownRoom(art,c,objects,index.regionIds?.[region],s,pos,t,ids)
    weather.panes(c,windowPanes(region-index.zones.length,index.regionIds?.[region],map.gym||map.hall||townHouse),env)
    if(!map.plan && !townHouse) workshop(art,map.furniture,t)
    if(!map.gym && !map.plan && !map.hall && !townHouse) {
      art.glow(132,49,14+Math.sin(t*4)*4,'#ffe67c95')
    }
  } else {
    north.under(art,c,s.scene.trip,view,t,pos.filter((p,i)=>p&&s.players[i].region===region))
    weather.ground(c,map,look(region),view,env,{low:fx.quality==='low'})
    decorations(art,look(region),t,x,y,w,h,map.fences,env,north.blow(s.scene.trip))
    fixtures(art,objects,look(region).scenery,view,t)
    if(look(region).things) {
      const hour=(s.scene.minutes??720)/60, play=s.scene.play||[]
      detail.things({art,c,objects,view,t,look:look(region),region,id:index.regionIds?.[region],rows:map.rows,rest:s.scene.rest||[],ball:s.scene.beachBall,
        people:pos.filter((_,i)=>s.players[i].region===region), row:id=>play.find(p=>p.id===id), dark:clamp((Math.abs(hour-12)-5)/2,0,1),
        wild:(form,u,v,face,anim,scale,phase)=>sprite(ids[form],u,v,face,art.imgs[ids[form]+anim]?anim:'Idle',scale,phase,false,true)})
    }
    // 主机页没有 field.js：门开没开按这个座位的状态算（和 field.js 的 gateShown 同一条规则）。
    const shown=cam ? i=>!s.scene.openGates || s.scene.openGates.includes(i) : hooks.gateShown
    for(const [i,g] of map.gates.entries()) if(g.kind==='gate'&&shown(i)) sign(art,g,t)
    for(const i of s.scene.roadworks||[]) roadworks(c,objects,map.gates[i],t)
  }
  // 多镜头（主机）按座位取落点圈；单座位照旧只画本页当前那片的。
  const mk=cam ? marks.get(me) : R===cur && marker
  if(mk && (!cam || mk[3]===region) && t-mk[2]<.5) oval(mk[0],mk[1],6,3,'#fff1abbb')
  const worn=s.players.map(p=>art.dressed(p.look,p.outfit,p.accessories))
  const decks=indoor?[]:mounts.deckCopies(c,index,region,map.rows,s,pos)
  if(!indoor)mounts.drawWater(art,c,index,region,map.rows,view,t,s)
  if(!indoor)swimmers.draw(art,c,index.swimmers,s.scene.trip?.swim,view,t,ids)
  // 屋里也有调查点，所以室内也画。
  // 有人在说话时，记下剧情地点上的人画在哪里，最后给说话的那个标感叹号（talk.js）。
  const talks=(co?.talks||[hooks.talk?.()]).filter(Boolean), cast=talks.length?watchCast(art,talks):null
  // 刚开口的主角或居民轻轻跳两下。
  const talkHop=test=>Math.max(0,...talks.filter(test).map(o=>speakerHop(o.since)))
  school.draw(cast?.art||art,c,objects,s,me,view,pos,t,ids,indoor,!indoor && !!(cam?cam.split:couch?.pts))
  if(s.scene.trip)life.landmarks(cast?.art||art,c,objects,s.scene.trip,view,pos[me],t,ids,s.players)
  // 沉船湾的渔村（bay.js）：屋子、火、暴鲤龙、小鲤鱼王和村民。
  const people=pos.filter((_,i)=>s.players[i].region===region)
  const bayNow=s.scene.trip?.bay ? bay.stage(cast?.art||art,c,objects,s.scene.trip,view,people,t) : null
  const here=pos.map((p,i)=>s.players[i].region===region ? p : [-1e4,-1e4])
  if(map.village)valley.draw(cast?.art||art,c,objects,s.scene.trip,map,view,here,t,ids)
  const words=gyms.draw(art,cast?.art||art,c,objects,R,s,view,pos,me,t,ids)
  if(!indoor)fieldSigns(art,objects,index.signs,region,s.scene.signs,view,t)
  if(!indoor) town.draw(art,c,objects,R,s,s.scene.trip,view,pos,t,ids)
  if(!indoor) skills.draw(art,c,objects,s.scene,view,t,ids,pos[me])
  for (const m of s.scene.wild) {
    const [id,key,a,b,face,walk,,rate,down,reason,,,mine,size,shiny,,emote,hooked]=m
    if(a<x-30||a>x+w+30||b<y-12||b>y+h+36) continue
    const [u,v]=frames.get(id)||[a,b]
    if(m[19] && !down){
      // 水里的：远看是影子，近了才浮上来。
      const near=Math.min(...pos.filter((_,i)=>s.players[i].region===region).map(q=>Math.hypot(q[0]-u,q[1]-v)))
      objects.push([v,()=>mounts.drawSwimmer(art,c,ids,m,u,v,t,hooked?0:near,s.scene.minutes<360||s.scene.minutes>=1080,dt)])
      continue
    }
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
    if(p.region!==region) return
    let [a,b]=pos[i]
    const id=ids[p.lead]
    // Size from the idle frame so changing gait never rescales a companion.
    const bounds=art.imgs[id+'Idle']?.bounds
    // 随行伙伴按正常体型画（最长边约 34 像素），和野外的伙伴差不多大，不再像挂件。
    const size=bounds ? clamp(34/Math.max(bounds.width,bounds.height),.72,.95) : .9
    // 随行伙伴的位置在 frame 里推进好了，这里只画。
    // 坐在小火车上的人和伙伴跟着车厢一起画（town.js），这里只留名字和按键提示。
    const aboard=!!tour?.rides?.[i]
    const follower=fresh[i] && !aboard && !mounts.hidesFollower(i,p) && !town.performing(s.scene.trip,i) && companions.get('f'+i)
    if(follower && !(R.gym && gyms.helping(s.scene,i)) && s.scene.trip?.north?.helper?.[0]!==i) { // 去帮忙扶门、接绳子的伙伴由 north.js 画
      const [px,py]=follower.pos
      const behind=pos.some(([u,v],k)=>s.players[k].region===region && Math.abs(u-px)<16 && Math.abs(v-py)<20)
      objects.push([behind ? -1 : py,()=>{
        c.save()
        if(behind)c.globalAlpha*=.5
        actions.focusRing(c,px,py+2,13,4,'#929a9a',.82)
        // 雨停了，抖一抖身上的水。
        const dry=env.shake*Math.sin(t*46+i)*1.8
        if(env.shake)for(let k=0;k<4;k++)rect(px+(k-1.5)*7*(2-env.shake),py-14-Math.sin((1-env.shake)*Math.PI)*9+k%2*5,1,2,'#dff3ff')
        sprite(id,px+dry,py,follower.face,follower.moving?'Walk':'Idle',size*(p.scale||1),follower.moving?follower.walkPhase:follower.idlePhase,!!p.shiny,true)
        if(p.lead==='machamp' && s.scene.trip?.north_scarf)north.knot(art,px+9,py-17,t)
        c.restore()
      }])
    }
    // 同行的栗子：跟在带它的人身后另一侧（每人身边最多一位）。
    const trip=s.scene.trip
    const escort=(trip?.escorts || (trip?.escort ? [trip.escort] : [])).find(e=>e && e[1]===i)
    const companion=fresh[i] && escortDrawn(escort) && companions.get('escort'+i)
    if(companion && escort[0]==='hazefox'){
      // 雾面狐有自己的跟法：人站住它就趴到脚边（fog_art.js）。
      const fox=heel(i,companion.pos,pos[i],p.moving,t)
      objects.push([fox.y,()=>followFox(art,c,ids.hazefox,fox,trip.fox,t)])
    }else if(companion){
      const [ex,ey]=companion.pos
      const overlap=pos.some(([u,v],k)=>s.players[k].region===region && Math.abs(u-ex)<16 && Math.abs(v-ey)<20)
      objects.push([overlap ? -1 : ey,()=>{
        c.save()
        if(overlap)c.globalAlpha*=.5
        actions.focusRing(c,ex,ey+2,12,4,'#929a9a',.82)
        const look=escortLook(escort[0])
        if(look!==null)hero(look,ex,ey-(look===12?talkHop(o=>o.who==='阿牧'):0),companion.face,companion.moving?t*8:null,.95)
        else sprite(ids[escort[0]],ex,ey,companion.face,companion.moving?'Walk':'Idle',.62,companion.moving?companion.walkPhase:companion.idlePhase,false,true)
        c.restore()
      }])
    }
    // 坐在长椅、秋千上的人画到座位上（map_play.py）。
    const up=mounts.lift(p,i)
    const chair=!indoor && !aboard && !p.ride && fresh[i] && detail.sit(s.scene.rest,i,a,b,t)
    if(chair) [a,b]=[chair.x,chair.y]
    objects.push([aboard?b+40:chair?chair.sort:p.ride?b+4:b,()=>{
      const b=aboard?pos[i][1]-14:chair?chair.y:pos[i][1]
      const tag=co?.tags?.[i]
      if (!aboard && !chair && !p.ride && (i===me || tag)) oval(a,b,9,3,p.sneak?'#8ffae4aa':tag==='2P'?'#8fe6ffbb':'#fff5a5bb')
      if(aboard || p.ride){
        // 见上；骑着的时候人由 mounts.js 画。
      }else if(rides[i]){
        const [start,,end]=rides[i], facing=end>start?6:2
        if(i===me || !s.solo)sprite(ids.lapras,a,b+8,facing,'Walk',1.05,t)
        hero(art.dressed(p.look,p.outfit,p.accessories),a,b-14-(s.solo&&i!==me?11:0),facing,null,.88)
      }else if(chair) detail.seated(art,c,chair,(u,v,face)=>hero((['jump','stomp'].includes(chair.pose)?q=>q:art.stowed)(art.dressed(p.look,p.outfit,p.accessories)),u,v,face,null,1),t,art.wearColors(art.dressed(p.look,p.outfit,p.accessories)).pants)
      else hero(art.dressed(p.look,p.outfit,p.accessories),a,b-talkHop(o=>o.seat===i),p.face,p.moving?t*(p.sneak?6:10):null,p.sneak?.92:1)
      if(!chair && !p.ride && s.scene.trip?.valley?.wear?.[i])valley.wear(c,a,b,p.face,p.sneak?.92:1)
      // 手柄的 A 键提示浮在各自头顶，1P 金色、2P 蓝色。合屏时两层画面都画两人的提示，接缝处不会被切掉。
      const act=co?.prompts ? co.prompts[i] : i===me && co ? couchAct : ''
      if (act) {
        // 两人挨着时 2P 的提示往上错开一行，免得叠在一起。
        const other=pos[1-i], close=tag==='2P' && co?.prompts?.[1-i] && other && Math.abs(other[0]-a)<80 && Math.abs(other[1]-b)<30
        actions.drawOverhead(c,act,a,b-(tag?50:38)-(close?17:0)-up,tag==='2P'?'#9beaff':'#ffe58a',document.documentElement.classList.contains('tv')?12:9)
      }
      if (tag) {
        c.font='bold '+(document.documentElement.classList.contains('tv')?12:9)+'px system-ui'
        c.textAlign='center'
        c.strokeStyle='#132d37'
        c.lineWidth=2
        const label=p.battling?tag+' · 对战中':tag
        c.strokeText(label,a,b-28-up)
        c.fillStyle=tag==='2P'?'#9beaff':'#ffe58a'
        c.fillText(label,a,b-28-up)
      } else if (i!==me && !s.solo) {
        c.font='bold '+(document.documentElement.classList.contains('tv')?12:9)+'px system-ui'
        c.textAlign='center'
        c.strokeStyle='#132d37'
        c.lineWidth=2
        const label=p.battling?p.name+' · 对战中':p.name
        c.strokeText(label,a,b-28-up)
        c.fillStyle='#c3fff2'
        c.fillText(label,a,b-28-up)
      }
    }])
  })
  if(!indoor)mounts.addObjects(art,c,objects,ids,index,region,map.rows,s,me,pos,worn,view,t,decks)
  const together=indoor && !!cam?.split && !!pos[1-me]
  life.residents(art,objects,s.scene.people,together?[pos[me],pos[1-me]]:[pos[me]],t,indoor?0:env.wet,name=>talkHop(o=>o.who===name))
  const keeper=indoor && s.scene.keeper
  if(keeper)life.keeper(art,objects,keeper,together?[pos[me],pos[1-me]]:[pos[me]],t)
  if(!indoor)asidePartner(art,objects,me,worn[1-me],t)
  objects.sort((a,b)=>a[0]-b[0]).forEach(o=>o[1]())
  mounts.drawDrops(c,region,t)
  for (const f of effects) if((f.z==null || f.z===region) && !s.players[f.seat]?.apart) throwEffect(c,f,t)
  // 多镜头时只画这片区域的粒子（单座位只有一片，全画）。
  fx.draw(c,view,cam?region:undefined)
  // 暮色、夜色和暖光（窗户、路灯、灯塔、主角提灯）由 fx.lighting 画；life.light 只留灯塔光束和萤火虫。
  const lamps=(co?pos.filter((_,i)=>s.players[i].region===region):[pos[me]]).map(([a,b])=>({x:a,y:b-8,r:46,color:'#fff8a3'}))
  fx.lighting(c,view,{minutes:s.scene.minutes,rain:env.wet,indoor,t,sky:dusk.sky,
    lights:[...R.lights,...lamps,...north.lights(s.scene.trip),...bay.lights(bayNow),...town.lights(R,s.scene.trip,view,t),...(indoor?[]:mounts.lights(s,region,pos,t))]})
  if(map.village)valley.glows(art,c,s.scene.trip,map,view,dusk.k,t)
  life.light(art,c,s.scene,region,map,view,[],t,{tint:false,calm:env.snow?0:1-env.wet})
  life.details(art,c,s.scene,region,pos.map((q,i)=>s.players[i].ride?[q[0],q[1]-mounts.lift(s.players[i],i)-6]:q),t)
  school.overlay(art,c,s,me,view,pos,t,indoor,i=>fresh[i] && s.players[i].region===region && companions.get('f'+i)?.pos)
  if(!indoor && s.scene.trip)life.weather(art,c,s.scene.trip,region,view,t,ids,{slot:me,strength:1-dusk.k})
  weather.air(c,map,look(region),view,env,{low:fx.quality==='low'})
  if(bayNow)bay.overlay(art,c,bayNow,view,pos.map((p,i)=>s.players[i].region===region ? p : null),me,t)
  if(s.scene.trip?.lampNorth)bay.northLight(art,c,map.buildings,s.scene.minutes,t)
  bay.bars(art,bayNow,view,me)
  if(s.scene.trip)life.trackedFootprints(art,c,s.scene.trip,pos[me],pos.filter((_,i)=>s.players[i].region===region))
  town.above(art,c,R,s,s.scene.trip,view,pos,t)
  north.overlay(art,c,s.scene.trip,view,pos[me],t,ids)
  if(cast)speakerMarks(art,t,talks,{scene:s.scene,seen:cast.seen,forms:map.forms,
    escort:i=>fresh[i] && s.players[i].region===region && companions.get('escort'+i)?.pos,
    // 主角的标记浮在自己名字（1P / 2P）上面。
    player:i=>s.players[i]?.region===region && pos[i] ? [pos[i][0],pos[i][1]-42] : null})
  words?.()
  // 刚进门的几秒，看店的帮手招呼一声。
  if(keeper && !s.scene.conversation && t-(together ? Math.max(...[0,1].map(i=>arrivals.get(i) ?? 0)) : arrivals.get(me) ?? arrivalAt)<4)gyms.bubble(c,keeper[3]*24+12,keeper[4]*24-22,keeper[5],view)
  // 动作目标画在夜色之后，晚上也一样清楚。
  drawFocus(c,s,me,pos,t,R,co,target)
  // 井里的倒影、九尾的回忆盖在最上面。
  if(map.village)valley.overlay(art,c,s.scene.trip,map,view,t,ids)
  const tv=document.documentElement.classList.contains('tv')
  const room=cam?null:hooks.edgeRoom(view)
  // 联机时同区域的队友跑出画面，在画面边缘画一个指向他的箭头、名字和距离。
  s.players.forEach((p,k)=>{
    // 同屏双人时两人总在屏幕上（合屏或分屏），不需要箭头。
    // 单人模式的 AI 同伴、掉线的好友不画。
    if(co || s.solo || k===me || !p || p.offline || p.region!==region || !pos[k]) return
    const [a,b]=pos[k]
    const meters=Math.round(Math.hypot(a-x-w/2,b-y-h/2)/16)
    edgeArrow(c,view,a,b,'#8fe6ff',(p.name||'队友')+' '+meters+'m',t,tv,room)
  })
  if(!indoor)asideMist(c,me,view,t)
  // 两人共一张小屋子的画面：屋里已经有人看着，后进来的不再盖一次淡入。
  const arrived=together ? Math.min(...[me,1-me].map(i=>arrivals.get(i) ?? Infinity)) : arrivals.get(me) ?? arrivalAt
  if(t-arrived<.32) {
    c.globalAlpha=clamp(1-(t-arrived)/.32,0,1)
    rect(x,y,w,h,'#132b33')
  }
  c.restore()
  if(clip && !cam.defer) c.restore()
  if(cut){
    c.restore()
    // 下层（1P）的按钮必须露出来，在自己的画面上挖掉那些位置。
    const ratio=w/innerWidth
    for(const [u,v,bw,bh] of couch.holes||[])c.clearRect(u*ratio-1,v*ratio-1,bw*ratio+2,bh*ratio+2)
  }
  return clip
}
