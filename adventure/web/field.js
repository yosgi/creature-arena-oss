import * as life from './life.js'
import * as north from './north.js'
// Interaction and interface of the field. The picture (terrain, sprites, effects, light, couch
// cameras) is in world.js, which also owns region, map and camera; this module only reads them and
// changes them through functions of world.js.
import {skyName} from './weather.js'
import {map,art,tile,width,height,index,region,requested,indoor,view,model,effects,ids,couchPos,couchAct,look,landOf,
  resetWorld,requestRegion,loadArea,enterRegion,setMarker,markArrival,addEffect,bindField} from './world.js'
import {L as LAYER} from './terrain.js'
// The drawing interface that game.js, couch.js and tests take from field.js (art.js takes initWorld
// / draw from world.js directly).
export {fx,storyForms,companionStep,splitCamera,focusPlan,couchCamera,couchPrompt} from './world.js'
let rewardTimer=0, rewardAt=0
const REWARD_HOLD=700
import {signCard,minimap,regionMap} from './signs.js'
import {peoplePage,peopleKey} from './people.js'
let lastSigns=null, lastWarp=null, waitingSign=null
import * as skills from './skills.js'
import * as gyms from './gyms.js'
import * as actions from './actions.js'
import * as pad from './pad.js'
import * as shopUi from './shop.js'
import * as fishing from './fishing.js'
import {grannyPortrait} from './fog_art.js'
import * as speakers from './speakers.js'
import * as school from './school.js'
import * as townUi from './town_games.js'
import {noticeCue,talkVoice,fieldSfx} from './story_music.js'
import {createTitles} from './titles.js'
import * as bay from './bay.js'
import * as mounts from './mounts.js'
import {portrait as villager} from './valley.js'
// Shared pixel coordinates with wild.py. Only the camera and effects are local.
const $ = id => document.getElementById(id)
const clamp = (x, a, b) => Math.max(a, Math.min(b, x))
let terrain, send, beep, toast, portrait, state, seat, selected, target
let storyPoint=null, storyLine=0
// What was being read (dialogue and line) before the page was rebuilt, to continue there.
let reading=null
export const readOn=(was,point)=>was?.point.ticket===point.ticket?was:null
// Merging couch dialogues (talk.js). sheetTalk: the dialogue open in the card; together: callback
// while the host shows both as one; heldUntil: the partner has just paged or closed it, so ignore
// confirm until then, or two near-simultaneous presses would skip a line.
let sheetTalk=null, together=null, heldUntil=0
const TURN_HOLD=350
// When the last page shows two or more choices, a confirm within this time (ms) does not count and
// restarts it.
const CHOICE_HOLD=450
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
const overlays='dialog[open],#catchReward.show,#signCard.show,#evoCeremony.open,#reelGame.show'
const outdoorTitle=z=>title(z)
outdoorTitle.outdoors=()=>index?.zones.length??0
const titles=createTitles({send:(...a)=>send?.(...a), beep:cue=>beep?.(cue), talking:storyActive,
  blocked:()=>document.hidden||state?.scene.kind!=='field'||!!state.fight||storyActive()||!!document.querySelector(overlays)||titleGate.blocked(),
  drawn:()=>!!view, names:outdoorTitle, table:()=>index?.titles, ids:()=>index.regionIds, host:()=>titleGate.host(), seat:()=>titleGate.seat})
// The confirm key puts the title card away first. Next to something to interact with it returns
// false, so the same press also does what the button says. With only a wild creature near, the
// press just closes the title, so that skipping it never starts a battle.
export const titleSkip=()=>titles.skip() && actionNow.primary!=='interact'
export function drawInfo() {
  return { act: couchAct, focus: ownFocus(), target, talk: talkNow() }
}
// Current room code. Counters kept per room (haulSeen for catch cards, lastGain for reward cards)
// are cleared on a change of room, but not when reconnecting to the same one, so pending cards
// still appear.
let roomCode = null
export function room(code) {
  if(code===roomCode) return
  roomCode=code
  lastGain=null
  titles.reset()
  fishing.forget()
  townUi.hide()
}
export function reset() {
  roomCode=null
  lastGain=null
  titles.reset()
  fishing.forget()
  townUi.hide()
  resetWorld()
  $('ui').classList.remove('indoors','story-talking')
  reading=null
  storyPoint=null
  storyLine=0
  state = selected = target = lastCode = null
  clearTimeout(notice)
  dismissReward()
  pendingUntil = 0
  lastSigns = lastWarp = waitingSign = null
}
// Colour of each minimap tile: the middle step of the terrain's ramp.
function ground(x,y) {
  const z = region, p = model?.pal
  if(!p) return landOf(z)
  switch(map.rows[y]?.[x]) {
    case '~': return p.swatch('shallow')
    case '+': return p.swatch('wood')
    case '=': return p.swatch(p.path)
    case 'T': return p.swatch('forest')
    case 'R': return p.swatch('cliff')
    // Buildings are roof red; things placed by map_detail.py (palms, benches, crystals) a darker
    // green, to tell them apart.
    case '#': return map.buildings.some(([i,j])=>Math.abs(i-x)<4&&y<=j&&y>j-3) ? '#884837' : p.swatch('forest')
    case 'V': return '#2f4a63'
    default: return model.member[LAYER.SHORE][y*model.W+x] ? p.swatch('shore') : p.swatch('ground')
  }
}
let lastNotice,interact
function title(z) {
  return index.zones[z] || index.rooms[z-index.zones.length] || '远方'
}
function changeRegion(z) {
  requestRegion(z)
  waitingSign=null
  target=selected=lastNotice=interact=null
  clearTimeout(notice)
  dismissReward()
  $('atlas').lastChild.textContent=title(z)
  $('atlas').disabled=$('fieldMenu').disabled=$('journalQuick').disabled=true
  $('inspectPlace').hidden=true
  $('ui').classList.toggle('indoors',z>=index.zones.length)
  loadArea(z).then(data=>{
    if(requested!==z || !$('atlas')) return
    terrain=null
    enterRegion(z,data)
    $('atlas').disabled=$('fieldMenu').disabled=false
    update(state,seat)
  }).catch(()=>{
    if(requested!==z || !$('atlas')) return
    toast('地图载入中断，正在重试')
    setTimeout(()=>{if(requested===z && $('atlas')) changeRegion(z)},1800)
  })
}
function drawMap(canvas) {
  if(!terrain) terrain=art.bake(width/tile,height/tile,()=>{
    map.rows.forEach((row,y)=>{for(let x=0;x<row.length;x++)art.rect(x,y,1,1,ground(x,y))})
  })
  minimap(canvas,{terrain,rows:map.rows,gates:map.gates.filter((g,i)=>gateShown(i)),tile,region,indoor,players:state.players,seat,
    pos:couchPos,view,signs:index.signs,unlocked:state.scene.signs,solo:state.solo})
}
function travelButton(label,sub,value) {
  const b=document.createElement('button')
  b.className='localStop'
  b.innerHTML='<strong>'+label+'</strong><small>'+sub+'</small>'
  b.onclick=()=>{ $('fieldSheet').close(); send('interact',value) }
  $('exits').appendChild(b)
}
function stopKey(a) {
  return a.people.map(p=>p[0]).join(',')+'-'+a.routes.length
}
function localStops(a) {
  $('exits').dataset.stops=stopKey(a)
  if(a.counter) travelButton(a.keeper?.[0]||'自助柜台',a.shopName||'购物','counter')
  if($('inventory') && !a.counter && !a.people.some(p=>p[5])) {
    const door=map.gates.findIndex(g=>index.shops.includes(g.to))
    if(door>=0) travelButton(index.shopLabels?.[map.gates[door].to]||'商店',map.gates[door].name,door)
  }
  if(a.pier) travelButton('去钓鱼','水边抛竿','pier')
  for(const [n,name,,,,shop] of a.people) travelButton(name,shop?'商店':'聊聊',{talk:n})
  for(const [name,z,,,to,n] of a.routes) if(z===region) travelButton(title(to),name,{route:n})
}
function inventory(a) {
  shopUi.inventory(a,{send,index,art,look:state.players[seat].look,names:map.names})
}
function updateWardrobe(a) {
  const box=$('wardrobe')
  const remembered=pad.marked()
  const focused=box.contains(remembered)?remembered:box.contains(document.activeElement)?document.activeElement:null
  const wasPad=focused===remembered
  shopUi.wardrobe(a,{send,index,art,look:state.players[seat].look})
  if(focused?.dataset.slot || focused?.dataset.rotate){
    const next=focused.dataset.rotate ? $(focused.id) : [...box.querySelectorAll('[data-outfit]')].find(b=>b.dataset.slot===focused.dataset.slot && b.dataset.outfit===focused.dataset.outfit)
    if(next && wasPad)pad.mark(next)
    else if(next)next.focus({preventScroll:true})
  }
}
function openWardrobe() {
  $('sheetBody').innerHTML='<section id="wardrobe"></section>'
  updateWardrobe(state.scene)
}
function backpack() {
  const a=state.scene
  $('sheetBody').innerHTML=(a.bag?
    '<header class="wallet"><h3>道具背包</h3><strong>'+a.coins+' 金币</strong></header><section id="inventory"></section>':
    '<p class="wallet">金币 '+a.coins+'　香饵 '+a.bait+'</p>')+
    '<h3 class="areaTime">'+title(region)+'　<span id="bagTime">'+life.clockLabel(a.minutes,a.day)+'</span></h3>'+
    '<div id="exits"></div><section id="camp"><button id="morning">睡到早上</button><button id="evening">等到夜里</button></section>'+
    '<p id="invitation"></p>'
  if(a.bag) inventory(a)
  localStops(a)
  for(const [id,hour] of [['morning',8],['evening',20]]) $(id).onclick=()=>{
    $('fieldSheet').close()
    send('rest',hour)
  }
}
function shop(a,panel) {
  shopUi.shopPanel(a,panel,{send,beep,index})
}

// Narrative interactions use the same bottom-of-screen reading rhythm as
// chapter dialogue. All decisions appear after the last line has been read.
function storyDialogue(id, name, text, form, choices=[], {endLabel, optional=false}={}) {
  const sheet=$('fieldSheet')
  const seatWidth=document.body.dataset.half ? innerWidth/2 : innerWidth
  const limit=Math.max(32,Math.min(108,Math.floor((seatWidth-64)/17)*4))
  const pages=[]
  const speech=Array.isArray(text)?text:[[name,text]]
  for(const [speaker,line] of speech)for(const paragraph of String(line||'').split(/\n+/).filter(Boolean)){
    let rest=paragraph.trim()
    while(rest.length>limit){
      const head=rest.slice(0,limit)
      const cut=Math.max(head.lastIndexOf('。'),head.lastIndexOf('！'),head.lastIndexOf('？'),head.lastIndexOf('；'))+1
      const end=cut>=limit*.55?cut:limit
      pages.push([speaker,rest.slice(0,end)])
      rest=rest.slice(end)
    }
    if(rest)pages.push([speaker,rest])
  }
  if(!pages.length)pages.push([name,''])
  $('sheetBody').innerHTML='<section id="'+id+'" class="storyDialogue"><header>'+
    '<canvas width="48" height="48" hidden></canvas><h3></h3></header><p class="storyLine" aria-live="polite"></p>'+
    '<footer><small class="storyCount"></small><button id="storyNext" class="gold">继续　›</button>'+
    '<div class="storyChoices" hidden></div>'+
    // shown only with a controller, to tell that B goes back; the trainee's challenge starts a
    // battle and has no way back
    (id==='gymGreeting'?'':'<button class="talkBack padOnly">返回</button>')+'</footer></section>'
  const box=$(id), next=box.querySelector('#storyNext'), options=box.querySelector('.storyChoices')
  choices.forEach(button=>options.append(button))
  // Pause briefly when repeated confirms reach the choices, so none is picked by accident (as
  // CHOICE_HOLD).
  let openAt=0
  options.addEventListener('click',e=>{
    if(performance.now()>=openAt)return
    openAt=performance.now()+CHOICE_HOLD
    e.stopImmediatePropagation()
    e.preventDefault()
  },true)
  if(choices.length===1||optional){
    const later=document.createElement('button')
    later.textContent='稍后再说'
    later.className='talkBack'
    later.onclick=()=>sheet.close()
    options.append(later)
  }
  let at=0
  const paint=()=>{
    if(sheetTalk?.box===box)sheetTalk.at=at
    showSpeaker(box,'h3',pages[at][0],name,form)
    box.querySelector('.storyLine').textContent=pages[at][1]
    box.querySelector('.storyCount').textContent=pages.length>1?(at+1)+' / '+pages.length:''
    next.textContent=at<pages.length-1||choices.length?'继续　›':endLabel||'结束对话'
  }
  const advance=()=>{
    if(at<pages.length-1){at++;paint();return true}
    if(!choices.length||next.hidden)return false
    next.hidden=true
    options.hidden=false
    if(back&&options.querySelector('.talkBack'))back.hidden=true
    pad.clear()
    openAt=performance.now()+CHOICE_HOLD
    // Keep a cursor when "continue" disappears, so the arrow keys can choose at once (a controller
    // finds one itself).
    if(!document.documentElement.dataset.couch)options.querySelector('button')?.focus({preventScroll:true})
    return true
  }
  next.onclick=()=>{ if(!advance()){ sheet.close(); talkDone(id,'dismiss') } }
  // Clicking the text also turns the page, as in story dialogue.
  box.querySelector('.storyLine').onclick=()=>{ if(at<pages.length-1)advance() }
  const back=box.querySelector('.padOnly')
  if(back)back.onclick=()=>sheet.close()
  lastWho=''
  sheetTalk={id,box,at,advance,title:name,rows:pages.map(([who,line])=>who+'\n'+line),ends:choices.map(b=>b.dataset.resolve+b.textContent).join('|')}
  paint()
  fillIcons()
  if(!sheet.open)sheet.showModal()
}

