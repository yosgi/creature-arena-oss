import * as life from './life.js'
import * as north from './north.js'
// 野外画面（地形、精灵、特效、光照、同屏镜头）在 world.js；这里是野外的交互和界面。
// 区域、地图、镜头等状态归 world.js，这里只读；要改都调 world.js 的小函数。
import {skyName} from './weather.js'
import {map,art,tile,width,height,index,region,requested,indoor,view,model,effects,ids,couchPos,couchAct,look,landOf,
  resetWorld,requestRegion,loadArea,enterRegion,setMarker,markArrival,addEffect,bindField} from './world.js'
import {L as LAYER} from './terrain.js'
// 原先在这里的画面接口，game.js、couch.js 和测试照旧从 field.js 取（art.js 直接从 world.js 取 initWorld / draw）。
export {fx,storyForms,companionStep,splitCamera,focusPlan,couchCamera,couchPrompt} from './world.js'
let rewardTimer=0, rewardAt=0
const REWARD_HOLD=700
// 路牌、小地图、大地图、故事目标（signs.js）。
import {signCard,minimap,regionMap} from './signs.js'
// 手记里的人物卡片（people.js）。
import {peoplePage,peopleKey} from './people.js'
let lastSigns=null, lastWarp=null, waitingSign=null
// 场景技能（居合斩、碎岩、怪力）：障碍绘制、动画和互动提示都在 skills.js。
import * as skills from './skills.js'
import * as gyms from './gyms.js'
import * as actions from './actions.js'
import * as pad from './pad.js'
// 商店面板、背包（道具、选用的球、衣柜）、HUD 上的效果倒计时（shop.js）。
import * as shopUi from './shop.js'
// 浮漂、拉线小游戏和收获卡片（fishing.js）。
import * as fishing from './fishing.js'
import {grannyPortrait} from './fog_art.js'
// 谁在说话：颜色、头像、名牌（speakers.js 的表）。
import * as speakers from './speakers.js'
import * as school from './school.js'
// 枫桥镇的小活动面板、坐小火车的提示条（town_games.js）。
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
// 页面重搭之前正读着的那段（对话和第几句）：搭好以后接着读，不从头再来。
let reading=null
export const readOn=(was,point)=>was?.point.ticket===point.ticket?was:null
// 同屏双人合并对话（talk.js）。sheetTalk：对话卡里正在看的那段；together：主机把两人的对话合成一个时的回调；
// heldUntil：刚被对方翻页或收起，这之前不收确认键，免得两人差不多同时按时跳过一句。
let sheetTalk=null, together=null, heldUntil=0
const TURN_HOLD=350
// 最后一页出现两个以上选项时，这么久以内的确认不算，并重新计时（毫秒）。
const CHOICE_HOLD=450
let notice, lastCode, pendingUntil = 0, lastGain = null
export function couchInfo() {
  if (region < 0 || region !== state?.players[seat].region || !view) return null
  return { region, indoor: !!indoor, apart: !!state.scene.trip?.apart, pos: couchPos, act: couchAct, focus: ownFocus(), talk: talkNow() }
}
// 同屏主机画面要的、只有本页知道的画面信息：头顶的按键提示、动作目标轮廓、选中的野生（不要求已有镜头）。
// 进地图的小标题（titles.js）。gate 由 game.js 给：暂停、进化仪式、加载画面这些野外之外的界面，还有同屏的主机页。
let titleGate={blocked:()=>false,host:()=>null,seat:0}
export const bindTitles=gate=>{titleGate=gate}
const overlays='dialog[open],#catchReward.show,#signCard.show,#evoCeremony.open,#reelGame.show'
const outdoorTitle=z=>title(z)
outdoorTitle.outdoors=()=>index?.zones.length??0
const titles=createTitles({send:(...a)=>send?.(...a), beep:cue=>beep?.(cue), talking:storyActive,
  blocked:()=>document.hidden||state?.scene.kind!=='field'||!!state.fight||storyActive()||!!document.querySelector(overlays)||titleGate.blocked(),
  drawn:()=>!!view, names:outdoorTitle, table:()=>index?.titles, ids:()=>index.regionIds, host:()=>titleGate.host(), seat:()=>titleGate.seat})
