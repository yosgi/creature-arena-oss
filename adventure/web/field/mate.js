// What a trainer can do with the friend beside them: the action button that offers it, the small
// panel with the choices, and picking a gift. The rules are in activities/bond.py.
import { tr } from '../i18n.js'
import { index } from '../world.js'
import { itemIcon } from '../shop.js'
import * as pad from '../pad.js'
import { $, send, beep, toast, state, seat, esc } from './context.js'

const now = () => performance.now()
const bond = () => state?.scene?.trip?.bond || null
const friend = () => state.players[1 - seat].name || tr('好友')
const STAND = 900 // ms without walking or talking before the friend is offered, so skipping lines never opens it
const SCENE = 1800 // the same after a talk or a scene of a story, whose last picture is still being looked at
const GONE = 1500 // the same after the button was for somebody or something: they may only have walked on
const ASIDE = 1600 // ms, for whoever does not look at the friend or has something to use close by
const ANSWER = { five: tr('击掌！'), eat: tr('一起吃'), race: tr('比就比！'), gift: tr('收下') }
const ICONS = {
  five: '<path d="M7 12V6a1.4 1.4 0 0 1 2.8 0v4-6a1.4 1.4 0 0 1 2.8 0v6-5a1.4 1.4 0 0 1 2.8 0v6-3a1.4 1.4 0 0 1 2.8 0v7c0 4-2.3 6-5.6 6-3 0-4.5-1.3-6-4l-2.2-4c-.8-1.5 1.2-2.5 2.2-1.2Z" fill="#ffd9a8"/>',
  eat: '<path d="M4 11c0-4 4-6 8-6s8 2 8 6c0 1.5-1 2-1 2v5a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 5 18v-5s-1-.5-1-2Z" fill="#eeb35d"/><path d="M9 9v3M12 8.5v3M15 9v3" fill="none"/>',
  give: '<path d="M4 10h16v10H4Z" fill="#ef8f7b"/><path d="M3 7h18v3.5H3Z" fill="#ffb3a0"/><path d="M12 7v13M12 7C9 7 7 5.5 8 4s3.5 0 4 3c.5-3 3-4.5 4-3s-1 3-4 3Z" fill="#fff1b8"/>',
  race: '<path d="M6 21V4" fill="none"/><path d="M6 4h12v9H6Z" fill="#fff"/><path d="M6 4h4v4.5H6ZM14 4h4v4.5h-4ZM10 8.5h4V13h-4Z" fill="#26303a" stroke="none"/>',
  poke: '<path d="M4 13h9l-2.5-6.5c-.5-1.5 1.7-2.3 2.4-.8L16 12h3v7h-7c-2 0-3-1-4-3H4Z" fill="#ffd9a8"/>',
}
const icon = id => '<svg aria-hidden="true" viewBox="0 0 24 24" stroke="#17282e" stroke-width="1.6" stroke-linejoin="round" stroke-linecap="round">' + ICONS[id] + '</svg>'