function gymGreeting(greeting) {
  const sheet=$('fieldSheet')
  if(!greeting){
    if(sheet.open&&$('gymGreeting'))sheet.close()
    delete sheet.dataset.greeting
    return
  }
  const key=greeting.id+':'+greeting.started
  if(sheet.dataset.greeting===key)return
  sheet.dataset.greeting=key
  storyDialogue('gymGreeting',greeting.name,greeting.text,'',[],{
    endLabel:'开始对战',
  })
}
function updateFieldWallet(a) {
  $('fieldMoney').lastElementChild.textContent=a.coins??0
  const ball=shopUi.ballInfo(a,index), button=$('quickBall')
  const key=ball.kind+'|'+ball.count
  if(button.dataset.ball!==key) {
    button.dataset.ball=key
    button.innerHTML=shopUi.itemIcon(ball.kind,index)+'<span>'+ball.name+' ×'+ball.count+'</span>'
    button.setAttribute('aria-label',ball.name+'，剩余 '+ball.count+' 个；切换球')
  }
  button.disabled=!!a.lines[seat]
}
function cycleBall() {
  const a=state.scene, kind=shopUi.nextBall(a)
  if(kind && kind!==a.ball) {
    send('use',['ball',kind])
    beep('notice')
  }
}
function updateLife(a) {
  const cast=a.lines[seat], sheet=$('fieldSheet'), panel=a.conversation
  if(a.bag) {
    shopUi.hud(a,$('ui'))
    updateFieldWallet(a)
  }
  $('counter').hidden=!a.counter
  if(a.counter) $('counter').textContent=a.shopName||'商店'
  $('fieldMenu').disabled=$('atlas').disabled=$('journalQuick').disabled=!!cast
  $('journalQuick').hidden=!a.trip
  $('ui').classList.toggle('fishing',!!cast)
  // fishing.js handles nibbles and bites, the reeling game and the catch card.
  fishing.update(cast,a.haul)
  const reel=$('reel'), fight=cast?.phase==='fight'
  reel.hidden=!cast || fight
  $('cutLine').hidden=!fight
  if(cast) {
    reel.classList.toggle('gold',fishing.biting() || fight)
    reel.textContent=fishing.label(cast)
  } else { reel.classList.remove('gold'); delete reel.dataset.bob }
  if(sheet.open && $('bagTime')) {
    $('bagTime').textContent=life.clockLabel(a.minutes,a.day)
    if($('inventory')) {
      if($('inventory').dataset.items!==shopUi.inventoryKey(a)) keepFocus($('inventory'),()=>inventory(a))
      shopUi.tickInventory(a)
    }
  }
  if(sheet.open && $('wardrobe') && $('wardrobe').dataset.items!==shopUi.wardrobeKey(a)) updateWardrobe(a)
  if($('invitation')) $('invitation').textContent=state.solo?'':a.invitation?'好友想休息到 '+a.invitation+' 点':'和好友选同一时间就能一起休息。'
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
    storyDialogue('conversation',panel.name,panel.text,'')
    return
  }
  $('sheetBody').innerHTML='<section id="conversation"><h3>'+panel.name+'</h3><p>'+panel.text+'</p></section>'
  if(panel.offers){
    shop(a,panel)
    const focused=buyFocus!==undefined&&$('shop').querySelector('[data-buy="'+buyFocus+'"]:not(:disabled)')
    if(focused&&padBuy!==undefined)pad.mark(focused)
    else if(focused)focused.focus({preventScroll:true})
  }
  else if(panel.goods) {
    const [name,cost,description]=panel.goods
    $('conversation').insertAdjacentHTML('beforeend','<div class="wares"><strong>'+name+'</strong><p>'+description+'</p>'+
      '<small>剩余 '+a.coins+' 金币　'+panel.message+'</small><button class="gold" id="purchase">'+(a.coins<cost?'零钱不足':'购买 · '+cost+' 金币')+'</button></div>')
    $('purchase').disabled=a.coins<cost
    $('purchase').onclick=()=>{ $('purchase').disabled=true; send('buy',panel.id) }
  }
  if(!sheet.open){
    sheet.showModal()
    // The browser would focus the first "buy"; stay on "back", so that one press too many does not
    // spend money.
    if(document.activeElement?.matches('[data-buy], #purchase')) $('closeSheet').focus({preventScroll:true})
  }
}