// 确认键先收标题卡。
// 标题卡还在时按 A：收起标题。身边正好有能互动的东西就返回 false，这一下照样算数（按钮上写着「荡秋千」，按了就得荡）；
// 只有野生伙伴时这一下只收标题，免得想跳过标题却开了一场对战。
export const titleSkip=()=>titles.skip() && actionNow.primary!=='interact'
export function drawInfo() {
  return { act: couchAct, focus: ownFocus(), target, talk: talkNow() }
}
// 当前房间码。换房间时按房间记的序号（收获卡片 haulSeen、收服卡片 lastGain）要清掉（评审 C7）；
// 同一房间断线重连不清，重连时弹出的卡片照旧。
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
// 小地图上每格的颜色：和地形用同一套色阶的中间级。
function ground(x,y) {
  const z = region, p = model?.pal
  if(!p) return landOf(z)
  switch(map.rows[y]?.[x]) {
    case '~': return p.swatch('shallow')
    case '+': return p.swatch('wood')
    case '=': return p.swatch(p.path)
    case 'T': return p.swatch('forest')
    case 'R': return p.swatch('cliff')
    // 房子是红屋顶的颜色；map_detail.py 摆的东西（椰树、长椅、水晶……）用深一点的绿，不和房子混在一起。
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
    // 只有用手柄时才露出来，告诉他 B 能返回；约战问候看完就开打，没有返回。
    (id==='gymGreeting'?'':'<button class="talkBack padOnly">返回</button>')+'</footer></section>'
  const box=$(id), next=box.querySelector('#storyNext'), options=box.querySelector('.storyChoices')
  choices.forEach(button=>options.append(button))
  // 连按确认翻到选项这一步时先停半拍，免得顺手选中（和剧情对话的 CHOICE_HOLD 一样，一直连按就一直不算）。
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
    // 「继续」收起后光标别丢：键盘接着就能用方向键选（手柄下一帧自己会找）。
    if(!document.documentElement.dataset.couch)options.querySelector('button')?.focus({preventScroll:true})
    return true
  }
  next.onclick=()=>{ if(!advance()){ sheet.close(); talkDone(id,'dismiss') } }
  // 点对话的文字也能翻页，和剧情对话一样。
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
  // 浮漂的轻点 / 猛沉、拉线小游戏和收获卡片都在 fishing.js。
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
  // 买完重画：光标（手柄或键盘）留在刚买的那一行，可以接着买。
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
    // 浏览器会把焦点给第一个「购买」；停在返回，免得开店时多按一下就花了钱（手柄也是这样）。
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
  // 石碑面板按行列数收放，地点少的时候不留一大块空框（style.css 的 --sign-rows / --sign-cols）。
  if(container.id==='signposts')for(const k of ['rows','cols'])
    $('fieldSheet').style.setProperty('--sign-'+k,container.querySelector('.regionMap').style.getPropertyValue('--map-'+k))
}
function journalHint(goal) {
  const gate=goal.via==null?null:map.gates[goal.via]
  const gym=index.spots?.[goal.id]?.kind==='gym'
  const destination=goal.z===region?'就在这一带。':'在'+title(goal.z)+'。'
  // 旧校舍的目标本身就是一句提示，不再套「可以去看看」。
  if(goal.id==='school')return destination+(gate?'可以从「'+gate.name+'」过去。':'')
  return (gym?'可以去挑战':'可以去看看')+goal.name+'。'+destination+(gate?'可以从「'+gate.name+'」过去。':'')
}
function openMap() {
  const flying=state.scene.canFly&&!indoor
  $('sheetBody').innerHTML='<section id="fullMap"><header class="mapHeading"><h3>区域地图</h3><small>当前位置 · '+title(region)+'</small></header>'+
    (flying?'<p class="mapFlyHint">白羽翅膀 · 选择已解锁地点飞行</p>':'')+'<div id="mapRegions"></div></section>'
  drawRegionMap($('mapRegions'),flying,flying)
}
// 快速旅行只由实际交互的石碑打开。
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
// 不能直投的目标仍然可以选中，用来对战。
function inReach(m) {
  return !!(m?.[7] || m?.[9])
}
// 自动动作提示只在目标跟前出现：[面朝它时, 没面朝它时] 的像素距离（一格 24）。
// 隔着两格就冒出来的话，路过谁都会抢走按钮，想找块空地骑上、下来都难。
// 服务端的判定（46）比这里宽，按下去不会落空；点地图/物体自动寻路仍使用原来的入口。
export const INTERACTION_REACH={outdoor:[38,26], indoor:[35,26], surface:[34,26], furniture:[33,33], wild:[52,38], sign:[44,44]}
export function withinInteraction(d, kind, inside=false, front=true) {
  const limit=INTERACTION_REACH[kind] ?? INTERACTION_REACH[inside?'indoor':'outdoor']
  return d<limit[front?0:1]
}
// 占好几格的东西（大树、雕像、码头），中心站不到跟前：从中心到最近能站的那格有多远，就多让多少。
// 能站上去、或者旁边一格就能站的是 0。
export function standOff(open,a,b) {
  if(open(a,b)) return 0
  let best=Infinity
  for(let j=-2;j<=2;j++) for(let i=-2;i<=2;i++)
    if(open(a+i,b+j)) best=Math.min(best,Math.hypot(Math.max(0,Math.abs(i)-.5),Math.max(0,Math.abs(j)-.5))*24)
  return best===Infinity ? 0 : Math.max(0,best-12)
}
function reachableWild(m,x,y) {
  // 水里的只有骑着的人够得着；坐骑大，隔远一点也行。
  if(m[19]) return !!state.players[seat].ride && !mounts.onLand(state.players[seat]) && inReach(m) && Math.hypot(m[2]-x,m[3]-y)<98
  return inReach(m) && withinInteraction(Math.hypot(m[2]-x,m[3]-y),'wild',false,facingTarget(state.players[seat].face,m[2]-x,m[3]-y))
}
function catchLabel(m,p) {
  if (!m) return ''
  const [id,key,x,y,face,walking,level,rate,down,reason,quiet,rear,mine]=m
  const label=(m[14]?'✦ ':'')+map.names[key]+' Lv.'+level
  // 趴下的伙伴：自己打趴的可以投球，好友打趴的只能看。
  // 角落的信息条只放一行关键结论；规则讲解在新手故事里讲过了。
  if(down) return label+' · '+(mine?(rate?'投球 '+rate+'%':'靠近投球'):'好友的')+' · '+down+'秒'
  if(!inReach(m)) return (key==='ditto'||key==='scyther'?'？':label)+' · 靠近'
  if(reason) return label+' · '+(m[17]===1?'钓上岸 · ':'')+reason
  const bonus=[quiet?'潜行':'',rear?'背后':''].filter(Boolean).join('·')
  return label+' · 投球 '+rate+'%'+(bonus?' ('+bonus+')':'')
}
// 互动键挑目标：人、剧情地点、路牌算近一格（TALK_BONUS 像素），
// 站在人旁边时不会被身后的门、通路、亮光、树和石头抢走；正站在门口时门照样优先，门不会被路过的人堵住。
// prev 是上一次选中的目标（JSON 键）：它还在、也没比最好的那个差出 KEEP_INTERACT 像素，就继续选它，按钮不来回跳。
// 野生伙伴、好友不在这里比，和互动目标一起交给 actions.pickAction 排。
export const TALK_BONUS=24
export const KEEP_INTERACT=10
// 剧情地点里站着人或伙伴的（不是脚印、木箱这些东西）。没追到底的精英只有痕迹，不算。
export const livingSpot=s=>(s.kind!=='elite' || s.stage>=4) && !!(s.form || s.trainer!=null)
// 角色朝向：0 朝南、2 朝西、4 朝北、6 朝东。约 100° 的前方扇区优先。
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
// 「对战」「投球」的自动目标：上一个目标还在范围里、也没比最近的那只远出 KEEP_TARGET 像素，就继续锁着它，
// 两只挨得近时目标不会随着它们走动来回跳。near 已按（好友打趴的排后，再按距离）排好。
export const KEEP_TARGET=12
export function pickWild(near, prev, dist, blocked=()=>false) {
  if(!near.length) return null
  const held=prev==null ? null : near.find(m=>m[0]===prev)
  return held && blocked(held)===blocked(near[0]) && dist(held)<=dist(near[0])+KEEP_TARGET ? held : near[0]
}
// 收集身边能互动的东西，选出一个放进 interactPick（按钮由 layoutActions 统一摆）。
// offer：d 距离、id 发给服务端的值、kind（见 actions.OFFER_KINDS）、detail 按钮上的小字、talk 是否算「说话」。
let interactPick=null, deskNear=false
function promptNear(x,y) {
  const near=INTERACTION_REACH[indoor?'indoor':'outdoor'], open=(i,j)=>'.=+,'.includes(map.rows[j]?.[i]??'T')   // 能走的格子，同 regions.py 的 PASSABLE
  const offers=[]
  const face=state.players[seat].face
  const prevKey=interactPick?JSON.stringify(interactPick.id):null
  interact=interactPick=null
  deskNear=false
  const offer=(a,b,id,kind,detail,talk=false,limit=near,extra)=>{
    const d=Math.hypot(a*24+12-x,b*24+12-y), front=facingTarget(face,a*tile+tile/2-x,b*tile+tile/2-y)
    // 数字是这件事自己定的距离（几个人一起做的大场面），不看朝向。
    let most=limit
    if(Array.isArray(limit)) {
      if(d>=limit[0]+24) return
      most=limit[front?0:1]+standOff(open,a,b)+(JSON.stringify(id)===prevKey?4:0)
    }
    if(d<most) offers.push({d,id,kind,talk,at:[a,b],front,...actions.offerText(detail,extra)})
  }
  // 骑着马也能说话、看路牌、进门（按下去它自己停住让人下来）；树、石头、水边、长椅这些要先下来。飞奔的时候什么都不提示，免得一路闪。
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
  // 坐下、荡秋千、堆沙堡这些小事（map_play.py）。
  if(!indoor && !mounted) for(const p of state.scene.play||[]) offer(p.wide?clamp(Math.floor(x/tile),p.x+p.wide[0],p.x+p.wide[1]):p.x,p.y,{play:p.id},'spot',p.name,false,near,{verb:p.verb})
  if(!indoor) for(const o of skills.offers(state.scene)) offer(o.x,o.y,{skill:o.id},'skill','',false,near,{verb:skills.label(o),obstacle:o})
  if(indoor) {
    map.furniture.forEach(([name,a,b,w,h],prop)=>{
      const col=clamp(Math.floor(x/tile),a,a+w-1)
      const row=clamp(Math.floor(y/tile),b,b+h-1)
      offer(col,row,{prop},'furniture',name,false,INTERACTION_REACH.furniture,{box:[a,b,w,h]})
    })
  }
  // 身边一格多的范围内没有别的可做，才提示摇树、翻石头、钓鱼。
  // 人或伙伴就在身边（不到一格半）时先和他们互动，树和石头不抢；
  // 只要够得着人或伙伴，哪怕正对着水，也不提示钓鱼：走开一点再抛竿。
  const living=offers.filter(o=>o.live)
  if(!indoor && !mounted && !living.some(o=>o.d<30)) {
    const otherNear=offers.some(o=>o.d<=INTERACTION_REACH.surface[0])
    // 已经站在长椅、鸟食台这些小东西跟前，就不让旁边的树和石头抢走按钮。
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
  // 商店的自助柜台就在里屋台子上（查看物品的那个位置）。
  deskNear=offers.some(o=>o.kind==='inspect')
  if(interactPick) interact=interactPick.id
}
// ---- 单一动作键 ----
// 互动目标、野生伙伴、好友、柜台交给 actions.decide 挑出主键和副键；这里把对应的按钮摆进右下角。
// 按钮 id 不变（#inspectPlace / #counter / #peerDuel / #challenge / #throwBall），键盘、手柄、测试都还认这些 id。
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
  // updateLife 每次会把柜台按钮重写成纯文字，所以还要看图标在不在。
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
    // 和野生伙伴比时只有人和路牌按「说话」档（近 24 像素）；剧情地点和门、道具一档（近 12 像素）——
    // 开场「芦苇中的小包」67 像素、身边的伙伴 48 像素，要让伙伴先上主键。
    interact:actions.interactCandidate(interactPick),
    // 好友钓上岸的伙伴（target[17]===2）只能看，服务端不收挑战：和好友打趴的一样当「做不了」的灰键。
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
  // 野生伙伴的名字、等级、成功率只在它占着主键或副键时显示，贴在动作键上面。
  if(r.primary!=='challenge' && r.primary!=='throw' && r.chip!=='challenge' && r.chip!=='throw') $('wildFocus').textContent=''
}
// 主键的目标：人物和宝可梦描边，物体在脚下画圈。
// 这一层自己这个座位的动作目标（couch.js 每帧取走，交给另一层画，见 world.js 的 drawFocus）。
function ownFocus() {
  return { primary: actionNow.primary?.startsWith('ride') ? null : actionNow.primary, pick: interactPick, wild: target?.[0] ?? null, difficulty: target?.[18] }
}
// world.js 画面要读的交互状态（见 world.js 的 bindField）。
bindField({target:()=>target, focus:ownFocus, gateShown, edgeRoom, talk:()=>talkNow()})
// 手柄、键盘找按钮用：'primary' 或 'chip'，看得见才返回。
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
// 面板的内容重画前后，光标留在同一个控件上（手柄的高亮框或键盘焦点）；那个控件没了就不管。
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
  // 浏览器总把焦点给第一个标签（背包）：挪到正开着的这一页。
  if(document.activeElement?.closest('#fieldMenuTabs')) sheet.querySelector('[aria-current="true"]')?.focus()
}
// 在手柄和键盘之间换了：把开着的界面上写的键改过来。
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
  // 自己去和人、东西互动：标题卡让开，别挡着。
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
    // 右下角的动作区：一个主键（data-slot=primary）+ 最多一个小副键（data-slot=chip），由 layoutActions 摆。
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
  // 合着的时候自己的框是透明的：鼠标或触屏真的点到它不算（代码里的 .click() 照常）。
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
  // 中央站的远途站台：直接打开大地图，坐车去点亮过路牌的地方。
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
// force 为假是按确认键收的：刚弹出来的那一下多半是还在连按投球，不收，让人看清收服了谁。
export function dismissReward(force=true) {
  const box=$('catchReward')
  if(!box?.classList.contains('show')) return false
  if(!force && performance.now()-rewardAt<REWARD_HOLD) return true
  clearTimeout(rewardTimer)
  box.classList.remove('show')
  return true
}
// 收服奖励：大号弹窗。第一次自己收服、伙伴册新物种、闪光、稀有更隆重；点一下或几秒后自动收起，不挡操作。
// 投球（events）、邀请同行和礼物（gain）都走这里。
const RARITY_LABELS={normal:'普通伙伴',rare:'稀有伙伴','very-rare':'非常稀有伙伴',legendary:'传说伙伴',mythical:'梦幻伙伴'}
function reward({key,coins=0,boxed,fresh,level,shiny,count,rare,source,rarity}){
  let box=document.getElementById('catchReward')
  if(!box){
    box=document.createElement('div')
    box.id='catchReward'
    box.innerHTML='<div class="cr-burst"></div><div class="cr-rays"></div><div class="cr-card"><p class="cr-kicker"></p>'+
      '<div class="cr-portrait"><canvas width="48" height="48"></canvas></div><h2></h2><p class="cr-line"></p><p class="cr-tags"></p><small class="cr-pointer">点击或回车继续</small><small class="cr-gamepad"></small></div>'
    // 只有卡片本身能点（点一下收起）；四周照常能摇杆、点按钮，不挡操作。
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
  // 新解锁的路牌弹一张小卡；传送（同区也算）淡入一下。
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
  // 沉船湾：死光、塌屋、长啸的声音按服务器的钟响（离渔村越远越轻）；过场时收起按钮。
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
  // 好友打趴的目标排在最后：手柄没法切换目标，别让它挡住身边能对战的伙伴。
  const blocked=m=>!!(m[8] && !m[12] || m[17]===2)
  const front=m=>facingTarget(p.face,m[2]-x,m[3]-y)
  const near=a.wild.filter(m=>reachableWild(m,x,y)).sort((a,b)=>Number(blocked(a))-Number(blocked(b)) || Number(front(b))-Number(front(a)) || dist(a)-dist(b))
  const preferred=near.filter(m=>blocked(m)===blocked(near[0]) && front(m)===front(near[0]))
  const locked=near.find(m=>m[0]===selected)
  if(!a.wild.some(m=>m[0]===selected && dist(m)<260) || (target?.[0]===selected && !locked))selected=null
  target=preferred.includes(locked) ? locked : pickWild(preferred,target?.[0],dist,blocked)
  const can=!a.lines[me] && inReach(target) && !a.busy && performance.now()>=pendingUntil
  // 服务端自动切到下一种有库存的球，投球标签和库存显示同步。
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
  // 不是投球得到的伙伴（邀请同行、礼物……）也弹同一个大号收服奖励。刚连上时看到的旧记录不再弹。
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
    // 骑着时点水面就往那边游，点水里的伙伴就靠过去。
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

// 队友箭头要留在的区域和要躲开的 HUD：摇杆、右下角动作按钮、小地图、顶栏按钮。
// 直接量 DOM，桌面、手机、电视和同屏半屏的布局都不用另写。量 DOM 会强制重排，每 250 ms 才重新量一次。
// 区域取 #ui 的范围：平时是整个窗口，同屏合屏时是自己那半边。结果是 CSS 像素，画的时候再换成世界坐标。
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
// 队伍面板：点一只伙伴弹出小菜单（查看 / 换位 / 设为随行 / 寄存或入队）。
// group 是当前分页；menu 是开着菜单的那只；crewView 是展开详情的那只；
// pick 是「换位」「换下谁」时等着选第二只的状态：{kind:'swap'|'replace', from}。
let group='team', menu=-1, crewView=-1, pick=null, crewBusy=0, crewFocus='', crewPad=false, crewShown=''
// 放生：bulk 是电脑箱「批量放生」时选中的编号（Set，不在批量模式时为 null）；
// ask 是确认框 {ids, step}，step 2 是异色 / 高等级伙伴的第二次确认。经验由服务端报价（trip.quote），确认框只负责显示。
// askNonce 从随机数起（评审 N3）：页面重载后不会又从 1 数，撞上服务端还留着的上一份报价。
// freed 是刚发出去、还没等到结果的那一次；said 是放完以后写在列表上面的那句话。
let freed=null, said=''
// 播一次进化仪式（game.js 给的），播完才算数。
let evolve=async()=>{}
let bulk=null, ask=null, askNonce=Math.floor(Math.random()*2147483646)
// 鼠标按住一行伙伴时，这个时刻之前不重画面板：按下和松开之间换掉按钮，浏览器就不算点击，这一下会白点。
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
// 结果回来之前就把面板关了：说一声，有伙伴进化照样演一遍（评审 R5-27）。正忙着别的就先等着。
function lateFreed(done){
  if(!done || done.id===freed.was || done.ids.join()!==freed.ids.join())return
  if(state.scene.kind!=='field' || document.querySelector('dialog[open]') || storyActive())return
  freed=null
  toast(freedLine(done,k=>map.forms[k]))
  if(done.growth.some(r=>r.evolved))evolve(done)
}
// 放生的结果回来了：留在电脑箱，说一声谁长大了，可以接着放下一批。只认自己刚发的那一次。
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
  // 有伙伴进化：先把面板收起来看它进化，看完回到电脑箱原来的地方。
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
// 放完以后的一句话。
export function freedLine(done,name){
  const up=done.growth.filter(r=>r.levelled).map(r=>name(r.form)+' 升到 Lv.'+r.level)
  const gained=Math.max(0,...done.growth.map(r=>r.gained))
  return done.ids.length+' 只伙伴回到了原野。'+(up.length?up.join('、')+'！':gained?'队伍各得 '+gained+' 点经验。':'队伍已到等级上限，没有获得经验。')
}
// 多选里的「选重复的」：同一种（含队伍里的）留下最强的一只，其余的勾上。
// 异色、高等级和锁着的从不自动勾，它们也优先留下。
export function duplicates(book,box,team,locked,rules){
  const keep=new Map(), rank=n=>{const m=book[n];return [team.includes(n)||!!locked[n]?1:0,m.shiny?1:0,m.level,m.xp||0]}
  const better=(a,b)=>{const x=rank(a),y=rank(b);for(let k=0;k<x.length;k++)if(x[k]!==y[k])return x[k]>y[k];return false}
  for(const n of [...team,...box]){const f=book[n].form;if(!keep.has(f)||better(n,keep.get(f)))keep.set(f,n)}
  // 比留下的那只等级还高的不勾（队伍里的、异色的优先留下，等级可能更低）：放生收不回来（评审 R5-26）。
  return box.filter(n=>keep.get(book[n].form)!==n && book[n].level<=book[keep.get(book[n].form)].level && !locked[n] && !precious(book[n],rules)).sort((a,b)=>book[a].level-book[b].level).slice(0,rules.max||12)
}
function crewPress(e){
  // 「换位 / 换下谁」点一行就会发操作，不拦重画；其余情况点一行只改本页的菜单或勾选。
  if(pick || !e.target.closest?.('#crew .monRow'))return
  crewHold=performance.now()+4000
  const end=()=>{
    removeEventListener('pointerup',end,true)
    removeEventListener('pointercancel',end,true)
    // 点击事件紧跟在松开之后，等它处理完再补上错过的重画。
    crewHold=performance.now()+50
    setTimeout(crewSync,60)
  }
  addEventListener('pointerup',end,true)
  addEventListener('pointercancel',end,true)
}
// 报价是不是这一次确认框要的：编号（nonce）和伙伴编号列表都要对上（评审 N3）。服务端原样带回发去的编号列表。
export function quoteMatches(q,want){
  return !!q && !!want && q.nonce===want.nonce && Array.isArray(q.ids) && q.ids.length===want.ids.length &&
    q.ids.every((n,k)=>n===want.ids[k])
}
// 测试用：当前的报价编号。
export function askNonceNow(){ return askNonce }
function imageTag(k,shiny=false){
  return '<canvas class="monIcon'+(shiny?' shiny':'')+'" data-form="'+k+'" width="48" height="48"></canvas>'
}
function fillIcons(){
  for(const canvas of $('sheetBody').querySelectorAll('[data-form]'))showPortrait(canvas,canvas.dataset.form,portrait)
}
// 已按当前形态、等级计算的实战基础属性，使用战斗引擎导出的未取整数值。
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
// 队伍面板的签名：队伍顺序和每只伙伴的样子（进化、升级、新收服进电脑箱）变了才重画。
function crewKey(trip,book){
  return trip.party.join(',')+'|'+book.map(m=>m.form+':'+m.level+':'+m.xp+':'+(m.walked||0)+':'+(m.shiny?1:0)+(m.released?':r':'')).join(',')+
    '|'+JSON.stringify(trip.quote||null)+'|'+(trip.released?.id||'')+'|'+Object.keys(trip.locked||{}).join(',')
}
// 发一条整理操作。末尾带上发出时看到的队伍：服务端只在队伍没变时执行，连点、重发都只生效一次。
// 回包之前按钮先锁住；1.5 秒没变化（被服务端拒绝）就解锁重画。
function crewAct(op,...ids){
  if(performance.now()<crewBusy)return
  send('team',[op,...ids,state.scene.trip.party.slice()])
  crewBusy=performance.now()+1500
  menu=-1
  pick=null
  partyPage()
  setTimeout(()=>{ if($('fieldSheet').open && $('crew') && crewBusy && performance.now()>=crewBusy){crewBusy=0;partyPage()} },1550)
}
// 放生：先要一份报价（不改服务端状态），确认后再发 release。都带上发出时看到的队伍。
function askRelease(ids){
  // 每次报价带一个新编号，确认框只认回来的同一个编号（评审 L6）。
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
// 批量放生勾选一只：只改这一行和上面的计数，不重画列表（分页、焦点、下一次点击都不受影响）。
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
  // 提示写在面板里：普通的提示条会被对话框盖住。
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
  // 服务端状态变了，菜单和「选第二只」里引用的伙伴可能已经不在原来的分页里：对不上就收起。
  if(pick && (pick.kind==='swap'?!team.includes(pick.from)||team.length<2:team.includes(pick.from)||book[pick.from]===undefined))pick=null
  const shown=pick?'team':group
  // 放生了的伙伴还在伙伴册里（编号不动），但不在任何列表里出现。
  const box=book.map((m,i)=>i).filter(i=>!team.includes(i)&&!book[i].released)
  const locked=a.trip.locked||{}, rules=a.trip.releaseRules||{max:12}
  if(ask && ask.ids.some(n=>!book[n]||book[n].released))ask=null
  if(bulk && (shown!=='box'||pick)){bulk=null}
  if(bulk)for(const n of [...bulk])if(!box.includes(n)||locked[n])bulk.delete(n)
  const list=shown==='team'?team:box
  if(!list.includes(menu))menu=-1
  if(crewView>=0 && !book[crewView])crewView=-1
  // 记下焦点（键盘的 activeElement 或手柄的高亮框），重画后放回同一个控件上。
  const sheet=$('fieldSheet'), old=sheet.querySelector('.pad-focus[data-key]')||(sheet.contains(document.activeElement)?document.activeElement:null)
  const focusKey=crewFocus||old?.dataset?.key||''
  const usePad=crewPad||!!sheet.querySelector('.pad-focus')
  // 换了分页（含「换下谁」切到队伍）就从顶上看起；同一页重画保持滚动位置。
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
  // 电脑箱的「批量放生」：点伙伴勾选，一次确认。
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
        // 列表停在正看着的地方，焦点给画面里第一只能放生的。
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
    // 不能放生的那几只不设 disabled：手柄能走到，点了会说明原因。
    if(bulk&&locked[n])btn.setAttribute('aria-disabled','true')
    else if(bulk)btn.setAttribute('aria-pressed',chosen)
    const tick=bulk?'<em class="tick">'+(locked[n]?'—':chosen?'✓':'')+'</em>':''
    const marks=(at===0?'<em class="fighter lead">随行</em>':'')+(at>=0&&at<3?'<em class="fighter">出战</em>':'')
    // 卡片只放认得出、比得了的：名字、等级、属性、三项数值。在哪收服的、会什么写在「招式」里。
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
    // 小菜单就在这一行下面，手柄按下就能走进去。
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
        // 寄存 / 入队后这只换到另一页去了，焦点落到同一页的邻居上。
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
    // 等回包时按钮是灰的，焦点先记着，回包重画时再放回去。
    crewFocus=focusKey
    crewPad=usePad
  }else{
    crewFocus=''
    crewPad=false
  }
}
// Esc / 手柄 B 先一层层退：选第二只 → 菜单 → 详情，最后才关面板。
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
  if(freed)freed.multi=false   // 重新打开时结果还没回来：回来照样说一声，不再接着多选
  said=''
  partyPage()
}
// ---- 同一页里的小分页（队伍 / 电脑箱、手记的六页）：LT / RT 切换 ----
const subTabs=()=>[...($('sheetBody')?.querySelectorAll('#crew > .tripTabs > button, #guide > .tripTabs > button')||[])]
// 标签上写键：前一页 LT、后一页 RT，和上面大分页的 LB / RB 一样；只有两页时左边 LT、右边 RT。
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
// 手柄在电脑箱里的快捷键：X 从光标这只开始多选，多选时 X 选重复的、Y 放生所选。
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
// 手记一页放不下时自己往下滚：上下键先滚，滚到头再挪光标。next 是光标本来要去的控件。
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
    // 没遇到过的那几只，图还没载过。
    art.loadWild(Object.keys(index.mounts.rides),['Idle']).then(()=>$('ridesPage')?.isConnected&&fillIcons()).catch(()=>{})
  }else if(a.school?.stolen){
    body.innerHTML=school.COVER+'<p class="journalHint">纪念册夹在手记里，也被叼走了。找到阿影就能拿回来，离开这一带也会自己飞回来。</p>'
  }else{
    // 路上得到的照片：[画布 id, 说明, 怎么画]，再多一张就在这里加一行。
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
    // 出发那天还不认识电龙；和它的合照另有一张。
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
  // 清空：留着的旧按钮会和对话卡里的同名。
  if(box){box.hidden=true;box.textContent=''}
  showPhoto(null)
  $('ui').classList.remove('story-talking')
}
// 刚答完的那段：服务器收到之前，晚一步到的旧状态里还有它，别又弹出来。真没办成（被拒绝）过一会儿会再出现。
let answered=null, answeredUntil=0
function chooseStory(point, command) {
  answered=point.ticket
  answeredUntil=performance.now()+1200
  closeStory()
  send(command==='dismiss'?'dismiss':'resolve',command==='dismiss'?undefined:[point.ticket,command])
}
// ---- 同屏双人：交给主机合并的对话 ----
// 这边正在看的对话；没有、或上面盖着别的界面时为 null。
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
// ---- 谁在说话 ----
let lastWho='', spokenBy={who:null,since:0}
const whoIs=(name,title,form)=>speakers.describe(name,title,{players:state?.players,scene:state?.scene,cards:index?.people,forms:map?.forms,form})
// 名字后面的小标：同屏写 1P / 2P，单人只在自己说话时写「你」。
const seatMark=who=>who.kind!=='player'?'':document.documentElement.dataset.couch?(who.seat===seat?document.documentElement.dataset.couch:3-document.documentElement.dataset.couch)+'P':who.seat===seat?'你':''
const speakerNow=(name,title)=>{const who=whoIs(name,title);return {kind:who.kind,name:who.name,color:who.color,mark:seatMark(who)}}
function showSpeaker(box,tag,name,title,form) {
  const who=whoIs(name,title,name===title?form:null), key=who.kind+name
  const changed=lastWho!==key
  lastWho=key
  speakers.dress(box,box.querySelector('header'),box.querySelector(tag),who,seatMark(who),changed)
  drawFace(box.querySelector('header canvas'),who,form)
}
// 头像：人、换了衣服的人、伙伴、自己画的，都没有就写名字的第一个字。旁白和地点说明不画（地点自带伙伴的照画）。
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
    // 图还没载进来：先写名字，载好再换。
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
  // pad：这边现在用的是手柄；back：B 键那个按钮是第几个；onBack：光标停在它上面。
  return {choices:buttons.map(b=>b.textContent),cmds:buttons.map(b=>b.dataset.resolve||''),focus:buttons.indexOf(at),
    pad:document.documentElement.hasAttribute('data-gamepad'),back:buttons.findIndex(b=>b.matches('.talkBack')),onBack:!!at?.matches('.talkBack')}
}
// 主机告诉这边合上了没有；合上时把自己的对话框藏起来。收起时晚一点再放出来，不让正在关的框闪一下。
export function talkTogether(picked) {
  together=picked
  if(picked)document.body.dataset.talk='shared'
  else if(document.body.dataset.talk&&(talkInfo()||performance.now()>heldUntil))delete document.body.dataset.talk
}
export const talkHeld=()=>performance.now()<heldUntil
const talkHold=()=>{heldUntil=performance.now()+TURN_HOLD}
// 对方翻到了第 stage 步，这边跟上（不再出一遍声）。
export function talkGo(stage) {
  talkHold()
  if(storyActive()&&storyPoint) {
    storyLine=Math.min(stage,storyPoint.dialogue.length-1)
    return paintStory(true)
  }
  for(let i=talkInfo()?.stage??stage;i<stage&&sheetTalk.advance();i++);
}
// 这边选了 cmd（dismiss 是看完收起）：合着的时候告诉主机，由它决定对方要不要跟着。
function talkDone(id,cmd) {
  const tell=together
  if(!tell)return
  talkHold()
  tell(id,cmd)
}
// 对方选了 cmd，这边照做；没有这个选项就收起。
export function talkPartner(id,cmd) {
  if(talkInfo()?.id!==id)return // 这边刚好换成了另一段，不能替它答
  together=null
  talkHold()
  if(storyActive()&&storyPoint)return chooseStory(storyPoint,storyPoint.buttons.some(([c])=>c===cmd)?cmd:'dismiss')
  const same=sheetTalk?.box.isConnected&&[...sheetTalk.box.querySelectorAll('[data-resolve]')].find(b=>b.dataset.resolve===cmd)
  if(same)same.click()
  else $('fieldSheet')?.close()
}
// 鼠标或触屏点了主机那个框：-1 是继续，-2 是返回，其他是第几个选项。
export function talkPress(i) {
  const root=storyActive()?$('storyDialogue'):sheetTalk?.box
  if(i<0)root?.querySelector(i===-2?'.talkBack':'#storyNext')?.click()
  else (storyActive()?root:root?.querySelector('.storyChoices'))?.querySelectorAll('button')[i]?.click()
}

