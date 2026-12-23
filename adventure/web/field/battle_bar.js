// The bar above a battle: opponent, phase and retreat.
import { tr } from '../i18n.js'
import { map } from '../world.js'
import * as pad from '../pad.js'
import { $ } from './context.js'

export function battleUI(ui,a,transmit) {
  if(a.trial){
    const control=a.canRetreat===false?'<small class="gymMatchRule">' + tr('馆主战 · 无法撤退') + '</small>':
      '<button id="retreat" data-pad="' + pad.keyName('Start') + '" aria-label="' + tr('撤退（{key}）', { key: pad.keyName('Start')==='Start'?tr('手柄 Start'):pad.keyName('Start') }) + '">' + tr('撤退') + '</button>'
    ui.insertAdjacentHTML('beforeend','<section id="encounterBar"><div><strong>'+a.trial+'</strong><small id="trialPhase"></small><small id="battleMoney"></small></div>'+control+'</section>')
    if($('retreat')) $('retreat').onclick=()=>{ $('retreat').disabled=true; transmit('retreat') }
    return
  }
  ui.insertAdjacentHTML('beforeend',
    '<section id="encounterBar"><div><strong>' + map.forms[a.key] + '</strong><span class="foeLevel">Lv.' + a.level +
      '</span><small id="wildHp"></small><small id="battleMoney"></small></div><button id="retreat" data-pad="' + pad.keyName('Start') + '" aria-label="' +
      tr('撤退（{key}）', { key: pad.keyName('Start')==='Start'?tr('手柄 Start'):pad.keyName('Start') }) + '">' + tr('撤退') + '</button></section>')
  $('retreat').onclick=()=>{ $('retreat').disabled=true; transmit('retreat') }
}
export function updateBattle(a) {
  if($('battleMoney') && a.wallet!=null) $('battleMoney').textContent=tr('{wallet} 金币', { wallet: a.wallet })
  if(a.trial && $('trialPhase')){
    $('trialPhase').textContent=a.phase?tr('第二阶段 · 护盾与绝招'):a.duel?'':a.coop?tr('双人协作'):tr('独自挑战')
    $('encounterBar').classList.toggle('opening',!!a.phase)
    return
  }
  if (!$('wildHp')) return
  // Full health says nothing, least of all while the battle is still loading.
  $('wildHp').textContent=[a.hp<100?tr('体力 {hp}%', { hp: a.hp }):'', a.coop?tr('双人协作'):''].filter(Boolean).join(' · ')
  $('retreat').disabled=!!a.ending
}
