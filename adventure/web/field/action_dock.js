// The action keys at the lower right: which actions they carry now and how they are labelled.
// Which action wins is decided in actions.js.
import { tr } from '../i18n.js'
import { index, region } from '../world.js'
import * as actions from '../actions.js'
import * as mounts from '../mounts.js'
import { pickMate } from './mate.js'
import { reportMenu } from './menu_open.js'
import { storyActive } from './dialogue.js'
import { arriving } from './arriving.js'
import { formName } from './creature_card.js'
import { $, send, state, DIFFICULTY_LABEL } from './context.js'
import { target, inReach, facingTarget, interactPick, deskNear, crowded, busyHands, FRONT_KEEP } from './nearby.js'

// actions.decide chooses primary and secondary action among interaction target, wild creature,
// friend and counter; this places their buttons at the lower right. The button ids (#inspectPlace,
// #counter, #peerDuel, #challenge, #throwBall, #joinWild) are used by keyboard, controller and tests.
const ACTION_IDS={join:'joinWild',interact:'inspectPlace',counter:'counter',duel:'peerDuel',challenge:'challenge',throw:'throwBall',ride:'rideMain',rideSide:'rideSide',mate:'mateButton',ball:'eggBall'}
const BATTLE_LABEL={gym:tr('道馆对手'),boss:tr('首领'),elite:tr('精英'),legend:tr('传说宝可梦')}
function battleLabel(button,kind,difficulty,detail='') {
  const label=DIFFICULTY_LABEL[difficulty]
  if(label) button.dataset.difficulty=difficulty
  else delete button.dataset.difficulty
  setLabel(button,'duel',kind+(label?' · '+label:''),detail)
}
// What the friend's button does now (mate.js), or null.
export let mateNow=null
let joinId=null, joinAt=0 // the battle on the large key, and since when
let extra=null, extraAt=0 // the same for the third key
let large=null // what the large key stands for (actions.follow)
let kept=null // what the large key said when it was pressed too early, and the frame time of that press
let fell=null // the beaten creature: { id, at: since when it can be caught, calm: when the last press came too early }
// Never by mistake, and so never from a press that was remembered.
const CAREFUL=['challenge','throw','join','duel']
// A door counts too: behind it is another map.
const careful=()=>CAREFUL.includes(actionNow.primary) ||
  actionNow.primary==='interact' && !!(interactPick?.difficulty || interactPick?.kind==='door')
