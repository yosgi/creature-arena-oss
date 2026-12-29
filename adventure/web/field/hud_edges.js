// Where the partner arrow may appear: the page area without the controls on it.
import { $, state, seat } from './context.js'
import { talkBox } from './talk_box.js'

// The area for the partner arrow and the HUD parts it avoids: stick, action buttons, minimap, top
// bar. Measured from the DOM, so desktop, phone, TV and half screens need no layout of their own;
// measuring forces a reflow, hence every 250 ms at most. The area is that of #ui: the window, or
// this player's half when merged. In CSS pixels, converted to world coordinates when drawn.
// fixed: the same without the chapter card, for which the camera does not move (card_place.js).
let hudEdges=null, hudEdgesAt=-1e9, hudEdgesOf=''
function hudLayout() {
  const at=performance.now()
  const page=[state?.scene?.kind,!!state?.fight,state?.players?.[seat]?.region].join() // other buttons after a battle or in a room
  if(page===hudEdgesOf && at-hudEdgesAt<250 && hudEdges) return hudEdges
  hudEdgesOf=page
  hudEdgesAt=at
  const box=r=>[r.left,r.top,r.right,r.bottom]
  const area=$('ui')?.getBoundingClientRect()
  const avoid=[], fixed=[]
  for(const el of document.querySelectorAll('#ui button, #ui .stick, #fieldMoney, #wildFocus, #requestBar, #nav button, #episodeCard .epPaper, .catchCard.show .cr-card, #mapTag, #photoButton')){
    if(el.closest('dialog') && !el.matches('.cr-card') || el.hidden || el.closest('[hidden]') || getComputedStyle(el).visibility==='hidden') continue
    const r=el.getBoundingClientRect()
    if(!r.width || !r.height) continue
    avoid.push(box(r))
    if(!el.closest('#episodeCard, .catchCard')) fixed.push(box(r))
  }
  return hudEdges={safe:area?.width && area?.height?box(area):[0,0,innerWidth,innerHeight],avoid,fixed}
}
export function edgeRoom(view) {
  const {safe,avoid,fixed}=hudLayout(), k=view.w/innerWidth
  const world=([l,t,r,b])=>[view.x+l*k,view.y+t*k,view.x+r*k,view.y+b*k]
  return {safe:world(safe),avoid:avoid.map(world),fixed:fixed.map(world),talk:talkBox().map(world)}
}
