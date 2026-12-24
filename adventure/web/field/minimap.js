// Maps and travel: the minimap, the region map and signposts. Drawing the maps is in signs.js.
import { tr } from '../i18n.js'
import {
  map, art, tile, width, height, index, region, indoor, view, model, couchPos, landOf
} from '../world.js'
import { L as LAYER } from '../terrain.js'
import { minimap, regionMap } from '../signs.js'
import * as pad from '../pad.js'
import { mapLight } from '../daylight.js'
import { $, send, state, seat, title } from './context.js'
import { gateShown, withinInteraction } from './nearby.js'

// The signpost just touched, until the server confirms that it is unlocked.
export let waitingSign=null
export function awaitSign(z) { waitingSign=z }
// The minimap's terrain, drawn once per region.
let terrain
export function forgetTerrain() { terrain=null }
// Colour of each minimap tile: the middle step of the terrain's ramp.
function ground(x,y,swatch) {
  const p = model?.pal
  if(!p) return landOf(region)
  switch(map.rows[y]?.[x]) {
    case '~': return swatch('shallow')
    case '+': return swatch('wood')
    case '=': return swatch(p.path)
    case 'T': return swatch('forest')
    case 'R': return swatch('cliff')
    // Buildings are roof red; things placed by map_detail.py (palms, benches, crystals) a darker
    // green, to tell them apart.
    case '#': return map.buildings.some(([i,j])=>Math.abs(i-x)<4&&y<=j&&y>j-3) ? '#884837' : swatch('forest')
    case 'V': return '#2f4a63'
    default: return model.member[LAYER.SHORE][y*model.W+x] ? swatch('shore') : swatch('ground')
  }
}
export function drawMap(canvas) {
  if(!terrain) {
    // A dozen colours for some 3000 tiles; working one out takes longer than drawing it.
    const known=new Map(), swatch=name=>{ if(!known.has(name)) known.set(name,model.pal.swatch(name)); return known.get(name) }
    terrain=art.bake(width/tile,height/tile,()=>{
      map.rows.forEach((row,y)=>{for(let x=0;x<row.length;x++)art.rect(x,y,1,1,ground(x,y,swatch))})
    })
  }
  minimap(canvas,{terrain,rows:map.rows,gates:map.gates.filter((g,i)=>gateShown(i)),tile,region,indoor,players:state.players,seat,
    pos:couchPos,view,signs:index.signs,unlocked:state.scene.signs,solo:state.solo,
    light:indoor?null:mapLight(state.scene.minutes,model?.look)})
}
export function regionMapKey(a) {
  return JSON.stringify([a.revealedRegions,a.revealedLinks,a.signs,a.trip?.visited,region,a.canFly])
}
export function drawRegionMap(container,travel=false,flying=false) {
  container.dataset.mapKey=regionMapKey(state.scene)
  regionMap(container,{index,region,unlocked:state.scene.signs||[],visited:state.scene.trip?.visited||[],revealed:state.scene.revealedRegions,links:state.scene.revealedLinks,
    travel,onSelect:z=>warpTo(z,flying)})
  // The signpost panel shrinks with its rows and columns (--sign-rows / --sign-cols in css/field_menu.css).
  if(container.id==='signposts')for(const k of ['rows','cols'])
    $('fieldSheet').style.setProperty('--sign-'+k,container.querySelector('.regionMap').style.getPropertyValue('--map-'+k))
}
export function openMap() {
  const flying=state.scene.canFly&&!indoor
  $('sheetBody').innerHTML='<section id="fullMap"><header class="mapHeading"><h3>' + tr('区域地图') + '</h3><small>' + tr('当前位置 · {place}', { place: title(region) }) +
    '</small></header>' + (flying?'<p class="mapFlyHint">' + tr('白羽翅膀 · 选择已解锁地点飞行') + '</p>':'') + '<div id="mapRegions"></div></section>'
  drawRegionMap($('mapRegions'),flying,flying)
}
// Fast travel opens only from a signpost the player really touched.
function warpTo(z,flying=false) {
  $('fieldSheet').close()
  send(flying?'fly':'warp',z)
}
function signposts() {
  drawRegionMap($('signposts'),true)
}
export function openSignTravel() {
  const sheet=$('fieldSheet')
  if(!sheet || sheet.open) return
  pad.clear()
  $('sheetBody').innerHTML='<section id="signTravel"><header class="mapHeading"><h3>' + tr('快速旅行') + '</h3><small>' + tr('当前位置 · {place}', { place: title(region) }) + '</small></header><div id="signposts"></div></section>'
  signposts()
  $('sheetBody').scrollTop=0
  if(!sheet.open) sheet.showModal()
  $('signposts').querySelector('button')?.focus({preventScroll:true})
}
export function openSignUnlock(z) {
  const sheet=$('fieldSheet')
  if(!sheet || sheet.open) return
  pad.clear()
  $('sheetBody').innerHTML='<section id="signUnlock"><i aria-hidden="true"></i><h3>' + tr('石碑点亮了！') + '</h3><strong></strong><p>' + tr('以后能从别的石碑回到这里。\n想去别处时，再来石碑前按一次就行。') + '</p><button class="gold" id="confirmSignUnlock">' + tr('确认') + '</button></section>'
  $('signUnlock').querySelector('strong').textContent=title(z)
  $('confirmSignUnlock').onclick=()=>sheet.close()
  sheet.showModal()
}
export function interactSign(z) {
  const post=index.signs?.[z], p=state.players[seat]
  if(!post || p.region!==z) return
  const close=withinInteraction(Math.hypot(post[1]*tile+tile/2-p.pos[0],post[2]*tile+tile/2-p.pos[1]),'sign')
  waitingSign=state.scene.signs?.includes(z)?null:z
  if(close) send('axis',[0,0])
  if(close && waitingSign===null) openSignTravel()
  else send('sign',z)
}
