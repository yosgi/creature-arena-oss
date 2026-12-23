// Pieces that show a creature in a panel: name, portrait, types and stats.
import { tr } from '../i18n.js'
import { map, art, index, ids } from '../world.js'
import { $, portrait } from './context.js'

export function formName(key) {
  return map.forms[key]
}
export function showPortrait(canvas,key,paint) {
  if (!art.imgs[ids[key]+'Idle']) return false
  paint(canvas,ids[key],true)
  return true
}

export const elements={water:tr('水'),fire:tr('火'),electric:tr('电'),rock:tr('岩石'),ground:tr('地面'),grass:tr('草'),ice:tr('冰'),steel:tr('钢'),
  ghost:tr('幽灵'),dark:tr('恶'),psychic:tr('超能'),poison:tr('毒'),fighting:tr('格斗'),normal:tr('一般'),dragon:tr('龙'),flying:tr('飞行'),bug:tr('虫'),fairy:tr('妖精')}
export function typeBadges(form) {
  const row=index.catalog[form]
  const types=[row[0],row[6]].filter(Boolean)
  return '<span class="monTypes" aria-label="' + tr('属性') + '">' +
    types.map(t=>
    '<span class="monType" data-type="'+t+'">'+(elements[t]||t)+'</span>').join('') + '</span>'
}
export function imageTag(k,shiny=false){
  return '<canvas class="monIcon'+(shiny?' shiny':'')+'" data-form="'+k+'" width="48" height="48"></canvas>'
}
export function fillIcons(){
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
  [tr('体力'),'#ff8d9d','<path d="M12 21 3.6 12.8C-1 7.8 5.8 1.9 12 8c6.2-6.1 13-.2 8.4 4.8Z"/>'],
  [tr('攻击'),'#f8d58b','<path d="M19 2 22 5 11 16 8 16 8 13Z"/><path d="m6 12 6 6-2 2-2-2-4 4-2-2 4-4-2-2Z"/>'],
  [tr('防御'),'#88d5f4','<path d="M12 2 21 6v6c0 5-5 8-9 10-4-2-9-5-9-10V6Z"/><path d="m12 6 5 2v4c0 3-2 5-5 7" fill="none" stroke="#30586b" stroke-width="1.6"/>']
]
export function statRow(m) {
  return '<span class="monStats">'+memberStats(m,index).map((value,i)=>{
    const [label,color,path]=STAT_ICONS[i]
    return '<span class="monStat" title="'+label+'" aria-label="'+label+' '+value+'"><svg viewBox="0 0 24 24" aria-hidden="true" fill="'+color+'">'+path+'</svg>'+value+'</span>'
  }).join('')+'</span>'
}