function gateShown(i) {
  return !state.scene.openGates || state.scene.openGates.includes(i)
}
function regionMapKey(a) {
  return JSON.stringify([a.revealedRegions,a.revealedLinks,a.signs,a.trip?.visited,region,a.canFly])
}
function drawRegionMap(container,travel=false,flying=false) {
  container.dataset.mapKey=regionMapKey(state.scene)
  regionMap(container,{index,region,unlocked:state.scene.signs||[],visited:state.scene.trip?.visited||[],revealed:state.scene.revealedRegions,links:state.scene.revealedLinks,
    travel,onSelect:z=>warpTo(z,flying)})
  // The signpost panel shrinks with its rows and columns (--sign-rows / --sign-cols in style.css).
  if(container.id==='signposts')for(const k of ['rows','cols'])
    $('fieldSheet').style.setProperty('--sign-'+k,container.querySelector('.regionMap').style.getPropertyValue('--map-'+k))
}
function journalHint(goal) {
  const gate=goal.via==null?null:map.gates[goal.via]
  const gym=index.spots?.[goal.id]?.kind==='gym'
  const destination=goal.z===region?'就在这一带。':'在'+title(goal.z)+'。'
  // The old school's goal is a hint in itself and needs no "you could go to".
  if(goal.id==='school')return destination+(gate?'可以从「'+gate.name+'」过去。':'')
  return (gym?'可以去挑战':'可以去看看')+goal.name+'。'+destination+(gate?'可以从「'+gate.name+'」过去。':'')
}
function openMap() {
  const flying=state.scene.canFly&&!indoor
  $('sheetBody').innerHTML='<section id="fullMap"><header class="mapHeading"><h3>区域地图</h3><small>当前位置 · '+title(region)+'</small></header>'+
    (flying?'<p class="mapFlyHint">白羽翅膀 · 选择已解锁地点飞行</p>':'')+'<div id="mapRegions"></div></section>'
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
function openSignTravel() {
  const sheet=$('fieldSheet')
  if(!sheet || (sheet.open && !$('signUnlock'))) return
  pad.clear()
  $('sheetBody').innerHTML='<section id="signTravel"><header class="mapHeading"><h3>快速旅行</h3><small>当前位置 · '+title(region)+'</small></header><div id="signposts"></div></section>'
  signposts()
  $('sheetBody').scrollTop=0
  if(!sheet.open) sheet.showModal()
  $('signposts').querySelector('button')?.focus({preventScroll:true})
}
function openSignUnlock(z) {
  const sheet=$('fieldSheet')
  if(!sheet || sheet.open) return
  pad.clear()
  $('sheetBody').innerHTML='<section id="signUnlock"><h3>快速旅行已解锁</h3><strong></strong><p>此地点已加入快速旅行列表。</p><button class="gold" id="confirmSignUnlock">确认</button></section>'
  $('signUnlock').querySelector('strong').textContent=title(z)
  $('confirmSignUnlock').onclick=openSignTravel
  sheet.showModal()
}
function interactSign(z) {
  const post=index.signs?.[z], p=state.players[seat]
  if(!post || p.region!==z) return
  const close=withinInteraction(Math.hypot(post[1]*tile+tile/2-p.pos[0],post[2]*tile+tile/2-p.pos[1]),'sign')
  waitingSign=state.scene.signs?.includes(z)?null:z
  if(close) send('axis',[0,0])
  if(close && waitingSign===null) openSignTravel()
  else send('sign',z)
}
// Targets out of throwing range can still be selected, for a battle.
function inReach(m) {
  return !!(m?.[7] || m?.[9])
}
// Prompts appear only right in front of the target: pixels [when facing it, when not] (a tile is
// 24). Further away, everything one passes would take the button, and there would be no free spot
// to mount or dismount. The server's range (46) is wider, so a press never misses. Walking by
// tapping the map uses its own entry.
export const INTERACTION_REACH={outdoor:[38,26], indoor:[35,26], surface:[34,26], furniture:[33,33], wild:[52,38], sign:[44,44]}
export function withinInteraction(d, kind, inside=false, front=true) {
  const limit=INTERACTION_REACH[kind] ?? INTERACTION_REACH[inside?'indoor':'outdoor']
  return d<limit[front?0:1]
}
// For things several tiles large (big trees, statues, piers) whose centre is out of reach: the
// distance from the centre to the nearest walkable tile is added. 0 if it or a tile beside it can
// be stood on.
export function standOff(open,a,b) {
  if(open(a,b)) return 0
  let best=Infinity
  for(let j=-2;j<=2;j++) for(let i=-2;i<=2;i++)
    if(open(a+i,b+j)) best=Math.min(best,Math.hypot(Math.max(0,Math.abs(i)-.5),Math.max(0,Math.abs(j)-.5))*24)
  return best===Infinity ? 0 : Math.max(0,best-12)
}
function reachableWild(m,x,y) {
  // Creatures in the water are within reach only while riding on it, from a little further since
  // mounts are large.
  if(m[19]) return !!state.players[seat].ride && !mounts.onLand(state.players[seat]) && inReach(m) && Math.hypot(m[2]-x,m[3]-y)<98
  return inReach(m) && withinInteraction(Math.hypot(m[2]-x,m[3]-y),'wild',false,facingTarget(state.players[seat].face,m[2]-x,m[3]-y))
}
function catchLabel(m,p) {
  if (!m) return ''
  const [id,key,x,y,face,walking,level,rate,down,reason,quiet,rear,mine]=m
  const label=(m[14]?'✦ ':'')+map.names[key]+' Lv.'+level
  // Fainted creatures: throw at your own, only look at the friend's. The chip has room for one
  // line; the opening story explains the rules.
  if(down) return label+' · '+(mine?(rate?'投球 '+rate+'%':'靠近投球'):'好友的')+' · '+down+'秒'
  if(!inReach(m)) return (key==='ditto'||key==='scyther'?'？':label)+' · 靠近'
  if(reason) return label+' · '+(m[17]===1?'钓上岸 · ':'')+reason
  const bonus=[quiet?'潜行':'',rear?'背后':''].filter(Boolean).join('·')
  return label+' · 投球 '+rate+'%'+(bonus?' ('+bonus+')':'')
}
// Choosing what the interact key does: people, story spots and signs count as TALK_BONUS pixels
// nearer, so doors, paths, glints, trees and rocks behind do not take over while standing beside a
// person. Standing in a doorway, the door still wins, and passers-by cannot block it. prev is the
// last choice (JSON key): it is kept while present and at most KEEP_INTERACT pixels worse than the
// best, so the button does not flicker. Wild creatures and friends are ranked together with this
// result in actions.pickAction.
export const TALK_BONUS=24
export const KEEP_INTERACT=10
// Story spots with a person or creature (rather than tracks or crates). An elite not tracked down
// yet has only traces.
export const livingSpot=s=>(s.kind!=='elite' || s.stage>=4) && !!(s.form || s.trainer!=null)
// Facing: 0 south, 2 west, 4 north, 6 east. A front sector of about 100 degrees takes precedence.
export function facingTarget(face,dx,dy) {
  const distance=Math.hypot(dx,dy)
  const angle=face*Math.PI/4
  return distance>2 && (-Math.sin(angle)*dx+Math.cos(angle)*dy)/distance>=.64
}
export function pickInteract(offers, prev=null) {
  let best=null, score=Infinity
  const pool=offers.some(o=>o.front)?offers.filter(o=>o.front):offers
  const rank=o=>o.d-(o.talk?TALK_BONUS:0)
  for(const o of pool) {
    const s=rank(o)
    if(s<score) { score=s; best=o }
  }
  if(best && prev!=null) {
    const held=pool.find(o=>JSON.stringify(o.id)===prev)
    if(held && rank(held)<=score+KEEP_INTERACT) return held
  }
  return best
}
// Automatic target of battle and throw: the previous one is kept while in range and at most
// KEEP_TARGET pixels further than the nearest, so two creatures close together do not swap. near is
// already sorted (the friend's fainted ones last, then by distance).
export const KEEP_TARGET=12
export function pickWild(near, prev, dist, blocked=()=>false) {
  if(!near.length) return null
  const held=prev==null ? null : near.find(m=>m[0]===prev)
  return held && blocked(held)===blocked(near[0]) && dist(held)<=dist(near[0])+KEEP_TARGET ? held : near[0]
}
// Collects what can be interacted with nearby and puts one into interactPick (layoutActions places
// the button). An offer has d distance, id the value sent to the server, kind (OFFER_KINDS in
// actions.js), detail the small text on the button, talk whether it counts as talking.
let interactPick=null, deskNear=false
function promptNear(x,y) {
  const near=INTERACTION_REACH[indoor?'indoor':'outdoor'], open=(i,j)=>'.=+,'.includes(map.rows[j]?.[i]??'T')   // walkable tiles, same as PASSABLE in regions.py
  const offers=[]
  const face=state.players[seat].face
  const prevKey=interactPick?JSON.stringify(interactPick.id):null
  interact=interactPick=null
  deskNear=false
  const offer=(a,b,id,kind,detail,talk=false,limit=near,extra)=>{
    const d=Math.hypot(a*24+12-x,b*24+12-y), front=facingTarget(face,a*tile+tile/2-x,b*tile+tile/2-y)
    // a number is the spot's own range (large scenes with several people), regardless of facing
    let most=limit
    if(Array.isArray(limit)) {
      if(d>=limit[0]+24) return
      most=limit[front?0:1]+standOff(open,a,b)+(JSON.stringify(id)===prevKey?4:0)
    }
    if(d<most) offers.push({d,id,kind,talk,at:[a,b],front,...actions.offerText(detail,extra)})
  }
  // Riders can talk, read signs and enter doors (the steed stops and lets them off), but trees,
  // rocks, shores and benches need dismounting first. No prompts at a gallop, or they would flicker
  // all the way.
  const riding=state.players[seat].ride, mounted=mounts.onLand(state.players[seat])
  if(state.scene.lines[seat] || riding && (!mounted || riding.ph!=='ride' || riding.v>(riding.seat?20:96))) return
  for(const s of state.scene.trip?.spots||[])if(!s.roadMoving&&!s.flee)offer(s.x,s.y,{site:s.id},'spot',s.label||s.name,true,s.reach?s.reach-2:near,
    {live:livingSpot(s),difficulty:s.difficulty,battleKind:s.kind,...(s.label?actions.spotPrompt(s.label):{}),...(s.verb?{verb:s.verb}:{}),...s.offer})
  const post=!indoor && index.signs?.[region]
  if(post) offer(post[1],post[2],{sign:region},'sign','快速旅行石碑',true,near,{verb:state.scene.signs?.includes(region)?'快速旅行':'解锁'})
  for(const [n,name,,a,b] of state.scene.people) offer(a,b,{talk:n},'talk',name,true,near,{live:true})
  if(state.scene.keeper) offer(state.scene.keeper[3],state.scene.keeper[4],'counter','talk',state.scene.keeper[0],true,near,{live:true,verb:'买东西'})
  for(const [a,b,id,kind,detail,talk,limit,verb] of gyms.offers(state.scene,[x,y])) offer(a,b,id,kind,detail,talk,limit,{verb})
  if(indoor) offer(...(map.inspect||[5,2]),'inspect','inspect',map.item)
  map.gates.forEach((g,i)=>gateShown(i)&&offer(g.x,g.y,i,'door',g.kind==='gate'?title(g.to):g.kind==='door'?g.name:'',false,near,
    {verb:g.kind==='gate'?'前往':g.kind==='door'?'进门':'出门'}))
  for(const i of state.scene.roadworks||[]) offer(map.gates[i].x,map.gates[i].y,i,'sign','前面还在修路',false,58,{verb:'看看'})
  for(const [name,z,a,b,,n] of state.scene.routes) if(region===z) offer(a,b,{route:n},'route',name)
  for(const [a,b] of state.scene.glints) offer(a,b,[a,b],'glint','亮光')
  // Small things such as sitting, swinging and sand castles (map_play.py).
  if(!indoor && !mounted) for(const p of state.scene.play||[]) offer(p.wide?clamp(Math.floor(x/tile),p.x+p.wide[0],p.x+p.wide[1]):p.x,p.y,{play:p.id},'spot',p.name,false,near,{verb:p.verb})
  if(!indoor) for(const o of skills.offers(state.scene)) offer(o.x,o.y,{skill:o.id},'skill','',false,near,{verb:skills.label(o),obstacle:o})
  if(indoor) {
    map.furniture.forEach(([name,a,b,w,h],prop)=>{
      const col=clamp(Math.floor(x/tile),a,a+w-1)
      const row=clamp(Math.floor(y/tile),b,b+h-1)
      offer(col,row,{prop},'furniture',name,false,INTERACTION_REACH.furniture,{box:[a,b,w,h]})
    })
  }
  // Trees, rocks and fishing are offered only when nothing else is within about a tile. People and
  // creatures nearby come first, and while one is in reach no fishing is offered, even facing
  // water: step away to cast.
  const living=offers.filter(o=>o.live)
  if(!indoor && !mounted && !living.some(o=>o.d<30)) {
    const otherNear=offers.some(o=>o.d<=INTERACTION_REACH.surface[0])
    // In front of a bench, bird table or the like, trees and rocks beside it do not take the
    // button.
    const otherFront=offers.some(o=>o.front || o.id?.play && o.d<actions.SEAT_STEP)
    for(let j=Math.floor(y/tile)-1;j<=Math.floor(y/tile)+1;j++)
      for(let i=Math.floor(x/tile)-1;i<=Math.floor(x/tile)+1;i++){
        const kind=map.rows[j]?.[i]
        if(kind==='~' && living.length) continue
        if((kind==='T'||kind==='R'||kind==='~') && (!otherNear || (!otherFront && facingTarget(face,i*tile+tile/2-x,j*tile+tile/2-y)))) offer(i,j,[i,j],kind==='T'?'tree':kind==='R'?'rock':look(region).lava?'lava':'fish',
          kind==='R'?'石块':kind==='~'&&look(region).lava?'熔岩':'',false,INTERACTION_REACH.surface)
      }
  }
  interactPick=pickInteract(offers,prevKey)
  // The shop's self-service counter is the table in its room (the inspect spot).
  deskNear=offers.some(o=>o.kind==='inspect')
  if(interactPick) interact=interactPick.id
}
// ---- Single action key ----
// actions.decide chooses primary and secondary action among interaction target, wild creature,
// friend and counter; this places their buttons at the lower right. The button ids (#inspectPlace,
// #counter, #peerDuel, #challenge, #throwBall) are used by keyboard, controller and tests.
const ACTION_IDS={interact:'inspectPlace',counter:'counter',duel:'peerDuel',challenge:'challenge',throw:'throwBall',ride:'rideMain',rideSide:'rideSide'}
const DIFFICULTY_LABEL={weak:'弱',medium:'中',strong:'强'}
const BATTLE_LABEL={gym:'道馆对手',boss:'首领',elite:'精英',legend:'传说宝可梦'}
function battleLabel(button,kind,difficulty,detail='') {
  const label=DIFFICULTY_LABEL[difficulty]
  if(label) button.dataset.difficulty=difficulty
  else delete button.dataset.difficulty
  setLabel(button,'duel',kind+(label?' · '+label:''),detail)
}
let actionPrev=null, actionNow={primary:null,chip:null}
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
function layoutActions(s,me,x,y,dist,down,empty) {
  const a=s.scene, peer=s.players[1-me]
  const fishing=!!a.lines[me]
  const r=actions.decide({
    fishing,
    // Compared with wild creatures only people and signs count as talking (24 px nearer); story
    // spots rank with doors and items (12 px), so that a creature beside you comes before a story
    // item further away.
    interact:actions.interactCandidate(interactPick),
    // A creature landed by the friend (target[17]===2) can only be looked at, since the server
    // accepts no challenge; it gets a disabled button, like one the friend knocked out.
    wild:target && {d:dist(target),front:facingTarget(s.players[me].face,target[2]-x,target[3]-y),reach:inReach(target)&&target[17]!==2,down,mine:target[12],rate:target[7],reason:target[9],empty},
    peer:peer && {couch:document.documentElement.hasAttribute('data-couch'),solo:s.solo,trip:a.trip,me:s.players[me],peer,region,
      busy:a.busy,fishing,d:Math.hypot(peer.pos[0]-x,peer.pos[1]-y)},
    counter:a.counter && deskNear && interactPick?.kind==='inspect' ? 'near' : false,
  },actionPrev)
  actionPrev=r.primary
  const rides=fishing?[]:mounts.pickRide(r,mounts.offers(index,a),interactPick?.kind,!!(r.primary||target))
  actionNow=r
  for(const [act,id] of Object.entries(ACTION_IDS)) {
    const el=$(id), slot=r.primary===act?'primary':r.chip===act?'chip':''
    if((el.dataset.slot||'')!==slot) {
      if(slot) el.dataset.slot=slot
      else delete el.dataset.slot
    }
    el.hidden=!slot
  }
  for(const [id,o] of rides) { $(id).dataset.quiet=o.quiet?'1':''; setLabel($(id),o.icon,o.label,''); $(id).onclick=()=>send('interact',o.value) }
  if(interactPick) {
    const k=actions.OFFER_KINDS[interactPick.kind]
    const button=$('inspectPlace')
    if(interactPick.difficulty) battleLabel(button,BATTLE_LABEL[interactPick.battleKind]||'对手',interactPick.difficulty,interactPick.detail)
    else {
      delete button.dataset.difficulty
      setLabel(button,interactPick.icon||k.icon,interactPick.verb||k.verb,interactPick.detail||'')
    }
  }
  if(target) battleLabel($('challenge'),'野生宝可梦',target[18])
  if(a.counter) setLabel($('counter'),'shop',r.primary==='counter'?(a.shopName||'商店'):'商店','')
  if(r.chip==='duel') setLabel($('peerDuel'),'duel','邀请对战',peer.name||'')
  // Name, level and catch rate of the wild creature show only while it holds one of the two keys,
  // above them.
  if(r.primary!=='challenge' && r.primary!=='throw' && r.chip!=='challenge' && r.chip!=='throw') $('wildFocus').textContent=''
}
// Target of the primary key: people and creatures get an outline, objects a ring at their feet.
// couch.js takes it every frame for the other layer (drawFocus in world.js).
function ownFocus() {
  return { primary: actionNow.primary?.startsWith('ride') ? null : actionNow.primary, pick: interactPick, wild: target?.[0] ?? null, difficulty: target?.[18] }
}
// Interaction state the picture needs (bindField in world.js).
bindField({target:()=>target, focus:ownFocus, gateShown, edgeRoom, talk:()=>talkNow()})
// Finds the button for controller and keyboard: 'primary' or 'chip', only if visible.
export function actionButton(slot) {
  const el=document.querySelector('#actionDock [data-slot="'+slot+'"]')
  return el && !el.hidden ? el : null
}
function openBook() {
  if(state.scene.trip)return showCrew()
  const dialog=$('fieldSheet'), book=state.scene.book, slot=state.players[seat].slot
  $('sheetBody').innerHTML='<h3>同行伙伴　'+book.filter(m=>!m.released).length+'</h3><section id="wildList"></section>'
  const list=$('wildList')
  book.forEach(({form:key,level,area:z,xp,floor,next,released},i)=>{
    if(released)return
    const exp=next ? (xp-floor)+' / '+(next-floor)+' EXP' : '满级'
    const b = document.createElement('button')
    b.innerHTML='<canvas width="48" height="48"></canvas><span>'+map.forms[key]+'　Lv.'+level+typeBadges(key)+
      '<small>'+(i ? map.zones[z] : '初始伙伴')+' · '+exp+'</small>'+statRow({form:key,level})+
      '<progress max="'+(next ? next-floor : 1)+'" value="'+(next ? xp-floor : 1)+'"></progress></span><b>'+(slot===i?'随行中':'随行')+'</b>'
    if (art.imgs[ids[key]+'Idle']) portrait(b.firstChild,ids[key],true)
    b.disabled=slot===i
    b.onclick=()=>{send('lead',i); dialog.close()}
    list.appendChild(b)
  })
}
function settings() {
  $('sheetBody').innerHTML='<section id="prefs"></section>'
  dispatchEvent(new CustomEvent('prologue:prefs',{detail:$('prefs')}))
}

const MENU_PAGES = [
  ['bag','背包',backpack], ['wardrobe','衣柜',openWardrobe], ['team','队伍',openBook], ['journal','手记',guide],
  ['map','地图',openMap], ['settings','设置',settings],
]
// Keeps the cursor (controller highlight or keyboard focus) on the same control when a panel is
// redrawn, if it still exists.
function keepFocus(box,redraw) {
  const mark=pad.marked(), at=box.contains(mark)?mark:box.contains(document.activeElement)?document.activeElement:null
  const data=at&&Object.entries(at.dataset).find(([k])=>!['pad','paged'].includes(k))
  const key=at&&(at.id?'#'+at.id:data&&'[data-'+data[0].replace(/[A-Z]/g,c=>'-'+c.toLowerCase())+'="'+CSS.escape(data[1])+'"]')
  redraw()
  const next=key&&box.querySelector(key)
  if(!next||next.disabled)return
  if(at===mark)pad.mark(next)
  else next.focus({preventScroll:true})
}
export function menuPage() {
  const sheet=$('fieldSheet')
  if(!sheet?.open || !$('sheetBody').querySelector('#camp, #wardrobe, #wildList, #guide, #fullMap, #prefs')) return null
  return sheet.querySelector('#fieldMenuTabs [aria-current="true"]')?.dataset.menuPage
}
export function openMenu(page='bag') {
  if(!$('fieldMenu') || $('fieldMenu').disabled) return
  const entry=MENU_PAGES.find(([id])=>id===page)
  if(!entry || (page==='journal' && !state.scene.trip)) return
  const sheet=$('fieldSheet')
  if(!sheet.open) send('axis',[0,0])
  pad.clear()
  const pages=MENU_PAGES.filter(([id])=>id!=='journal' || state.scene.trip)
  const current=pages.findIndex(([id])=>id===page)
  const previous=pages[(current+pages.length-1)%pages.length][0]
  const next=pages[(current+1)%pages.length][0]
  for(const tab of $('fieldMenuTabs').children){
    if(tab.dataset.menuPage===previous) tab.dataset.shoulder=pad.keyName('LB')
    else if(tab.dataset.menuPage===next) tab.dataset.shoulder=pad.keyName('RB')
    else delete tab.dataset.shoulder
    tab.hidden=tab.dataset.menuPage==='journal' && !state.scene.trip
    const selected=tab.dataset.menuPage===page
    tab.setAttribute('aria-current',String(selected))
    tab.classList.toggle('gold',selected)
  }
  entry[2]()
  $('sheetBody').scrollTop=0
  if(!sheet.open)sheet.showModal()
  // The browser always focuses the first tab (bag); move to the open page's.
  if(document.activeElement?.closest('#fieldMenuTabs')) sheet.querySelector('[aria-current="true"]')?.focus()
}
// Switched between controller and keyboard: update the key names written on open panels.
export function keysChanged() {
  pad.refreshKeycaps()
  if($('retreat')) $('retreat').dataset.pad=pad.keyName('Start')
  if(!$('fieldMenuTabs')) return
  tabKeys()
  const at=[...$('fieldMenuTabs').children].filter(tab=>!tab.hidden), now=at.findIndex(tab=>tab.getAttribute('aria-current')==='true')
  if(now<0) return
  at[(now+at.length-1)%at.length].dataset.shoulder=pad.keyName('LB')
  at[(now+1)%at.length].dataset.shoulder=pad.keyName('RB')
}
export function turnMenu(dir) {
  const current=menuPage()
  if(!current) return
  const pages=MENU_PAGES.filter(([id])=>id!=='journal' || state.scene.trip)
  const at=pages.findIndex(([id])=>id===current)
  openMenu(pages[(at+dir+pages.length)%pages.length][0])
}
export function mount(ui, transmit, message, sound, icon, evolving) {
  // Interacting with someone or something dismisses the title card.
  send=(action,value)=>{ if(action==='site'||action==='interact')titles.skip(); return transmit(action,value) }
  toast=message
  beep=sound
  portrait=icon
  evolve=evolving
  if(storyPoint)reading={point:storyPoint,line:storyLine}
  storyPoint=null
  storyLine=0
  ui.classList.remove('story-talking')
  ui.innerHTML='<div id="fieldNav"><button id="atlas"><canvas width="150" height="90"></canvas><span></span></button>'+
    '<button id="fieldMenu" aria-haspopup="dialog"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 6h16M4 12h16M4 18h16" stroke="currentColor" stroke-width="2.5" stroke-linecap="round"/></svg>菜单</button><button id="journalQuick" aria-haspopup="dialog" title="手记（J）" hidden><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 6C9 3 5 3 2 4v14c4-1 7 0 10 2 3-2 6-3 10-2V4c-3-1-7-1-10 2v14" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round"/></svg>手记</button><div id="fieldWallet"><div id="fieldMoney"><span>金币</span><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="10" fill="#e8b447" stroke="#ffe4a0" stroke-width="2"/><path d="M12 6l4 6-4 6-4-6Z" fill="#fff1b2"/></svg><strong></strong></div><button id="quickBall" aria-label="切换球"></button></div></div><section id="requestBar" hidden><span id="requestText"></span>'+
    '<button class="gold" id="acceptTrip">接受<small class="keyHint">Y</small></button><button id="declineTrip">婉拒</button></section>'+
    '<section id="wildJoinBar" hidden><button class="gold" id="joinWild">Y 加入战斗</button></section>'+
    '<button id="reel" hidden></button>'+
    '<button id="cutLine" hidden>剪线</button>'+
    '<div class="stick" id="stick"><div></div></div>'+
    // Action area at the lower right: one primary key (data-slot=primary) and at most one small
    // secondary (data-slot=chip), placed by layoutActions.
    '<section class="catchControls" id="actionDock"><div id="wildFocus"></div><div class="actionGrid">'+
    '<button id="sneak">潜行</button>'+
    '<button id="inspectPlace" hidden></button><button id="counter" hidden></button><button id="peerDuel" hidden></button><button id="rideMain" hidden></button><button id="rideSide" hidden></button>'+
    '<button id="challenge" hidden><i></i><span>挑战</span></button>'+
    '<button id="throwBall" hidden><i></i><span>投球</span></button></div></section>'+
    '<figure id="storyPhoto" hidden><canvas width="320" height="174" role="img" aria-label="照片"></canvas></figure>'+
    '<section id="storyDialogue" role="region" aria-label="剧情对话" hidden></section>'+
    '<dialog id="fieldSheet"><nav id="fieldMenuTabs" aria-label="菜单分页">'+
    MENU_PAGES.map(([id,label])=>'<button data-menu-page="'+id+'">'+label+'</button>').join('')+
    '</nav><div id="sheetBody"></div><button id="closeSheet">返回</button></dialog>'
  $('counter').onclick=()=>send('interact','counter')
  $('fieldMenu').onclick=()=>openMenu()
  $('journalQuick').onclick=()=>openMenu('journal')
  $('quickBall').onclick=cycleBall
  for(const tab of $('fieldMenuTabs').children) tab.onclick=()=>openMenu(tab.dataset.menuPage)
  $('reel').onclick=()=>send('reel')
  $('cutLine').onclick=()=>send('reel','cut')
  townUi.mount(send,beep,art,ids)
  fishing.mount(send,beep,new Proxy({},{get:(_,k)=>map?.forms?.[k]||map?.names?.[k]}))
  const dialog=$('fieldSheet')
  // While merged, this page's box is transparent: real clicks and taps on it are ignored, .click()
  // from code works.
  for(const el of [dialog,$('storyDialogue')])el.addEventListener('click',e=>{
    if(e.isTrusted&&document.body.dataset.talk){e.stopPropagation();e.preventDefault()}
  },true)
  crewHold=0
  dialog.addEventListener('pointerdown',crewPress,true)
  dialog.onclose=()=>{
    if(dialog.querySelector('#gymGreeting')&&state?.scene?.gymGreeting)send('gymReady',state.scene.gymGreeting.id)
    if(dialog.dataset.talk)send('bye')
    if(dialog.dataset.site){delete dialog.dataset.site;send('dismiss')}
  }
  $('atlas').onclick=()=>openMenu('map')
  // Long-distance platform of the central station: opens the map to travel to any unlocked
  // signpost.
  $('inspectPlace').onclick=()=>{if(interact?.gym)send('gym',interact.gym);else if(interact?.site==='long_train')openSignTravel();else if(interact?.site)send('site',interact.site);else if(interact?.sign!==undefined)interactSign(interact.sign);else if(interact!==null) send('interact',interact)}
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
    selected=target[0]
    pendingUntil=performance.now()+450
    $('challenge').disabled=$('throwBall').disabled=true
    send(action,selected)
  }
  $('challenge').onclick=()=>attempt('challenge')
  $('throwBall').onclick=()=>attempt('throw')
  $('peerDuel').onclick=()=>send('duel')
}
// force is false for the confirm key: right after the card appears that is likely a repeated throw,
// so it stays open and shows what was caught.
export function dismissReward(force=true) {
  const box=$('catchReward')
  if(!box?.classList.contains('show')) return false
  if(!force && performance.now()-rewardAt<REWARD_HOLD) return true
  clearTimeout(rewardTimer)
  box.classList.remove('show')
  return true
}
// Reward card for a new creature. First catch, new species, shiny and rare ones are celebrated
// more. A tap or a few seconds close it, and it blocks nothing. Throws (events), invitations and
// gifts (gain) all come here.
const RARITY_LABELS={normal:'普通伙伴',rare:'稀有伙伴','very-rare':'非常稀有伙伴',legendary:'传说伙伴',mythical:'梦幻伙伴'}
function reward({key,coins=0,boxed,fresh,level,shiny,count,rare,source,rarity}){
  let box=document.getElementById('catchReward')
  if(!box){
    box=document.createElement('div')
    box.id='catchReward'
    box.innerHTML='<div class="cr-burst"></div><div class="cr-rays"></div><div class="cr-card"><p class="cr-kicker"></p>'+
      '<div class="cr-portrait"><canvas width="48" height="48"></canvas></div><h2></h2><p class="cr-line"></p><p class="cr-tags"></p><small class="cr-pointer">点击或回车继续</small><small class="cr-gamepad"></small></div>'
    // Only the card itself takes taps; stick and buttons around it keep working.
    box.querySelector('.cr-card').onclick=dismissReward
    document.body.appendChild(box)
  }
  box.querySelector('.cr-gamepad').textContent=pad.keyName('A')+' 继续'
  const tier=Object.hasOwn(RARITY_LABELS,rarity)?rarity:rare?'very-rare':'normal'
  const first=count===2, big=first||fresh||shiny||tier!=='normal'
  const name=map.forms?.[key]||map.names[key]
  box.classList.toggle('big',!!big)
  box.classList.toggle('boxed',!!boxed)
  box.dataset.rarity=tier
  box.classList.toggle('rare',tier!=='normal'||!!shiny)
  box.querySelector('.cr-kicker').textContent=RARITY_LABELS[tier]
  box.querySelector('h2').textContent=(source&&source!=='throw'?'得到了 ':'收服了 ')+name+'！'
  box.querySelector('.cr-line').textContent='Lv.'+(level||'?')+' · '+(boxed?'队伍已满 · 已自动送入电脑箱':'加入了队伍')
  box.querySelector('.cr-tags').textContent=[shiny?'✦ 闪光伙伴 ✦':'',first?'你的第一只伙伴！':'',fresh?'伙伴册 +1':'',coins?'金币 +'+coins:''].filter(Boolean).join('　')
  const cv=box.querySelector('canvas')
  const id=ids[key]??'wild_'+key
  // A newly encountered species may still be loading. Never retain the last
  // reward's creature or let an earlier image overwrite this one.
  box.dataset.partner=key
  cv.getContext('2d').clearRect(0,0,cv.width,cv.height)
  delete box.dataset.portraitReady
  const drawPortrait=()=>{
    if(box.dataset.partner!==key||!art.imgs[id+'Idle'])return
    portrait(cv,id,true)
    box.dataset.portraitReady='true'
  }
  if(art.imgs[id+'Idle']) drawPortrait()
  else art.loadWild([key]).then(drawPortrait).catch(()=>{})
  cv.classList.toggle('shiny',!!shiny)
  box.classList.remove('show')
  void box.offsetWidth
  box.classList.add('show')
  if(big){ beep('evolveFanfare',0,.2); navigator.vibrate?.([80,40,80,40,160]) }
  else if(source) beep('caught')
  clearTimeout(rewardTimer)
  rewardAt=performance.now()
  rewardTimer=setTimeout(dismissReward,tier==='legendary'||tier==='mythical'?7000:big?5600:3200)
}
export function update(s,me) {
  state=s
  seat=me
  const p=s.players[me], [x,y]=p.pos, a=s.scene
  if (p.region!==region) {
    titles.arrive(p.region,a.trip?.title)
    if(requested!==p.region) changeRegion(p.region)
    return
  }
  $('ui').classList.toggle('indoors',indoor)
  // A newly unlocked signpost shows a small card; travelling fades in, also within a region.
  const signKey=seat+':'+(a.signs||[]).join(',')
  if(lastSigns && lastSigns.split(':')[0]===String(seat)) {
    const before=lastSigns.split(':')[1].split(',')
    for(const z of a.signs||[]) if(!before.includes(String(z)) && z!==waitingSign) { signCard(index.signs[z][3]); beep('notice') }
  }
  lastSigns=signKey
  if(waitingSign!==null && a.signs?.includes(waitingSign)) {
    const z=waitingSign
    waitingSign=null
    openSignUnlock(z)
    beep('notice')
  }
  if(lastWarp!==null && a.warped!==lastWarp) markArrival()
  lastWarp=a.warped
  updateLife(a)
  townUi.update(s,me,index)
  skills.update(a,beep)
  gyms.update(a,beep)
  if(!p.ride)fieldSfx(p,a,map.rows,tile,indoor,beep,look(region))
  mounts.sounds(p,me,(cue,options)=>beep(cue,0,0,options))
  // Shipwreck Bay: beam, collapsing houses and cries sound by the server clock, softer with
  // distance from the village. Cutscenes hide the buttons.
  bay.sounds(a.trip?.bay,performance.now()/1000,me,clamp(1-(Math.hypot(x-1220,y-840)-260)/700,0,1),(cue,volume)=>beep(cue,0,0,{volume}))
  $('ui').classList.toggle('in-scene',!!a.trip?.bay?.scene?.seats.includes(me))
  if(a.trip)tripUpdate(a.trip)
  school.sfx(a.trip?.school,beep)
  gymGreeting(a.gymGreeting)
  const nearbyBattle=a.joinWild
  $('wildJoinBar').hidden=!nearbyBattle
  if(nearbyBattle){
    $('joinWild').textContent='加入战斗 · '+nearbyBattle.name
    $('joinWild').onclick=()=>send('joinWild',nearbyBattle.id)
  }
  promptNear(x,y)
  if (a.notice && a.notice[0]!==lastNotice) {
    lastNotice=a.notice[0]
    toast(a.notice[1].startsWith('同伴邀请你')?townUi.keyed(a.notice[1]):a.notice[1])
    beep(noticeCue(a.notice[1]))
  }
  const dist = m=>Math.hypot(m[2]-x,m[3]-y)
  // The friend's fainted targets come last: a controller cannot change target, and they must not
  // hide one that can be battled.
  const blocked=m=>!!(m[8] && !m[12] || m[17]===2)
  const front=m=>facingTarget(p.face,m[2]-x,m[3]-y)
  const near=a.wild.filter(m=>reachableWild(m,x,y)).sort((a,b)=>Number(blocked(a))-Number(blocked(b)) || Number(front(b))-Number(front(a)) || dist(a)-dist(b))
  const preferred=near.filter(m=>blocked(m)===blocked(near[0]) && front(m)===front(near[0]))
  const locked=near.find(m=>m[0]===selected)
  if(!a.wild.some(m=>m[0]===selected && dist(m)<260) || (target?.[0]===selected && !locked))selected=null
  target=preferred.includes(locked) ? locked : pickWild(preferred,target?.[0],dist,blocked)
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
  $('sneak').textContent=p.sneak?'潜行中':'潜行'
  $('sneak').hidden=!!p.ride && !mounts.onLand(p)
  $('wildFocus').textContent=empty && target && !down?map.names[target[1]]+' Lv.'+target[6]+' · 没球了':
    empty && down && target[12]?map.names[target[1]]+' · 趴下了\n精灵球用完了':catchLabel(target,p)
  layoutActions(s,me,x,y,dist,down,empty)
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
  if(a.gain && lastGain!==null && a.gain[0]!==lastGain) {
    const [,,key,level,shiny,fresh,boxed,count,source,rare,rarity]=a.gain
    reward({key,level,shiny,fresh,boxed,count,rare,source,rarity})
  }
  if(a.gain || lastGain===null) lastGain=a.gain?a.gain[0]:0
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
    const stillDown=a.wild.some(m=>m[1]===key && m[8] && m[12])
    clearTimeout(notice)
    notice=setTimeout(()=>{
      if(result==='caught') {
        const [,,key,,,,,,coins,boxed,fresh,level,shiny,count,rare,rarity]=event
        reward({key,coins,boxed,fresh,level,shiny,count,rare,rarity})
        beep('caught')
      } else {
        toast(map.names[key]+(stillDown?' 挣脱了！再投一次':' 挣脱了！先对战'))
        beep('escaped')
      }
    },915)
  })
}

