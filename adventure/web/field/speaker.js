// Who is speaking in a dialogue: name, colour, seat mark and portrait. The rules for names are in
// speakers.js.
import { tr } from '../i18n.js'
import { map, art, index, ids } from '../world.js'
import { grannyPortrait } from '../fog_art.js'
import * as speakers from '../speakers.js'
import { portrait as villager } from '../valley.js'
import { portrait, state, seat } from './context.js'
import { showPortrait } from './creature_card.js'

let lastWho=''
export function forgetSpeaker() { lastWho='' }
// Names are those of the source language, which identify people in every language; shown is the name to
// display.
export const whoIs=(name,title,form,shown=name)=>speakers.describe(name,title,{players:state?.players,scene:state?.scene,cards:index?.people,forms:map?.formNames||map?.forms,form,shown})
// Small mark after the name: 1P / 2P in couch play; alone, "you" only when the player speaks.
const seatMark=who=>who.kind!=='player'?'':document.documentElement.dataset.couch?(who.seat===seat?document.documentElement.dataset.couch:3-document.documentElement.dataset.couch)+'P':who.seat===seat?tr('你'):''
export const speakerNow=(name,title,shown)=>{const who=whoIs(name,title,null,shown);return {kind:who.kind,name:who.name,color:who.color,mark:seatMark(who)}}
export function showSpeaker(box,tag,name,title,form,shown=name) {
  const who=whoIs(name,title,name===title?form:null,shown), key=who.kind+name
  const changed=lastWho!==key
  lastWho=key
  speakers.dress(box,box.querySelector('header'),box.querySelector(tag),who,seatMark(who),changed)
  drawFace(box.querySelector('header canvas'),who,form)
}
// Portrait of a person, creature or hand-drawn figure, otherwise the first character of the name.
// None for narration and descriptions (unless the place brings its own creature).
function drawFace(canvas,who,form) {
  let look=who.look
  if(who.kind==='narrator'||who.kind==='scene')look=form||null
  canvas.hidden=look==null&&who.kind!=='person'
  if(canvas.hidden)return
  if(look==null)return speakers.initial(canvas,who)
  if(look==='shadow')return speakers.shadow(canvas)
  if(look==='granny')return grannyPortrait(art,canvas)
  if(look[0]==='@'){if(!villager(canvas,look.slice(1))&&!villager(canvas,who.id))speakers.initial(canvas,who);return}
  if(typeof look==='string'){
    if(showPortrait(canvas,look,portrait))return
    // The picture is not loaded: write the name first and replace it later.
    if(who.color)speakers.initial(canvas,who)
    if(ids[look]!=null)art.loadWild([look],['Idle']).then(()=>canvas.isConnected&&showPortrait(canvas,look,portrait)).catch(()=>{})
    return
  }
  portrait(canvas,Array.isArray(look)?art.dressed(...look):typeof look==='object'?art.dressed(look.look,look.outfit,look.accessories):look,false)
}
export const talkFace=box=>box.querySelector('header canvas:not([hidden])')
