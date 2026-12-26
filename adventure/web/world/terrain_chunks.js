// Terrain and water baked in small pieces, in a worker where possible (terrain_worker.js),
// otherwise in idle time.
import * as north from '../north.js'
import * as detail from '../map_detail.js'
import { details } from '../places.js'
import { shimmerAtlas, foamCells, foamSize, foamTile } from '../terrain.js'
import { groundChunk } from '../ground.js'
import { art, tile, index, look } from './catalog.js'
import { regions, live } from './regions.js'

// Terrain is pre-rendered in chunks of 8x8 tiles, small enough for phone canvas limits: visible
// ones first, the others when idle (requestIdleCallback) from near to far, 48 for a region of 64x48
// tiles, kept in R.chunks. Each frame draws only glints and foam on top.
export const side = 8
// Cost of a chunk on this device, shared by all regions.
let chunkCost=1.5
// A chunk is drawn in four steps of 4x4 tiles: a whole one takes 20-30 ms on slow phones. partial
// holds unfinished chunks; chunkStep draws one step and stores the chunk when complete (a
// background shows until then).
export function chunkStep(R,cx,cy) {
  const {chunks,partial,model}=R, key = cx+','+cy
  const hit=chunks.get(key)
  if (hit) return hit
  const t0=performance.now()
  let p=partial.get(key)
  if(!p) partial.set(key,p={canvas:art.bake(side*tile,side*tile,()=>{}),step:0})
  const half=side/2, qx=p.step%2, qy=p.step>>1
  const px = groundChunk(model,look(R.z),cx*side+qx*half,cy*side+qy*half,half,half)
  p.canvas.getContext('2d').putImageData(new ImageData(px.data,px.w,px.h),qx*half*tile,qy*half*tile)
  chunkCost=chunkCost*.7+(performance.now()-t0)*.3
  if(++p.step<4) return null
  partial.delete(key)
  return finishChunk(R,cx,cy,p.canvas)
}
function finishChunk(R,cx,cy,ground) {
  const {map}=R
  const {bake,rnd} = art
  // Small things on the ground (mushrooms, leaves, wheat, shells, water lilies) are drawn over the
  // terrain.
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
// Terrain is computed in a worker if possible (terrain_worker.js) and only blitted here: the Mac
// app has no requestIdleCallback, and computing here makes the first seconds in a region stutter.
// Falls back to chunkStep when the worker fails.
let baker, bakeId=0
export function bakery() {
  if(baker!==undefined) return baker
  baker=null
  if(typeof Worker==='undefined') return baker
  try {
    baker=new Worker(new URL('../terrain_worker.js',import.meta.url),{type:'module'})
    baker.onmessage=({data:{prop,id,x,y,data,w,h,ax,ay,shimmer,foam,at}})=>{
      // It answers, so what still waits is not lost: a slow computer needs seconds for a view.
      stillWaiting()
      if(prop) return detail.baked(prop,data&&{data,w,h,ax,ay})
      const R=[...regions.values()].find(R=>R.bakeId===id), key=x/side+','+y/side
      if(foam) {
        if(R) { R.waterFx={shimmer:toCanvas(shimmer),foam:toCanvas(foam),at}; R.foamAt=Infinity; R.water=false }
        return
      }
      if(!R?.asked.delete(key) || R.chunks.has(key)) return
      finishChunk(R,x/side,y/side,art.bake(w,h,c=>c.putImageData(new ImageData(data,w,h),0,0)))
    }
    baker.onerror=e=>quitBakery(e.message)
  } catch { baker=null }
  return baker
}
function stillWaiting(now=performance.now()) { for(const R of regions.values()) for(const key of R.asked?.keys()||[]) R.asked.set(key,now) }
function quitBakery(why) {
  console.warn('Terrain worker unavailable',why)
  baker?.terminate()
  baker=null
  detail.forget()
  for(const R of regions.values()) { R.asked?.clear(); if(R.foamAt<Infinity) R.water=false }
}
// What the worker needs to build the region's terrain model.
const recipe=R=>({id:R.bakeId??=++bakeId,rows:R.map.rows,look:look(R.z),seed:look(R.z).seed??R.z})
export function askChunk(R,i,j) {
  const key=i+','+j, at=R.asked.get(key)
  // The worker reports no error but does not answer: stop waiting and draw the rest here.
  if(at) { if(performance.now()-at>5000) quitBakery('no answer'); return }
  R.asked.set(key,performance.now())
  baker.postMessage({...recipe(R),x:i*side,y:j*side,side})
}
export const idle=fn=>typeof requestIdleCallback==='function' ? requestIdleCallback(fn,{timeout:800}) : setTimeout(fn,40)
// A small piece of idle work (part of a foam atlas, a sprite): if too little idle time is left,
// wait for the next period, at most 8 times, so that a timeout does not force it into a busy frame.
export const idleWork=(fn,tries=0)=>typeof requestIdleCallback==='function'
  ? requestIdleCallback(d=>d.timeRemaining()>=8 || tries>=8 ? fn() : idleWork(fn,tries+1),{timeout:400})
  : setTimeout(fn,40)
// Draws missing chunks when idle, those near this region's camera (R.view) first, and only if the
// remaining time is enough.
export function prefetch(R) {
  const {model,chunks}=R
  if(R.idleQueued || !model || chunks.size>=Math.ceil(model.W/side)*Math.ceil(model.H/side)) return
  // Queue only two at a time in the worker, so visible chunks need not wait behind distant ones.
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
      // Draw step by step while time remains; unfinished chunks continue next time.
      let img=null
      while(!img && (deadline.timeRemaining()>=chunkCost+1 || (deadline.fake && !done))) { img=chunkStep(R,i,j); done++ }
      if(!img) break
    }
    prefetch(R)
  }
  if(baker) return run()
  if(typeof requestIdleCallback==='function') requestIdleCallback(run,{timeout:1500})
  // iOS Safari has no requestIdleCallback: imitate it with 6 ms every 20 ms (at least one step each
  // time).
  else setTimeout(()=>{const t0=performance.now();run({timeRemaining:()=>Math.max(0,6-(performance.now()-t0)),fake:true})},20)
}
// Water atlases (glints 8 frames x 4 variants, foam 6 frames per shore cell), built once per
// region. Foam is built 8 cells per idle period into one canvas, and cells not done yet have no
// foam; all at once would stall slow phones. R.foamAt records progress, so leaving the region pauses it.
// The worker makes both at once where there is one: all of it takes 50 ms on a fast Mac.
const toCanvas=({data,w,h})=>art.bake(w,h,c=>c.putImageData(new ImageData(data,w,h),0,0))
export function buildWaterFx(R) {
  if(bakery()) return baker.postMessage({...recipe(R),foam:true})
  R.waterFx={shimmer:toCanvas(shimmerAtlas(R.model)),foam:null,at:null}
  idleWork(()=>foamStep(R))
}
export function foamStep(R) {
  if(!live(R)) return R.water=false
  const fx=R.waterFx, {cells,at}=foamCells(R.model), {w,h}=foamSize(R.model)
  fx.foam??=art.bake(w,h,()=>{}); fx.at=at
  for(const to=Math.min(cells.length,R.foamAt+8);R.foamAt<to;R.foamAt++) {
    const part=foamTile(R.model,R.foamAt)
    fx.foam.getContext('2d').putImageData(new ImageData(part.data,part.w,part.h),part.x,part.y)
  }
  if(R.foamAt<cells.length) idleWork(()=>foamStep(R))
  else { R.foamAt=Infinity; R.water=false }
}
// Once per frame, however many cameras are drawn: advances interpolation, followers, dust, falling
// leaves, throws and particles, which drawView only reads. list = [{s, me}, ...] holds each seat's
// latest state; the server trims states per seat (wild creatures near it only). When something
// appears in several, the later one in list wins, so callers put the newest last. If no seat's
// region is ready, nothing advances. After sleep or suspension, the worker's silence is not counted
// as a missing answer.
let frameAt=0
export function wakeBakery() {
  const now=performance.now()
  if(now-frameAt>1000) for(const R of regions.values()) for(const key of R.asked?.keys()||[]) R.asked.set(key,now)
  frameAt=now
}
