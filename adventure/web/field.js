// Interaction and interface of the field: builds the page's controls, applies every state from the
// server and turns taps into messages. The parts with a job of their own are in field/. The
// picture is world.js, which also owns region, map and camera; the modules here read those and
// change them only through its functions.
// game.js, couch.js and the tests import from this file only.
import { tr, idOf } from './i18n.js'
import * as life from './life.js'
import {
  map, art, tile, index, region, requested, indoor, view, effects, ids, couchPos, couchAct, look, opened, shut,
  resetWorld, requestRegion, loadArea, enterRegion, setMarker, markArrival, addEffect, bindField
} from './world.js'
import { signCard } from './signs.js'
import * as skills from './skills.js'
import * as gyms from './gyms.js'
import * as pad from './pad.js'
import * as shopUi from './shop.js'
import * as fishing from './fishing.js'
import * as school from './school.js'
import * as townUi from './town_games.js'
import { fieldSfx } from './story_music.js'
import { createTitles } from './titles.js'
import * as bay from './bay.js'
import { sounds as tideSounds } from './tide.js'
import * as mounts from './mounts.js'
import {
  $, clamp, send, beep, toast, hideToast, bindPage, state, seat, setState, title
} from './field/context.js'
import { fillIcons } from './field/creature_card.js'
import {
  target, selected, aim, select, interact, interactMessage, forgetInteract, gateShown, inReach, reachableWild,
  aimNear, catchLabel, onCourse, promptNear
} from './field/nearby.js'
import { cardWaits, dismissReward, joinCard, lateCard, reward, rewardOpen } from './field/reward.js'
import { placeTexts } from './field/place_texts.js'
import { arriving } from './field/arriving.js'
import { JUMP } from './world/arrival.js'
import { drawnAt, wildUnder } from './world/motion.js'
import { settings, MENU_PAGES, bindMenu, keepFocus, openMenu, subTabs } from './field/menu.js'
import {
  forgetStory, updatePledges, keepReading, storyDialogue, gymGreeting, storyActive, talkDone, updateStory,
  talkNow, holdChoice
} from './field/dialogue.js'
import {
  waitingSign, awaitSign, drawMap, regionMapKey, drawRegionMap, openMap,
  openSignTravel, openSignUnlock, interactSign
} from './field/minimap.js'
import {
  stopKey, localStops, inventory, updateWardrobe, openWardrobe, backpack, shop, updateFieldWallet,
  cycleBall
} from './field/bag.js'
import { openBook, ask, dropCrewHold, crewSync, crewPress, crewBack } from './field/crew.js'
import { guide, guideKey } from './field/guide.js'
import { actionNow, forgetPress, layoutActions, mateNow, ownFocus, tooEarly } from './field/action_dock.js'
import * as mate from './field/mate.js'
import * as bond from './world/bond.js'
import * as egg from './world/eggs.js'
import { edgeRoom } from './field/hud_edges.js'
import { placeCard } from './field/card_place.js'
import { bare } from './fog_dream.js'
// The drawing interface that game.js, couch.js and tests take from field.js (art.js takes initWorld
// / draw from world.js directly).
export {fx,storyForms,companionStep,splitCamera,focusPlan,couchCamera,couchPrompt} from './world.js'
export { formName, showPortrait, memberStats } from './field/creature_card.js'
export {
  INTERACTION_REACH, withinInteraction, standOff, TALK_BONUS, KEEP_INTERACT, livingSpot,
  aimWild, facingTarget, pickInteract, KEEP_TARGET, pickWild
} from './field/nearby.js'
export { cardWaits, dismissReward, rewardOpen } from './field/reward.js'
export { menuPage, openMenu, keysChanged, turnMenu } from './field/menu.js'
export {
  readOn, resultClosed, lineHeld, choosing, storyTicket, choiceKeys, holdChoice, holdView, holdHint, holdNames, holdsAlone, pressStuck, storyActive, talkInfo, talkTogether, talkWaits, talkHeld, talkGo, talkShown, talkComing, leaveChoices, talkPartner, talkPress, storyKey,
  talkNext
} from './field/dialogue.js'
export { freedLine, duplicates, quoteMatches, askNonceNow, crewShortcut } from './field/crew.js'
export { scrollGuide } from './field/guide.js'
export { actionButton } from './field/action_dock.js'
export { missed as actionMissed } from './field/mate.js'
export { arriving } from './field/arriving.js'
export { battleUI, updateBattle } from './field/battle_bar.js'

