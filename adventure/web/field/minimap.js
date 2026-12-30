// Maps and travel: the minimap, the region map and signposts. Drawing the maps is in signs.js.
import { tr } from '../i18n.js'
import {
  map, tile, index, region, indoor, view, model, couchPos
} from '../world.js'
import { coarse } from '../world/coarse.js'
import { cur } from '../world/regions.js'
import { goalHere, minimap, regionMap } from '../signs.js'
import * as pad from '../pad.js'
import { mapLight } from '../daylight.js'
import { $, send, state, seat, title } from './context.js'
import { gateShown, withinInteraction } from './nearby.js'

// The signpost just touched, until the server confirms that it is unlocked.
export let waitingSign=null
export function awaitSign(z) { waitingSign=z }
export function drawMap(canvas) {
  minimap(canvas,{terrain:coarse(cur),rows:map.rows,gates:map.gates.filter((g,i)=>gateShown(i)),tile,region,indoor,players:state.players,seat,
    pos:couchPos,view,signs:index.signs,unlocked:state.scene.signs,solo:state.solo,
    light:indoor?null:mapLight(state.scene.minutes,model?.look)})
}
// The whole region with the names of its doors and roads, for the map page.
function localMap(canvas) {
  const gates=map.gates.filter((g,i)=>gateShown(i)&&(g.kind==='door'||g.kind==='gate'))
  minimap(canvas,{terrain:coarse(cur),rows:map.rows,gates,tile,region,indoor,players:state.players,seat,pos:couchPos,view:null,signs:index.signs,
    unlocked:state.scene.signs,solo:state.solo,light:null,goal:goalHere(state.scene.goal,region,gates),sights:region===index.town?.zone?index.town.sights:[],names:g=>g.kind==='door'?g.name:title(g.to)})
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
  // Where to go in this region; for somebody who can fly the places far away come first.
  const here=indoor?'':'<canvas id="localMap" width="'+map.rows[0].length*9+'" height="'+map.rows.length*9+'" aria-label="'+title(region)+'"></canvas>'
  $('sheetBody').innerHTML='<section id="fullMap">'+(flying?'':here)+'<header class="mapHeading"><h3>' + tr('区域地图') + '</h3><small>' + tr('当前位置 · {place}', { place: title(region) }) +
    '</small></header>' + (flying?'<p class="mapFlyHint">' + tr('白羽翅膀 · 选择已解锁地点飞行') + '</p>':'') + '<div id="mapRegions"></div>'+(flying?here:'')+'</section>'
  drawRegionMap($('mapRegions'),flying,flying)
  if($('localMap'))localMap($('localMap'))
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
  if(close) send('axis',[0,0,-1])
  if(close && waitingSign===null) openSignTravel()
  else send('sign',z)
}