// 对话带着照片（dragon_photo.py）：在对话框上方摆出来，这段对话收起才收走。刚拍的那张闪一下。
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
    // 有得选的时候先停半拍；一直连按就一直不算，松手停一下再按才选。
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
  // 同一段对话的内容变了（比如同伴刚替两人做了决定）：回到第一句变了的地方，别停在后面跳过新内容。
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
  // 标题卡在时，开场对话等它收起再出来。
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

// 手柄和键盘的收线按键与触屏按钮共用同一入口。
export function reelActive() { return fishing.active() }
export function reelTap(key) { fishing.tap(key) }
// 枫桥镇：正在玩小活动或坐在小火车上时，按键先交给它。
// 离开野外画面（进对战、看结果）时收起小活动：面板不能盖在战斗上，也不能继续吃确认键。回到野外由下一份快照重新打开。
export const leaveTown=()=>townUi.hide()
export const townShared=()=>townUi.sharedInfo(), townShare=(on,steer)=>townUi.share(on,steer)
export const townActive=()=>townUi.active(), townPlaying=()=>townUi.playing(), townTap=k=>townUi.tap(k), townSteer=x=>townUi.steer(x), townPress=k=>townUi.press(k)

// ---- 手柄按 A / 谁在说话 ----
// A 现在该按的「继续」；光标自己移到别的按钮上时不算（两人合着的框里看不到这个光标，仍是继续）。
export function talkNext() {
  const root=storyActive()?$('storyDialogue'):$('fieldSheet')?.open&&sheetTalk?.box.isConnected?sheetTalk.box:null
  const next=root?.querySelector('#storyNext'), at=pad.marked()
  return !next||next.hidden||!together&&at&&at!==next&&root.contains(at)?null:next
}
// 正在显示的这句是谁说的，给画面标感叹号用；spot 是在哪个地点聊。自己人和旁白的 who 是空的。没在对话时为 null。
function talkNow() {
  const now=speakingNow()
  if(!now)spokenBy={who:null,since:0}   // 聊完了：下次开口再跳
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
  // since：这个人开口的时刻，地图上的人跟着轻轻跳一下（speakers.js 的 hop）；跨页可比。
  if(spokenBy.who!==who)spokenBy={who,since:performance.timeOrigin+performance.now()}
  return {spot,who:now.kind==='person'?who:'',seat:now.seat,color:talking?now.color:'',since:spokenBy.since}
}
