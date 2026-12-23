// 地形块在这个后台线程里算（world.js 的 askChunk 发请求），主线程只贴图，走路时不被占住。
// 请求 {id, rows, look, seed, x, y, side}：id 是哪片区域，x / y 是块左上角的格子；回 {id, x, y, data, w, h}。
// 野外细节的小图（map_props.js）也在这里画：请求 {prop, v}，回 {prop, data, w, h, ax, ay}。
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