export function tap(e) {
  if(!view || !state || townUi.active()) return
  const x=Math.round(view.x+e.clientX*view.w/innerWidth), y=Math.round(view.y+e.clientY*view.h/innerHeight)
  const i=Math.floor(x/tile), j=Math.floor(y/tile)
  if(gyms.steering(state.scene)) return send('move',[x,y])
  const device=gyms.tapped(state.scene,x,y)
  if(device) return send('gym',device)
  if(state.scene.lines[seat]) {
    const {x:a,y:b}=state.scene.lines[seat]
    if(fishing.active()) return
    if(Math.hypot(a*tile+12-x,b*tile+12-y)<32) send('reel')
    else if('.,=+'.includes(map.rows[j]?.[i])) send('move',[x,y])
    return
  }
  if(state.players[seat].ride && !mounts.onLand(state.players[seat])) {
    // While riding on water a tap on it swims there, and a tap on a creature in it approaches.
    const m=state.scene.wild.find(q=>q[19] && Math.hypot(q[2]-x,q[3]-y)<26)
    if(m) { selected=m[0]; return send('approach',m[0]) }
    setMarker([x,y,performance.now()/1000])
    return send('move',[x,y])
  }
  for(const s of state.scene.trip?.spots||[]){
    if(Math.hypot(x-s.x*24-12,y-s.y*24+2)<19)return s.id==='long_train'&&interact?.site===s.id?openSignTravel():send('site',s.id)
  }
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
  const distance = m=>Math.hypot(m[2]-x,m[3]-y-9)
  const m=state.scene.wild.filter(m=>distance(m)<17).sort((a,b)=>distance(a)-distance(b))[0]
  if(!indoor && !m) {
    const hit=map.rows[j]?.[i]
    if(hit && 'TR~'.includes(hit)) return send('interact',[i,j])
    if(map.rows[j+1]?.[i]==='T') return send('interact',[i,j+1])
  }
  selected=m?.[0]
  if (reachableWild(m,...state.players[seat].pos)) return send('axis',[0,0])
  const dest=m?[m[2],m[3]]:[x,y]
  if(!'.,=+'.includes(map.rows[Math.floor(dest[1]/tile)]?.[Math.floor(dest[0]/tile)])) return
  setMarker([...dest,performance.now()/1000])
  if (m) send('approach',m[0])
  else send('move',dest)
}