let lastSigns=null, lastWarp=null
let notice, lastCode, pendingUntil = 0, lastGain = null
export function couchInfo() {
  if (region < 0 || region !== state?.players[seat].region || !view) return null
  return { region, indoor: !!indoor, apart: !!state.scene.trip?.apart, pos: couchPos, act: couchAct, focus: ownFocus(), talk: talkNow() }
}
// What only this page knows and the couch host draws: key hints overhead, outline of the action
// target, the selected wild creature (needs no camera yet). gate for titles.js comes from game.js:
// pause, evolution and loading screens, and the couch host page.
let titleGate={blocked:()=>false,host:()=>null,seat:0}
export const bindTitles=gate=>{titleGate=gate}
const overlays='dialog[open],#catchReward.show,#signCard.show,#evoCeremony.open,#reelGame.show:not(.helping)'
const outdoorTitle=z=>title(z)
outdoorTitle.outdoors=()=>index?.zones.length??0
const titles=createTitles({send:(...a)=>send?.(...a), beep:cue=>beep?.(cue), talking:storyActive,
  blocked:()=>document.hidden||state?.scene.kind!=='field'||!!state.fight||storyActive()||!!document.querySelector(overlays)||rewardOpen()||titleGate.blocked(),
  drawn:()=>!!view && opened(), names:outdoorTitle, table:()=>index?.titles, ids:()=>index.regionIds, host:()=>titleGate.host(), seat:()=>titleGate.seat, place:placeCard})