// ---- The action button ----
let stoodAt = 0, was = ''
// Fills what is free on the action keys: {primary, chip} as decided so far, changed in place. An
// invitation of the friend may take the small button, except from a throw; the general offer only an
// empty main button.
// scene: a talk is open or a story shows something around this trainer. facing: false when they look
// elsewhere. around: something to use, or somebody, is near (nearby.js). Neither takes the button away from
// two who stand still beside each other: it only comes later, or it would flash up on the way to something.
// Returns {label, quiet, offer} or null.
export function pickMate(r, o, t = now()) {
  const { b, me, moving, busy, scene, facing, around } = o
  // Whoever presses the key again and again for something that has just gone does not mean the friend.
  if (moving || busy || r.primary) stoodAt = Math.max(stoodAt, t)
  if (r.primary === 'interact' || r.primary === 'ride') stoodAt = Math.max(stoodAt, t + GONE - STAND)
  if (scene) stoodAt = Math.max(stoodAt, t + SCENE - STAND)
  if (!b?.near) return null
  const offer = b.offer
  if (offer && offer.by !== me) {
    if (r.primary === 'throw' && r.chip) return null
    if (!r.primary) r.primary = 'mate'
    else if (r.chip !== 'throw') r.chip = 'mate'
    else return null
    return { offer: offer.id, kind: offer.kind, label: ANSWER[offer.kind], quiet: false }
  }
  if (r.primary || busy || offer || t - stoodAt < (around || facing === false ? ASIDE : STAND)) return null
  r.primary = 'mate'
  return { label: tr('找{name}', { name: o.name }), quiet: true }
}
// The action key was pressed while it offered nothing.
export function missed(t = now()) { stoodAt = Math.max(stoodAt, t) }
export function press(found) {
  if (!found) return
  if (found.offer) send('bond', ['yes', found.offer])
  else openMate()
}

// ---- The panel ----
let box = null, item = '', count = 1, giving = false
const own = key => (key === 'coins' ? state.scene.coins : state.scene.bag[key] || 0)
const nameOf = key => (key === 'coins' ? tr('金币') : index.items[key]?.[0] || key)
const picture = key => (key === 'coins'
  ? '<svg aria-hidden="true" class="itemIcon" viewBox="0 0 24 24"><circle cx="12" cy="12" r="9" fill="#e8b447" stroke="#17282e" stroke-width="2"/><path d="M12 7l3.5 5-3.5 5-3.5-5Z" fill="#fff1b2"/></svg>'
  : itemIcon(key, index))
