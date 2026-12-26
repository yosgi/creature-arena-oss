// The frame of the field menu: its pages, tabs, key labels and keeping the cursor when a page is
// redrawn. The pages are in bag.js, crew.js, guide.js and minimap.js.
import * as pad from '../pad.js'
import * as fishing from '../fishing.js'
import { $, send, state } from './context.js'
import { choiceCaps } from './dialogue.js'
import { toGoal } from './guide.js'

export function settings() {
  $('sheetBody').innerHTML='<section id="prefs"></section>'
  dispatchEvent(new CustomEvent('prologue:prefs',{detail:$('prefs')}))
}

// Pages of the menu as [id, label, function that draws it]; field.js puts them together.
export let MENU_PAGES = []
export function bindMenu(pages) { MENU_PAGES=pages }
// Keeps the cursor (controller highlight or keyboard focus) on the same control when a panel is
// redrawn, if it still exists.
export function keepFocus(box,redraw) {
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
  // The clothes shop is laid out like the wardrobe but is no page of the menu.
  if(!sheet?.open || $('sheetBody').querySelector('.boutique') || !$('sheetBody').querySelector('#camp, #wardrobe, #wildList, #guide, #fullMap, #prefs')) return null
  return sheet.querySelector('#fieldMenuTabs [aria-current="true"]')?.dataset.menuPage
}
export function openMenu(page='bag') {
  if(!$('fieldMenu') || $('fieldMenu').disabled) return
  const entry=MENU_PAGES.find(([id])=>id===page)
  if(!entry || (page==='journal' && !state.scene.trip)) return
  const sheet=$('fieldSheet')
  if(!sheet.open) send('axis',[0,0,-1]) // stop, whatever was pressed before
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
  if(page==='journal') toGoal()
}
// Switched between controller and keyboard: update the key names written on open panels.
export function keysChanged() {
  pad.refreshKeycaps()
  choiceCaps()
  fishing.keysChanged()
  if($('retreat')) $('retreat').dataset.pad=pad.keyName('Start')
  if(!$('fieldMenuTabs')) return
  tabKeys(false)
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
// Sub-pages (team / box, kinds of clothes, the journal) are turned with LT / RT.
export const subTabs=()=>[...($('sheetBody')?.querySelectorAll('#crew > .tripTabs > button, #guide > .tripTabs > button, #wardrobe > .tripTabs > button')||[])]
// Key labels on the tabs: LT on the previous page, RT on the next, like LB / RB on the main tabs.
// With two pages LT is on the left and RT on the right.
// While the open one has pages of its own, LT and RT turn those first (popup.js): the label then
// is on the page bar.
let place={index:0,count:1}
globalThis.addEventListener?.('prologue:page',e=>{ place=e.detail; tabKeys(false) })
export function tabKeys(fresh=true){
  if(fresh)place={index:0,count:1}
  const tabs=subTabs(), at=tabs.findIndex(b=>b.classList.contains('gold')), n=tabs.length
  if(at<0)return
  for(const b of tabs)delete b.dataset.shoulder
  if(n<2)return
  const before=place.index===0, after=place.index===place.count-1
  if(n===2){
    if(at?before:after)tabs[1-at].dataset.shoulder=pad.keyName(at?'LT':'RT')
    return
  }
  if(before)tabs[(at+n-1)%n].dataset.shoulder=pad.keyName('LT')
  if(after)tabs[(at+1)%n].dataset.shoulder=pad.keyName('RT')
}
