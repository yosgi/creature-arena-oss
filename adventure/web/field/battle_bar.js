// The bar above a battle: opponent, phase and retreat.
import { map } from '../world.js'
import * as pad from '../pad.js'
import { $ } from './context.js'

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