function shell() {
  if (box?.isConnected) return box
  box = document.createElement('dialog')
  box.id = 'mateBox'
  box.className = 'card'
  box.onclose = () => { stoodAt = now(); if (giving) send('bond', ['choose', false]); giving = false; box.remove(); box = null }
  box.addEventListener('cancel', e => { if (back()) e.preventDefault() })
  box.addEventListener('click', e => {
    if (e.target !== box) return
    const r = box.getBoundingClientRect()
    if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) box.close()
  })
  $('ui').append(box)
  return box
}
// Gift pages go back one page; false on the first one.
function back() {
  if (item) { item = ''; pickItem(); return true }
  if (giving) { giving = false; send('bond', ['choose', false]); choices(); return true }
  return false
}
export function closeMate() { box?.close() }
export const canMate = () => !!bond()?.near
export function openMate() {
  if (!canMate()) return
  send('axis', [0, 0, -1])
  item = ''
  giving = false
  shell()
  choices()
  if (!box.open) box.showModal()
}
function fill(html, page) {
  box.dataset.page = page
  box.innerHTML = html + '<button class="lite" data-back>' + tr('返回') + '</button>'
  box.querySelector('[data-back]').onclick = () => { if (!back()) box.close() }
}
function choices() {
  const b = bond(), hungry = b?.meals > 0
  const rows = [
    ['five', tr('击掌')], ['eat', tr('分着吃'), hungry ? b?.bread ? '' : tr('没有面包') : tr('今天吃饱了')],
    ['give', tr('送东西')], ['race', tr('赛跑')], ['poke', tr('戳一下')],
  ]
  fill('<h3>' + tr('和{name}一起', { name: esc(friend()) }) + '</h3><div class="mateGrid">' + rows.map(([id, name, note = '']) =>
    '<button data-mate="' + id + '"' + (note ? ' data-none' : '') + '>' + icon(id) + '<span>' + name + '</span>' + (note ? '<small>' + note + '</small>' : '') + '</button>').join('') + '</div>', 'choices')
  for (const el of box.querySelectorAll('[data-mate]')) el.onclick = () => {
    const id = el.dataset.mate
    if (id === 'give') {
      giving = true
      send('bond', ['choose', true])
      beep(640, .04)
      return pickItem()
    }
    send('bond', [id])
    box.close()
  }
  pad.clear()
  box.querySelector('[data-mate]').focus({ preventScroll: true })
}
function pickItem() {
  const b = bond(), room = b?.room || {}
  const rows = Object.keys(room).filter(key => own(key) > 0)
  fill('<h3>' + tr('送什么给{name}？', { name: esc(friend()) }) + '</h3><div class="mateItems">' + (rows.length ? rows.map(key =>
    '<button data-item="' + key + '"' + (room[key] ? '' : ' disabled') + '>' + picture(key) + '<span>' + esc(nameOf(key)) + '</span><b>' + own(key) + '</b>' +
    (room[key] ? '' : '<small>' + tr('对方装不下了') + '</small>') + '</button>').join('') : '<p>' + tr('口袋空空的，下次再送吧。') + '</p>') + '</div>', 'items')
  for (const el of box.querySelectorAll('[data-item]')) el.onclick = () => { item = el.dataset.item; count = 1; pickCount() }
  pad.clear()
  box.querySelector('button:not(:disabled)')?.focus({ preventScroll: true })
}
export const steps = most => (most >= 40 ? [-10, -1, 1, 10] : most >= 12 ? [-5, -1, 1, 5] : [-1, 1])
function pickCount() {
  const most = bond()?.room?.[item] || 0
  if (!most) { item = ''; return pickItem() }
  send('bond', ['choose', true])
  count = Math.min(count, most)
  const row = steps(most), half = row.length / 2, step = n => '<button data-step="' + n + '">' + (n > 0 ? '+' : '−') + Math.abs(n) + '</button>'
  fill('<h3>' + picture(item) + esc(nameOf(item)) + '</h3><div class="mateCount">' + row.slice(0, half).map(step).join('') + '<strong aria-live="polite"></strong>' + row.slice(half).map(step).join('') +
    '</div><p class="mateLeft"></p><button class="gold" id="giveNow">' + tr('送给{name}', { name: esc(friend()) }) + '</button>', 'count')
  const show = () => {
    box.querySelector('.mateCount strong').textContent = '×' + count
    box.querySelector('.mateLeft').textContent = tr('送出后自己还剩 {n}', { n: own(item) - count })
  }
  for (const el of box.querySelectorAll('[data-step]')) el.onclick = () => {
    count = Math.max(1, Math.min(bond()?.room?.[item] || 1, count + Number(el.dataset.step)))
    beep(640, .04)
    show()
  }
  $('giveNow').onclick = () => {
    const ticket = bond()?.ticket
    if (!ticket) return
    giving = false
    send('bond', ['give', ticket, item, count])
    box.close()
  }
  show()
  pad.clear()
  $('giveNow').focus({ preventScroll: true })
}

// Every state: the panel closes by itself when the friend walks off or something else begins.
let missing = 0
export function updateMate(talking) {
  if (!box?.open) { missing = 0; return }
  const near = !!bond()?.near
  missing = near ? 0 : missing || now()
  if (talking || state.fight || missing && now() - missing > 500) {
    if (!talking && !state.fight) toast(tr('{name}走开了。', { name: friend() }))
    return box.close()
  }
  // The bag changed meanwhile, for instance through a gift of the friend.
  const key = JSON.stringify([bond()?.room, bond()?.meals, bond()?.bread])
  if (was && key !== was && near) {
    if (box.dataset.page === 'items') pickItem()
    else if (box.dataset.page === 'count') {
      // The cursor stays: a press meant for "+1" must not give.
      const at = (pad.marked() || document.activeElement)?.dataset || {}
      pickCount()
      const same = 'back' in at ? box.querySelector('[data-back]')
        : at.step && (box.querySelector('[data-step="' + at.step + '"]') || box.querySelector('[data-step="1"]'))
      if (same) { same.focus({ preventScroll: true }); pad.mark(same) }
    }
  }
  if (near) was = key
}
