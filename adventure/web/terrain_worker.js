// Terrain chunks are computed in this worker (requested by world/terrain_chunks.js), so the main thread only blits
// and walking stays smooth. Request { id, rows, look, seed, x, y, side }: id is the region, x and y
// the chunk's top left tile; reply { id, x, y, data, w, h }. Sprites for field details
// (map_props.js) are baked here too: request { prop, v }, reply { prop, data, w, h, ax, ay },
// and the water animation: request { id, rows, look, seed, foam: true }, reply { id, shimmer, foam, at },
// where at gives each cell of the map its place in the foam atlas.
import {buildModel,renderChunk,shimmerAtlas,foamAtlas,foamCells} from './terrain.js'
import {propSprite} from './map_props.js'
const models=new Map()
onmessage=({data:{prop,v,id,rows,look,seed,x,y,side,foam}})=>{
  if(prop) {
    const sprite=propSprite(prop,v)
    if(!sprite) return postMessage({prop:prop+':'+v}) // from a newer version than this page
    const {data,w,h,ax,ay}=sprite
    return postMessage({prop:prop+':'+v,data,w,h,ax,ay},[data.buffer])
  }
  let model=models.get(id)
  if(!model) {
    if(models.size>=3) models.delete(models.keys().next().value)
    models.set(id,model=buildModel(rows,look,seed))
  }
  if(foam) {
    const atlases={id,shimmer:shimmerAtlas(model),foam:foamAtlas(model),at:foamCells(model).at}
    return postMessage(atlases,[atlases.shimmer.data.buffer,atlases.foam.data.buffer])
  }
  const {data,w,h}=renderChunk(model,x,y,side,side)
  postMessage({id,x,y,data,w,h},[data.buffer])
}
