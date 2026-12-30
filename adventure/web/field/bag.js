// The bag and wardrobe pages, local places to go, and the wallet and ball shown in the field.
import { tr } from '../i18n.js'
import * as life from '../life.js'
import { map, art, index, region } from '../world.js'
import * as pad from '../pad.js'
import * as shopUi from '../shop.js'
import { $, send, beep, state, seat, title } from './context.js'
import { canMate, openMate } from './mate.js'

function travelButton(label,sub,value,go=()=>send('interact',value)) {
  const b=document.createElement('button')
  b.className='localStop'
  b.innerHTML='<strong>'+label+'</strong><small>'+sub+'</small>'
  b.onclick=()=>{ $('fieldSheet').close(); go() }
  $('exits').appendChild(b)
  return b
}
export function stopKey(a) {
  return (a.met||[]).join(',')+'-'+a.routes.length+'-'+canMate()
}
export function localStops(a) {
  $('exits').dataset.stops=stopKey(a)
  // The companion walks behind the player, so looking at her takes a moment; here she is always found.
  const mate=state.solo && a.trip?.bond && state.players[1-seat]
  if(mate) travelButton(tr('找{name}', { name: mate.name }),canMate()?tr('一起做点什么'):tr('现在不方便'),null,openMate).disabled=!canMate()
  if(a.counter) travelButton(a.keeper?.[0]||tr('自助柜台'),a.shopName||tr('购物'),'counter')
  if($('inventory') && !a.counter && !a.people.some(p=>p[5])) {
    const door=map.gates.findIndex(g=>index.shops.includes(g.to))
    if(door>=0) travelButton(index.shopLabels?.[map.gates[door].to]||tr('商店'),map.gates[door].name,door)
  }
  if(a.pier) travelButton(tr('去钓鱼'),tr('水边抛竿'),'pier')
  // Only whom this trainer has talked to: names nobody has told are no places to go.
  for(const [n,name,,,,shop] of a.people) if(a.met?.includes(n)) travelButton(name,shop?tr('商店'):tr('对话'),{talk:n})
  for(const [name,z,,,to,n] of a.routes) if(z===region) travelButton(title(to),name,{route:n})
}
export function inventory(a) {
  shopUi.inventory(a,{send,index,art,look:state.players[seat].look,names:map.forms})
}
export function updateWardrobe(a) {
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
export function openWardrobe() {
  $('sheetBody').innerHTML='<section id="wardrobe"></section>'
  updateWardrobe(state.scene)
}
export function backpack() {
  const a=state.scene
  $('sheetBody').innerHTML=(a.bag?
    '<header class="wallet"><h3>' + tr('道具背包') + '</h3><strong>' + tr('{coins} 金币', { coins: a.coins }) + '</strong></header><section id="inventory"></section>':
    '<p class="wallet">' + tr('金币 {coins}　香饵 {bait}', { coins: a.coins, bait: a.bait }) + '</p>') +
    '<section id="camp"><h3 class="areaTime">' + title(region) + '　<span id="bagTime">' + life.clockLabel(a.minutes,a.day) +
    '</span></h3><button id="morning">' + tr('睡到早上') + '</button><button id="evening">' + tr('等到夜里') +
    '</button></section><p id="invitation"></p><div id="exits"></div>'
  shopUi.stopFeeding()
  if(a.bag) inventory(a)
  localStops(a)
  for(const [id,hour] of [['morning',8],['evening',20]]) $(id).onclick=()=>{
    $('fieldSheet').close()
    send('rest',hour)
  }
}
export function shop(a,panel,again) {
  shopUi.shopPanel(a,panel,{send,beep,index,art,look:state.players[seat].look,again})
}
export function updateFieldWallet(a) {
  walletPop(a.coins??0)
  const ball=shopUi.ballInfo(a,index), button=$('quickBall')
  const key=ball.kind+'|'+ball.count
  if(button.dataset.ball!==key) {
    button.dataset.ball=key
    button.innerHTML=shopUi.itemIcon(ball.kind,index)+'<span><span class="ballName">'+ball.name+' </span>×'+ball.count+'</span>'
    button.setAttribute('aria-label',tr('{name}，剩余 {count} 个；切换球', { name: ball.name, count: ball.count }))
  }
  // The key changes the kind of ball and throws none: without another kind it has nothing to do.
  const other=shopUi.nextBall(a)
  button.dataset.swap=other&&other!==ball.kind?' '+tr('换球'):''
  button.disabled=!!a.lines[seat]
}
export function cycleBall() {
  const a=state.scene, kind=shopUi.nextBall(a)
  if(kind && kind!==a.ball) {
    send('use',['ball',kind])
    beep('notice')
  }
}

// Money that comes or goes jumps up beside the wallet, so that nobody misses it.
let shownCoins=null
function walletPop(coins) {
  const box=$('fieldMoney')
  box.lastElementChild.textContent=coins
  const before=shownCoins
  shownCoins=[seat,coins]
  if(!before || before[0]!==seat || before[1]===coins) return
  const pop=document.createElement('b')
  pop.className='walletPop'+(coins<before[1]?' less':'')
  pop.textContent=(coins<before[1]?'−':'+')+Math.abs(coins-before[1])
  box.parentElement.append(pop)
  setTimeout(()=>pop.remove(),1900)
}
