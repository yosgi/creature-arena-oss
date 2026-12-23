// Terrain chunks are computed in this worker (requested by world/terrain_chunks.js), so the main thread only blits
// and walking stays smooth. Request { id, rows, look, seed, x, y, side }: id is the region, x and y
// the chunk's top left tile; reply { id, x, y, data, w, h }. Sprites for field details
// (map_props.js) are baked here too: request { prop, v }, reply { prop, data, w, h, ax, ay }.
import {buildModel,renderChunk} from './terrain.js'
import {propSprite} from './map_props.js'
const models=new Map()
onmessage=({data:{prop,v,id,rows,look,seed,x,y,side}})=>{
  if(prop) {
    const {data,w,h,ax,ay}=propSprite(prop,v)
    return postMessage({prop:prop+':'+v,data,w,h,ax,ay},[data.buffer])
  }
  let model=models.get(id)
  if(!model) {
    if(models.size>=3) models.delete(models.keys().next().value)
    models.set(id,model=buildModel(rows,look,seed))
  }
  const {data,w,h}=renderChunk(model,x,y,side,side)
  postMessage({id,x,y,data,w,h},[data.buffer])
}
