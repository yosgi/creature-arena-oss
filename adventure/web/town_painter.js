// Paints the sprites of the Maple Bridge minigames in a worker (requested by town_pixels.js), so
// that opening a panel does not hold up a frame. Request { id, list } with entries [module, name,
// ...arguments]; reply { id, sprites: [{ key, data, w, h, ox, oy }] }.
import * as props from './town_props.js'
import * as scenes from './town_scenes.js'
const modules={props,scenes}
onmessage=({data:{id,list}})=>{
  const sprites=list.map(([from,name,...args])=>{ const {key,image,ox,oy}=modules[from][name](...args); return {key,data:image.data,w:image.width,h:image.height,ox,oy} })
  postMessage({id,sprites})
}
