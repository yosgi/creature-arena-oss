// The bag and wardrobe pages, local places to go, and the wallet and ball shown in the field.
import * as life from '../life.js'
import { map, art, index, region } from '../world.js'
import * as pad from '../pad.js'
import * as shopUi from '../shop.js'
import { $, send, beep, state, seat, title } from './context.js'

function travelButton(label,sub,value) {
  const b=document.createElement('button')
  b.className='localStop'
  b.innerHTML='<strong>'+label+'</strong><small>'+sub+'</small>'
  b.onclick=()=>{ $('fieldSheet').close(); send('interact',value) }
  $('exits').appendChild(b)
}
export function stopKey(a) {
  return a.people.map(p=>p[0]).join(',')+'-'+a.routes.length
}
export function localStops(a) {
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
export function inventory(a) {
  shopUi.inventory(a,{send,index,art,look:state.players[seat].look,names:map.names})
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
export function shop(a,panel) {
  shopUi.shopPanel(a,panel,{send,beep,index})
}
export function updateFieldWallet(a) {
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
export function cycleBall() {
  const a=state.scene, kind=shopUi.nextBall(a)
  if(kind && kind!==a.ball) {
    send('use',['ball',kind])
    beep('notice')
  }
}
