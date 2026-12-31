// Building blocks of the HTML interface: buttons, cards, dialogs, the toast and the save icon.
import { tr } from '../i18n.js'
import { $, ui } from './page.js'
import { beep } from './sound.js'
import * as pad from '../pad.js'
import { firstPlace, readingTime, saidThere } from '../field/toast_place.js'

let toastTimer
let saveTimer = 0
export function flashSave() {
  beep('save')
  const el = $('saveFlash')
  if (!el) return
  el.hidden = false
  // To the left of the button row at the upper right, clear of the action buttons below.
  const nav = $('nav').getBoundingClientRect()
  if (nav.width) {
    el.style.right = Math.round(innerWidth - nav.left + 6) + 'px'
    el.style.top = Math.round(nav.top + nav.height / 2 - el.offsetHeight / 2) + 'px'
  }
  el.classList.remove('show')
  void el.offsetWidth
  el.classList.add('show')
  clearTimeout(saveTimer)
  saveTimer = setTimeout(() => { el.hidden = true; el.classList.remove('show') }, 1100)
}
export function toast(str) {
  hideToast()
  const el = $('toast')
  if (saidThere(str)) return
  el.textContent = str
  el.hidden = false
  // An open dialog covers normal layers, so the toast moves to the top layer (popover) while it
  // shows.
  if (el.showPopover && document.querySelector('dialog[open]')) {
    el.popover = 'manual'
    el.showPopover()
  }
  firstPlace(el)
  toastTimer = setTimeout(hideToast, readingTime(str))
}
export function hideToast() {
  clearTimeout(toastTimer)
  $('toast').hidden = true
  $('toast').removeAttribute('popover')
  delete $('toast').dataset.both
}
export function btn(id, text, cls = '') {
  return '<button id="' + id + '" class="' + cls + '">' + text + '</button>'
}
export function on(id, fn) {
  if ($(id))
    $(id).onclick = () => {
      beep('confirm')
      fn()
    }
}
export function panel(html, cls = '') {
  ui.innerHTML = '<section class="center card stack ' + cls + '">' + html + '</section>'
}
export function retirePanel(dialog) {
  if (dialog.dataset.retiring) return
  dialog.dataset.retiring = '1'
  // Release IDs immediately so a new panel can open before the exit completes.
  for (const child of dialog.querySelectorAll('[id]')) child.removeAttribute('id')
  const delay = matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 200
  setTimeout(() => { if (!dialog.open) dialog.remove() }, delay)
}
// Where the mark was before each panel, so that it goes back there and not to the first button.
const openers = new WeakMap()
export function openPanel(contents) {
  const at = pad.marked(), host = at?.closest('dialog')
  const dialog = document.createElement('dialog')
  dialog.className = 'card lan-menu'
  dialog.innerHTML = '<div class="stack">' + contents + btn('lanClose', tr('返回'), 'lite') + '</div>'
  ui.appendChild(dialog)
  openers.set(dialog, host ? openers.get(host) : at)
  dialog.onclose = () => {
    retirePanel(dialog)
    const from = openers.get(dialog), page = document.documentElement
    if ((page.hasAttribute('data-gamepad') || page.dataset.couch) && pad.visible(from) && !document.querySelector('dialog[open]')) pad.mark(from)
  }
  on('lanClose', () => dialog.close())
  dialog.showModal()
  return dialog
}