// What hides the keys until it is closed: menu, sheet, shop, talk, result, town game. When a frame last saw one.
const COVERS='dialog[open],.battle-result,#pause:not([hidden]),#evoCeremony.open,#townPlay.show,#reelGame.show:not(.helping)'
let coveredAt=-Infinity, resting=false
let resultAt=-Infinity // the same for the result of a battle
const AFTER_RESULT=2000 // ms in which one press more on "continue" opens no menu over the talk that follows
globalThis.requestAnimationFrame?.(function look(){
  requestAnimationFrame(look) // first: an error further down must not end this for good
  if(storyActive() || document.querySelector(COVERS)) coveredAt=performance.now()
  if(document.querySelector('.battle-result')) resultAt=performance.now()
  pressKept()
  reportMenu()
  // The keys that rest are pale meanwhile (css/field_hud.css). Those of --fresh rest only while they are new.
  const now=performance.now(), dock=$('actionDock')
  const fresh=large && careful() ? (now-large.since)/actions.UNREAD : 1
  const rest=Math.min((now-coveredAt)/actions.JOIN_AFTER, actionNow.primary==='throw' && fell ? (now-Math.max(fell.at,fell.calm))/actions.JOIN_AFTER : 1, fresh)
  for(const [name,part] of [['--rest',rest],['--fresh',fresh]]) {
    if(part<1) dock?.style.setProperty(name,(.35+.65*part).toFixed(2))
    else if(resting) dock?.style.removeProperty(name)
  }
  resting=rest<1
})
const FACE_TO_FACE=14 // pixels: two who stand in each other face each other
export let actionPrev=null, actionNow={primary:null,chip:null}
function setLabel(el,icon,verb,detail) {
  const key=icon+'|'+verb+'|'+detail
  // updateLife rewrites the counter button as plain text, so also check that the icon is there.
  if(el.dataset.label===key && el.firstChild?.className==='actIcon') return
  el.dataset.label=key
  el.replaceChildren()
  const i=document.createElement('i')
  i.className='actIcon'
  i.dataset.icon=icon
  const b=document.createElement('span')
  b.textContent=verb
  el.append(i,b)
  if(detail) {
    const small=document.createElement('small')
    small.textContent=detail
    el.append(small)
  }
}
const facingTo=(p,q)=>{
  const dx=q.pos[0]-p.pos[0], dy=q.pos[1]-p.pos[1]
  return Math.hypot(dx,dy)<FACE_TO_FACE || facingTarget(p.face,dx,dy)
}
// joining: the friend's battle that this trainer may join now, or nothing.
// The thing at the end of a counter, and the shop on the same spot: the shop has the key, unless the journal sends them
// to look at that thing (stories/lamplight.py).
export const deskFirst=a=>!!a.counter && deskNear && interactPick?.kind==='inspect' && !a.trip?.lamp?.at
export function layoutActions(s,me,x,y,dist,down,empty,joining) {
  const a=s.scene, peer=s.players[1-me]
  const fishing=!!a.lines[me], watches=!!a.trip?.mead?.crowd?.includes(me), full=!!a.trip?.hands||busyHands(a.play,me)||watches
  const r=full?{primary:watches&&interactPick?'interact':null,chip:null}:actions.decide({
    fishing,
    interact:actions.interactCandidate(interactPick),
    // No battle button for a trainer whom the lullaby put to sleep (stories/meadow_lullaby.py).
    wild:target && typeof a.trip?.mead?.doze?.[me]!=='number' && {d:dist(target),front:facingTarget(s.players[me].face,target[2]-x,target[3]-y,actionPrev==='challenge'?FRONT_KEEP:undefined),reach:inReach(target),down,rate:target[7],reason:target[9],empty},
    peer:peer && {couch:document.documentElement.hasAttribute('data-couch'),solo:s.solo,trip:a.trip,me:s.players[me],peer,region,
      busy:a.busy,fishing,d:Math.hypot(peer.pos[0]-x,peer.pos[1]-y)},
    riding:s.players[me].ride ? mounts.onLand(s.players[me]) ? 'land' : 'water' : false,
    counter:deskFirst(a) ? 'near' : false,
  },actionPrev)
  actionPrev=r.primary
  const rides=fishing||full?[]:mounts.pickRide(r,mounts.offers(index,a),interactPick?.kind,!!(r.primary||target),performance.now(),crowded)
  mateNow=fishing||full?null:pickMate(r,{b:a.trip?.bond,me,name:peer?.name||tr('好友'),moving:s.players[me].moving||peer?.moving,busy:!!target||!!a.joinWild||!!a.trip?.eggs?.hint?.[me]||!!a.trip?.eggs?.scene,scene:!!a.trip?.hush?.[me]||storyActive(),
    facing:!!peer && facingTo(s.players[me],peer),around:crowded})
  const ball=a.trip?.eggs?.ball?.[me]
  actions.ballChip(r,{ball,quiet:fishing||full||storyActive()})
  actions.joinFirst(r,!!joining && !fishing && !full)
  actionNow=r
  if(target && !down && fell?.id===target[0]) fell=null // on its feet again
  if(down && fell?.id!==target[0]) fell={id:target[0],at:performance.now(),calm:-Infinity}
  if(extra!==(r.extra||null)) { extra=r.extra||null; extraAt=performance.now() }
  for(const [act,id] of Object.entries(ACTION_IDS)) {
    const el=$(id), slot=r.primary===act?'primary':r.chip===act?'chip':r.extra===act?'extra':''
    if((el.dataset.slot||'')!==slot) {
      if(slot) el.dataset.slot=slot
      else delete el.dataset.slot
    }
    el.hidden=!slot
  }
  for(const [id,o] of rides) { $(id).dataset.quiet=o.quiet?'1':''; setLabel($(id),o.icon,o.label,''); $(id).onclick=()=>send('interact',o.value) }
  if(r.primary==='join' || r.chip==='join') {
    setLabel($('joinWild'),'duel',tr('一起打'),peer.name+' · '+joining.name)
    if(joinId!==joining.id) { joinId=joining.id; joinAt=performance.now() }
    $('joinWild').onclick=()=>send('joinWild',joining.id)
  } else joinId=null
  if(mateNow) {
    $('mateButton').dataset.quiet=mateNow.quiet?'1':''
    $('mateButton').classList.toggle('asked',!!mateNow.offer)
    setLabel($('mateButton'),'mate',mateNow.label,'')
  }
  if([r.chip,r.extra].includes('ball')) setLabel($('eggBall'),'ball',tr('让{name}出来', { name: formName(ball[1]) }),'')
  // While the friend fights no other battle begins: the key says what it does instead (Together.waits).
  const mate=a.trip?.mateFight, elsewhere=button=>{
    delete button.dataset.difficulty
    if(mate==='help') setLabel(button,'duel',tr('去帮忙'),peer?.name||'')
    else setLabel(button,'duel',tr('等一等'),tr('{name}还在战斗', { name: peer?.name||tr('好友') }))
  }
  if(interactPick) {
    const k=actions.OFFER_KINDS[interactPick.kind]
    const button=$('inspectPlace')
    if(interactPick.difficulty && mate) elsewhere(button)
    else if(interactPick.difficulty) battleLabel(button,BATTLE_LABEL[interactPick.battleKind]||tr('对手'),interactPick.difficulty,interactPick.detail)
    else {
      delete button.dataset.difficulty
      setLabel(button,interactPick.icon||k.icon,interactPick.verb||k.verb,interactPick.detail||'')
    }
  }
  if(target) mate?elsewhere($('challenge')):battleLabel($('challenge'),tr('野生宝可梦'),target[18])
  if(a.counter) setLabel($('counter'),'shop',r.primary==='counter'?(a.shopName||tr('商店')):tr('商店'),'')
  if([r.chip,r.extra].includes('duel')) setLabel($('peerDuel'),'duel',tr('邀请对战'),peer.name||'')
  // Name, level and catch rate of the wild creature show only while it holds one of the two keys,
  // above them.
  if(r.primary!=='challenge' && r.primary!=='throw' && !['challenge','throw'].some(act=>[r.chip,r.extra].includes(act))) $('wildFocus').textContent=''
  // The next stroke of the same work is the same button.
  const label=r.primary && [region,r.primary,$(ACTION_IDS[r.primary]).dataset.label,r.primary==='interact'?interactPick.kind:''].join(' ').replace(/[●○]+/,'')
  large=actions.follow(large,label,performance.now(),r.primary==='interact' && (actions.PLAIN.includes(interactPick.kind) || !!interactPick.water))
  pressKept()
}
// What a press on this key does now: 'works', 'waits' (it is remembered, and works in a moment if the key still
// says the same) or 'rests' (the key is pale, and the press was meant for something else).
// The third key rests while it is new, for it comes with "join" and lies where something else was. After
// something that covered them closed, these two rest as well, and so do throwing and battling on the large
// key: the last press was meant for "back" or "continue". A ball is not thrown with the last presses of the
// battle either. Talking, looking and doors answer at once, unless the large key said something else just now.
export function pressNow(slot,id,now=performance.now()) {
  const since=slot==='extra'?extraAt:id==='joinWild'?joinAt:id==='throwBall'?(fell?Math.max(fell.at,fell.calm):-Infinity):slot==='primary'&&id==='challenge'?-Infinity:null
  if(since!==null && now-Math.max(coveredAt,since)<actions.JOIN_AFTER) return 'rests'
  if(id==='mateButton' && !mateNow?.offer && now-resultAt<AFTER_RESULT) return 'rests'
  if(slot==='primary' && large && now-large.since<actions.UNREAD) return careful() ? 'rests' : 'waits'
  return 'works'
}
// Before any click in the dock, by key or finger.
export function tooEarly(e) {
  const key=e.target.closest?.('[data-slot]'), now=performance.now(), does=pressNow(key?.dataset.slot,key?.id,now)
  if(does==='works') return
  if(does==='waits') kept={key:large.key,at:now}
  else if(key.id==='throwBall' && fell && now-Math.max(coveredAt,fell.at)<actions.CALM-actions.JOIN_AFTER) fell.calm=now
  e.stopImmediatePropagation()
  e.preventDefault()
}
// The press that waited: works once if the large key says the same, else it is void. A battle may have begun
// meanwhile: its page has none of these keys, while what was last on them is still known here.
function pressKept() {
  if(!kept) return
  const now=performance.now(), open=actionNow.primary && state?.scene.kind==='field' && !arriving()
  const key=open && $(ACTION_IDS[actionNow.primary])
  const same=key && !key.hidden && large?.key===kept.key && coveredAt<kept.at
  if(same && now-large.since<actions.UNREAD) return
  kept=null
  if(same) key.click()
}
// A new page: no press on the one before counts here.
export function forgetPress() { kept=null }
// Target of the primary key: people and creatures get an outline, objects a ring at their feet.
// couch.js takes it every frame for the other layer (drawFocusFor in world/overlays.js).
export function ownFocus() {
  const primary=actionNow.primary || (actionNow.chip==='throw' ? 'throw' : null)
  return { primary: primary?.startsWith('ride') || ['mate','join'].includes(primary) ? null : primary, pick: actionNow.primary==='join' ? null : interactPick, wild: target?.[0] ?? null, difficulty: target?.[18] }
}
// Finds the button for controller and keyboard: 'primary', 'chip' or 'extra', only if visible.
// None while an arrival is dark.
export function actionButton(slot) {
  const el=document.querySelector('#actionDock [data-slot="'+slot+'"]')
  return el && !el.hidden && !arriving() ? el : null
}