// The area for the partner arrow and the HUD parts it avoids: stick, action buttons, minimap, top
// bar. Measured from the DOM, so desktop, phone, TV and half screens need no layout of their own;
// measuring forces a reflow, hence every 250 ms at most. The area is that of #ui: the window, or
// this player's half when merged. In CSS pixels, converted to world coordinates when drawn.
let hudEdges=null, hudEdgesAt=-1e9
function hudLayout() {
  const at=performance.now()
  if(at-hudEdgesAt<250 && hudEdges) return hudEdges
  hudEdgesAt=at
  const box=r=>[r.left,r.top,r.right,r.bottom]
  const area=$('ui')?.getBoundingClientRect()
  const avoid=[]
  for(const el of document.querySelectorAll('#ui button, #ui .stick, #wildFocus, #requestBar, #nav button')){
    if(el.closest('dialog') || el.hidden || el.closest('[hidden]') || getComputedStyle(el).visibility==='hidden') continue
    const r=el.getBoundingClientRect()
    if(r.width && r.height) avoid.push(box(r))
  }
  return hudEdges={safe:area?.width && area?.height?box(area):[0,0,innerWidth,innerHeight],avoid}
}
function edgeRoom(view) {
  const {safe,avoid}=hudLayout(), k=view.w/innerWidth
  const world=([l,t,r,b])=>[view.x+l*k,view.y+t*k,view.x+r*k,view.y+b*k]
  return {safe:world(safe),avoid:avoid.map(world)}
}

export function formName(key) {
  return map.forms[key]
}
export function showPortrait(canvas,key,paint) {
  if (!art.imgs[ids[key]+'Idle']) return false
  paint(canvas,ids[key],true)
  return true
}
export function battleUI(ui,a,transmit) {
  if(a.trial){
    const control=a.canRetreat===false?'<small class="gymMatchRule">馆主战 · 无法撤退</small>':
      '<button id="retreat" data-pad="'+pad.keyName('Start')+'" aria-label="撤退（'+(pad.keyName('Start')==='Start'?'手柄 Start':pad.keyName('Start'))+'）">撤退</button>'
    ui.insertAdjacentHTML('beforeend','<section id="encounterBar"><div><strong>'+a.trial+'</strong><small id="trialPhase"></small><small id="battleMoney"></small></div>'+control+'</section>')
    if($('retreat')) $('retreat').onclick=()=>{ $('retreat').disabled=true; transmit('retreat') }
    return
  }
  ui.insertAdjacentHTML('beforeend',
    '<section id="encounterBar"><div><strong>'+map.forms[a.key]+'　Lv.'+a.level+'</strong>'+
    '<small id="wildHp"></small><small id="battleMoney"></small></div><button id="retreat" data-pad="'+pad.keyName('Start')+'" aria-label="撤退（'+(pad.keyName('Start')==='Start'?'手柄 Start':pad.keyName('Start'))+'）">撤退</button></section>')
  $('retreat').onclick=()=>{ $('retreat').disabled=true; transmit('retreat') }
}
export function updateBattle(a) {
  if($('battleMoney') && a.wallet!=null) $('battleMoney').textContent=a.wallet+' 金币'
  if(a.trial && $('trialPhase')){
    $('trialPhase').textContent=a.phase?'第二阶段 · 护盾与绝招':a.duel?'':a.coop?'双人协作':'独自挑战'
    $('encounterBar').classList.toggle('opening',!!a.phase)
    return
  }
  if (!$('wildHp')) return
  $('wildHp').textContent='体力 '+a.hp+'%'+(a.coop?' · 双人协作':'')
  $('retreat').disabled=!!a.ending
}

// The same sheet hosts the party, the regional guide and the trainer's private album.
const elements={water:'水',fire:'火',electric:'电',rock:'岩石',ground:'地面',grass:'草',ice:'冰',steel:'钢',
  ghost:'幽灵',dark:'恶',psychic:'超能',poison:'毒',fighting:'格斗',normal:'一般',dragon:'龙',flying:'飞行',bug:'虫',fairy:'妖精'}
