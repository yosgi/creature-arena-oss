// 地形块在这个后台线程里算（world.js 的 askChunk 发请求），主线程只贴图，走路时不被占住。
// 请求 {id, rows, look, seed, x, y, side}：id 是哪片区域，x / y 是块左上角的格子；回 {id, x, y, data, w, h}。
import {buildModel,renderChunk} from './terrain.js'
const models=new Map()
onmessage=({data:{id,rows,look,seed,x,y,side}})=>{
  let model=models.get(id)
  if(!model) {
    if(models.size>=3) models.delete(models.keys().next().value)
    models.set(id,model=buildModel(rows,look,seed))
  }
  const {data,w,h}=renderChunk(model,x,y,side,side)
  postMessage({id,x,y,data,w,h},[data.buffer])
}