// The confirm key puts the title card away first. Next to something to interact with it returns
// false, so the same press also does what the button says. With only a wild creature near, the
// press just closes the title, so that skipping it never starts a battle.
export const titleSkip=()=>titles.skip() && actionNow.primary!=='interact'
// A line in the water, or a beaten creature waiting for the ball: the hands know where the keys are.
export const occupied=()=>!!state?.scene.lines?.[seat] || !!target?.[8]
export function drawInfo() {
  return { act: couchAct, focus: ownFocus(), target, talk: talkNow() }
}
// Current room code. Counters kept per room (haulSeen for catch cards, lastGain for reward cards)
// are cleared on a change of room, but not when reconnecting to the same one, so pending cards
// still appear.
let roomCode = null
export function room(code) {
  unsaid=true  // the server counts every connection as an arrival
  if(code===roomCode) return
  roomCode=code
  lastGain=keptGain=null
  texts.forget()
  dropNotices()
  titles.reset()
  fishing.forget()
  townUi.hide()
}
export function reset() {
  roomCode=null
  lastGain=keptGain=null
  texts.forget()
  dropNotices()
  titles.reset()
  fishing.forget()
  townUi.hide()
  resetWorld()
  $('ui').classList.remove('indoors','story-talking')
  forgetStory()
  setState(null,seat)
  aim(null)
  select(null)
  lastCode = null
  clearTimeout(notice)
  dismissReward()
  pendingUntil = 0
  lastSigns = lastWarp = stood = place = null
  waiting = false
  unsaid = true
  awaitSign(null)
}
const texts=placeTexts()
// A region whose data came while the buttons of the field were gone (a battle): entered once they are back.
let missed=null
function changeRegion(z) {
  missed=null
  if(texts.enter(z)) hideToast()
  requestRegion(z)
  awaitSign(null)
  aim(null)
  select(null)
  forgetInteract()
  clearTimeout(notice)
  dismissReward()
  $('atlas').lastChild.textContent=title(z)
  $('atlas').disabled=$('fieldMenu').disabled=$('journalQuick').disabled=true
  $('inspectPlace').hidden=true
  $('ui').classList.toggle('indoors',z>=index.zones.length)
  loadArea(z).then(data=>{
    if(requested!==z) return
    if(!$('atlas')) { missed=z; return }
    enterRegion(z,data)
    $('atlas').disabled=$('fieldMenu').disabled=false
    update(state,seat)
  }).catch(()=>{
    if(requested!==z) return
    if(!$('atlas')) { missed=z; return }
    toast(tr('地图载入中断，正在重试'))
    setTimeout(()=>{ if(requested===z) $('atlas') ? changeRegion(z) : missed=z },1800)
  })
}
function updateLife(a) {
  const cast=a.lines[seat], sheet=$('fieldSheet'), panel=a.conversation
  if(a.bag) {
    shopUi.hud(a,$('ui'))
    updateFieldWallet(a)
  }
  $('counter').hidden=!a.counter
  if(a.counter) $('counter').textContent=a.shopName||tr('商店')
  $('fieldMenu').disabled=$('atlas').disabled=$('journalQuick').disabled=!!cast
  $('journalQuick').hidden=!a.trip
  $('ui').classList.toggle('fishing',!!cast)
  // fishing.js handles nibbles and bites, the reeling game and the catch card. Beside a friend who
  // reels one in, their line comes with a prompt too.
  fishing.update(cast||a.lines.find(l=>l?.game)||null,a.haul,!cast)
  const reel=$('reel'), fight=cast?.phase==='fight'
  reel.hidden=!cast || fight
  $('cutLine').hidden=!fight
  if(cast) {
    reel.classList.toggle('gold',fishing.biting() || fight)
    reel.textContent=fishing.label(cast)
    reel.dataset.quiet=fight || fishing.biting() ? '' : '1' // nothing to press yet: no hint over the head
  } else { reel.classList.remove('gold'); delete reel.dataset.bob }
  if(sheet.open && $('bagTime')) {
    $('bagTime').textContent=life.clockLabel(a.minutes,a.day)
    if($('inventory')) {
      if($('inventory').dataset.items!==shopUi.inventoryKey(a)) keepFocus($('inventory'),()=>inventory(a))
      shopUi.tickInventory(a)
    }
  }
  if(sheet.open && $('wardrobe') && !$('conversation') && $('wardrobe').dataset.items!==shopUi.wardrobeKey(a)) updateWardrobe(a)
  if($('invitation')) $('invitation').textContent=state.solo?'':a.invitation?tr('好友想休息到 {invitation} 点', { invitation: a.invitation }):tr('和好友选同一时间就能一起休息。')
  if(!panel) {
    if(sheet.dataset.talk) {
      delete sheet.dataset.talk
      if(sheet.open && $('conversation')) sheet.close()
    }
    return
  }
  if(sheet.dataset.talk===String(panel.id)) return
  // Redrawn after a purchase: the cursor stays on the row just bought, ready to buy again.
  const padBuy=pad.marked()?.dataset.buy, buyFocus=padBuy??document.activeElement?.dataset?.buy
  sheet.dataset.talk=panel.id
  if(!panel.message) beep(panel.offers||panel.goods?'shopBell':'talk',0,0,{voice:'person'})
  if(!panel.offers && !panel.goods){
    storyDialogue('conversation',panel.name,panel.text,'',[],{who:idOf(panel)})
    return
  }
  $('sheetBody').innerHTML='<section id="conversation"><h3>'+panel.name+'</h3><p>'+panel.text+'</p></section>'
  if(panel.offers){
    shop(a,panel,buyFocus===undefined?'':padBuy!==undefined?'pad':'focus')
    const focused=buyFocus!==undefined&&$('shop')?.querySelector('[data-buy="'+buyFocus+'"]:not(:disabled)')
    if(focused&&padBuy!==undefined)pad.mark(focused)
    else if(focused)focused.focus({preventScroll:true})
  }
  else if(panel.goods) {
    const [name,cost,description]=panel.goods
    $('conversation').insertAdjacentHTML('beforeend','<div class="wares"><strong>' + name + '</strong><p>' + description + '</p><small>' +
      tr('剩余 {coins} 金币　{message}', { coins: a.coins, message: panel.message }) + '</small><button class="gold" id="purchase">' +
      (a.coins<cost?tr('零钱不足'):tr('购买 · {cost} 金币', { cost })) + '</button></div>')
    $('purchase').disabled=a.coins<cost
    $('purchase').onclick=()=>{ if(shopUi.buyRests()) return; $('purchase').disabled=true; send('buy',panel.id) }
  }
  if(!sheet.open){
    sheet.showModal()
    // Not on something to buy: the presses of the talk would pay for it.
    shopUi.shopOpens(sheet)
    if(!$('sheetBody').querySelector('.boutique')||!document.activeElement?.matches('#sheetBody button:not(#purchase)')) $('closeSheet').focus({preventScroll:true})
  }
}
// Interaction state the picture needs (bindField in world.js).
bindField({target:()=>target, focus:ownFocus, gateShown, edgeRoom, talk:()=>talkNow()})
bindMenu([
  ['bag',tr('背包'),backpack], ['wardrobe',tr('衣柜'),openWardrobe], ['team',tr('队伍'),openBook], ['journal',tr('手记'),guide],
  ['map',tr('地图'),openMap], ['settings',tr('设置'),settings],
])
export function mount(ui, transmit, message, sound, icon, evolving, hush) {
  // Interacting with someone or something dismisses the title card.
  bindPage({send:(action,value)=>{ if(['site','interact','goal'].includes(action))titles.skip(); return transmit(action,value) },
    toast:message,hideToast:hush,beep:sound,portrait:icon,evolve:evolving})
  keepReading()
  forgetPress()
  inMenu=false
  ui.classList.remove('story-talking')
  ui.innerHTML='<div id="fieldNav"><button id="atlas"><canvas width="150" height="90"></canvas><span></span></button><button id="fieldMenu" aria-haspopup="dialog" aria-label="' + tr('菜单') + '"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 6h16M4 12h16M4 18h16" stroke="currentColor" stroke-width="2.5" stroke-linecap="round"/></svg><span class="word">' +
    tr('菜单') + '</span></button><button id="journalQuick" aria-haspopup="dialog" title="' + tr('手记（J）') +
    '" aria-label="' + tr('手记') + '" hidden><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 6C9 3 5 3 2 4v14c4-1 7 0 10 2 3-2 6-3 10-2V4c-3-1-7-1-10 2v14" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round"/></svg><span class="word">' +
    tr('手记') + '</span></button><div id="fieldWallet"><div id="fieldMoney"><span>' + tr('金币') +
    '</span><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="10" fill="#e8b447" stroke="#ffe4a0" stroke-width="2"/><path d="M12 6l4 6-4 6-4-6Z" fill="#fff1b2"/></svg><strong></strong></div><button id="quickBall" aria-label="' +
    tr('切换球') + '"></button></div></div><section id="requestBar" hidden><span id="requestText"></span><small id="requestHow" hidden></small><button class="gold" id="acceptTrip">' + tr('接受') +
    '<small class="keyHint">C</small></button><button id="declineTrip">' + tr('婉拒') +
    '</button></section><button id="reel" hidden></button><button id="cutLine" hidden>' + tr('剪线') +
    '</button><div class="stick" id="stick"><div></div></div><section class="catchControls" id="actionDock"><div id="wildFocus"></div><div class="actionGrid"><button id="sneak">' +
    tr('潜行') +
    '</button><button id="joinWild" hidden></button><button id="inspectPlace" hidden></button><button id="counter" hidden></button><button id="peerDuel" hidden></button><button id="rideMain" hidden></button><button id="rideSide" hidden></button><button id="mateButton" hidden></button><button id="eggBall" hidden></button><button id="challenge" hidden><i></i><span>' +
    tr('挑战') + '</span></button><button id="throwBall" hidden><i></i><span>' + tr('投球') +
    '</span></button></div></section><figure id="storyPhoto" hidden><canvas width="320" height="174" role="img" aria-label="' + tr('照片') +
    '"></canvas></figure><section id="storyDialogue" role="region" aria-label="' + tr('剧情对话') +
    '" hidden></section><dialog id="fieldSheet"><nav id="fieldMenuTabs" aria-label="' + tr('菜单分页') + '">' +
    MENU_PAGES.map(([id,label])=>'<button data-menu-page="'+id+'">'+label+'</button>').join('') +
    '</nav><div id="sheetBody"></div><button id="closeSheet">' + tr('返回') + '</button></dialog>'
  $('counter').onclick=()=>send('interact','counter')
  $('fieldMenu').onclick=()=>openMenu()
  $('journalQuick').onclick=()=>openMenu('journal')
  $('quickBall').onclick=cycleBall
  for(const tab of $('fieldMenuTabs').children) tab.onclick=()=>openMenu(tab.dataset.menuPage)
  $('actionDock').addEventListener('click',tooEarly,true)
  $('reel').onclick=pullUp
  // On a phone it lies where the rod button was a moment ago.
  $('cutLine').onclick=()=>{ if(!fishing.hasty()) send('reel','cut') }
  townUi.mount(send,beep,art,ids)
  fishing.mount(send,beep,new Proxy({},{get:(_,k)=>map?.forms?.[k]||map?.names?.[k]}))
  const dialog=$('fieldSheet')
  // While merged, this page's box is transparent: real clicks and taps on it are ignored, .click()
  // from code works.
  for(const el of [dialog,$('storyDialogue')])el.addEventListener('click',e=>{
    if(e.isTrusted&&document.body.dataset.talk){e.stopPropagation();e.preventDefault()}
  },true)
  dropCrewHold()
  dialog.addEventListener('pointerdown',crewPress,true)
  dialog.onclose=()=>{
    if(dialog.querySelector('#gymGreeting')&&state?.scene?.gymGreeting)send('gymReady',state.scene.gymGreeting.id)
    if(dialog.dataset.talk)send('bye')
  }
  $('atlas').onclick=()=>openMenu('map')
  // Long-distance platform of the central station: opens the map to travel to any unlocked
  // signpost.
  $('inspectPlace').onclick=()=>{if(interact?.site==='long_train')openSignTravel();else if(interact?.sign!==undefined)interactSign(interact.sign);else if(interact!==null) send(...interactMessage(interact))}
  $('closeSheet').onclick=()=>{ if(!crewBack()) dialog.close() }
  dialog.addEventListener('cancel',e=>{ if(crewBack())e.preventDefault() })
  dialog.addEventListener('click',e=>{
    if((!$('signTravel') && !$('signUnlock')) || e.target!==dialog) return
    const r=dialog.getBoundingClientRect()
    if(e.clientX<r.left || e.clientX>r.right || e.clientY<r.top || e.clientY>r.bottom) dialog.close()
  })
  $('sneak').onclick=()=>send('sneak')
  function attempt(action) {
    if (!inReach(target) || (action==='throw' && !target[7])) return
    select(target[0])
    pendingUntil=performance.now()+450
    $('challenge').disabled=$('throwBall').disabled=true
    send(action,selected)
  }
  $('challenge').onclick=()=>attempt('challenge')
  $('throwBall').onclick=()=>attempt('throw')
  $('peerDuel').onclick=()=>send('duel')
  $('mateButton').onclick=()=>mate.press(mateNow)
  $('eggBall').onclick=()=>{ const ball=state?.scene.trip?.eggs?.ball?.[seat]; if(ball)send('egg',['ball',ball[0]]) }
}
// waiting: an arrival is still dark. stood: where this player was in the last state.
let waiting=false, stood=null
// Whether the server still has to hear that this player sees the place: its scenes wait for that.
let unsaid=true
// The map of the last state, although perhaps not loaded yet.
let place=null
// Notices of the server still to be shown: { message, dark, full }. One heard in the dark belongs to
// that arrival: it gets its full time once the picture is open, and stays behind when the map changes
// first. Any other shows at once in place of the last one, or as soon as those had their time.
let notices=[], noticeAt=0
const NOTICE_MS=2400 // while another one waits; the last one stays until it is read (readingTime)
function dropNotices() { notices=[]; noticeAt=0 }
function hearNotice(message,dark) {
  if(texts.fresh(message)) notices.push({message,dark,full:dark})
  // The same one again, now perhaps marked as told.
  else if(message && notices.at(-1)?.message[0]===message[0]) notices.at(-1).message=message
}
// On a new map: what was heard while the last one was in view still comes, after this arrival.
function carryNotices() {
  notices=notices.filter(n=>!n.dark)
  for(const n of notices) n.full=true
  noticeAt=0
}
function showNotices(now=performance.now()) {
  while(notices.length && now>=noticeAt) {
    const {message:[,text,cue,told],full}=notices.shift()
    if(cue==='unsaid') { hideToast(); continue } // it is no longer so (wild.py: unsay)
    if(!told)toast(cue==='invitation'?townUi.keyed(text,state.scene.invited):text)
    beep(cue==='invitation'?'notice':cue||'notice')
    noticeAt=full ? now+(told?500:NOTICE_MS) : 0
  }
}
// A creature gained while an arrival is dark gets its card afterwards. What the first state after opening the page already holds is an old one.
let keptGain=null
function keepGain({gain}) {
  if(lastGain===null) lastGain=gain?gain[0]:0
  else if(gain && gain[0]!==lastGain) keptGain=gain
}
// Every frame: shows what waited for the picture, from its beginning.
export function resume(s,me) {
  if((waiting || notices.length) && !arriving()) waiting ? update(s,me) : showNotices()
}
export function update(s,me) {
  setState(s,me)
  const p=s.players[me], [x,y]=p.pos, a=s.scene
  if(place!==p.region && place!==null) carryNotices()
  place=p.region
  // The server repeats a notice for only four seconds, a gain for eight.
  if (p.region!==region) {
    hearNotice(a.notice,true)
    keepGain(a)
    titles.arrive(p.region,a.trip?.title)
    $('ui').classList.add('arriving')
    unsaid=true
    if(requested!==p.region || missed===p.region) changeRegion(p.region)
    return
  }
  $('ui').classList.toggle('indoors',indoor)
  const away=bare(state.scene.trip,seat)
  $('ui').classList.toggle('veiled',away)
  // On a shared screen the photo button belongs to the page around both.
  try{ if(parent!==window) parent.document.body.toggleAttribute('data-veiled'+seat,away) }catch{}
  if(stood?.[0]===p.region && Math.hypot(stood[1]-x,stood[2]-y)>JUMP) { shut(); unsaid=true }
  stood=[p.region,x,y]
  if(lastWarp!==null && a.warped!==lastWarp) { markArrival(); unsaid=true }
  lastWarp=a.warped
  const dark=arriving()
  $('ui').classList.toggle('arriving',dark)
  if(dark) {
    if(!waiting) holdChoice(null)
    waiting=true
    hearNotice(a.notice,true)
    keepGain(a)
    // A fresh page shows money and balls at once, not empty frames.
    if(a.bag && !$('quickBall').dataset.ball) updateFieldWallet(a)
    drawMap($('atlas').firstChild)
    unsaid=true
    return
  }
  waiting=false
  if(unsaid) { unsaid=false; send('here',['seen',p.region]) }
  hearNotice(a.notice,false)
  // A newly unlocked signpost shows a small card; travelling fades in, also within a region.
  const signKey=seat+':'+(a.signs||[]).join(',')
  if(lastSigns && lastSigns.split(':')[0]===String(seat)) {
    const before=lastSigns.split(':')[1].split(',')
    for(const z of a.signs||[]) if(!before.includes(String(z)) && z!==waitingSign) { signCard(index.signs[z][3]); beep('notice') }
  }
  lastSigns=signKey
  if(waitingSign!==null && a.signs?.includes(waitingSign)) {
    const z=waitingSign
    awaitSign(null)
    openSignUnlock(z)
    beep('notice')
  }
  updateLife(a)
  townUi.update(s,me,index)
  skills.update(a,beep)
  gyms.update(a,beep)
  bond.sounds(s,me,beep)
  egg.sounds(s,me,beep)
  if(!p.ride)fieldSfx(p,a,map.rows,tile,indoor,beep,look(region))
  mounts.sounds(p,me,(cue,options)=>beep(cue,0,0,options))
  // Shipwreck Bay: beam, collapsing houses and cries sound by the server clock, softer with
  // distance from the village. Cutscenes hide the buttons.
  bay.sounds(s,performance.now()/1000,me,clamp(1-(Math.hypot(x-1220,y-840)-260)/700,0,1),(cue,volume)=>beep(cue,0,0,{volume}))
  tideSounds(s,performance.now()/1000,me,beep)
  $('ui').classList.toggle('in-scene',!!(a.trip?.bay?.scene||a.trip?.tide?.scene||a.trip?.tide?.petting)?.seats.includes(me))
  // Beside Ampharos in the evening whoever has seen enough may get up (stories/lamplight.py).
  $('ui').classList.toggle('may-rise',!!a.trip?.spots.some(s=>s.id==='lamp_rise'))
  if(a.trip)tripUpdate(a.trip)
  school.sfx(a.trip?.school,beep)
  gymGreeting(a.gymGreeting)
  const hush=a.trip?.hush?.[me] || onCourse(p)
  const nearbyBattle=!hush && a.joinWild
  promptNear(x,y)
  showNotices()
  const dist = m=>Math.hypot(m[2]-x,m[3]-y)
  aimNear(x,y)
  const can=!a.lines[me] && inReach(target) && !a.busy && performance.now()>=pendingUntil
  // The server switches to the next ball in stock by itself; keep label and count in step.
  const balls=shopUi.ballInfo(a,index)
  const down=target?.[8], empty=balls.empty
  $('challenge').disabled=!can || !!down
  $('throwBall').disabled=!can || !target?.[7] || empty
  $('throwBall').lastChild.textContent=balls.label
  const throwIcon=$('throwBall').firstChild
  if(throwIcon.dataset.ball!==balls.kind) {
    throwIcon.dataset.ball=balls.kind
    throwIcon.innerHTML=shopUi.itemIcon(balls.kind,index)
  }
  $('sneak').setAttribute('aria-pressed',p.sneak)
  $('sneak').textContent=p.sneak?tr('潜行中'):tr('潜行')
  $('sneak').hidden=!!p.ride && !mounts.onLand(p)
  $('wildFocus').textContent=empty && target && !down?tr('{name} Lv.{level} · 没球了', { name: map.names[target[1]], level: target[6] }):
    empty && down?tr('{name} · 趴下了\n精灵球用完了', { name: map.names[target[1]] }):catchLabel(target,p)
  layoutActions(s,me,x,y,dist,down,empty,nearbyBattle)
  mate.updateMate(storyActive()||$('fieldSheet').open)
  $('atlas').lastChild.textContent=title(region)
  drawMap($('atlas').firstChild)
  const mapContainer=$('mapRegions')||$('signposts')
  if(mapContainer && $('fieldSheet').open && mapContainer.dataset.mapKey!==regionMapKey(a)) {
    const flying=mapContainer.id==='mapRegions' && a.canFly && !indoor
    drawRegionMap(mapContainer,mapContainer.id==='signposts'||flying,flying)
  }
  if ($('exits') && $('fieldSheet').open && $('exits').dataset.stops!==stopKey(a)) {
    for(const node of $('exits').querySelectorAll('.localStop')) node.remove()
    localStops(a)
  }
  // Creatures gained without a throw (invitations, gifts) show the same card; old records seen on
  // connecting do not.
  const gain=a.gain || keptGain
  keptGain=null
  if(gain && lastGain!==null && gain[0]!==lastGain) {
    const [,,key,level,shiny,fresh,boxed,count,source,rare,rarity,n]=gain
    joinCard({key,level,shiny,fresh,boxed,count,rare,source,rarity,n})
  } else lateCard()
  if(gain || lastGain===null) lastGain=gain?gain[0]:0
  a.events.forEach((event,i)=>{
    if (!event || effects.some(f=>f.seat===i && f.event[0]===event[0])) return
    const [,result,key]=event
    addEffect(i,event)
    if (i!==me) return
    const code=event[0]+'-'+event[7]
    if(code===lastCode) return
    lastCode=code
    beep('throw')
    ;[1,2,3].forEach(n=>beep('wobble',0,.34+n*.18,{index:n}))
    const stillDown=a.wild.some(m=>m[1]===key && m[8])
    clearTimeout(notice)
    notice=setTimeout(()=>{
      if(result==='caught') {
        const [,,key,,,,,,coins,boxed,fresh,level,shiny,count,rare,rarity]=event
        reward({key,coins,boxed,fresh,level,shiny,count,rare,rarity})
        beep('caught')
      } else {
        toast(stillDown?tr('{name} 挣脱了！再投一次', { name: map.names[key] }):tr('{name} 挣脱了！先对战', { name: map.names[key] }))
        beep('escaped')
      }
    },915)
  })
}