function typeBadges(form) {
  const row=index.catalog[form]
  const types=[row[0],row[6]].filter(Boolean)
  return '<span class="monTypes" aria-label="属性">'+types.map(t=>
    '<span class="monType" data-type="'+t+'">'+(elements[t]||t)+'</span>').join('')+'</span>'
}
const tags={gym:'道馆',boss:'霸主',elite:'精英',legend:'传说',clue:'调查',story:'往事',hook:'车站'}
// Team panel: tapping a creature opens a small menu (view, swap, set as follower, store or add).
// group is the page; menu the creature with an open menu; crewView the one with details; pick waits
// for the second creature of a swap or replacement: {kind:'swap' 'replace', from}.
let group='team', menu=-1, crewView=-1, pick=null, crewBusy=0, crewFocus='', crewPad=false, crewShown=''
// Releasing: bulk is the Set of selected indices in the box's bulk mode, else null. ask is the
// confirmation {ids, step}, where step 2 asks again for shiny or high-level ones. The server quotes
// the experience (trip.quote). askNonce starts at a random number, so that after a reload it cannot
// match an old quote the server still holds. freed is the release sent and not answered yet; said
// is the sentence above the list afterwards.
let freed=null, said=''
// Plays an evolution (provided by game.js) and resolves at its end.
let evolve=async()=>{}
let bulk=null, ask=null, askNonce=Math.floor(Math.random()*2147483646)
// Do not redraw the panel before this moment while the mouse holds a row: replacing the button
// between press and release would lose the click.
let crewHold=0
function crewSync(){
  const a=state?.scene?.trip
  if(a && freed && !($('fieldSheet')?.open && $('crew'))) lateFreed(a.released)
  if(!a || !$('fieldSheet')?.open || !$('crew') || $('crew').dataset.key===crewKey(a,state.scene.book))return
  if(performance.now()<crewHold)return
  crewBusy=0
  crewFreed(a.released)
  partyPage()
}
// The panel was closed before the result arrived: still tell it, and show evolutions. Waits while
// something else is going on.
function lateFreed(done){
  if(!done || done.id===freed.was || done.ids.join()!==freed.ids.join())return
  if(state.scene.kind!=='field' || document.querySelector('dialog[open]') || storyActive())return
  freed=null
  toast(freedLine(done,k=>map.forms[k]))
  if(done.growth.some(r=>r.evolved))evolve(done)
}
// The result of a release: stay in the box, tell who grew, and allow the next batch. Only for this
// page's own request.
function crewFreed(done){
  if(!freed || !done || done.id===freed.was || done.ids.join()!==freed.ids.join())return
  const multi=freed.multi
  freed=null
  said=freedLine(done,k=>map.forms[k])
  beep(done.growth.some(r=>r.levelled)?'levelUp':'confirm')
  if(multi){
    const {party,locked={}}=state.scene.trip, next=state.scene.book.findIndex((m,n)=>!m.released&&!party.includes(n)&&!locked[n])
    bulk=next<0?null:new Set()
    crewFocus=next<0?'':'mon'+next
  }
  if(!done.growth.some(r=>r.evolved))return
  // Someone evolves: put the panel away to watch, then return to the same place in the box.
  const back=group
  setTimeout(()=>{
    if(state.scene.kind!=='field')return
    $('fieldSheet').close()
    evolve(done).then(()=>{
      if(state?.scene?.kind!=='field' || state.scene.trip===undefined || document.querySelector('dialog[open]') || storyActive())return
      const line=said
      openMenu('team')
      group=back
      said=line
      if(multi&&back==='box'&&state.scene.book.some((m,n)=>!m.released&&!state.scene.trip.party.includes(n)&&!state.scene.trip.locked?.[n]))bulk=new Set()
      partyPage()
    })
  },0)
}
// The sentence shown after a release.
export function freedLine(done,name){
  const up=done.growth.filter(r=>r.levelled).map(r=>name(r.form)+' 升到 Lv.'+r.level)
  const gained=Math.max(0,...done.growth.map(r=>r.gained))
  return done.ids.length+' 只伙伴回到了原野。'+(up.length?up.join('、')+'！':gained?'队伍各得 '+gained+' 点经验。':'队伍已到等级上限，没有获得经验。')
}
// "Select duplicates": of each species (team included) keep the strongest and select the rest.
// Shiny, high-level and locked ones are never selected automatically and are kept first.
export function duplicates(book,box,team,locked,rules){
  const keep=new Map(), rank=n=>{const m=book[n];return [team.includes(n)||!!locked[n]?1:0,m.shiny?1:0,m.level,m.xp||0]}
  const better=(a,b)=>{const x=rank(a),y=rank(b);for(let k=0;k<x.length;k++)if(x[k]!==y[k])return x[k]>y[k];return false}
  for(const n of [...team,...box]){const f=book[n].form;if(!keep.has(f)||better(n,keep.get(f)))keep.set(f,n)}
  // Never select one with a higher level than the one kept (team members and shiny ones are kept
  // first and may be lower), since a release cannot be undone.
  return box.filter(n=>keep.get(book[n].form)!==n && book[n].level<=book[keep.get(book[n].form)].level && !locked[n] && !precious(book[n],rules)).sort((a,b)=>book[a].level-book[b].level).slice(0,rules.max||12)
}
function crewPress(e){
  // Tapping a row while choosing the second creature sends an action and may be redrawn; otherwise
  // it only changes the menu or selection on this page.
  if(pick || !e.target.closest?.('#crew .monRow'))return
  crewHold=performance.now()+4000
  const end=()=>{
    removeEventListener('pointerup',end,true)
    removeEventListener('pointercancel',end,true)
    // The click follows the release; catch up on the skipped redraw after it.
    crewHold=performance.now()+50
    setTimeout(crewSync,60)
  }
  addEventListener('pointerup',end,true)
  addEventListener('pointercancel',end,true)
}
// Whether a quote belongs to this confirmation: nonce and list of indices must both match; the
// server returns the list unchanged.
export function quoteMatches(q,want){
  return !!q && !!want && q.nonce===want.nonce && Array.isArray(q.ids) && q.ids.length===want.ids.length &&
    q.ids.every((n,k)=>n===want.ids[k])
}
// For tests: the current quote number.
export function askNonceNow(){ return askNonce }
function imageTag(k,shiny=false){
  return '<canvas class="monIcon'+(shiny?' shiny':'')+'" data-form="'+k+'" width="48" height="48"></canvas>'
}
function fillIcons(){
  for(const canvas of $('sheetBody').querySelectorAll('[data-form]'))showPortrait(canvas,canvas.dataset.form,portrait)
}
// Base stats for the current form and level, using the unrounded values exported from the battle
// engine.
export function memberStats(m,data) {
  const g=data.statGrowth||{step:.02,until:10,late_step:.015,max_bonus:.48}
  const boost=1+Math.min(g.max_bonus,g.step*(Math.min(m.level,g.until)-1)+g.late_step*Math.max(0,m.level-g.until))
  const base=data.formStats?.[m.form]||data.catalog[m.form].slice(3,6)
  return base.map(value=>Math.max(1,Math.round(value*boost)))
}
const STAT_ICONS=[
  ['体力','#ff8d9d','<path d="M12 21 3.6 12.8C-1 7.8 5.8 1.9 12 8c6.2-6.1 13-.2 8.4 4.8Z"/>'],
  ['攻击','#f8d58b','<path d="M19 2 22 5 11 16 8 16 8 13Z"/><path d="m6 12 6 6-2 2-2-2-4 4-2-2 4-4-2-2Z"/>'],
  ['防御','#88d5f4','<path d="M12 2 21 6v6c0 5-5 8-9 10-4-2-9-5-9-10V6Z"/><path d="m12 6 5 2v4c0 3-2 5-5 7" fill="none" stroke="#30586b" stroke-width="1.6"/>']
]
function statRow(m) {
  return '<span class="monStats">'+memberStats(m,index).map((value,i)=>{
    const [label,color,path]=STAT_ICONS[i]
    return '<span class="monStat" title="'+label+'" aria-label="'+label+' '+value+'"><svg viewBox="0 0 24 24" aria-hidden="true" fill="'+color+'">'+path+'</svg>'+value+'</span>'
  }).join('')+'</span>'
}
function memberInfo(n){
  const m=state.scene.book[n], k=m.form
  const [type,moves,ult,,,,secondary]=index.catalog[k]
  const status=[type,secondary].filter(Boolean).map(v=>elements[v]||v).join(' / ')
  const list=moves.join('　·　')
  return '<section class="memberDetail"><strong>'+map.forms[k]+'</strong><small>'+
    [status,n===0?'最初的伙伴':title(m.area),m.nature,m.size?Math.round(m.size*100)+'% 体型':'',index.skills[k]].filter(Boolean).join(' · ')+
    '</small>'+mounts.rideLine(index,m)+statRow(m)+'<p>'+list+'</p><b>'+(ult?'绝招　'+ult:'最终进化后解锁绝招')+'</b></section>'
}
// Signature of the team panel: redraw only when the team's order or a creature (evolution, level,
// new catch) changed.
function crewKey(trip,book){
  return trip.party.join(',')+'|'+book.map(m=>m.form+':'+m.level+':'+m.xp+':'+(m.walked||0)+':'+(m.shiny?1:0)+(m.released?':r':'')).join(',')+
    '|'+JSON.stringify(trip.quote||null)+'|'+(trip.released?.id||'')+'|'+Object.keys(trip.locked||{}).join(',')
}
// Sends one change with the team as seen at that moment. The server applies it only if the team is
// unchanged, so repeated taps and resends take effect once. Buttons stay locked until the reply, or
// 1.5 s if it was refused.
function crewAct(op,...ids){
  if(performance.now()<crewBusy)return
  send('team',[op,...ids,state.scene.trip.party.slice()])
  crewBusy=performance.now()+1500
  menu=-1
  pick=null
  partyPage()
  setTimeout(()=>{ if($('fieldSheet').open && $('crew') && crewBusy && performance.now()>=crewBusy){crewBusy=0;partyPage()} },1550)
}
// Releasing asks for a quote first, which changes nothing on the server, and sends release after
// the confirmation; both include the team as seen.
function askRelease(ids){
  // Every quote gets a new number, and the confirmation accepts only that one.
  askNonce=(askNonce+1)%2147483647
  ask={ids:ids.slice(),step:1,nonce:askNonce}
  menu=-1
  send('team',['quote',ask.ids,state.scene.trip.party.slice(),ask.nonce])
  crewFocus='askCancel'
  partyPage()
}
function releaseGo(){
  if(!ask||performance.now()<crewBusy)return
  send('team',['release',ask.ids,state.scene.trip.party.slice()])
  crewBusy=performance.now()+1500
  freed={ids:ask.ids,multi:!!bulk,was:state.scene.trip.released?.id}
  ask=null
  bulk=null
  partyPage()
  setTimeout(()=>{ if($('fieldSheet')?.open && $('crew') && crewBusy && performance.now()>=crewBusy){crewBusy=0;partyPage()} },1550)
}
function precious(m,rules){
  return !!m.shiny||m.level>=(rules.confirmLevel||15)
}
function releasePage(a,busy){
  const book=a.book, rules=a.trip.releaseRules||{}, q=a.trip.quote
  const ready=quoteMatches(q,ask)
  const mons=ask.ids.map(n=>book[n])
  const rare=mons.filter(m=>precious(m,rules))
  let gain='<p class="askWait">正在估算队伍能拿到的经验…</p>'
  if(ready&&q.error)gain='<p class="askWarn">'+esc(q.error)+'</p>'
  else if(ready)gain='<p>留在队伍里的伙伴会获得经验：</p><ul class="askGain">'+q.growth.map(r=>'<li>'+map.forms[r.old]+
      '<span>'+(r.levelled?'Lv.'+r.prior+' → <b>Lv.'+r.level+'</b>':'Lv.'+r.level)+'</span><b>'+(r.gained>0?'+'+r.gained+' EXP':r.capped?'已到上限':'+0 EXP')+
      '</b>'+(r.evolved?'<em>要进化了！</em>':'')+'</li>').join('')+'</ul>'+
      (q.coins?'<small class="wallet">金币 +'+q.coins+'</small>':'')+(q.capHint?'<p class="capHint">'+q.capHint+'</p>':'')
  $('wildList').innerHTML='<section id="releaseAsk"><h4>放生'+(mons.length>1?' '+mons.length+' 只伙伴':' '+map.forms[mons[0].form])+'？</h4>'+
    '<div class="askMons">'+mons.map(m=>'<span>'+imageTag(m.form,m.shiny)+'<small>'+(m.shiny?'✦ ':'')+map.forms[m.form]+' Lv.'+m.level+'</small>'+mounts.rideBadge(index,m)+'</span>').join('')+'</div>'+
    '<p>放生后它们会回到原野，不能再找回来。图鉴里的收服记录会留着。</p>'+gain+
    (ask.step===2?'<p class="askWarn">其中有'+[rare.some(m=>m.shiny)?'异色伙伴':'',rare.some(m=>m.level>=(rules.confirmLevel||15))?'Lv.'+(rules.confirmLevel||15)+' 以上的伙伴':''].filter(Boolean).join('和')+
      '。真的要放生吗？再按一次「确定放生」。</p>':'')+
    '<div class="crewKeys"><button id="askGo" data-key="askGo" class="gold">'+(ask.step===2?'确定放生':'放生')+'</button>'+
    '<button id="askCancel" data-key="askCancel">取消</button></div></section>'
  $('askGo').disabled=busy||!ready||!!q.error
  $('askGo').onclick=()=>{
    if(ask.step===1&&rare.length){ask.step=2;crewFocus='askCancel';return partyPage()}
    releaseGo()
  }
  $('askCancel').onclick=()=>{
    const first=ask.ids[0]
    ask=null
    crewFocus=bulk?'bulkGo':'mon'+first
    partyPage()
  }
}
const BULK_TIP='点一下勾选，再点一下取消'
function bulkStart(first){
  bulk=new Set(first===undefined?[]:[first])
  said=''
  menu=crewView=-1
}
// Selecting one in bulk mode changes only its row and the count, not the list, so page, focus and
// the next click are unaffected.
function bulkToggle(btn,n){
  const a=state.scene, why=a.trip.locked?.[n], max=a.trip.releaseRules?.max||12
  said=''
  let note=BULK_TIP
  if(why)note=crewName(n)+'：'+why
  else if(bulk.has(n))bulk.delete(n)
  else if(bulk.size<max)bulk.add(n)
  else note='一次最多放生 '+max+' 只，先取消一只再选'
  const on=bulk.has(n)
  btn.classList.toggle('chosen',on)
  if(!why){
    btn.setAttribute('aria-pressed',on)
    btn.querySelector('.tick').textContent=on?'✓':''
  }
  // The hint is inside the panel: a toast would be covered by the dialog.
  $('bulkNote').textContent=note
  $('bulkNote').classList.toggle('warn',note!==BULK_TIP)
  $('bulkCount').textContent=bulk.size
  $('bulkGo').disabled=performance.now()<crewBusy||!bulk.size
  $('bulkGo').classList.toggle('gold',bulk.size>0)
  if($('fieldSheet').querySelector('.pad-focus'))pad.mark(btn)
  else btn.focus({preventScroll:true})
}
function crewName(n){
  const m=state.scene.book[n]
  return map.forms[m.form]
}
function partyPage(){
  const a=state.scene,team=a.trip.party,book=a.book
  const busy=performance.now()<crewBusy
  // The server's state changed: close menus and selections whose creature has left the page.
  if(pick && (pick.kind==='swap'?!team.includes(pick.from)||team.length<2:team.includes(pick.from)||book[pick.from]===undefined))pick=null
  const shown=pick?'team':group
  // Released creatures stay in the book, so indices do not move, but appear in no list.
  const box=book.map((m,i)=>i).filter(i=>!team.includes(i)&&!book[i].released)
  const locked=a.trip.locked||{}, rules=a.trip.releaseRules||{max:12}
  if(ask && ask.ids.some(n=>!book[n]||book[n].released))ask=null
  if(bulk && (shown!=='box'||pick)){bulk=null}
  if(bulk)for(const n of [...bulk])if(!box.includes(n)||locked[n])bulk.delete(n)
  const list=shown==='team'?team:box
  if(!list.includes(menu))menu=-1
  if(crewView>=0 && !book[crewView])crewView=-1
  // Remember the focus (activeElement or the controller's highlight) and restore it after
  // redrawing.
  const sheet=$('fieldSheet'), old=sheet.querySelector('.pad-focus[data-key]')||(sheet.contains(document.activeElement)?document.activeElement:null)
  const focusKey=crewFocus||old?.dataset?.key||''
  const usePad=crewPad||!!sheet.querySelector('.pad-focus')
  // A different page (or "replace" switching to the team) starts at the top; the same page keeps
  // its scroll position.
  const scroll=crewShown===shown?$('wildList')?.scrollTop||0:0
  crewShown=shown
  const gone=book.filter(m=>m.released).length
  $('sheetBody').innerHTML='<section id="crew" class="'+(ask?'asking':shown+(crewView>=0?' viewing':menu>=0?' choosing':''))+'"><header class="wallet"><h3>同行伙伴</h3><strong>收服 '+(book.length-1)+(gone?' · 放生 '+gone:'')+'</strong></header>'+
    '<div class="tripTabs"><button id="teamTab" data-key="teamTab">队伍 '+team.length+'/6</button><button id="boxTab" data-key="boxTab">电脑箱 '+box.length+
    '</button></div><div id="pickHint"></div><div id="wildList"></div><div id="profile"></div></section>'
  $(shown==='team'?'teamTab':'boxTab').classList.add('gold')
  for(const [id,to] of [['teamTab','team'],['boxTab','box']])$(id).onclick=()=>{group=to;menu=crewView=-1;pick=null;bulk=ask=null;said='';partyPage()}
  tabKeys()
  if(pick){
    $('pickHint').innerHTML='<p>'+(pick.kind==='swap'?'和<b>'+crewName(pick.from)+'</b>换位：选另一只伙伴':
      '队伍满了，让<b>'+crewName(pick.from)+'</b>换下谁？被换下的会回到电脑箱')+'</p><button id="cancelPick" data-key="cancelPick">取消</button>'
    $('cancelPick').onclick=()=>{
      crewFocus='mon'+pick.from
      if(pick.kind==='replace')group='box'
      menu=pick.from
      pick=null
      partyPage()
    }
  }
  if(ask){
    releasePage(a,busy)
    return crewFinish(a,book,busy,focusKey,usePad)
  }
  // "Bulk release" in the box: tap to select, confirm once.
  if(shown==='box'&&!pick&&box.length){
    const free=box.filter(n=>!locked[n])
    if(bulk){
      const twins=duplicates(book,box,team,locked,rules)
      $('pickHint').innerHTML='<p>已选 <b id="bulkCount">'+bulk.size+'</b> / '+Math.min(rules.max||12,free.length)+
        '<small id="bulkNote" role="status">'+(said||BULK_TIP)+'</small></p>'+
        '<button id="bulkTwins" data-key="bulkTwins">选重复的</button>'+
        '<button id="bulkGo" data-key="bulkGo"'+(bulk.size?' class="gold"':'')+'>放生所选</button><button id="bulkCancel" data-key="bulkCancel">取消</button>'
      $('bulkTwins').disabled=busy||!twins.length
      $('bulkTwins').onclick=()=>{bulk=new Set(twins);said='每种留一只；更强的、异色和高等级的没有选';partyPage()}
      $('bulkGo').disabled=busy||!bulk.size
      $('bulkGo').onclick=()=>askRelease([...bulk].sort((x,y)=>x-y))
      $('bulkCancel').onclick=()=>{bulk=null;said='';crewFocus='bulkRelease';partyPage()}
    }else{
      $('pickHint').innerHTML='<p role="status">'+(said||(free.length?'':'电脑箱里的伙伴都不能放生：初始、结缘和传说的伙伴会一直留着。'))+'</p>'+
        '<button id="bulkRelease" data-key="bulkRelease" class="bulkRelease">多选放生</button>'
      $('bulkRelease').disabled=busy||!free.length
      $('bulkRelease').onclick=()=>{
        // The list stays where it is and the focus goes to the first visible creature that can be
        // released.
        const seen=$('wildList').getBoundingClientRect()
        const here=[...$('wildList').querySelectorAll('.monRow')].filter(b=>{ const r=b.getBoundingClientRect(); return pad.visible(b) && r.top>=seen.top-2 && r.bottom<=seen.bottom+2 }).map(b=>+b.dataset.mon).find(n=>!locked[n])
        bulkStart();crewFocus='mon'+(here??free[0]??'');partyPage()
      }
    }
  }
  if(!list.length)$('wildList').innerHTML='<p class="emptyBox">队伍满员后，新伙伴会来到这里。</p>'
  list.forEach(n=>{
    const m=book[n], at=team.indexOf(n), btn=document.createElement('button')
    const chosen=!!bulk?.has(n)
    btn.className='monRow'+(at>=0&&at<3?' fights':'')+(menu===n||crewView===n?' viewed':'')+(pick?.from===n?' picking':'')+(chosen?' chosen':'')+(bulk&&locked[n]?' locked':'')
    btn.dataset.key='mon'+n
    btn.dataset.mon=n
    // Those that cannot be released are not disabled, so a controller can reach them and learn why.
    if(bulk&&locked[n])btn.setAttribute('aria-disabled','true')
    else if(bulk)btn.setAttribute('aria-pressed',chosen)
    const tick=bulk?'<em class="tick">'+(locked[n]?'—':chosen?'✓':'')+'</em>':''
    const marks=(at===0?'<em class="fighter lead">随行</em>':'')+(at>=0&&at<3?'<em class="fighter">出战</em>':'')
    // Cards show only what helps to recognise and compare: name, level, types, three stats. Where
    // it was caught and its moves are under "moves".
    btn.innerHTML=imageTag(m.form,m.shiny)+'<span class="monBody"><span class="monName">'+tick+'<b>'+(m.shiny?'✦ ':'')+map.forms[m.form]+'</b><i>Lv.'+m.level+'</i>'+mounts.rideBadge(index,m)+'</span>'+
      '<span class="monMarks">'+typeBadges(m.form)+marks+'</span>'+
      (bulk&&locked[n]?'<small>'+locked[n]+'</small>':statRow(m))+
      '<progress value="'+(m.next?m.xp-m.floor:1)+'" max="'+(m.next?m.next-m.floor:1)+'"></progress></span>'
    btn.disabled=busy||pick?.kind==='swap'&&pick.from===n
    btn.onclick=()=>{
      if(bulk)return bulkToggle(btn,n)
      if(pick){
        const {kind,from}=pick
        crewFocus='mon'+from
        if(kind==='replace')group='team'
        return crewAct(kind,from,n)
      }
      said=''
      menu=menu===n?-1:n
      crewFocus=menu===n?'menu0':'mon'+n
      partyPage()
    }
    const row=document.createElement('div')
    row.className='partyLine'
    row.append(btn)
    $('wildList').append(row)
    if(menu!==n)return
    // The small menu is right below the row, so pressing down enters it.
    const items=at>=0?[
      ['view','招式'],
      ['swap','换位',team.length<2],
      ['lead',at===0?'随行中':'设为随行',at===0],
      ['box','寄存',team.length<=1],
      ['release','放生',team.length<=1||!!locked[n]],
    ]:[
      ['view','招式'],
      ['in',team.length>=6?'入队 · 换下谁':'入队'],
      ['release','放生',!!locked[n]],
    ]
    items.push(['close','取消'])
    const pop=document.createElement('div')
    pop.className='monMenu'
    items.forEach(([act,label,off],k)=>{
      const b=document.createElement('button')
      b.textContent=label
      b.dataset.act=act
      b.dataset.key=k?'act-'+act:'menu0'
      b.disabled=busy||!!off
      if(act==='box'&&off)b.title='队伍里至少要留一只'
      if(act==='release'&&off)b.title=locked[n]||'队伍里至少要留一只'
      b.onclick=()=>{
        if(act==='close'){menu=-1;crewFocus='mon'+n;return partyPage()}
        if(act==='view'){crewView=crewView===n?-1:n;menu=-1;crewFocus='mon'+n;return partyPage()}
        if(act==='swap'){pick={kind:'swap',from:n};menu=-1;crewFocus='mon'+team.find(x=>x!==n);return partyPage()}
        if(act==='in'&&team.length>=6){pick={kind:'replace',from:n};menu=-1;crewFocus='mon'+team[0];return partyPage()}
        if(act==='release')return askRelease([n])
        crewFocus='mon'+n
        // After storing or adding, the creature is on the other page; the focus goes to its
        // neighbour.
        if(act==='box'||act==='in')crewFocus='mon'+(list[list.indexOf(n)+1]??list[list.indexOf(n)-1]??n)
        if(act==='lead')return crewAct('swap',n,team[0])
        if(act==='box')return crewAct('box',n)
        if(act==='in')return crewAct('in',n)
      }
      pop.append(b)
    })
    row.after(pop)
  })
  $('wildList').scrollTop=scroll
  if(crewView>=0 && !pick){
    const at=team.indexOf(crewView)
    $('profile').innerHTML=memberInfo(crewView)+'<div class="crewKeys">'+(at>=0?'<button id="earlier" data-key="earlier">上移</button><button id="later" data-key="later">下移</button>':'')+
      '<button id="hideInfo" data-key="hideInfo">关闭</button></div>'
    if(at>=0){
      $('earlier').disabled=busy||at===0
      $('later').disabled=busy||at===team.length-1
      $('earlier').onclick=()=>{crewFocus='earlier';crewAct('up',crewView)}
      $('later').onclick=()=>{crewFocus='later';crewAct('down',crewView)}
    }
    $('hideInfo').onclick=()=>{crewFocus='mon'+crewView;crewView=-1;partyPage()}
  }
  crewFinish(a,book,busy,focusKey,usePad)
}
function crewFinish(a,book,busy,focusKey,usePad){
  $('crew').dataset.key=crewKey(a.trip,book)
  $('crew').dataset.busy=busy?'1':''
  fillIcons()
  const target=focusKey&&$('sheetBody').querySelector('[data-key="'+focusKey+'"]')
  if(target && !target.disabled){
    if(usePad)pad.mark(target)
    else target.focus({preventScroll:true})
    target.scrollIntoView({block:'nearest'})
    crewFocus=''
    crewPad=false
  }else if(busy && focusKey){
    // Buttons are disabled while waiting for the reply; remember the focus for the redraw.
    crewFocus=focusKey
    crewPad=usePad
  }else{
    crewFocus=''
    crewPad=false
  }
}
// Esc / B goes back one level at a time: second choice, menu, details, then the panel.
function crewBack(){
  if(!$('crew'))return false
  if(ask){$('askCancel').click();return true}
  if(pick){$('cancelPick').click();return true}
  if(bulk){$('bulkCancel').click();return true}
  if(menu>=0){crewFocus='mon'+menu;menu=-1;partyPage();return true}
  if(crewView>=0){$('hideInfo').click();return true}
  return false
}
function showCrew(){
  group='team'
  crewShown=''
  menu=crewView=-1
  pick=null
  bulk=ask=null
  if(freed)freed.multi=false   // reopened before the result arrived: still tell it, but do not resume the selection
  said=''
  partyPage()
}
// ---- Sub-pages (team / box, the journal's six pages): LT / RT ----
const subTabs=()=>[...($('sheetBody')?.querySelectorAll('#crew > .tripTabs > button, #guide > .tripTabs > button')||[])]
// Key labels on the tabs: LT on the previous page, RT on the next, like LB / RB on the main tabs.
// With two pages LT is on the left and RT on the right.
function tabKeys(){
  const tabs=subTabs(), at=tabs.findIndex(b=>b.classList.contains('gold')), n=tabs.length
  if(at<0)return
  for(const b of tabs)delete b.dataset.shoulder
  tabs[(at+n-1)%n].dataset.shoulder=pad.keyName(n===2&&at===0?'RT':'LT')
  if(n>2)tabs[(at+1)%n].dataset.shoulder=pad.keyName('RT')
}
export function turnTab(dir){
  if(!$('fieldSheet')?.open || ask)return false
  const tabs=subTabs(), at=tabs.findIndex(b=>b.classList.contains('gold'))
  if(at<0)return false
  const next=tabs[(at+dir+tabs.length)%tabs.length]
  next.click()
  return true
}
// Controller shortcuts in the box: X starts a selection at the cursor; while selecting, X picks
// duplicates and Y releases them.
export function crewShortcut(key){
  if(!$('fieldSheet')?.open || !$('crew')?.classList.contains('box'))return false
  if(bulk){const b=$(key==='x'?'bulkTwins':'bulkGo');if(b&&!b.disabled)b.click();return true}
  if(key!=='x' || !$('bulkRelease') || $('bulkRelease').disabled)return false
  const at=pad.marked()?.dataset.mon, n=at===undefined?-1:+at
  if(n<0 || state.scene.trip.locked?.[n]){$('bulkRelease').click();return true}
  bulkStart(n)
  crewFocus='mon'+n
  partyPage()
  return true
}
// Journal pages longer than the screen: up and down scroll first and move the cursor at the end.
// next is the control the cursor would move to.
export function scrollGuide(dir,next){
  const box=$('guideBody')
  if(!box || dir!=='up'&&dir!=='down')return false
  const down=dir==='down'
  if(down?box.scrollTop+box.clientHeight>=box.scrollHeight-2:box.scrollTop<=1)return false
  if(next&&box.contains(next)){
    const r=next.getBoundingClientRect(), b=box.getBoundingClientRect(), reach=b.height*.5
    if(down?r.top<b.bottom+reach:r.bottom>b.top-reach)return false
  }
  box.scrollBy({top:(down?1:-1)*Math.max(80,box.clientHeight*.45),behavior:'smooth'})
  return true
}
function sheetAction(id,action,value){
  if($(id))$(id).onclick=()=>{ $('fieldSheet').close();send(action,value) }
}
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
function guide(tab='next'){
  const at=$('guide')?.dataset.tab===tab?$('guideBody').scrollTop:0
  keepFocus($('sheetBody'),()=>drawGuide(tab))
  $('guideBody').scrollTop=at
}
function drawGuide(tab){
  const a=state.scene.trip,stats=a.stats
  $('sheetBody').innerHTML='<section id="guide"><header class="wallet"><h3>'+title(region)+'</h3><strong>'+skyName(a.sky,look(region))+' · '+(a.low?'退潮':'涨潮')+
    '</strong></header><div class="tripTabs"><button id="nextPage">下一步</button><button id="localPage">附近</button><button id="friendsPage">同行</button><button id="peoplePage">人物</button><button id="ridesPage">坐骑</button><button id="memoryPage">纪念册</button></div><div id="guideBody"></div></section>'
  for(const page of ['next','local','friends','people','rides','memory'])$(page+'Page').onclick=()=>{beep('pageTurn');guide(page)}
  $(tab+'Page').classList.add('gold')
  tabKeys()
  $('guide').dataset.tab=tab
  $('guide').dataset.signature=guideKey(a)
  const body=$('guideBody')
  if(tab==='next'){
    const goal=state.scene.goal
    body.innerHTML=(a.school?.stolen?school.COVER:'')+'<section class="journalHint">'+(goal?
      '<h4>'+esc(goal.name)+'</h4><p>'+esc(journalHint(goal))+'</p>':
      '<p>这段旅程先走到这里。前面的路还在修，修好以前，可以坐小火车、钓鱼、骑伙伴出海，或者去看看认识的人。</p>')+'</section>'
  }else if(tab==='local'){
    const p=state.players[seat].pos
    const entries=a.spots.filter(s=>!s.hidden).sort((l,r)=>Number(l.done)-Number(r.done))
    const trails=a.spots.filter(s=>s.hidden && s.stage>0)
    body.innerHTML='<div class="paths"></div><div id="discoveries"></div>'
    for(const n of a.roads){
      const [,name,z,to]=index.tracks[n]
      if(z!==region&&to!==region)continue
      const b=document.createElement('button')
      b.textContent=name+' → '+title(z===region?to:z)
      b.onclick=()=>{ $('fieldSheet').close();send('shortcut',n) }
      body.querySelector('.paths').append(b)
    }
    for(const s of entries){
      const b=document.createElement('button')
      b.dataset.site=s.id
      const d=Math.hypot(p[0]-s.x*24-12,p[1]-s.y*24-12)
      b.innerHTML='<i class="'+s.kind+'">'+(s.done?'✓':s.kind==='elite'?'？':tags[s.kind])+'</i><span>'+s.name+
        (s.level && s.kind!=='elite'?'<small>Lv.'+s.level+'</small>':'')+'</span><b>'+(d<43?'查看':Math.ceil(d/24)+' 步')+' ›</b>'
      b.onclick=()=>{ $('fieldSheet').close();send('site',s.id) }
      $('discoveries').append(b)
    }
    for(const s of trails){
      const b=document.createElement('button')
      b.dataset.site=s.id
      b.className='trail'
      b.innerHTML='<i class="elite">？</i><span>追踪中 · '+s.name+'<small>'+(s.trace||'就在这附近')+'</small></span><b>自己找 ›</b>'
      b.onclick=()=>{ $('fieldSheet').close();send('site',s.id) }
      $('discoveries').append(b)
    }
    if(!entries.length&&!trails.length)$('discoveries').innerHTML='<p>'+(region<index.zones.length?'这一带没看到明显的动静。留意地上的足迹。':'看看屋内的陈设，或出门继续探索。')+'</p>'
    body.insertAdjacentHTML('beforeend','<button id="searchPoint">四处找找有没有痕迹</button>')
    $('searchPoint').disabled=!a.spots.length
    sheetAction('searchPoint','search')
  }else if(tab==='friends'){
    const mark=a.marks[1-seat]
    body.innerHTML='<div class="friendCard"><strong id="peerName"></strong><small>'+(state.players[1-seat].apart?'在雾里走散了':title(state.players[1-seat].region))+
      (a.bot?' · AI 同行':' · 在线')+'</small></div><button class="gold" id="duel">发起劲敌对战</button>'+
      '<p>劲敌战 '+stats.duels+' 场　'+stats.wins+' 胜　'+stats.losses+' 负</p>'+
      (state.solo?'':'<div class="tripTabs"><button id="markHere">标记这里</button><button id="shareEvidence">分享线索</button></div>'+
        (mark?'<button id="goMark">好友标记 · '+title(mark[0])+' ('+mark[1]+', '+mark[2]+')</button>':''))+
      '<p>'+(a.clue||'')+'</p><p>'+(a.observer?'好友发现　'+a.observer:'')+'</p>'
    $('peerName').textContent=state.players[1-seat].name
    $('duel').disabled=(!state.solo&&a.bot)||!!a.invited||!!a.apart
    sheetAction('duel','duel')
    sheetAction('markHere','mark')
    if($('shareEvidence'))$('shareEvidence').disabled=!a.clue
    sheetAction('shareEvidence','share')
    if($('goMark'))$('goMark').disabled=mark[0]!==region
  }else if(tab==='people'){
    peoplePage(body,index,a,{art,ids,portrait,title})
  }else if(tab==='rides'){
    mounts.ridesPage(body,index,state.scene.book,a,imageTag)
    fillIcons()
    // pictures of those never met are not loaded yet
    art.loadWild(Object.keys(index.mounts.rides),['Idle']).then(()=>$('ridesPage')?.isConnected&&fillIcons()).catch(()=>{})
  }else if(a.school?.stolen){
    body.innerHTML=school.COVER+'<p class="journalHint">纪念册夹在手记里，也被叼走了。找到阿影就能拿回来，离开这一带也会自己飞回来。</p>'
  }else{
    // Photos received on the way: [canvas id, caption, how to draw]; add new ones here.
    const album=[
      a.dragonPhoto&&['dragonPhoto','和电龙的合照 · 灯塔下',cv=>art.dragonPhoto(cv,a.dragonPhoto)],
      a.bayPhoto&&['bayPhoto','毯子下的旧照 · 沉船底舱',cv=>art.oldPhoto(cv)],
    ].filter(Boolean)
    body.innerHTML='<div class="tripPhoto"><canvas id="pairPhoto" width="320" height="174"></canvas><strong>出发那天 · 潮汐镇</strong></div>'+
      album.map(([id,label])=>'<div class="tripPhoto"><canvas id="'+id+'" width="320" height="174"></canvas><strong>'+label+'</strong></div>').join('')+
      '<p>'+a.visited.filter(z=>z<index.zones.length).length+' / '+index.zones.length+' 区域　'+stats.battles+' 场战斗　'+stats.coops+' 次合作　'+stats.rescues+' 次救援</p>'+
      '<div class="medals">'+['浪花徽章','风铃徽章','枫叶徽章'].map(v=>'<span class="'+(a.badges.includes(v)?'won':'')+'">'+(a.badges.includes(v)?'◆ ':'◇ ')+v+'</span>').join('')+'</div>'+
      (a.school?.page?school.PAGE:'')+(a.keepsakes||[]).map(k=>'<div class="keepsake"><strong>'+esc(k.title)+'</strong>'+(k.snap?'<canvas class="townSnap"></canvas>':'')+'<p>'+esc(k.text)+'</p></div>').join('')+
      '<div class="travelNotes">'+[a.first,a.evolution,...Object.values(a.story),...a.log.slice().reverse()].filter(Boolean).map(line=>'<p>'+line+'</p>').join('')+'</div>'+
      '<small>'+(state.saved?'自动存档 · 原设备可继续':'存档暂不可用')+'</small>'
    // on the day of departure they had not met Ampharos yet; there is another photo with it
    art.photo($('pairPhoto'),state.players,[0,0],false,false)
    for(const [id,,paint] of album)paint($(id))
    const snaps=(a.keepsakes||[]).filter(k=>k.snap)
    body.querySelectorAll('.townSnap').forEach((c,n)=>townUi.snapshot(c,snaps[n].snap,art))
  }
  school.paintPages(body)
}
function guideKey(a){
  return [JSON.stringify(state.scene.goal),mounts.ridesKey(index,state.scene.book,a),a.sky,a.low,a.roads.length,a.bot,a.invited?.ticket,a.marks[1-seat],a.observer,(a.keepsakes||[]).length,!!a.dragonPhoto,!!a.bayPhoto,!!a.school?.stolen,!!a.school?.page,peopleKey(a),a.spots.map(s=>s.id+Number(s.done)+(s.stage??'')).join()].join('|')
}
export function storyActive() {
  return !!$('storyDialogue') && !$('storyDialogue').hidden
}
function closeStory() {
  storyPoint=null
  storyLine=0
  const box=$('storyDialogue')
  lastWho=''
  // empty it, since the old buttons would share ids with those in the dialogue card
  if(box){box.hidden=true;box.textContent=''}
  showPhoto(null)
  $('ui').classList.remove('story-talking')
}
// The dialogue just answered: a late state from before the server received the answer still
// contains it and must not open it again. If the answer was refused, it reappears after a while.
let answered=null, answeredUntil=0
function chooseStory(point, command) {
  answered=point.ticket
  answeredUntil=performance.now()+1200
  closeStory()
  send(command==='dismiss'?'dismiss':'resolve',command==='dismiss'?undefined:[point.ticket,command])
}
// ---- Couch: dialogue handed to the host for merging ----
// The dialogue being read here, or null if there is none or something covers it.
export function talkInfo() {
  const sheet=$('fieldSheet')
  if(storyActive()&&storyPoint) {
    const box=$('storyDialogue'), last=storyPoint.dialogue.length-1
    if(!storyRows.has(storyPoint))storyRows.set(storyPoint,storyPoint.dialogue.map(r=>(r.speaker||storyPoint.title)+'\n'+r.text))
    return {id:storyPoint.id,rows:storyRows.get(storyPoint),stage:storyLine,ends:JSON.stringify(storyPoint.buttons),
      ...talkButtons(storyLine===last?box:null),face:talkFace(box),speaker:speakerNow(storyPoint.dialogue[storyLine]?.speaker||storyPoint.title,storyPoint.title)}
  }
  const t=sheetTalk
  if(!t||!sheet?.open||!t.box.isConnected)return null
  const options=t.box.querySelector('.storyChoices'), open=!options.hidden
  return {id:t.id,rows:t.rows,stage:t.at+open,ends:t.ends,...talkButtons(open?options:null),face:talkFace(t.box),speaker:speakerNow(t.rows[t.at].split('\n')[0],t.title)}
}
const storyRows=new WeakMap()
// ---- Who is speaking ----
let lastWho='', spokenBy={who:null,since:0}
const whoIs=(name,title,form)=>speakers.describe(name,title,{players:state?.players,scene:state?.scene,cards:index?.people,forms:map?.forms,form})
// Small mark after the name: 1P / 2P in couch play; alone, "you" only when the player speaks.
const seatMark=who=>who.kind!=='player'?'':document.documentElement.dataset.couch?(who.seat===seat?document.documentElement.dataset.couch:3-document.documentElement.dataset.couch)+'P':who.seat===seat?'你':''
const speakerNow=(name,title)=>{const who=whoIs(name,title);return {kind:who.kind,name:who.name,color:who.color,mark:seatMark(who)}}
function showSpeaker(box,tag,name,title,form) {
  const who=whoIs(name,title,name===title?form:null), key=who.kind+name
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
  if(look==='granny')return grannyPortrait(art,canvas)
  if(look[0]==='@'){if(!villager(canvas,look.slice(1))&&!villager(canvas,who.name))speakers.initial(canvas,who);return}
  if(typeof look==='string'){
    if(showPortrait(canvas,look,portrait))return
    // The picture is not loaded: write the name first and replace it later.
    if(who.color)speakers.initial(canvas,who)
    if(ids[look]!=null)art.loadWild([look],['Idle']).then(()=>canvas.isConnected&&showPortrait(canvas,look,portrait)).catch(()=>{})
    return
  }
  portrait(canvas,Array.isArray(look)?art.dressed(...look):typeof look==='object'?art.dressed(look.look,look.outfit,look.accessories):look,false)
}
const talkFace=box=>box.querySelector('header canvas:not([hidden])')
function talkButtons(root) {
  const buttons=root?[...root.querySelectorAll('button')]:[]
  const at=pad.marked()
  // pad: a controller is in use here; back: index of the button for B; onBack: the cursor is on it.
  return {choices:buttons.map(b=>b.textContent),cmds:buttons.map(b=>b.dataset.resolve||''),focus:buttons.indexOf(at),
    pad:document.documentElement.hasAttribute('data-gamepad'),back:buttons.findIndex(b=>b.matches('.talkBack')),onBack:!!at?.matches('.talkBack')}
}
// The host says whether the dialogues are merged; while they are, hide this page's box. It
// reappears a little late, so that a closing box does not flash.
export function talkTogether(picked) {
  together=picked
  if(picked)document.body.dataset.talk='shared'
  else if(document.body.dataset.talk&&(talkInfo()||performance.now()>heldUntil))delete document.body.dataset.talk
}
export const talkHeld=()=>performance.now()<heldUntil
const talkHold=()=>{heldUntil=performance.now()+TURN_HOLD}
// The partner moved to this step: follow without a sound.
export function talkGo(stage) {
  talkHold()
  if(storyActive()&&storyPoint) {
    storyLine=Math.min(stage,storyPoint.dialogue.length-1)
    return paintStory(true)
  }
  for(let i=talkInfo()?.stage??stage;i<stage&&sheetTalk.advance();i++);
}
// cmd was chosen here (dismiss closes after reading): while merged, tell the host, which decides
// about the partner.
function talkDone(id,cmd) {
  const tell=together
  if(!tell)return
  talkHold()
  tell(id,cmd)
}
// The partner chose cmd: do the same, or close if there is no such choice.
export function talkPartner(id,cmd) {
  if(talkInfo()?.id!==id)return // this page has just moved to another dialogue and must not answer that one
  together=null
  talkHold()
  if(storyActive()&&storyPoint)return chooseStory(storyPoint,storyPoint.buttons.some(([c])=>c===cmd)?cmd:'dismiss')
  const same=sheetTalk?.box.isConnected&&[...sheetTalk.box.querySelectorAll('[data-resolve]')].find(b=>b.dataset.resolve===cmd)
  if(same)same.click()
  else $('fieldSheet')?.close()
}
// Click or tap on the host's box: -1 continue, -2 back, otherwise the index of the choice.
export function talkPress(i) {
  const root=storyActive()?$('storyDialogue'):sheetTalk?.box
  if(i<0)root?.querySelector(i===-2?'.talkBack':'#storyNext')?.click()
  else (storyActive()?root:root?.querySelector('.storyChoices'))?.querySelectorAll('button')[i]?.click()
}

