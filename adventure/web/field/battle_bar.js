// The bar above a battle: opponent, phase and retreat.
import { tr } from '../i18n.js'
import { map } from '../world.js'
import * as pad from '../pad.js'
import { $, state } from './context.js'

// The button may be pressed again after a moment, in case the first press got lost.
const AGAIN=1500 // ms
let pressed=-AGAIN
const resting=()=>performance.now()-pressed<AGAIN
// A battle for two ends for both, so the key asks first: the battle goes on, the button says what a second press does.
const ASKS=4000, DOUBLE=350 // ms: how long the question stands; a second press sooner than that is still the first one
let asked=-ASKS, both=false
const shared=a=>!!(a.coop||a.duel||a.joining)&&!state?.solo
function leaving(transmit) {
  const button=$('retreat')
  if(!button) return
  asked=-ASKS
  const plain=button.innerHTML
  button.onclick=()=>{
    const since=performance.now()-asked
    if(both&&since<DOUBLE)return
    if(both&&since>=ASKS){
      asked=performance.now()
      const mine=asked
      button.textContent=early?tr('再按一次：两个人都不打了'):tr('再按一次：两个人一起撤退')
      button.dataset.asks=''
      setTimeout(()=>{ if(asked===mine){ asked=-ASKS; button.innerHTML=plain; delete button.dataset.asks } },ASKS)
      return
    }
    pressed=performance.now(); button.disabled=true; transmit('retreat')
    setTimeout(()=>{ if(!('over' in button.dataset)) button.disabled=false },AGAIN)
  }
}
const rule=()=>'<small class="gymMatchRule">' + tr('馆主战 · 无法撤退') + '</small>'
// early: the leader's match, which can only be left before it begins. That is no retreat, and it says so.
const button=leader=>{
  early=!!leader
  const key=pad.keyName('Start')==='Start'?tr('手柄 Start'):pad.keyName('Start')
  return '<button id="retreat" data-pad="' + pad.keyName('Start') + '" aria-label="' + (early?tr('先不打了（{key}）', { key }):tr('撤退（{key}）', { key })) + '">' + (early?tr('先不打了'):tr('撤退')) + '</button>'
}
let send=null, early=false
export function battleUI(ui,a,transmit) {
  send=transmit; pressed=-AGAIN; both=shared(a)
  if(a.trial){
    // The leader's match may be left until it begins, that is, until the first picture is there.
    const control=a.canRetreat===false?rule():button(a.met==='gym')
    ui.insertAdjacentHTML('beforeend','<section id="encounterBar"><div><strong>'+a.trial+'</strong><small id="trialPhase"></small><small id="battleMoney"></small></div>'+control+'</section>')
    leaving(transmit)
    return
  }
  ui.insertAdjacentHTML('beforeend',
    '<section id="encounterBar"><div><strong>' + map.forms[a.key] + '</strong><span class="foeLevel">Lv.' + a.level +
      '</span><small id="wildHp"></small><small id="battleMoney"></small></div>' + button() + '</section>')
  leaving(transmit)
}
export function updateBattle(a) {
  both=shared(a)
  if($('battleMoney') && a.wallet!=null) $('battleMoney').textContent=tr('{wallet} 金币', { wallet: a.wallet })
  if(a.trial && $('trialPhase')){
    $('trialPhase').textContent=a.phase?tr('第二阶段 · 护盾与绝招'):a.duel?'':a.coop?tr('双人协作'):tr('独自挑战')
    $('encounterBar').classList.toggle('opening',!!a.phase)
    if((a.canRetreat===false)===!!$('retreat')) {
      $('encounterBar').lastElementChild.outerHTML=a.canRetreat===false?rule():button(a.met==='gym')
      leaving(send)
    }
    over(a)
    return
  }
  if (!$('wildHp')) return
  // Full health says nothing, least of all while the battle is still loading.
  $('wildHp').textContent=[a.hp<100?tr('体力 {hp}%', { hp: a.hp }):'', a.coop?tr('双人协作'):''].filter(Boolean).join(' · ')
  over(a)
}
function over(a) {
  const b=$('retreat')
  if(!b) return
  if(a.ending) b.dataset.over=''
  b.disabled=!!a.ending||resting()
}