// Pull the rod up, telling what this page shows: its float may go under a little before the server's.
function pullUp() { send('reel',fishing.biting()?'bite':null) }

export function tap(e) {
  if(!view || !state || townUi.active() || arriving()) return
  const x=Math.round(view.x+e.clientX*view.w/innerWidth), y=Math.round(view.y+e.clientY*view.h/innerHeight)
  const i=Math.floor(x/tile), j=Math.floor(y/tile)
  if(gyms.steering(state.scene)) return send('move',[x,y])
  const device=gyms.tapped(state.scene,x,y)
  if(device) return send('gym',device)
  if(state.scene.lines[seat]) {
    const {x:a,y:b}=state.scene.lines[seat]
    if(fishing.active()) return
    if(Math.hypot(a*tile+12-x,b*tile+12-y)<32) pullUp()
    else if('.,=+'.includes(map.rows[j]?.[i])) send('move',[x,y])
    return
  }
  if(state.players[seat].ride && !mounts.onLand(state.players[seat])) {
    // While riding on water a tap on it swims there, and a tap on a creature in it approaches.
    const m=wildUnder(state.scene.wild.filter(q=>q[19]),x,y,26)
    if(m) { select(m[0]); return send('approach',m[0]) }
    setMarker([x,y,performance.now()/1000])
    return send('move',[x,y])
  }
  for(const s of state.scene.trip?.spots||[]){
    if(Math.hypot(x-s.x*24-12,y-s.y*24+2)<19 || gyms.tapsLeader(state.scene,s,x,y))return s.id==='long_train'&&interact?.site===s.id?openSignTravel():send('site',s.id)
  }
  for(const [key,a,b] of state.scene.trip?.eggs?.here||[]) if(Math.hypot(x-a*24-12,y-b*24+2)<19) return send('site',key)
  const post=!indoor && index.signs?.[region]
  if(post && Math.abs(x-post[1]*24-12)<13 && y>post[2]*24-16 && y<post[2]*24+22) return interactSign(region)
  for(const [n,,,u,v] of state.scene.people) {
    if(Math.abs(u*24+12-x)<14 && y>=v*24-27 && y<=v*24+16) return send('interact',{talk:n})
  }
  const keeper=state.scene.keeper
  if(keeper && Math.abs(keeper[3]*24+12-x)<14 && y>=keeper[4]*24-27 && y<=keeper[4]*24+16) return send('interact','counter')
  if(indoor) {
    const prop=map.furniture.findIndex(([,u,v,w,h])=>i>=u && i<u+w && j>=v && j<v+h)
    if(prop>=0) return send('interact',{prop})
    // The pictures are taller than their cells: a tap on the upper part means the thing as well.
    const tall=map.rows[j]?.[i]==='#'?map.furniture.findIndex(([,u,v,w])=>i>=u && i<u+w && j<v && j>=v-2):-1
    if(tall>=0) return send('interact',{prop:tall})
  }
  const [inspectX,inspectY]=map.inspect||[5,2]
  if (indoor && j>=Math.max(0,inspectY-2) && j<=inspectY && Math.abs(i-inspectX)<3) return send('interact','inspect')
  const small=!indoor && (state.scene.play||[]).find(p=>Math.abs(x-p.x*24-12)<22 && y>p.y*24-20 && y<p.y*24+26)
  if(small) return send('interact',{play:small.id})
  const obstacle=!indoor && skills.at(state.scene,i,j)
  if(obstacle) return send('interact',{skill:obstacle.id})
  const door=map.gates.findIndex(g=>{
    const dx=x-(g.x*tile+12),dy=y-(g.y*tile+12)
    if(g.kind==='door') return Math.abs(dx)<49 && dy<=6 && dy>=-96
    return Math.abs(dx)<19 && dy>=-26 && dy<=14
  })
  if(door>=0) return send('interact',door)
  const m=wildUnder(state.scene.wild,x,y,17,9)
  if(!indoor && !m) {
    const hit=map.rows[j]?.[i]
    if(hit && 'TR~'.includes(hit)) return send('interact',[i,j])
    if(map.rows[j+1]?.[i]==='T') return send('interact',[i,j+1])
  }
  select(m?.[0])
  if (reachableWild(m,...state.players[seat].pos)) return send('axis',[0,0,-1])
  const dest=m?[m[2],m[3]]:[x,y]
  if(!'.,=+'.includes(map.rows[Math.floor(dest[1]/tile)]?.[Math.floor(dest[0]/tile)])) return
  setMarker([...(m ? drawnAt(m) : dest),performance.now()/1000])
  if (m) send('approach',m[0])
  else send('move',dest)
}
export function turnTab(dir){
  if(!$('fieldSheet')?.open || ask)return false
  const tabs=subTabs(), at=tabs.findIndex(b=>b.classList.contains('gold'))
  if(at<0)return false
  const to=(at+dir+tabs.length)%tabs.length, onTab=tabs.includes(pad.marked())
  tabs[to].click()
  // The cursor goes to what the new page is about, or the first thing in it.
  if(onTab)pad.clear()
  return true
}