// A dialogue with a photo (dragon_photo.py): shown above the box until the dialogue closes, with a
// flash when it has just been taken.
function showPhoto(point) {
  const card=$('storyPhoto'), key=point?.photo?point.ticket+point.photo:''
  if(!card || (card.dataset.shown||'')===key)return
  card.dataset.shown=key
  card.hidden=!key
  if(!key)return
  card.className=point.photo
  if(point.photo==='old')art.oldPhoto(card.firstChild)
  else{
    art.dragonPhoto(card.firstChild,state.scene.trip.dragonPhoto)
    beep('pageTurn')
  }
}
function advanceStory() {
  if(!storyPoint || storyLine>=storyPoint.dialogue.length-1)return
  storyLine++
  paintStory()
}
function paintStory(quiet=false) {
  const box=$('storyDialogue'), point=storyPoint
  if(!box || !point)return
  const row=point.dialogue[storyLine], last=storyLine===point.dialogue.length-1
  box.innerHTML='<header class="storySpeaker"><canvas width="48" height="48" hidden></canvas><strong></strong><small></small></header>'+
    '<p class="storyText" aria-live="polite"></p><div class="storyChoices"></div>'
  showSpeaker(box,'strong',row.speaker||point.title,point.title)
  box.querySelector('small').textContent=(storyLine+1)+' / '+point.dialogue.length
  box.querySelector('p').textContent=row.text
  if(!quiet)beep('talk',0,0,{voice:talkVoice(row.speaker,map.names)})
  box.querySelector('p').onclick=last?null:advanceStory
  const choices=box.querySelector('.storyChoices')
  if(!last){
    const next=document.createElement('button')
    next.id='storyNext';next.className='gold';next.textContent='继续 ›';next.onclick=advanceStory
    choices.append(next)
  }else{
    // Pause briefly when there is a choice; repeated presses restart it, so only a deliberate press
    // chooses.
    let openAt=point.buttons.length>1?performance.now()+CHOICE_HOLD:0
    for(const [cmd,label] of point.buttons){
      const button=document.createElement('button')
      button.textContent=label;button.dataset.resolve=cmd
      if(!choices.childElementCount)button.className='gold'
      button.onclick=()=>{if(performance.now()<openAt){openAt=performance.now()+CHOICE_HOLD;return}chooseStory(point,cmd);talkDone(point.id,cmd)}
      choices.append(button)
    }
    if(!choices.childElementCount){
      const button=document.createElement('button')
      button.className='gold';button.textContent='继续';button.dataset.resolve='dismiss';button.onclick=()=>{chooseStory(point,'dismiss');talkDone(point.id,'dismiss')}
      choices.append(button)
    }
  }
  const back=document.createElement('button')
  back.id='storyBack';back.className='storyBack talkBack';back.textContent='返回';back.onclick=()=>chooseStory(point,'dismiss')
  choices.append(back)
}
function updateStory(point) {
  const box=$('storyDialogue')
  if(!box)return
  if(!point?.dialogue?.length||point.ticket===answered&&performance.now()<answeredUntil){reading=null;if(storyPoint)closeStory();return}
  const resumed=!storyPoint&&readOn(reading,point)
  if(resumed){storyPoint=resumed.point;storyLine=resumed.line}
  reading=null
  if(!resumed && storyPoint?.ticket===point.ticket && JSON.stringify(storyPoint)===JSON.stringify(point))return
  if(storyPoint?.ticket!==point.ticket)storyLine=0
  // The dialogue changed (the partner has just decided for both, for example): go back to the first
  // changed line instead of skipping it.
  if(storyPoint?.ticket===point.ticket){
    const line=r=>r&&r.speaker+'\n'+r.text, changed=point.dialogue.findIndex((r,i)=>line(r)!==line(storyPoint.dialogue[i]))
    if(changed>=0)storyLine=Math.min(storyLine,changed)
  }
  storyPoint=point
  storyLine=Math.min(storyLine,point.dialogue.length-1)
  box.hidden=false
  showPhoto(point)
  $('ui').classList.add('story-talking')
  paintStory(!!resumed)
}
export function storyKey(key) {
  if(!storyActive())return false
  const box=$('storyDialogue'), buttons=[...box.querySelectorAll('button')]
  if(key==='escape')$('storyBack').click()
  else if(key==='enter'||key===' '||key==='e'){
    const current=box.contains(document.activeElement)?document.activeElement:null
    const next=box.querySelector('#storyNext')
    if(next)next.click()
    else if(current?.tagName==='BUTTON')current.click()
    else if(buttons.length===2)buttons[0].click()
    else buttons[0]?.focus()
  }else if(['arrowleft','arrowright','arrowup','arrowdown'].includes(key)){
    const current=buttons.indexOf(document.activeElement)
    const offset=key==='arrowleft'||key==='arrowup'?-1:1
    buttons[(current<0?0:(current+offset+buttons.length)%buttons.length)]?.focus()
  }
  return true
}

