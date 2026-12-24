// Region data: loading maps, and the cache of regions in use with the region each seat has
// entered. What the picture builds for a region is in region_picture.js.
import { localized } from '../i18n.js'
import { buildModel } from '../terrain.js'
import { index, tile, look } from './catalog.js'

// A Region: map, indoor or not, size and terrain model are built on entering, since the logic and
// minimap of field.js need them without drawing. Terrain chunks, sprites, water animation, room
// picture, gym audience and lights are built when it is first drawn (show), so pages that draw
// nothing do not pay for them. Cached by index in order of last use, see trim. With several seats
// (the host draws two players) seatRegion holds the region each seat has entered and arrivals their
// fade-ins; single-seat pages use only cur / arrivalAt.
export const regions=new Map(), seatRegion=new Map(), arrivals=new Map()
export let cur=null
export function setCurrent(R) { cur=R }
// Number of the frame being drawn.
export let frameNo=0
export function countFrame() { frameNo++ }
export function makeRegion(z,data) {
  const m={...index,...data}, indoor=!!m.item
  return {z,data,map:m,indoor,width:m.rows[0].length*tile,height:m.rows.length*tile,
    model:indoor?null:buildModel(m.rows,look(z),look(z).seed??z),shown:false,seen:-1,wanted:-9}
}
// Regions in use: the current seat's, those any seat has entered, those drawn in this frame, and
// those prepared because somebody stands near the way there (wanted, see placeAhead).
// Idle baking and prefetching run only for these; they stop otherwise and resume where they were
// (warm checks every frame).
export const live=R=>R===cur || R.seen===frameNo || frameNo-R.wanted<2 || [...seatRegion.values()].includes(R)
// Cache limit: keep all regions in use and one more, the last used, so that leaving a house does
// not redraw the region. An outdoor region takes about 10-15 MB.
export function trim() {
  let spare=0
  for(const [k,R] of [...regions].reverse()) if(!live(R) && spare++) regions.delete(k)
}
// Which regions were drawn, with how many chunks and sprites (couch seat pages should have none);
// for debugging and tests.
export const regionStats=()=>[...regions.values()].map(R=>({z:R.z,shown:R.shown,chunks:R.chunks?.size||0,props:R.props?.size||0}))
// Whether this seat can be drawn: single-seat pages wait until enterRegion has switched cur (frames
// before that only get a background), several seats use seatRegion.
export const ready=(R,me)=>!!R && (R===cur || seatRegion.get(me)===R)

const cache=new Map()
// Furniture is drawn by its name in the source language, which a translated map has as last item.
// title is the name to show.
function byKind(map) {
  for(const f of map.furniture||[]) {
    f.title=f[0]
    if(f.length>5)f[0]=f.pop()
  }
  return map
}
// Region maps (region-z.json), at most 6 cached.
export function loadArea(z) {
  // Move hits to the end for least-recently-used eviction, so that large regions visited often
  // stay.
  const hit=cache.get(z)
  if (hit) { cache.delete(z); cache.set(z,hit) }
  if (!cache.has(z)) {
    if (cache.size>=6) cache.delete(cache.keys().next().value)
    const promise=fetch(localized('./region-'+z+'.json')).then(r=>{
      if(!r.ok) throw Error('Map unavailable')
      return r.json()
    }).then(byKind)
    cache.set(z,promise)
    promise.catch(()=>cache.delete(z))
  }
  return cache.get(z)
}
// Size of a room in world pixels, [0,0] outdoors or before it is ready. wholeRoom: small enough to
// be seen whole.
export function roomSize(z) { const R=regions.get(z); return R?.indoor && R.map ? [R.width,R.height] : [0,0] }
export function wholeRoom(z) { const [w,h]=roomSize(z), own=!!regions.get(z)?.map.room; return w>0 && w<=(own?408:264) && h<=(own?288:240) }