let departed=0 // the last time the friend was about to leave
// The key that answers a friend's question opens the journal while there is none. A press just after the
// question came was meant for the journal.
const NEW_QUESTION=800 // ms
let question='', askedAt=-Infinity
export const answerable=(now=performance.now())=>now-askedAt>=NEW_QUESTION
export function asks(key,now=performance.now()) {
  if(key && key!==question) askedAt=now
  question=key
}
let called=false // whether the friend had their time to answer
let inMenu=false // where the bar is now
// The menu lies over everything else on the page and takes the keys, so a friend's question moves into it.
function placeRequest(bar,sheet) {
  const inside=!!sheet.open && !sheet.querySelector('.storyDialogue')
  if(inside===inMenu) return
  inMenu=inside
  if(inside) sheet.insertBefore(bar,$('sheetBody'))
  else $('reel').before(bar)
}
function tripUpdate(a){
  // An opening dialogue waits until the title card is gone.
  if(titles.update(region,a.title,a.point))a.point=null
  const sheet=$('fieldSheet'), point=a.point, v=a.invited
  crewSync()
  if(sheet.open && $('guide') && $('guide').dataset.signature!==guideKey(a))guide($('guide').dataset.tab)
  updatePledges(a.pledges)
  updateStory(point)
  const bar=$('requestBar')
  placeRequest(bar,sheet)
  bar.hidden=!v
  asks(v && v.host!==seat ? 'invited '+v.ticket : a.departing ? 'along '+a.departing.ticket : '')
  bar.classList.remove('told')
  $('declineTrip').hidden=false
  // In the menu the keys turn and close its pages.
  $('requestHow').textContent=tr('在这里选，或关上菜单再答')
  $('requestHow').hidden=!inMenu || !(v ? v.host!==seat : a.departing)
  if(v){
    const incoming=v.host!==seat
    $('acceptTrip').hidden=!incoming
    $('declineTrip').classList.toggle('cancel',!incoming)
    $('declineTrip').textContent=incoming?tr('婉拒'):tr('取消')
    $('requestText').textContent=(incoming?tr('邀请'):tr('等待回应'))+' · '+v.name+' '+v.left+'s'
    $('acceptTrip').onclick=()=>send('reply',[v.ticket,true])
    $('declineTrip').onclick=()=>send('reply',[v.ticket,false])
    $('acceptTrip').firstChild.data=tr('接受')
  } else if(a.departing) {
    // The friend stands at an exit: one press, and both are there.
    bar.hidden=false
    $('acceptTrip').hidden=false
    $('declineTrip').classList.remove('cancel')
    $('acceptTrip').firstChild.data=tr('跟上')
    $('declineTrip').textContent=tr('等一下')
    $('requestText').textContent=a.departing.text
    for(const [id,yes] of [['acceptTrip',true],['declineTrip',false]])$(id).onclick=()=>{
      send('along',[a.departing.ticket,yes])
      if(yes && inMenu) sheet.close()
    }
    if(departed!==a.departing.ticket) { departed=a.departing.ticket; beep('notice') }
  } else if(a.waiting) {
    // Whoever called the friend always reads how it stands, and when the next press takes both along.
    bar.hidden=false
    bar.classList.add('told')
    $('acceptTrip').hidden=$('declineTrip').hidden=true
    $('requestText').textContent=a.waiting.text
  }
  const calls=!!a.waiting?.ready
  if(calls && !called) beep('notice')
  called=calls
}

// Reeling with controller or keyboard uses the same entry as the touch button.
export function reelActive() { return fishing.active() }
export function reelHelping() { return fishing.helping() }
export function reelTap(key) { fishing.tap(key) }
export function reelLate(letter) { return fishing.lateKey(letter) }
export function reelPulled(key) { fishing.pulled(key) }
// In a Maple Bridge minigame or on the train, keys go there first. Leaving the field (battle,
// results) hides the minigame, or its panel would cover the battle and keep taking the confirm key;
// the next field snapshot reopens it.
export const leaveTown=()=>townUi.hide()
export const townShared=()=>townUi.sharedInfo(), townShare=on=>townUi.share(on)
export const shopRests=()=>shopUi.shopRests()
export const townActive=()=>townUi.active(), townPlaying=()=>townUi.playing(), townTap=k=>townUi.tap(k), townSteer=(x,y)=>townUi.steer(x,y), townPress=k=>townUi.press(k)