function tripUpdate(a){
  // An opening dialogue waits until the title card is gone.
  if(titles.update(region,a.title,a.point))a.point=null
  const sheet=$('fieldSheet'), point=a.point, v=a.invited
  crewSync()
  if(sheet.open && $('guide') && $('guide').dataset.signature!==guideKey(a))guide($('guide').dataset.tab)
  updateStory(point)
  if(point?.dialogue){
    if(sheet.dataset.site){delete sheet.dataset.site;if(sheet.open)sheet.close()}
  }else if(point){
    const key=JSON.stringify(point)
    if(sheet.dataset.site!==key){
      sheet.dataset.site=key
      const kind=index.spots[point.id].kind
      const site=a.spots.find(s=>s.id===point.id)
      const buttons=point.buttons.map(([cmd,label])=>{
        const b=document.createElement('button')
        const grade=cmd==='coop'?site?.coopDifficulty:cmd==='fight'?site?.difficulty:null
        b.textContent=label+(DIFFICULTY_LABEL[grade]?' · '+DIFFICULTY_LABEL[grade]:'')
        if(grade)b.dataset.difficulty=grade
        b.dataset.resolve=cmd
        if(cmd==='help'||cmd==='fight')b.className='gold'
        b.onclick=()=>{delete sheet.dataset.site;sheet.close();send('resolve',[point.ticket,cmd]);talkDone('point',cmd)}
        return b
      })
      if(point.speech){
        const advice=point.text.split('\n').find(line=>line.startsWith('首发'))
        const terms=[advice,point.id==='afeng'?'':'馆主战无法撤退。落败会扣除一半金币。'].filter(Boolean).join('\n')
        const speech=terms?[...point.speech,['对战信息',terms]]:point.speech
        storyDialogue('point',point.title,speech,point.form,buttons,{optional:true})
      }else if(kind==='story'||kind==='hook'){
        storyDialogue('point',point.title,point.text,point.form,buttons)
      }else{
        $('sheetBody').innerHTML='<section id="point"><small>'+tags[index.spots[point.id].kind]+'　·　'+title(region)+'</small>'+
          (point.form?imageTag(point.form):'')+'<h3>'+point.title+'</h3>'+
          (point.level?'<strong>'+map.forms[point.form]+'　Lv.'+point.level+'</strong>':'')+
          '<p style="white-space:pre-line">'+esc(point.text)+'</p>'+
          (index.spots[point.id].kind==='gym' && point.id!=='afeng' && point.buttons.some(([cmd])=>cmd==='fight'||cmd==='coop')?'<p class="gymMatchRule">馆主战无法撤退。落败会扣除一半金币。</p>':'')+
          '<div class="pointButtons"></div></section>'
        $('point').lastChild.append(...buttons)
        fillIcons()
        if(!sheet.open)sheet.showModal()
      }
      beep(570,.14)
    }
  }else if(sheet.dataset.site){
    delete sheet.dataset.site
    if(sheet.open && $('point'))sheet.close()
  }
  const bar=$('requestBar')
  bar.hidden=!v
  if(v){
    const incoming=v.host!==seat
    $('acceptTrip').hidden=!incoming
    $('declineTrip').textContent=incoming?'婉拒':'取消'
    $('requestText').textContent=(incoming?'邀请 · ':'等待回应 · ')+v.name+' '+v.left+'s'
    $('acceptTrip').onclick=()=>send('reply',[v.ticket,true])
    $('declineTrip').onclick=()=>send('reply',[v.ticket,false])
  }
}

// Reeling with controller or keyboard uses the same entry as the touch button.
export function reelActive() { return fishing.active() }
export function reelTap(key) { fishing.tap(key) }
// In a Maple Bridge minigame or on the train, keys go there first. Leaving the field (battle,
// results) hides the minigame, or its panel would cover the battle and keep taking the confirm key;
// the next field snapshot reopens it.
export const leaveTown=()=>townUi.hide()
export const townShared=()=>townUi.sharedInfo(), townShare=(on,steer)=>townUi.share(on,steer)
export const townActive=()=>townUi.active(), townPlaying=()=>townUi.playing(), townTap=k=>townUi.tap(k), townSteer=x=>townUi.steer(x), townPress=k=>townUi.press(k)

// ---- What A does in a dialogue, and who speaks ----
// The "continue" that A should press now. Not when the player moved the cursor to another button,
// unless merged: the shared box does not show this cursor.
export function talkNext() {
  const root=storyActive()?$('storyDialogue'):$('fieldSheet')?.open&&sheetTalk?.box.isConnected?sheetTalk.box:null
  const next=root?.querySelector('#storyNext'), at=pad.marked()
  return !next||next.hidden||!together&&at&&at!==next&&root.contains(at)?null:next
}
// Who says the line on screen, for the exclamation mark on the map; spot is where they talk. who is
// empty for players and narration. null without a dialogue.
function talkNow() {
  const now=speakingNow()
  if(!now)spokenBy={who:null,since:0}   // finished: hop again next time
  return now
}
function speakingNow() {
  let who='', spot='', title=''
  if(storyActive()&&storyPoint){
    title=storyPoint.title
    who=storyPoint.dialogue[storyLine]?.speaker||title
    spot=storyPoint.id
  }else{
    const t=sheetTalk
    if(!t||!$('fieldSheet')?.open||!t.box.isConnected)return null
    who=t.rows[t.at].split('\n')[0]
    if(t.id==='point')spot=state?.scene.trip?.point?.id||''
  }
  const now=whoIs(who,title), talking=now.kind==='player'||now.kind==='person'
  // since: when this person started speaking, for the small hop on the map (hop in speakers.js);
  // comparable across pages.
  if(spokenBy.who!==who)spokenBy={who,since:performance.timeOrigin+performance.now()}
  return {spot,who:now.kind==='person'?who:'',seat:now.seat,color:talking?now.color:'',since:spokenBy.since}
}
